// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win32 deep runtime thunks for libvodka_ntdll.so:
// - Linux futex-backed SRWLOCK, CONDITION_VARIABLE, InitOnce, WaitOnAddress,
//   recursive CRITICAL_SECTION, and Win32 Mutex synchronization primitives.
// - Per-thread 1088-slot TLS & FLS storage.
// - Real OS-backed bcrypt.dll (Linux getrandom + SHA-256/SHA-512/SHA-1/MD5)
//   and winhttp.dll (POSIX TCP + dynamic libssl.so TLS).
// - Complete UTF-8 <-> UTF-16LE conversion, file/mapping/system-info APIs,
//   and MinGW/UCRT C++ runtime thunks (_beginthreadex, stdio, heap, locale).

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const ucrt_sys_thunks = @import("ucrt_sys_thunks.zig");
const dll_domain = @import("dll_domain.zig");
const seh = @import("seh.zig");
const teb = @import("teb.zig");
const cpu_topology = @import("cpu_topology.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const linux = std.os.linux;

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;

const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const PROT_EXEC: c_int = 4;
const MAP_SHARED: c_int = 1;
const MAP_PRIVATE: c_int = 2;
const MAP_ANONYMOUS: c_int = 0x20;
const MAP_FAILED: usize = std.math.maxInt(usize);

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };
const Timeval = extern struct { tv_sec: i64, tv_usec: i64 };

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn malloc(size: usize) ?*anyopaque;
extern "c" fn calloc(nmemb: usize, size: usize) ?*anyopaque;
extern "c" fn realloc(ptr: ?*anyopaque, size: usize) ?*anyopaque;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn posix_memalign(memptr: *?*anyopaque, alignment: usize, size: usize) c_int;
extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn munmap(addr: *anyopaque, len: usize) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn lseek(fd: c_int, offset: i64, whence: c_int) i64;
extern "c" fn fsync(fd: c_int) c_int;
extern "c" fn ftruncate(fd: c_int, length: i64) c_int;
extern "c" fn isatty(fd: c_int) c_int;
extern "c" fn sched_yield() c_int;
extern "c" fn sysconf(name: c_int) c_long;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn getrandom(buf: [*]u8, buflen: usize, flags: c_uint) isize;
extern "c" fn realpath(path: [*:0]const u8, resolved: ?[*]u8) ?[*:0]u8;
extern "c" fn getpid() c_int;
extern "c" fn fopen(path: [*:0]const u8, mode: [*:0]const u8) ?*anyopaque;
extern "c" fn fclose(fp: *anyopaque) c_int;
extern "c" fn fread(ptr: *anyopaque, size: usize, nmemb: usize, fp: *anyopaque) usize;
extern "c" fn fseek(fp: *anyopaque, offset: c_long, whence: c_int) c_int;
extern "c" fn ftell(fp: *anyopaque) c_long;
extern "c" fn strerror(errnum: c_int) [*:0]const u8;
extern "c" fn strtol(nptr: [*:0]const u8, endptr: ?*?[*]u8, base: c_int) c_long;
extern "c" fn strtoul(nptr: [*:0]const u8, endptr: ?*?[*]u8, base: c_int) c_ulong;
extern "c" fn strtoll(nptr: [*:0]const u8, endptr: ?*?[*]u8, base: c_int) c_longlong;
extern "c" fn strtoull(nptr: [*:0]const u8, endptr: ?*?[*]u8, base: c_int) c_ulonglong;
extern "c" fn strtod(nptr: [*:0]const u8, endptr: ?*?[*]u8) f64;
extern "c" fn socket(domain: c_int, sock_type: c_int, protocol: c_int) c_int;
extern "c" fn connect(fd: c_int, addr: *const anyopaque, addrlen: u32) c_int;
extern "c" fn send(fd: c_int, buf: [*]const u8, len: usize, flags: c_int) isize;
extern "c" fn recv(fd: c_int, buf: [*]u8, len: usize, flags: c_int) isize;
extern "c" fn shutdown(fd: c_int, how: c_int) c_int;
extern "c" fn setsockopt(fd: c_int, level: c_int, optname: c_int, optval: *const anyopaque, optlen: u32) c_int;
extern "c" fn __errno_location() *c_int;

const AddrInfo = extern struct {
    ai_flags: c_int,
    ai_family: c_int,
    ai_socktype: c_int,
    ai_protocol: c_int,
    ai_addrlen: u32,
    ai_addr: ?*anyopaque,
    ai_canonname: ?[*:0]u8,
    ai_next: ?*AddrInfo,
};
extern "c" fn getaddrinfo(node: [*:0]const u8, service: [*:0]const u8, hints: ?*const AddrInfo, res: *?*AddrInfo) c_int;
extern "c" fn freeaddrinfo(res: *AddrInfo) void;

// ============================================================================
// Part 1: Linux Futex Helpers + SRWLOCK, CONDITION_VARIABLE, CRITICAL_SECTION,
//         InitOnce, WaitOnAddress, and Mutex Primitives
// ============================================================================

const FUTEX_WAIT_PRIVATE: u32 = 128;
const FUTEX_WAKE_PRIVATE: u32 = 129;

fn futexWait(addr: *const std.atomic.Value(u32), expected: u32, timeout_ms: u32) void {
    if (builtin.os.tag != .linux) return;
    var ts: linux.timespec = undefined;
    const ts_ptr: ?*const linux.timespec = if (timeout_ms == 0xFFFFFFFF) null else blk: {
        ts = .{
            .sec = @intCast(timeout_ms / 1000),
            .nsec = @intCast((timeout_ms % 1000) * 1_000_000),
        };
        break :blk &ts;
    };
    _ = linux.futex_4arg(
        @ptrCast(@constCast(&addr.raw)),
        .{ .cmd = .WAIT, .private = true },
        expected,
        ts_ptr,
    );
}

fn futexWake(addr: *const std.atomic.Value(u32), count: u32) void {
    if (builtin.os.tag != .linux) return;
    // Linux sys_futex FUTEX_WAKE expects a positive signed int (INT_MAX = 0x7FFFFFFF, NOT 0xFFFFFFFF = -1!)
    const clamped: u32 = @min(count, @as(u32, std.math.maxInt(i32)));
    _ = linux.futex_3arg(
        @ptrCast(@constCast(&addr.raw)),
        .{ .cmd = .WAKE, .private = true },
        clamped,
    );
}

// SRWLOCK state encoded directly in the low 32 bits of the 8-byte SRWLOCK:
//   0         = unlocked
//   0x80000000 = exclusive writer held
//   1..0x7FFF  = shared reader count
//   bit 30 (0x40000000) = waiters present hint
const SRW_WRITER: u32 = 0x8000_0000;
const SRW_WAITERS: u32 = 0x4000_0000;
const SRW_COUNT_MASK: u32 = 0x3FFF_FFFF;

fn srwWord(lock: *anyopaque) *std.atomic.Value(u32) {
    return @ptrCast(@alignCast(lock));
}

pub fn thunkInitializeSRWLock(lock: ?*anyopaque) callconv(win64_cc) void {
    const l = lock orelse return;
    const p: *u64 = @ptrCast(@alignCast(l));
    p.* = 0;
}

pub fn thunkTryAcquireSRWLockExclusive(lock: ?*anyopaque) callconv(win64_cc) u8 {
    const l = lock orelse return 0;
    const w = srwWord(l);
    return if (w.cmpxchgStrong(0, SRW_WRITER, .acquire, .monotonic) == null) 1 else 0;
}

pub fn thunkAcquireSRWLockExclusive(lock: ?*anyopaque) callconv(win64_cc) void {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.acq_srw, os_thunks.profNowNs() -| t0);
    const l = lock orelse return;
    const w = srwWord(l);
    var start_ms: u64 = 0;
    var logged = false;
    while (true) {
        const cur = w.load(.monotonic);
        if ((cur & (SRW_WRITER | SRW_COUNT_MASK)) == 0) {
            if (w.cmpxchgWeak(cur, cur | SRW_WRITER, .acquire, .monotonic) == null) return;
            continue;
        }
        const with_waiter = cur | SRW_WAITERS;
        if (cur != with_waiter) {
            _ = w.cmpxchgWeak(cur, with_waiter, .monotonic, .monotonic);
        }
        const watch = !logged and os_thunks.traceShutdownEnabled() and (os_thunks.isMainThread() or os_thunks.isShuttingDown());
        if (watch and start_ms == 0) start_ms = nowMsMonotonic();
        futexWait(w, with_waiter, if (watch) 3000 else 0xFFFFFFFF);
        if (watch and nowMsMonotonic() -| start_ms >= 2900) {
            logged = true;
            std.debug.print("vodka-srw-ex: >3s lock=0x{x} val=0x{x} tid={d} ret=0x{x}\n", .{
                @intFromPtr(l), w.load(.acquire), os_thunks.thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
    }
}

pub fn thunkReleaseSRWLockExclusive(lock: ?*anyopaque) callconv(win64_cc) void {
    const l = lock orelse return;
    const w = srwWord(l);
    const prev = w.swap(0, .release);
    if ((prev & SRW_WAITERS) != 0) futexWake(w, std.math.maxInt(u32));
}

pub fn thunkTryAcquireSRWLockShared(lock: ?*anyopaque) callconv(win64_cc) u8 {
    const l = lock orelse return 0;
    const w = srwWord(l);
    while (true) {
        const cur = w.load(.monotonic);
        if ((cur & SRW_WRITER) != 0) return 0;
        const cnt = cur & SRW_COUNT_MASK;
        if (cnt >= SRW_COUNT_MASK - 1) return 0;
        if (w.cmpxchgWeak(cur, (cur & ~SRW_COUNT_MASK) | (cnt + 1), .acquire, .monotonic) == null) return 1;
    }
}

pub fn thunkAcquireSRWLockShared(lock: ?*anyopaque) callconv(win64_cc) void {
    const l = lock orelse return;
    const w = srwWord(l);
    var start_ms: u64 = 0;
    var logged = false;
    while (true) {
        const cur = w.load(.monotonic);
        if ((cur & SRW_WRITER) == 0) {
            const cnt = cur & SRW_COUNT_MASK;
            if (cnt < SRW_COUNT_MASK - 1) {
                if (w.cmpxchgWeak(cur, (cur & ~SRW_COUNT_MASK) | (cnt + 1), .acquire, .monotonic) == null) return;
                continue;
            }
        }
        const with_waiter = cur | SRW_WAITERS;
        if (cur != with_waiter) {
            _ = w.cmpxchgWeak(cur, with_waiter, .monotonic, .monotonic);
        }
        const watch = !logged and os_thunks.traceShutdownEnabled() and (os_thunks.isMainThread() or os_thunks.isShuttingDown());
        if (watch and start_ms == 0) start_ms = nowMsMonotonic();
        futexWait(w, with_waiter, if (watch) 3000 else 0xFFFFFFFF);
        if (watch and nowMsMonotonic() -| start_ms >= 2900) {
            logged = true;
            std.debug.print("vodka-srw-sh: >3s lock=0x{x} val=0x{x} tid={d} ret=0x{x}\n", .{
                @intFromPtr(l), w.load(.acquire), os_thunks.thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
    }
}

pub fn thunkReleaseSRWLockShared(lock: ?*anyopaque) callconv(win64_cc) void {
    const l = lock orelse return;
    const w = srwWord(l);
    while (true) {
        const cur = w.load(.monotonic);
        const cnt = cur & SRW_COUNT_MASK;
        if (cnt == 0) return;
        const next_cnt = cnt - 1;
        const next = if (next_cnt == 0) @as(u32, 0) else (cur & ~SRW_COUNT_MASK) | next_cnt;
        if (w.cmpxchgWeak(cur, next, .release, .monotonic) == null) {
            if (next_cnt == 0 and (cur & SRW_WAITERS) != 0) futexWake(w, std.math.maxInt(u32));
            return;
        }
    }
}

// Recursive Win32 CRITICAL_SECTION (40 bytes on Win64: DebugInfo(8), LockCount(4), RecursionCount(4), OwningThread(8), LockSemaphore(8), SpinCount(8))
pub const WinCriticalSection = extern struct {
    debug_info: usize,
    lock_count: std.atomic.Value(u32), // 0=free, 1=locked, 2=contended
    recursion_count: u32,
    owning_thread: u64,
    lock_semaphore: usize,
    spin_count: usize,
};

pub fn thunkInitializeCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) void {
    const c = cs orelse return;
    c.debug_info = 0;
    c.lock_count = std.atomic.Value(u32).init(0);
    c.recursion_count = 0;
    c.owning_thread = 0;
    c.lock_semaphore = 0;
    c.spin_count = 0;
}

pub fn thunkInitializeCriticalSectionAndSpinCount(cs: ?*WinCriticalSection, spin: u32) callconv(win64_cc) i32 {
    const c = cs orelse return 0;
    thunkInitializeCriticalSection(c);
    c.spin_count = spin;
    return 1;
}

pub fn thunkInitializeCriticalSectionEx(cs: ?*WinCriticalSection, spin: u32, _: u32) callconv(win64_cc) i32 {
    return thunkInitializeCriticalSectionAndSpinCount(cs, spin);
}

pub fn thunkTryEnterCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) i32 {
    const c = cs orelse return 0;
    const tid: u64 = os_thunks.thunkGetCurrentThreadId();
    const cur = c.lock_count.load(.acquire);
    if (@atomicLoad(u64, &c.owning_thread, .acquire) == tid and cur != 0 and cur != 0xFFFF_FFFF) {
        c.recursion_count += 1;
        return 1;
    }
    if (c.lock_count.cmpxchgStrong(0, 1, .acquire, .monotonic) == null or
        c.lock_count.cmpxchgStrong(0xFFFF_FFFF, 1, .acquire, .monotonic) == null)
    {
        @atomicStore(u64, &c.owning_thread, tid, .release);
        c.recursion_count = 1;
        return 1;
    }
    return 0;
}

pub fn thunkEnterCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) void {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.enter_cs, os_thunks.profNowNs() -| t0);
    const c = cs orelse return;
    const tid: u64 = os_thunks.thunkGetCurrentThreadId();
    const cur = c.lock_count.load(.acquire);
    if (@atomicLoad(u64, &c.owning_thread, .acquire) == tid and cur != 0 and cur != 0xFFFF_FFFF) {
        c.recursion_count += 1;
        return;
    }
    if (c.lock_count.cmpxchgStrong(0, 1, .acquire, .monotonic) == null or
        c.lock_count.cmpxchgStrong(0xFFFF_FFFF, 1, .acquire, .monotonic) == null)
    {
        @atomicStore(u64, &c.owning_thread, tid, .release);
        c.recursion_count = 1;
        return;
    }
    var start_ms: u64 = 0;
    var logged = false;
    while (true) {
        const prev = c.lock_count.swap(2, .acquire);
        if (prev == 0 or prev == 0xFFFF_FFFF) {
            @atomicStore(u64, &c.owning_thread, tid, .release);
            c.recursion_count = 1;
            return;
        }
        const watch = !logged and os_thunks.traceShutdownEnabled() and (os_thunks.isMainThread() or os_thunks.isShuttingDown());
        if (watch and start_ms == 0) start_ms = nowMsMonotonic();
        futexWait(&c.lock_count, 2, if (watch) 3000 else 0xFFFFFFFF);
        if (watch and nowMsMonotonic() -| start_ms >= 2900) {
            logged = true;
            std.debug.print("vodka-cs: >3s cs=0x{x} owner={d} cnt={d} tid={d} ret=0x{x}\n", .{
                @intFromPtr(c), @atomicLoad(u64, &c.owning_thread, .acquire), c.lock_count.load(.acquire), tid, @returnAddress(),
            });
        }
    }
}

pub fn thunkLeaveCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) void {
    const c = cs orelse return;
    if (c.recursion_count > 1) {
        c.recursion_count -= 1;
        return;
    }
    c.recursion_count = 0;
    @atomicStore(u64, &c.owning_thread, 0, .release);
    if (c.lock_count.swap(0, .release) == 2) {
        futexWake(&c.lock_count, 1);
    }
}

pub fn thunkDeleteCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) void {
    const c = cs orelse return;
    c.owning_thread = 0;
    c.recursion_count = 0;
    c.lock_count.store(0, .release);
}

// Per Microsoft ntdll ABI, Rtl*CriticalSection functions return NTSTATUS (0 = STATUS_SUCCESS),
// whereas kernel32 *CriticalSection wrappers return void.
pub fn thunkRtlInitializeCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) i32 {
    thunkInitializeCriticalSection(cs);
    return 0;
}

pub fn thunkRtlInitializeCriticalSectionAndSpinCount(cs: ?*WinCriticalSection, spin_count: u32) callconv(win64_cc) i32 {
    _ = thunkInitializeCriticalSectionAndSpinCount(cs, spin_count);
    return 0;
}

pub fn thunkRtlInitializeCriticalSectionEx(cs: ?*WinCriticalSection, spin_count: u32, flags: u32) callconv(win64_cc) i32 {
    _ = thunkInitializeCriticalSectionEx(cs, spin_count, flags);
    return 0;
}

pub fn thunkRtlEnterCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) i32 {
    thunkEnterCriticalSection(cs);
    return 0;
}

pub fn thunkRtlLeaveCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) i32 {
    thunkLeaveCriticalSection(cs);
    return 0;
}

pub fn thunkRtlDeleteCriticalSection(cs: ?*WinCriticalSection) callconv(win64_cc) i32 {
    thunkDeleteCriticalSection(cs);
    return 0;
}

// CONDITION_VARIABLE (8 bytes; low 32 bits store futex sequence counter)
fn cvSeq(cv: *anyopaque) *std.atomic.Value(u32) {
    return @ptrCast(@alignCast(cv));
}

pub fn thunkInitializeConditionVariable(cv: ?*anyopaque) callconv(win64_cc) void {
    const c = cv orelse return;
    const p: *u64 = @ptrCast(@alignCast(c));
    p.* = 0;
}

pub fn thunkWakeConditionVariable(cv: ?*anyopaque) callconv(win64_cc) void {
    const c = cv orelse return;
    const seq = cvSeq(c);
    _ = seq.fetchAdd(1, .release);
    futexWake(seq, 1);
}

pub fn thunkWakeAllConditionVariable(cv: ?*anyopaque) callconv(win64_cc) void {
    const c = cv orelse return;
    const seq = cvSeq(c);
    _ = seq.fetchAdd(1, .release);
    futexWake(seq, std.math.maxInt(u32));
}

fn nowMsMonotonic() u64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(1, &ts); // CLOCK_MONOTONIC
    return @as(u64, @intCast(@max(ts.tv_sec, 0))) * 1000 + @as(u64, @intCast(@max(ts.tv_nsec, 0))) / 1_000_000;
}

pub fn thunkSleepConditionVariableCS(cv: ?*anyopaque, cs: ?*WinCriticalSection, timeout_ms: u32) callconv(win64_cc) i32 {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.sleep_cv, os_thunks.profNowNs() -| t0);
    const c = cv orelse return 0;
    const lock = cs orelse return 0;
    const seq = cvSeq(c);
    const snap = seq.load(.acquire);
    const start_ms = if (timeout_ms != 0xFFFFFFFF) nowMsMonotonic() else 0;

    thunkLeaveCriticalSection(lock);
    if (timeout_ms == 0xFFFFFFFF and os_thunks.traceShutdownEnabled() and (os_thunks.isMainThread() or os_thunks.isShuttingDown())) {
        futexWait(seq, snap, 3000);
        if (seq.load(.acquire) == snap) {
            std.debug.print("vodka-cv-cs: >3s cv=0x{x} tid={d} ret=0x{x}\n", .{ @intFromPtr(c), os_thunks.thunkGetCurrentThreadId(), @returnAddress() });
            futexWait(seq, snap, 0xFFFFFFFF);
        }
    } else {
        futexWait(seq, snap, timeout_ms);
    }
    thunkEnterCriticalSection(lock);

    if (seq.load(.acquire) != snap) return 1;
    if (timeout_ms != 0xFFFFFFFF and nowMsMonotonic() -| start_ms >= timeout_ms) {
        os_thunks.thunkSetLastError(1460); // ERROR_TIMEOUT
        return 0;
    }
    return 1;
}

pub fn thunkSleepConditionVariableSRW(cv: ?*anyopaque, lock: ?*anyopaque, timeout_ms: u32, flags: u32) callconv(win64_cc) i32 {
    const c = cv orelse return 0;
    const l = lock orelse return 0;
    const shared = (flags & 1) != 0; // CONDITION_VARIABLE_LOCKMODE_SHARED
    const seq = cvSeq(c);
    const snap = seq.load(.acquire);
    const start_ms = if (timeout_ms != 0xFFFFFFFF) nowMsMonotonic() else 0;

    if (shared) thunkReleaseSRWLockShared(l) else thunkReleaseSRWLockExclusive(l);
    if (timeout_ms == 0xFFFFFFFF and os_thunks.traceShutdownEnabled() and (os_thunks.isMainThread() or os_thunks.isShuttingDown())) {
        futexWait(seq, snap, 3000);
        if (seq.load(.acquire) == snap) {
            std.debug.print("vodka-cv-srw: >3s cv=0x{x} tid={d} ret=0x{x}\n", .{ @intFromPtr(c), os_thunks.thunkGetCurrentThreadId(), @returnAddress() });
            futexWait(seq, snap, 0xFFFFFFFF);
        }
    } else {
        futexWait(seq, snap, timeout_ms);
    }
    if (shared) thunkAcquireSRWLockShared(l) else thunkAcquireSRWLockExclusive(l);

    if (seq.load(.acquire) != snap) return 1;
    if (timeout_ms != 0xFFFFFFFF and nowMsMonotonic() -| start_ms >= timeout_ms) {
        os_thunks.thunkSetLastError(1460);
        return 0;
    }
    return 1;
}

// InitOnceExecuteOnce (0=uninit, 1=in_progress, 2=complete)
const InitOnceFn = *const fn (*anyopaque, ?*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32;

pub fn thunkInitOnceExecuteOnce(
    once: ?*anyopaque,
    init_fn: ?InitOnceFn,
    param: ?*anyopaque,
    context: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    const o = once orelse return 0;
    const state: *std.atomic.Value(u32) = @ptrCast(@alignCast(o));
    while (true) {
        const cur = state.load(.acquire);
        if (cur == 2) return 1;
        if (cur == 0) {
            if (state.cmpxchgWeak(0, 1, .acq_rel, .monotonic) == null) {
                const ok = if (init_fn) |f| f(o, param, context) != 0 else true;
                state.store(if (ok) 2 else 0, .release);
                futexWake(state, std.math.maxInt(u32));
                return if (ok) 1 else 0;
            }
            continue;
        }
        futexWait(state, 1, 0xFFFFFFFF);
    }
}

pub fn thunkInitOnceBeginInitialize(once: ?*anyopaque, flags: u32, pending: ?*i32, _: ?*?*anyopaque) callconv(win64_cc) i32 {
    const o = once orelse return 0;
    const state: *std.atomic.Value(u32) = @ptrCast(@alignCast(o));
    if ((flags & 1) != 0) { // INIT_ONCE_CHECK_ONLY
        if (pending) |p| p.* = 0;
        return if (state.load(.acquire) == 2) 1 else 0;
    }
    while (true) {
        const cur = state.load(.acquire);
        if (cur == 2) {
            if (pending) |p| p.* = 0;
            return 1;
        }
        if (cur == 0) {
            if (state.cmpxchgWeak(0, 1, .acq_rel, .monotonic) == null) {
                if (pending) |p| p.* = 1;
                return 1;
            }
            continue;
        }
        futexWait(state, 1, 0xFFFFFFFF);
    }
}

pub fn thunkInitOnceComplete(once: ?*anyopaque, flags: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    const o = once orelse return 0;
    const state: *std.atomic.Value(u32) = @ptrCast(@alignCast(o));
    const failed = (flags & 4) != 0; // INIT_ONCE_INIT_FAILED
    state.store(if (failed) 0 else 2, .release);
    futexWake(state, std.math.maxInt(u32));
    return 1;
}

// WaitOnAddress / WakeByAddressSingle / WakeByAddressAll (hashed futex buckets)
const WOA_BUCKETS: usize = 4096;
var g_woa_buckets: [WOA_BUCKETS]std.atomic.Value(u32) = @splat(std.atomic.Value(u32).init(0));

fn woaBucket(addr: *const anyopaque) *std.atomic.Value(u32) {
    const h = (@intFromPtr(addr) >> 3) *% 0x9E3779B97F4A7C15;
    return &g_woa_buckets[@intCast((h >> 52) & (WOA_BUCKETS - 1))];
}

fn memBytesEqual(a: [*]const u8, b: [*]const u8, sz: usize) bool {
    return switch (sz) {
        1 => @as(*const std.atomic.Value(u8), @ptrCast(a)).load(.acquire) == b[0],
        2 => @as(*const std.atomic.Value(u16), @ptrCast(@alignCast(a))).load(.acquire) == std.mem.readInt(u16, b[0..2], .little),
        4 => @as(*const std.atomic.Value(u32), @ptrCast(@alignCast(a))).load(.acquire) == std.mem.readInt(u32, b[0..4], .little),
        8 => @as(*const std.atomic.Value(u64), @ptrCast(@alignCast(a))).load(.acquire) == std.mem.readInt(u64, b[0..8], .little),
        else => false,
    };
}

pub fn thunkWaitOnAddress(addr: ?*const anyopaque, cmp: ?*const anyopaque, size: usize, timeout_ms: u32) callconv(win64_cc) i32 {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.woa, os_thunks.profNowNs() -| t0);
    const a = addr orelse return 0;
    const c = cmp orelse return 0;
    if (size != 1 and size != 2 and size != 4 and size != 8) return 0;
    const b = woaBucket(a);
    const start_ms = if (timeout_ms != 0xFFFFFFFF or (os_thunks.traceShutdownEnabled() and (os_thunks.isMainThread() or os_thunks.isShuttingDown()))) nowMsMonotonic() else 0;
    var logged = false;
    while (memBytesEqual(@ptrCast(a), @ptrCast(c), size)) {
        const snap = b.load(.acquire);
        if (!memBytesEqual(@ptrCast(a), @ptrCast(c), size)) return 1;
        const watch = timeout_ms == 0xFFFFFFFF and !logged and os_thunks.traceShutdownEnabled() and (os_thunks.isMainThread() or os_thunks.isShuttingDown());
        const rem: u32 = if (timeout_ms == 0xFFFFFFFF) (if (watch) 3000 else 0xFFFFFFFF) else blk: {
            const elapsed = nowMsMonotonic() -| start_ms;
            if (elapsed >= timeout_ms) {
                os_thunks.thunkSetLastError(1460);
                return 0;
            }
            break :blk @intCast(timeout_ms - elapsed);
        };
        futexWait(b, snap, rem);
        if (watch and start_ms != 0 and nowMsMonotonic() -| start_ms >= 2900) {
            logged = true;
            std.debug.print("vodka-woa: >3s addr=0x{x} sz={d} tid={d} ret=0x{x}\n", .{
                @intFromPtr(a), size, os_thunks.thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
    }
    return 1;
}

pub fn thunkWakeByAddressSingle(addr: ?*const anyopaque) callconv(win64_cc) void {
    const a = addr orelse return;
    const b = woaBucket(a);
    _ = b.fetchAdd(1, .release);
    // Wake all waiters in the hashed bucket so hash collisions can never drop a wakeup.
    futexWake(b, std.math.maxInt(u32));
}

pub fn thunkWakeByAddressAll(addr: ?*const anyopaque) callconv(win64_cc) void {
    const a = addr orelse return;
    const b = woaBucket(a);
    _ = b.fetchAdd(1, .release);
    futexWake(b, std.math.maxInt(u32));
}

pub fn thunkSwitchToThread() callconv(win64_cc) i32 {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.switch_thread, os_thunks.profNowNs() -| t0);
    _ = sched_yield();
    return 1;
}
pub fn thunkSetThreadPriority(_: usize, _: i32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkGetThreadPriority(_: usize) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkSetThreadDescription(_: usize, _: ?[*:0]const u16) callconv(win64_cc) i32 {
    return 0; // S_OK
}
pub fn thunkGetCurrentProcess() callconv(win64_cc) usize {
    return std.math.maxInt(usize); // (HANDLE)-1
}
pub fn thunkGetCurrentThread() callconv(win64_cc) usize {
    return std.math.maxInt(usize) - 1; // (HANDLE)-2
}
pub fn thunkDuplicateHandle(_: usize, src_h: usize, _: usize, dst_h: ?*usize, _: u32, _: i32, _: u32) callconv(win64_cc) i32 {
    const dup = os_thunks.duplicateHandle(src_h) orelse return 0;
    if (dst_h) |d| d.* = dup;
    return 1;
}

// ============================================================================
// Part 2: Real Per-Thread TLS & FLS (1088 slots per thread)
// ============================================================================

const MAX_TLS_SLOTS: usize = 1088;
const TLS_OUT_OF_INDEXES: u32 = 0xFFFFFFFF;

var g_tls_alloc_lock = std.atomic.Value(u8).init(0);
var g_tls_in_use: [MAX_TLS_SLOTS]bool = @splat(false);
threadlocal var tl_tls_values: [MAX_TLS_SLOTS]?*anyopaque = @splat(null);

pub fn thunkTlsAlloc() callconv(win64_cc) u32 {
    while (g_tls_alloc_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) std.atomic.spinLoopHint();
    defer g_tls_alloc_lock.store(0, .release);
    for (0..MAX_TLS_SLOTS) |i| {
        if (!g_tls_in_use[i]) {
            g_tls_in_use[i] = true;
            tl_tls_values[i] = null;
            return @intCast(i);
        }
    }
    return TLS_OUT_OF_INDEXES;
}

pub fn thunkTlsFree(idx: u32) callconv(win64_cc) i32 {
    if (idx >= MAX_TLS_SLOTS) return 0;
    while (g_tls_alloc_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) std.atomic.spinLoopHint();
    defer g_tls_alloc_lock.store(0, .release);
    g_tls_in_use[idx] = false;
    tl_tls_values[idx] = null;
    return 1;
}

pub fn thunkTlsGetValue(idx: u32) callconv(win64_cc) ?*anyopaque {
    if (os_thunks.profEnabled()) os_thunks.profRecord(.tls_get, 0);
    if (idx >= MAX_TLS_SLOTS) return null;
    os_thunks.thunkSetLastError(0);
    return tl_tls_values[idx];
}

pub fn thunkTlsSetValue(idx: u32, val: ?*anyopaque) callconv(win64_cc) i32 {
    if (idx >= MAX_TLS_SLOTS) return 0;
    tl_tls_values[idx] = val;
    return 1;
}

pub fn thunkFlsAlloc(_: ?*const anyopaque) callconv(win64_cc) u32 {
    return thunkTlsAlloc();
}
pub fn thunkFlsFree(idx: u32) callconv(win64_cc) i32 {
    return thunkTlsFree(idx);
}
pub fn thunkFlsGetValue(idx: u32) callconv(win64_cc) ?*anyopaque {
    return thunkTlsGetValue(idx);
}
pub fn thunkFlsSetValue(idx: u32, val: ?*anyopaque) callconv(win64_cc) i32 {
    return thunkTlsSetValue(idx, val);
}

// ============================================================================
// Part 3: Real OS-Backed Crypto (bcrypt.dll) & HTTP/TLS (winhttp.dll)
// ============================================================================

const HashAlg = enum(u32) { sha256 = 1, sha512 = 2, sha1 = 3, md5 = 4 };

const BcryptHashState = union(HashAlg) {
    sha256: std.crypto.hash.sha2.Sha256,
    sha512: std.crypto.hash.sha2.Sha512,
    sha1: std.crypto.hash.Sha1,
    md5: std.crypto.hash.Md5,
};

pub fn thunkBCryptGenRandom(_: usize, pb_buf: ?[*]u8, cb_buf: u32, _: u32) callconv(win64_cc) i32 {
    const buf = pb_buf orelse return @bitCast(@as(u32, 0xC000000D));
    var off: usize = 0;
    while (off < cb_buf) {
        const n = getrandom(buf + off, cb_buf - off, 0);
        if (n <= 0) return @bitCast(@as(u32, 0xC0000001));
        off += @intCast(n);
    }
    return 0; // STATUS_SUCCESS
}

fn utf16AsciiEqlIgnoreCase(w: [*:0]const u16, lit: []const u8) bool {
    for (lit, 0..) |c, i| {
        if (w[i] == 0 or w[i] > 127) return false;
        if (std.ascii.toUpper(@as(u8, @intCast(w[i]))) != std.ascii.toUpper(c)) return false;
    }
    return w[lit.len] == 0;
}

pub fn thunkBCryptOpenAlgorithmProvider(out_alg: ?*usize, alg_id_w: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win64_cc) i32 {
    const out = out_alg orelse return @bitCast(@as(u32, 0xC000000D));
    const aw = alg_id_w orelse return @bitCast(@as(u32, 0xC000000D));
    if (utf16AsciiEqlIgnoreCase(aw, "SHA256")) {
        out.* = 0xBC00_0001;
        return 0;
    }
    if (utf16AsciiEqlIgnoreCase(aw, "SHA512")) {
        out.* = 0xBC00_0002;
        return 0;
    }
    if (utf16AsciiEqlIgnoreCase(aw, "SHA1")) {
        out.* = 0xBC00_0003;
        return 0;
    }
    if (utf16AsciiEqlIgnoreCase(aw, "MD5")) {
        out.* = 0xBC00_0004;
        return 0;
    }
    if (utf16AsciiEqlIgnoreCase(aw, "RNG")) {
        out.* = 0xBC00_0010;
        return 0;
    }
    return @bitCast(@as(u32, 0xC0000225)); // STATUS_NOT_FOUND
}

pub fn thunkBCryptCloseAlgorithmProvider(_: usize, _: u32) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkBCryptGetProperty(h_obj: usize, prop_w: ?[*:0]const u16, out_buf: ?[*]u8, cb_out: u32, pcb_res: ?*u32, _: u32) callconv(win64_cc) i32 {
    const pw = prop_w orelse return @bitCast(@as(u32, 0xC000000D));
    var val: u32 = 0;
    if (utf16AsciiEqlIgnoreCase(pw, "HashDigestLength")) {
        val = switch (h_obj) {
            0xBC00_0001 => 32,
            0xBC00_0002 => 64,
            0xBC00_0003 => 20,
            0xBC00_0004 => 16,
            else => 32,
        };
    } else if (utf16AsciiEqlIgnoreCase(pw, "ObjectLength")) {
        val = @sizeOf(BcryptHashState);
    } else {
        return @bitCast(@as(u32, 0xC00000BB));
    }
    if (pcb_res) |r| r.* = 4;
    if (out_buf) |b| {
        if (cb_out >= 4) std.mem.writeInt(u32, b[0..4], val, .little);
    }
    return 0;
}

pub fn thunkBCryptCreateHash(h_alg: usize, out_hash: ?*usize, _: ?[*]u8, _: u32, _: ?[*]const u8, _: u32, _: u32) callconv(win64_cc) i32 {
    const out = out_hash orelse return @bitCast(@as(u32, 0xC000000D));
    const st = std.heap.c_allocator.create(BcryptHashState) catch return @bitCast(@as(u32, 0xC0000017));
    st.* = switch (h_alg) {
        0xBC00_0001 => .{ .sha256 = std.crypto.hash.sha2.Sha256.init(.{}) },
        0xBC00_0002 => .{ .sha512 = std.crypto.hash.sha2.Sha512.init(.{}) },
        0xBC00_0003 => .{ .sha1 = std.crypto.hash.Sha1.init(.{}) },
        0xBC00_0004 => .{ .md5 = std.crypto.hash.Md5.init(.{}) },
        else => .{ .sha256 = std.crypto.hash.sha2.Sha256.init(.{}) },
    };
    out.* = @intFromPtr(st);
    return 0;
}

pub fn thunkBCryptHashData(h_hash: usize, pb_in: ?[*]const u8, cb_in: u32, _: u32) callconv(win64_cc) i32 {
    if (h_hash == 0) return @bitCast(@as(u32, 0xC0000008));
    if (cb_in == 0) return 0;
    const data = (pb_in orelse return @bitCast(@as(u32, 0xC000000D)))[0..cb_in];
    const st: *BcryptHashState = @ptrFromInt(h_hash);
    switch (st.*) {
        .sha256 => |*h| h.update(data),
        .sha512 => |*h| h.update(data),
        .sha1 => |*h| h.update(data),
        .md5 => |*h| h.update(data),
    }
    return 0;
}

pub fn thunkBCryptFinishHash(h_hash: usize, pb_out: ?[*]u8, cb_out: u32, _: u32) callconv(win64_cc) i32 {
    if (h_hash == 0) return @bitCast(@as(u32, 0xC0000008));
    const dst = pb_out orelse return @bitCast(@as(u32, 0xC000000D));
    const st: *BcryptHashState = @ptrFromInt(h_hash);
    switch (st.*) {
        .sha256 => |*h| {
            if (cb_out < 32) return @bitCast(@as(u32, 0xC0000023));
            var d: [32]u8 = undefined;
            h.final(&d);
            @memcpy(dst[0..32], &d);
        },
        .sha512 => |*h| {
            if (cb_out < 64) return @bitCast(@as(u32, 0xC0000023));
            var d: [64]u8 = undefined;
            h.final(&d);
            @memcpy(dst[0..64], &d);
        },
        .sha1 => |*h| {
            if (cb_out < 20) return @bitCast(@as(u32, 0xC0000023));
            var d: [20]u8 = undefined;
            h.final(&d);
            @memcpy(dst[0..20], &d);
        },
        .md5 => |*h| {
            if (cb_out < 16) return @bitCast(@as(u32, 0xC0000023));
            var d: [16]u8 = undefined;
            h.final(&d);
            @memcpy(dst[0..16], &d);
        },
    }
    return 0;
}

pub fn thunkBCryptDestroyHash(h_hash: usize) callconv(win64_cc) i32 {
    if (h_hash != 0) {
        const st: *BcryptHashState = @ptrFromInt(h_hash);
        std.heap.c_allocator.destroy(st);
    }
    return 0;
}

// WinHTTP with dynamic libssl.so TLS (SNI + TLS 1.3 auto-retry) + POSIX TCP sockets
const ERROR_WINHTTP_TIMEOUT: u32 = 12002;
const ERROR_WINHTTP_NAME_NOT_RESOLVED: u32 = 12007;
const ERROR_WINHTTP_OPERATION_CANCELLED: u32 = 12017;
const ERROR_WINHTTP_CANNOT_CONNECT: u32 = 12029;
const ERROR_WINHTTP_CONNECTION_ERROR: u32 = 12030;
const ERROR_WINHTTP_HEADER_NOT_FOUND: u32 = 12150;
const ERROR_WINHTTP_SECURE_FAILURE: u32 = 12175;
const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
const ERROR_INVALID_PARAMETER: u32 = 87;

const SSL_CTRL_MODE: c_int = 33;
const SSL_MODE_AUTO_RETRY: c_long = 0x00000004;
const SSL_CTRL_SET_TLSEXT_HOSTNAME: c_int = 55;
const SSL_ERROR_WANT_READ: c_int = 2;
const SSL_ERROR_WANT_WRITE: c_int = 3;

const SslVTable = struct {
    probed: bool = false,
    available: bool = false,
    tls_client_method: ?*const fn () callconv(.c) ?*anyopaque = null,
    ctx_new: ?*const fn (?*anyopaque) callconv(.c) ?*anyopaque = null,
    ctx_free: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ctx_ctrl: ?*const fn (?*anyopaque, c_int, c_long, ?*anyopaque) callconv(.c) c_long = null,
    ssl_new: ?*const fn (?*anyopaque) callconv(.c) ?*anyopaque = null,
    ssl_free: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ssl_set_fd: ?*const fn (?*anyopaque, c_int) callconv(.c) c_int = null,
    ssl_ctrl: ?*const fn (?*anyopaque, c_int, c_long, ?*anyopaque) callconv(.c) c_long = null,
    ssl_connect: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    ssl_write: ?*const fn (?*anyopaque, [*]const u8, c_int) callconv(.c) c_int = null,
    ssl_read: ?*const fn (?*anyopaque, [*]u8, c_int) callconv(.c) c_int = null,
    ssl_get_error: ?*const fn (?*anyopaque, c_int) callconv(.c) c_int = null,
};
var g_ssl = SslVTable{};

fn ensureSslLoaded() bool {
    if (g_ssl.probed) return g_ssl.available;
    g_ssl.probed = true;
    const h = dlopen("libssl.so.3", RTLD_NOW | RTLD_LOCAL) orelse
        dlopen("libssl.so.4", RTLD_NOW | RTLD_LOCAL) orelse
        dlopen("libssl.so", RTLD_NOW | RTLD_LOCAL) orelse
        dlopen("libssl.so.1.1", RTLD_NOW | RTLD_LOCAL) orelse return false;
    g_ssl.tls_client_method = if (dlsym(h, "TLS_client_method")) |p| @ptrCast(@alignCast(p)) else return false;
    g_ssl.ctx_new = if (dlsym(h, "SSL_CTX_new")) |p| @ptrCast(@alignCast(p)) else return false;
    g_ssl.ctx_free = if (dlsym(h, "SSL_CTX_free")) |p| @ptrCast(@alignCast(p)) else null;
    g_ssl.ctx_ctrl = if (dlsym(h, "SSL_CTX_ctrl")) |p| @ptrCast(@alignCast(p)) else null;
    g_ssl.ssl_new = if (dlsym(h, "SSL_new")) |p| @ptrCast(@alignCast(p)) else return false;
    g_ssl.ssl_free = if (dlsym(h, "SSL_free")) |p| @ptrCast(@alignCast(p)) else null;
    g_ssl.ssl_set_fd = if (dlsym(h, "SSL_set_fd")) |p| @ptrCast(@alignCast(p)) else return false;
    g_ssl.ssl_ctrl = if (dlsym(h, "SSL_ctrl")) |p| @ptrCast(@alignCast(p)) else null;
    g_ssl.ssl_connect = if (dlsym(h, "SSL_connect")) |p| @ptrCast(@alignCast(p)) else return false;
    g_ssl.ssl_write = if (dlsym(h, "SSL_write")) |p| @ptrCast(@alignCast(p)) else return false;
    g_ssl.ssl_read = if (dlsym(h, "SSL_read")) |p| @ptrCast(@alignCast(p)) else return false;
    g_ssl.ssl_get_error = if (dlsym(h, "SSL_get_error")) |p| @ptrCast(@alignCast(p)) else null;
    g_ssl.available = true;
    return true;
}

fn traceHttpEnabled() bool {
    return std.c.getenv("VODKA_TRACE_HTTP") != null;
}

const WinHttpObjKind = enum { session, connect, request };
const WinHttpObj = struct {
    kind: WinHttpObjKind,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(1),
    closed: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    user_agent: [128]u8 = @splat(0),
    user_agent_len: usize = 0,
    host: [256]u8 = @splat(0),
    host_len: usize = 0,
    port: u16 = 0,
    verb: [16]u8 = @splat(0),
    verb_len: usize = 0,
    path: ?[]u8 = null,
    secure: bool = false,
    connect_timeout_ms: u32 = 30000,
    send_timeout_ms: u32 = 30000,
    recv_timeout_ms: u32 = 30000,
    redirect_policy: u32 = 1, // 0=NEVER, 1=DISALLOW_HTTPS_TO_HTTP (default), 2=ALWAYS
    sock_fd: std.atomic.Value(c_int) = std.atomic.Value(c_int).init(-1),
    ssl_ctx: ?*anyopaque = null,
    ssl: ?*anyopaque = null,
    req_headers: ?[]u8 = null,
    saved_extra_hdrs: ?[]u8 = null,
    saved_body: ?[]u8 = null,
    resp_raw_headers: ?[]u8 = null,
    resp_status_text: [64]u8 = @splat(0),
    resp_status_text_len: usize = 0,
    resp_body: ?[]u8 = null,
    resp_pos: usize = 0,
    status_code: u32 = 200,

    fn retain(self: *WinHttpObj) void {
        _ = self.ref_count.fetchAdd(1, .acq_rel);
    }

    fn release(self: *WinHttpObj) void {
        if (self.ref_count.fetchSub(1, .acq_rel) == 1) {
            self.resetTransport();
            if (self.path) |p| std.heap.c_allocator.free(p);
            if (self.req_headers) |rh| std.heap.c_allocator.free(rh);
            if (self.saved_extra_hdrs) |sh| std.heap.c_allocator.free(sh);
            if (self.saved_body) |sb| std.heap.c_allocator.free(sb);
            std.heap.c_allocator.destroy(self);
        }
    }

    fn resetTransport(self: *WinHttpObj) void {
        if (self.ssl) |s| if (g_ssl.ssl_free) |f| f(s);
        if (self.ssl_ctx) |c| if (g_ssl.ctx_free) |f| f(c);
        const fd = self.sock_fd.swap(-1, .acq_rel);
        if (fd >= 0) _ = close(fd);
        if (self.resp_raw_headers) |h| std.heap.c_allocator.free(h);
        if (self.resp_body) |b| std.heap.c_allocator.free(b);
        self.ssl = null;
        self.ssl_ctx = null;
        self.resp_raw_headers = null;
        self.resp_body = null;
        self.resp_pos = 0;
        self.resp_status_text_len = 0;
    }
};

fn utf16SliceToUtf8Alloc(alloc: std.mem.Allocator, ptr: [*:0]const u16, len_arg: u32) ![]u8 {
    var slice: []const u16 = undefined;
    if (len_arg == 0xFFFF_FFFF) {
        slice = std.mem.span(ptr);
    } else {
        const raw: [*]const u16 = @ptrCast(ptr);
        slice = raw[0..len_arg];
    }
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    for (slice) |cu| {
        if (cu == 0) break;
        if (cu < 0x80) {
            try out.append(alloc, @intCast(cu));
        } else if (cu < 0x800) {
            try out.append(alloc, @intCast(0xC0 | (cu >> 6)));
            try out.append(alloc, @intCast(0x80 | (cu & 0x3F)));
        } else {
            try out.append(alloc, @intCast(0xE0 | (cu >> 12)));
            try out.append(alloc, @intCast(0x80 | ((cu >> 6) & 0x3F)));
            try out.append(alloc, @intCast(0x80 | (cu & 0x3F)));
        }
    }
    return out.toOwnedSlice(alloc);
}

fn containsHeaderIgnoreCase(headers: []const u8, name: []const u8) bool {
    var it = std.mem.splitScalar(u8, headers, '\n');
    while (it.next()) |line_raw| {
        const line = std.mem.trim(u8, line_raw, " \t\r");
        if (line.len > name.len and line[name.len] == ':' and std.ascii.eqlIgnoreCase(line[0..name.len], name)) {
            return true;
        }
    }
    return false;
}

fn findHeaderValueIgnoreCase(raw_headers: []const u8, name: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, raw_headers, '\n');
    while (it.next()) |line_raw| {
        const line = std.mem.trim(u8, line_raw, " \t\r");
        if (line.len > name.len and line[name.len] == ':' and std.ascii.eqlIgnoreCase(line[0..name.len], name)) {
            return std.mem.trim(u8, line[name.len + 1 ..], " \t\r");
        }
    }
    return null;
}

fn hasChunkedTransferEncoding(hdr_slice: []const u8) bool {
    const te = findHeaderValueIgnoreCase(hdr_slice, "Transfer-Encoding") orelse return false;
    var tok_it = std.mem.splitScalar(u8, te, ',');
    while (tok_it.next()) |tok| {
        if (std.ascii.eqlIgnoreCase(std.mem.trim(u8, tok, " \t"), "chunked")) {
            return true;
        }
    }
    return false;
}

fn parseHttpStatusCode(hdr_slice: []const u8) u32 {
    const status_line_end = std.mem.indexOf(u8, hdr_slice, "\r\n") orelse hdr_slice.len;
    const status_line = hdr_slice[0..status_line_end];
    if (std.mem.indexOfScalar(u8, status_line, ' ')) |sp1| {
        const after_ver = std.mem.trimStart(u8, status_line[sp1 + 1 ..], " ");
        if (after_ver.len >= 3) {
            return std.fmt.parseInt(u32, after_ver[0..3], 10) catch 200;
        }
    }
    return 200;
}

fn isChunkedBodyComplete(src: []const u8) bool {
    var pos: usize = 0;
    while (pos < src.len) {
        const line_end = std.mem.indexOfPos(u8, src, pos, "\r\n") orelse return false;
        const size_line = std.mem.trim(u8, src[pos..line_end], " \t");
        const semi = std.mem.indexOfScalar(u8, size_line, ';') orelse size_line.len;
        const hex_str = std.mem.trim(u8, size_line[0..semi], " \t");
        if (hex_str.len == 0) return false;
        const chunk_len = std.fmt.parseInt(usize, hex_str, 16) catch return false;
        pos = line_end + 2;
        if (chunk_len == 0) {
            if (pos + 2 <= src.len and src[pos] == '\r' and src[pos + 1] == '\n') return true;
            if (std.mem.indexOfPos(u8, src, pos, "\r\n\r\n") != null) return true;
            return false;
        }
        if (pos + chunk_len + 2 > src.len) return false;
        pos += chunk_len + 2;
    }
    return false;
}

fn decodeChunkedBody(alloc: std.mem.Allocator, src: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var pos: usize = 0;
    while (pos < src.len) {
        const line_end = std.mem.indexOfPos(u8, src, pos, "\r\n") orelse break;
        const size_line = std.mem.trim(u8, src[pos..line_end], " \t");
        const semi = std.mem.indexOfScalar(u8, size_line, ';') orelse size_line.len;
        const hex_str = std.mem.trim(u8, size_line[0..semi], " \t");
        if (hex_str.len == 0) break;
        const chunk_len = std.fmt.parseInt(usize, hex_str, 16) catch break;
        pos = line_end + 2;
        if (chunk_len == 0) break;
        if (pos + chunk_len > src.len) {
            try out.appendSlice(alloc, src[pos..]);
            break;
        }
        try out.appendSlice(alloc, src[pos .. pos + chunk_len]);
        pos += chunk_len;
        if (pos + 2 <= src.len and src[pos] == '\r' and src[pos + 1] == '\n') pos += 2;
    }
    return out.toOwnedSlice(alloc);
}

fn writeUtf16QueryResult(val: []const u8, out_buf: ?*anyopaque, out_len: ?*u32) i32 {
    const needed_bytes: u32 = @intCast((val.len + 1) * 2);
    const len_ptr = out_len orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    if (out_buf == null or len_ptr.* < needed_bytes) {
        len_ptr.* = needed_bytes;
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    const dst: [*]u16 = @ptrCast(@alignCast(out_buf.?));
    for (val, 0..) |ch, i| {
        dst[i] = ch;
    }
    dst[val.len] = 0;
    len_ptr.* = @intCast(val.len * 2);
    return 1;
}

fn writeAllTransport(req: *WinHttpObj, data: []const u8) bool {
    var off: usize = 0;
    while (off < data.len) {
        if (req.closed.load(.acquire)) return false;
        const rem = data[off..];
        const n: isize = if (req.ssl) |s| blk: {
            const chunk: c_int = @intCast(@min(rem.len, 65536));
            const r = g_ssl.ssl_write.?(s, rem.ptr, chunk);
            if (r <= 0) {
                if (g_ssl.ssl_get_error) |get_err| {
                    const ssl_err = get_err(s, r);
                    if (ssl_err == SSL_ERROR_WANT_READ or ssl_err == SSL_ERROR_WANT_WRITE) {
                        continue;
                    }
                }
            }
            break :blk r;
        } else blk: {
            const fd = req.sock_fd.load(.acquire);
            if (fd < 0) return false;
            const r = send(fd, rem.ptr, rem.len, 0);
            if (r < 0 and __errno_location().* == 4) continue; // EINTR
            break :blk r;
        };
        if (n <= 0) return false;
        off += @intCast(n);
    }
    return true;
}

fn applyRedirectLocation(req: *WinHttpObj, loc_raw: []const u8) bool {
    const alloc = std.heap.c_allocator;
    const loc = std.mem.trim(u8, loc_raw, " \t\r\n");
    if (loc.len == 0) return false;

    const is_https = loc.len >= 8 and std.ascii.eqlIgnoreCase(loc[0..8], "https://");
    const is_http = loc.len >= 7 and std.ascii.eqlIgnoreCase(loc[0..7], "http://");
    const is_scheme_rel = loc.len >= 2 and loc[0] == '/' and loc[1] == '/';

    if (is_https or is_http or is_scheme_rel) {
        const next_secure = if (is_https) true else if (is_http) false else req.secure;
        if (req.secure and !next_secure and req.redirect_policy == 1) {
            return false; // WINHTTP_OPTION_REDIRECT_POLICY_DISALLOW_HTTPS_TO_HTTP
        }
        const rest = if (is_https) loc[8..] else if (is_http) loc[7..] else loc[2..];
        const path_idx = std.mem.indexOfAny(u8, rest, "/?#") orelse rest.len;
        const authority = rest[0..path_idx];
        if (authority.len == 0) return false;

        var next_host: []const u8 = authority;
        var next_port: u16 = if (next_secure) 443 else 80;
        if (authority[0] == '[') {
            if (std.mem.indexOfScalar(u8, authority, ']')) |rb| {
                next_host = authority[1..rb];
                if (rb + 1 < authority.len and authority[rb + 1] == ':') {
                    next_port = std.fmt.parseInt(u16, authority[rb + 2 ..], 10) catch next_port;
                }
            }
        } else if (std.mem.lastIndexOfScalar(u8, authority, ':')) |colon| {
            if (std.fmt.parseInt(u16, authority[colon + 1 ..], 10)) |p| {
                next_host = authority[0..colon];
                next_port = p;
            } else |_| {}
        }

        const n = @min(next_host.len, req.host.len - 1);
        @memcpy(req.host[0..n], next_host[0..n]);
        req.host[n] = 0;
        req.host_len = n;
        req.port = next_port;
        req.secure = next_secure;

        const tail = rest[path_idx..];
        const hash_idx = std.mem.indexOfScalar(u8, tail, '#') orelse tail.len;
        const clean_tail = tail[0..hash_idx];
        const next_path = if (clean_tail.len == 0)
            (alloc.dupe(u8, "/") catch return false)
        else if (clean_tail[0] == '/')
            (alloc.dupe(u8, clean_tail) catch return false)
        else
            (std.fmt.allocPrint(alloc, "/{s}", .{clean_tail}) catch return false);
        if (req.path) |old| alloc.free(old);
        req.path = next_path;
        return true;
    }

    const hash_idx = std.mem.indexOfScalar(u8, loc, '#') orelse loc.len;
    const clean_loc = loc[0..hash_idx];
    const next_path = if (clean_loc.len > 0 and clean_loc[0] == '/')
        (alloc.dupe(u8, clean_loc) catch return false)
    else blk: {
        const cur_path = req.path orelse "/";
        const slash = std.mem.lastIndexOfScalar(u8, cur_path, '/') orelse 0;
        break :blk std.fmt.allocPrint(alloc, "{s}/{s}", .{ cur_path[0..slash], clean_loc }) catch return false;
    };
    if (req.path) |old| alloc.free(old);
    req.path = next_path;
    return true;
}

fn performHttpSend(
    req: *WinHttpObj,
    extra_hdrs_slice: []const u8,
    opt_data: ?[*]const u8,
    opt_len: u32,
    total_len: u32,
) i32 {
    if (req.closed.load(.acquire)) {
        os_thunks.thunkSetLastError(ERROR_WINHTTP_OPERATION_CANCELLED);
        return 0;
    }
    req.resetTransport();
    const alloc = std.heap.c_allocator;

    const eff_port: u16 = if (req.port != 0) req.port else (if (req.secure) 443 else 80);
    var port_buf: [16]u8 = undefined;
    const port_z = std.fmt.bufPrintSentinel(&port_buf, "{d}", .{eff_port}, 0) catch {
        os_thunks.thunkSetLastError(ERROR_WINHTTP_CANNOT_CONNECT);
        return 0;
    };
    const host_z = alloc.dupeSentinel(u8, req.host[0..req.host_len], 0) catch {
        os_thunks.thunkSetLastError(8);
        return 0;
    };
    defer alloc.free(host_z);

    var hints = std.mem.zeroes(AddrInfo);
    hints.ai_family = 0; // AF_UNSPEC (IPv4 or IPv6)
    hints.ai_socktype = 1; // SOCK_STREAM
    var res: ?*AddrInfo = null;
    if (getaddrinfo(host_z.ptr, port_z.ptr, &hints, &res) != 0 or res == null) {
        std.debug.print("vodka-winhttp: fail step=dns host={s} port={d}\n", .{ req.host[0..req.host_len], eff_port });
        os_thunks.thunkSetLastError(ERROR_WINHTTP_NAME_NOT_RESOLVED);
        return 0;
    }
    defer freeaddrinfo(res.?);

    var fd: c_int = -1;
    var last_connect_errno: c_int = 0;
    const base_conn_ms = if (req.connect_timeout_ms > 0) req.connect_timeout_ms else 15000;
    // Prefer IPv4 candidates first, then IPv6/other, to avoid blackholed IPv6 SYN stalls while still supporting IPv6-only hosts.
    for ([_]bool{ true, false }) |want_ipv4| {
        if (fd >= 0) break;
        var cur_ai: ?*AddrInfo = res;
        while (cur_ai) |ai| : (cur_ai = ai.ai_next) {
            const is_ipv4 = ai.ai_family == 2; // AF_INET
            if (is_ipv4 != want_ipv4) continue;
            if (req.closed.load(.acquire)) {
                os_thunks.thunkSetLastError(ERROR_WINHTTP_OPERATION_CANCELLED);
                return 0;
            }
            const s = socket(ai.ai_family, ai.ai_socktype, ai.ai_protocol);
            if (s < 0) continue;
            const has_more = ai.ai_next != null or want_ipv4;
            const attempt_ms = if (has_more) @min(base_conn_ms, 4000) else base_conn_ms;
            const tv_conn = Timeval{ .tv_sec = @intCast(attempt_ms / 1000), .tv_usec = @intCast((attempt_ms % 1000) * 1000) };
            _ = setsockopt(s, 1, 21, &tv_conn, @sizeOf(Timeval)); // SOL_SOCKET, SO_SNDTIMEO for connect()
            if (connect(s, ai.ai_addr.?, ai.ai_addrlen) == 0) {
                fd = s;
                break;
            }
            last_connect_errno = __errno_location().*;
            _ = close(s);
        }
    }
    if (fd < 0) {
        std.debug.print("vodka-winhttp: fail step=connect host={s} port={d} errno={d}\n", .{ req.host[0..req.host_len], eff_port, last_connect_errno });
        os_thunks.thunkSetLastError(ERROR_WINHTTP_CANNOT_CONNECT);
        return 0;
    }
    const tv_send = Timeval{ .tv_sec = @intCast(req.send_timeout_ms / 1000), .tv_usec = @intCast((req.send_timeout_ms % 1000) * 1000) };
    const tv_recv = Timeval{ .tv_sec = @intCast(req.recv_timeout_ms / 1000), .tv_usec = @intCast((req.recv_timeout_ms % 1000) * 1000) };
    _ = setsockopt(fd, 1, 21, &tv_send, @sizeOf(Timeval)); // SOL_SOCKET, SO_SNDTIMEO
    _ = setsockopt(fd, 1, 20, &tv_recv, @sizeOf(Timeval)); // SOL_SOCKET, SO_RCVTIMEO
    req.sock_fd.store(fd, .release);

    if (req.secure) {
        if (!ensureSslLoaded()) {
            std.debug.print("vodka-winhttp: fail step=ssl_load host={s} port={d}\n", .{ req.host[0..req.host_len], eff_port });
            req.resetTransport();
            os_thunks.thunkSetLastError(ERROR_WINHTTP_SECURE_FAILURE);
            return 0;
        }
        const ctx = g_ssl.ctx_new.?(g_ssl.tls_client_method.?()) orelse {
            std.debug.print("vodka-winhttp: fail step=ssl_ctx host={s} port={d}\n", .{ req.host[0..req.host_len], eff_port });
            req.resetTransport();
            os_thunks.thunkSetLastError(ERROR_WINHTTP_SECURE_FAILURE);
            return 0;
        };
        if (g_ssl.ctx_ctrl) |ctx_ctrl| {
            _ = ctx_ctrl(ctx, SSL_CTRL_MODE, SSL_MODE_AUTO_RETRY, null);
        }
        const ssl = g_ssl.ssl_new.?(ctx) orelse {
            if (g_ssl.ctx_free) |f| f(ctx);
            req.resetTransport();
            os_thunks.thunkSetLastError(ERROR_WINHTTP_SECURE_FAILURE);
            return 0;
        };
        _ = g_ssl.ssl_set_fd.?(ssl, fd);
        if (g_ssl.ssl_ctrl) |ctrl| {
            _ = ctrl(ssl, SSL_CTRL_SET_TLSEXT_HOSTNAME, 0, @ptrCast(@constCast(host_z.ptr)));
        }
        const conn_rc = g_ssl.ssl_connect.?(ssl);
        if (conn_rc <= 0) {
            const ssl_err = if (g_ssl.ssl_get_error) |ge| ge(ssl, conn_rc) else -1;
            std.debug.print("vodka-winhttp: fail step=ssl_connect host={s} port={d} ssl_err={d}\n", .{ req.host[0..req.host_len], eff_port, ssl_err });
            if (g_ssl.ssl_free) |f| f(ssl);
            if (g_ssl.ctx_free) |f| f(ctx);
            req.resetTransport();
            os_thunks.thunkSetLastError(ERROR_WINHTTP_SECURE_FAILURE);
            return 0;
        }
        req.ssl_ctx = ctx;
        req.ssl = ssl;
    }

    var req_buf: std.ArrayList(u8) = .empty;
    defer req_buf.deinit(alloc);
    const req_path = req.path orelse "/";
    req_buf.print(alloc, "{s} {s} HTTP/1.1\r\n", .{ req.verb[0..req.verb_len], req_path }) catch {
        os_thunks.thunkSetLastError(8);
        return 0;
    };
    if (!containsHeaderIgnoreCase(extra_hdrs_slice, "Host")) {
        const default_port: u16 = if (req.secure) 443 else 80;
        if (eff_port == default_port) {
            req_buf.print(alloc, "Host: {s}\r\n", .{req.host[0..req.host_len]}) catch {};
        } else {
            req_buf.print(alloc, "Host: {s}:{d}\r\n", .{ req.host[0..req.host_len], eff_port }) catch {};
        }
    }
    if (!containsHeaderIgnoreCase(extra_hdrs_slice, "User-Agent")) {
        const ua = if (req.user_agent_len > 0) req.user_agent[0..req.user_agent_len] else "WinHTTP";
        req_buf.print(alloc, "User-Agent: {s}\r\n", .{ua}) catch {};
    }
    if (!containsHeaderIgnoreCase(extra_hdrs_slice, "Connection")) {
        req_buf.appendSlice(alloc, "Connection: close\r\n") catch {};
    }
    const body_total = @max(total_len, opt_len);
    const verb = req.verb[0..req.verb_len];
    const has_body_verb = std.ascii.eqlIgnoreCase(verb, "POST") or std.ascii.eqlIgnoreCase(verb, "PUT") or std.ascii.eqlIgnoreCase(verb, "PATCH");
    if ((body_total > 0 or has_body_verb) and !containsHeaderIgnoreCase(extra_hdrs_slice, "Content-Length")) {
        req_buf.print(alloc, "Content-Length: {d}\r\n", .{body_total}) catch {};
    }
    if (extra_hdrs_slice.len > 0) {
        req_buf.appendSlice(alloc, extra_hdrs_slice) catch {};
    }
    req_buf.appendSlice(alloc, "\r\n") catch {};

    if (!writeAllTransport(req, req_buf.items)) {
        std.debug.print("vodka-winhttp: fail step=write_hdr host={s} port={d} errno={d}\n", .{ req.host[0..req.host_len], eff_port, __errno_location().* });
        req.resetTransport();
        os_thunks.thunkSetLastError(ERROR_WINHTTP_CONNECTION_ERROR);
        return 0;
    }
    if (opt_data != null and opt_len > 0) {
        if (!writeAllTransport(req, opt_data.?[0..opt_len])) {
            std.debug.print("vodka-winhttp: fail step=write_body host={s} port={d} errno={d}\n", .{ req.host[0..req.host_len], eff_port, __errno_location().* });
            req.resetTransport();
            os_thunks.thunkSetLastError(ERROR_WINHTTP_CONNECTION_ERROR);
            return 0;
        }
    }
    return 1;
}

fn readSingleHttpResponse(req: *WinHttpObj) i32 {
    const fd_check = req.sock_fd.load(.acquire);
    if (fd_check < 0 and req.ssl == null) {
        std.debug.print("vodka-winhttp: fail step=not_connected host={s} port={d}\n", .{ req.host[0..req.host_len], req.port });
        os_thunks.thunkSetLastError(ERROR_WINHTTP_CONNECTION_ERROR);
        return 0;
    }
    const alloc = std.heap.c_allocator;
    var raw: std.ArrayList(u8) = .empty;
    defer raw.deinit(alloc);
    var buf: [4096]u8 = undefined;
    var response_complete = false;
    var parsed_content_length: ?usize = null;

    while (true) {
        // Check HTTP/1.1 framing completion as bytes arrive so we never stall waiting for keep-alive EOF.
        while (std.mem.indexOf(u8, raw.items, "\r\n\r\n")) |sep| {
            const hdr_part = raw.items[0 .. sep + 2];
            const st_code = parseHttpStatusCode(hdr_part);
            if (st_code >= 100 and st_code < 200) {
                const rem_len = raw.items.len - (sep + 4);
                if (rem_len > 0) std.mem.copyForwards(u8, raw.items[0..rem_len], raw.items[sep + 4 ..]);
                raw.items.len = rem_len;
                continue;
            }
            const body_part = raw.items[sep + 4 ..];
            const no_body = std.ascii.eqlIgnoreCase(req.verb[0..req.verb_len], "HEAD") or
                st_code == 204 or st_code == 304;
            if (no_body) {
                response_complete = true;
            } else if (hasChunkedTransferEncoding(hdr_part)) {
                if (isChunkedBodyComplete(body_part)) response_complete = true;
            } else if (findHeaderValueIgnoreCase(hdr_part, "Content-Length")) |cl_str| {
                if (std.fmt.parseInt(usize, cl_str, 10)) |cl| {
                    parsed_content_length = cl;
                    if (body_part.len >= cl) response_complete = true;
                } else |_| {}
            }
            break;
        }
        if (response_complete) break;
        if (req.closed.load(.acquire)) break;

        const n: isize = if (req.ssl) |s| blk: {
            const r = g_ssl.ssl_read.?(s, &buf, @intCast(buf.len));
            if (r <= 0) {
                if (g_ssl.ssl_get_error) |get_err| {
                    const ssl_err = get_err(s, r);
                    if ((ssl_err == SSL_ERROR_WANT_READ or ssl_err == SSL_ERROR_WANT_WRITE) and !req.closed.load(.acquire)) {
                        continue;
                    }
                }
            }
            break :blk r;
        } else blk: {
            const fd = req.sock_fd.load(.acquire);
            if (fd < 0) break;
            const r = recv(fd, &buf, buf.len, 0);
            if (r < 0 and __errno_location().* == 4 and !req.closed.load(.acquire)) continue; // EINTR
            break :blk r;
        };
        if (n <= 0) break;
        raw.appendSlice(alloc, buf[0..@intCast(n)]) catch break;
        if (raw.items.len > 16 * 1024 * 1024) break;
    }

    if (req.closed.load(.acquire)) {
        os_thunks.thunkSetLastError(ERROR_WINHTTP_OPERATION_CANCELLED);
        return 0;
    }
    if (raw.items.len == 0) {
        std.debug.print("vodka-winhttp: fail step=recv_empty host={s} port={d} errno={d}\n", .{ req.host[0..req.host_len], req.port, __errno_location().* });
        os_thunks.thunkSetLastError(ERROR_WINHTTP_TIMEOUT);
        return 0;
    }

    const header_end = std.mem.indexOf(u8, raw.items, "\r\n\r\n");
    const hdr_slice = if (header_end) |sep| raw.items[0 .. sep + 2] else raw.items;
    var body_raw = if (header_end) |sep| raw.items[sep + 4 ..] else raw.items[raw.items.len..];

    req.status_code = parseHttpStatusCode(hdr_slice);
    req.resp_status_text_len = 0;
    const status_line_end = std.mem.indexOf(u8, hdr_slice, "\r\n") orelse hdr_slice.len;
    const status_line = hdr_slice[0..status_line_end];
    if (std.mem.indexOfScalar(u8, status_line, ' ')) |sp1| {
        const after_ver = std.mem.trimStart(u8, status_line[sp1 + 1 ..], " ");
        if (after_ver.len >= 3) {
            const reason = std.mem.trim(u8, after_ver[3..], " \t");
            const rn = @min(reason.len, req.resp_status_text.len - 1);
            @memcpy(req.resp_status_text[0..rn], reason[0..rn]);
            req.resp_status_text_len = rn;
        }
    }

    if (req.resp_raw_headers) |prev| alloc.free(prev);
    req.resp_raw_headers = alloc.dupe(u8, hdr_slice) catch null;

    const is_chunked = hasChunkedTransferEncoding(hdr_slice);
    if (!is_chunked) {
        if (parsed_content_length) |cl| {
            if (body_raw.len > cl) body_raw = body_raw[0..cl];
        }
    }
    if (req.resp_body) |prev| alloc.free(prev);
    req.resp_body = if (is_chunked)
        (decodeChunkedBody(alloc, body_raw) catch alloc.dupe(u8, body_raw) catch null)
    else
        (alloc.dupe(u8, body_raw) catch null);
    req.resp_pos = 0;

    if (traceHttpEnabled()) {
        const blen: usize = if (req.resp_body) |b| b.len else 0;
        std.debug.print("vodka-winhttp: {s} {s}:{d}{s} -> {d} ({d} bytes)\n", .{
            req.verb[0..req.verb_len],
            req.host[0..req.host_len],
            req.port,
            req.path orelse "/",
            req.status_code,
            blen,
        });
    }
    return 1;
}

pub fn thunkWinHttpOpen(agent_w: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win64_cc) usize {
    const o = std.heap.c_allocator.create(WinHttpObj) catch {
        os_thunks.thunkSetLastError(8);
        return 0;
    };
    o.* = .{ .kind = .session };
    if (agent_w) |aw| {
        if (path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, aw)) |ua| {
            defer std.heap.c_allocator.free(ua);
            const n = @min(ua.len, o.user_agent.len - 1);
            @memcpy(o.user_agent[0..n], ua[0..n]);
            o.user_agent_len = n;
        } else |_| {}
    }
    return @intFromPtr(o);
}

pub fn thunkWinHttpConnect(h_sess: usize, host_w: ?[*:0]const u16, port: u16, _: u32) callconv(win64_cc) usize {
    const hw = host_w orelse {
        std.debug.print("vodka-winhttp: fail step=connect_null_host\n", .{});
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, hw) catch {
        os_thunks.thunkSetLastError(8);
        return 0;
    };
    defer std.heap.c_allocator.free(utf8);
    const o = std.heap.c_allocator.create(WinHttpObj) catch {
        os_thunks.thunkSetLastError(8);
        return 0;
    };
    o.* = .{ .kind = .connect, .port = port };
    if (h_sess != 0) {
        const sess: *WinHttpObj = @ptrFromInt(h_sess);
        o.user_agent = sess.user_agent;
        o.user_agent_len = sess.user_agent_len;
        o.connect_timeout_ms = sess.connect_timeout_ms;
        o.send_timeout_ms = sess.send_timeout_ms;
        o.recv_timeout_ms = sess.recv_timeout_ms;
        o.redirect_policy = sess.redirect_policy;
    }
    const n = @min(utf8.len, o.host.len - 1);
    @memcpy(o.host[0..n], utf8[0..n]);
    o.host_len = n;
    return @intFromPtr(o);
}

pub fn thunkWinHttpOpenRequest(h_conn: usize, verb_w: ?[*:0]const u16, path_w: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*const anyopaque, flags: u32) callconv(win64_cc) usize {
    if (h_conn == 0) {
        std.debug.print("vodka-winhttp: fail step=open_request_null_conn\n", .{});
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const conn: *WinHttpObj = @ptrFromInt(h_conn);
    const o = std.heap.c_allocator.create(WinHttpObj) catch {
        os_thunks.thunkSetLastError(8);
        return 0;
    };
    const is_secure = (flags & 0x00800000) != 0; // WINHTTP_FLAG_SECURE
    const eff_port: u16 = if (conn.port != 0) conn.port else (if (is_secure) 443 else 80);
    o.* = .{
        .kind = .request,
        .user_agent = conn.user_agent,
        .user_agent_len = conn.user_agent_len,
        .host = conn.host,
        .host_len = conn.host_len,
        .port = eff_port,
        .secure = is_secure,
        .connect_timeout_ms = conn.connect_timeout_ms,
        .send_timeout_ms = conn.send_timeout_ms,
        .recv_timeout_ms = conn.recv_timeout_ms,
        .redirect_policy = conn.redirect_policy,
    };
    const verb_u = if (verb_w) |vw| (path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, vw) catch null) else null;
    defer if (verb_u) |v| std.heap.c_allocator.free(v);
    const v_str = if (verb_u != null and verb_u.?.len > 0) verb_u.? else "GET";
    const vn = @min(v_str.len, o.verb.len - 1);
    @memcpy(o.verb[0..vn], v_str[0..vn]);
    o.verb_len = vn;

    const path_u = if (path_w) |pw| (path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, pw) catch null) else null;
    defer if (path_u) |p| std.heap.c_allocator.free(p);
    if (path_u) |p_str| {
        if (p_str.len > 0) {
            if (p_str[0] == '/') {
                o.path = std.heap.c_allocator.dupe(u8, p_str) catch null;
            } else {
                o.path = std.fmt.allocPrint(std.heap.c_allocator, "/{s}", .{p_str}) catch null;
            }
        }
    }
    if (o.path == null) {
        o.path = std.heap.c_allocator.dupe(u8, "/") catch null;
    }
    return @intFromPtr(o);
}

pub fn thunkWinHttpSetOption(h: usize, option: u32, buf: ?*const anyopaque, buf_len: u32) callconv(win64_cc) i32 {
    if (h != 0 and buf != null and buf_len >= 4) {
        const o: *WinHttpObj = @ptrFromInt(h);
        const val = @as(*const u32, @ptrCast(@alignCast(buf.?))).*;
        switch (option) {
            3 => o.connect_timeout_ms = val, // WINHTTP_OPTION_CONNECT_TIMEOUT
            5 => o.send_timeout_ms = val, // WINHTTP_OPTION_SEND_TIMEOUT
            6 => o.recv_timeout_ms = val, // WINHTTP_OPTION_RECEIVE_TIMEOUT
            88 => o.redirect_policy = val, // WINHTTP_OPTION_REDIRECT_POLICY
            else => {},
        }
    }
    return 1;
}

pub fn thunkWinHttpQueryOption(h: usize, option: u32, buf: ?*anyopaque, buf_len: ?*u32) callconv(win64_cc) i32 {
    if (h == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const o: *WinHttpObj = @ptrFromInt(h);
    const lp = buf_len orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    if (option == 3 or option == 5 or option == 6 or option == 88) {
        if (buf == null or lp.* < 4) {
            lp.* = 4;
            os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
            return 0;
        }
        const out_u32: *u32 = @ptrCast(@alignCast(buf.?));
        out_u32.* = switch (option) {
            3 => o.connect_timeout_ms,
            5 => o.send_timeout_ms,
            6 => o.recv_timeout_ms,
            else => o.redirect_policy,
        };
        lp.* = 4;
        return 1;
    }
    lp.* = 0;
    return 1;
}

pub fn thunkWinHttpSetTimeouts(h: usize, _: i32, connect_ms: i32, send_ms: i32, recv_ms: i32) callconv(win64_cc) i32 {
    if (h != 0) {
        const o: *WinHttpObj = @ptrFromInt(h);
        if (connect_ms > 0) o.connect_timeout_ms = @intCast(connect_ms);
        if (send_ms > 0) o.send_timeout_ms = @intCast(send_ms);
        if (recv_ms > 0) o.recv_timeout_ms = @intCast(recv_ms);
    }
    return 1;
}

pub fn thunkWinHttpAddRequestHeaders(h_req: usize, headers_w: ?[*:0]const u16, headers_len: u32, _: u32) callconv(win64_cc) i32 {
    if (h_req == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const hw = headers_w orelse return 1;
    if (headers_len == 0) return 1;
    const req: *WinHttpObj = @ptrFromInt(h_req);
    const alloc = std.heap.c_allocator;
    const add_u8 = utf16SliceToUtf8Alloc(alloc, hw, headers_len) catch return 0;
    defer alloc.free(add_u8);
    const trimmed = std.mem.trim(u8, add_u8, "\r\n");
    if (trimmed.len == 0) return 1;

    var combined: std.ArrayList(u8) = .empty;
    if (req.req_headers) |prev| {
        combined.appendSlice(alloc, prev) catch {
            combined.deinit(alloc);
            return 0;
        };
    }
    combined.appendSlice(alloc, trimmed) catch {
        combined.deinit(alloc);
        return 0;
    };
    combined.appendSlice(alloc, "\r\n") catch {
        combined.deinit(alloc);
        return 0;
    };
    const next_slice = combined.toOwnedSlice(alloc) catch return 0;
    if (req.req_headers) |prev| alloc.free(prev);
    req.req_headers = next_slice;
    return 1;
}

pub fn thunkWinHttpSendRequest(
    h_req: usize,
    headers_w: ?[*:0]const u16,
    headers_len: u32,
    opt_data: ?[*]const u8,
    opt_len: u32,
    total_len: u32,
    _: usize,
) callconv(win64_cc) i32 {
    if (h_req == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const req: *WinHttpObj = @ptrFromInt(h_req);
    req.retain();
    defer req.release();

    const alloc = std.heap.c_allocator;
    var extra_hdrs: std.ArrayList(u8) = .empty;
    defer extra_hdrs.deinit(alloc);
    if (req.req_headers) |rh| {
        extra_hdrs.appendSlice(alloc, rh) catch {};
    }
    if (headers_w) |hw| {
        if (headers_len != 0) {
            if (utf16SliceToUtf8Alloc(alloc, hw, headers_len)) |h_u8| {
                defer alloc.free(h_u8);
                const tr = std.mem.trim(u8, h_u8, "\r\n");
                if (tr.len > 0) {
                    extra_hdrs.appendSlice(alloc, tr) catch {};
                    extra_hdrs.appendSlice(alloc, "\r\n") catch {};
                }
            } else |_| {}
        }
    }

    if (req.saved_extra_hdrs) |prev| alloc.free(prev);
    req.saved_extra_hdrs = if (extra_hdrs.items.len > 0) (alloc.dupe(u8, extra_hdrs.items) catch null) else null;
    if (req.saved_body) |prev| alloc.free(prev);
    req.saved_body = if (opt_data != null and opt_len > 0 and opt_len <= 2 * 1024 * 1024)
        (alloc.dupe(u8, opt_data.?[0..opt_len]) catch null)
    else
        null;

    return performHttpSend(req, extra_hdrs.items, opt_data, opt_len, total_len);
}

pub fn thunkWinHttpWriteData(h_req: usize, buf: ?[*]const u8, to_write: u32, out_written: ?*u32) callconv(win64_cc) i32 {
    if (h_req == 0 or buf == null) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const req: *WinHttpObj = @ptrFromInt(h_req);
    req.retain();
    defer req.release();

    if (to_write == 0) {
        if (out_written) |w| w.* = 0;
        return 1;
    }
    if (!writeAllTransport(req, buf.?[0..to_write])) {
        std.debug.print("vodka-winhttp: fail step=write_data host={s} port={d}\n", .{ req.host[0..req.host_len], req.port });
        os_thunks.thunkSetLastError(ERROR_WINHTTP_CONNECTION_ERROR);
        return 0;
    }
    if (out_written) |w| w.* = to_write;
    return 1;
}

pub fn thunkWinHttpReceiveResponse(h_req: usize, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (h_req == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const req: *WinHttpObj = @ptrFromInt(h_req);
    req.retain();
    defer req.release();

    var redirects: u32 = 0;
    while (true) {
        if (readSingleHttpResponse(req) == 0) return 0;

        const is_redirect = req.status_code == 301 or req.status_code == 302 or
            req.status_code == 303 or req.status_code == 307 or req.status_code == 308;
        if (!is_redirect or req.redirect_policy == 0 or redirects >= 10) return 1;

        const hdrs = req.resp_raw_headers orelse return 1;
        const loc = findHeaderValueIgnoreCase(hdrs, "Location") orelse return 1;
        const loc_copy = std.heap.c_allocator.dupe(u8, loc) catch return 1;
        defer std.heap.c_allocator.free(loc_copy);

        if (!applyRedirectLocation(req, loc_copy)) return 1;
        redirects += 1;

        // Per WinHTTP spec: 301/302/303 change POST -> GET and drop body; 307/308 preserve verb & body.
        var send_body: ?[*]const u8 = null;
        var send_body_len: u32 = 0;
        if (req.status_code == 307 or req.status_code == 308) {
            if (req.saved_body) |sb| {
                send_body = sb.ptr;
                send_body_len = @intCast(sb.len);
            }
        } else if (std.ascii.eqlIgnoreCase(req.verb[0..req.verb_len], "POST")) {
            @memcpy(req.verb[0..3], "GET");
            req.verb[3] = 0;
            req.verb_len = 3;
        }
        const saved_hdrs = req.saved_extra_hdrs orelse "";
        if (performHttpSend(req, saved_hdrs, send_body, send_body_len, send_body_len) == 0) return 0;
    }
}

pub fn thunkWinHttpQueryDataAvailable(h_req: usize, out_avail: ?*u32) callconv(win64_cc) i32 {
    const out = out_avail orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    if (h_req == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const req: *WinHttpObj = @ptrFromInt(h_req);
    req.retain();
    defer req.release();

    const body = req.resp_body orelse {
        out.* = 0;
        return 1;
    };
    out.* = @intCast(body.len -| req.resp_pos);
    return 1;
}

pub fn thunkWinHttpReadData(h_req: usize, out_buf: ?[*]u8, to_read: u32, out_read: ?*u32) callconv(win64_cc) i32 {
    const dst = out_buf orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    if (h_req == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const req: *WinHttpObj = @ptrFromInt(h_req);
    req.retain();
    defer req.release();

    const body = req.resp_body orelse {
        if (out_read) |r| r.* = 0;
        return 1;
    };
    const rem = body.len -| req.resp_pos;
    const n = @min(rem, @as(usize, to_read));
    if (n > 0) @memcpy(dst[0..n], body[req.resp_pos .. req.resp_pos + n]);
    req.resp_pos += n;
    if (out_read) |r| r.* = @intCast(n);
    return 1;
}

pub fn thunkWinHttpQueryHeaders(
    h_req: usize,
    info_level: u32,
    name_w: ?[*:0]const u16,
    out_buf: ?*anyopaque,
    out_len: ?*u32,
    _: ?*u32,
) callconv(win64_cc) i32 {
    if (h_req == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const req: *WinHttpObj = @ptrFromInt(h_req);
    req.retain();
    defer req.release();

    const query_id = info_level & 0xFFFF;
    const want_number = (info_level & 0x20000000) != 0; // WINHTTP_QUERY_FLAG_NUMBER
    const hdrs = req.resp_raw_headers orelse "";

    switch (query_id) {
        19 => { // WINHTTP_QUERY_STATUS_CODE
            if (want_number) {
                const lp = out_len orelse return 0;
                if (out_buf == null or lp.* < 4) {
                    lp.* = 4;
                    os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                    return 0;
                }
                @as(*u32, @ptrCast(@alignCast(out_buf.?))).* = req.status_code;
                lp.* = 4;
                return 1;
            }
            var num_buf: [16]u8 = undefined;
            const s = std.fmt.bufPrint(&num_buf, "{d}", .{req.status_code}) catch "200";
            return writeUtf16QueryResult(s, out_buf, out_len);
        },
        20 => { // WINHTTP_QUERY_STATUS_TEXT
            const st = if (req.resp_status_text_len > 0) req.resp_status_text[0..req.resp_status_text_len] else "OK";
            return writeUtf16QueryResult(st, out_buf, out_len);
        },
        1 => { // WINHTTP_QUERY_CONTENT_TYPE
            const val = findHeaderValueIgnoreCase(hdrs, "Content-Type") orelse {
                std.debug.print("vodka-winhttp: fail step=query_content_type host={s} status={d}\n", .{ req.host[0..req.host_len], req.status_code });
                os_thunks.thunkSetLastError(ERROR_WINHTTP_HEADER_NOT_FOUND);
                return 0;
            };
            const ok = writeUtf16QueryResult(val, out_buf, out_len);
            if (ok == 0 and out_buf != null) {
                std.debug.print("vodka-winhttp: fail step=query_content_type_buf host={s} len={d}\n", .{ req.host[0..req.host_len], val.len });
            }
            return ok;
        },
        5 => { // WINHTTP_QUERY_CONTENT_LENGTH
            const body_len: u32 = if (req.resp_body) |b| @intCast(b.len) else 0;
            const hdr_val = findHeaderValueIgnoreCase(hdrs, "Content-Length");
            const cl_num: u32 = if (hdr_val) |v| (std.fmt.parseInt(u32, v, 10) catch body_len) else body_len;
            if (want_number) {
                const lp = out_len orelse return 0;
                if (out_buf == null or lp.* < 4) {
                    lp.* = 4;
                    os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                    return 0;
                }
                @as(*u32, @ptrCast(@alignCast(out_buf.?))).* = cl_num;
                lp.* = 4;
                return 1;
            }
            var num_buf: [24]u8 = undefined;
            const s = std.fmt.bufPrint(&num_buf, "{d}", .{cl_num}) catch "0";
            return writeUtf16QueryResult(s, out_buf, out_len);
        },
        21, 22 => { // WINHTTP_QUERY_RAW_HEADERS / WINHTTP_QUERY_RAW_HEADERS_CRLF
            return writeUtf16QueryResult(hdrs, out_buf, out_len);
        },
        33 => { // WINHTTP_QUERY_LOCATION
            const val = findHeaderValueIgnoreCase(hdrs, "Location") orelse {
                os_thunks.thunkSetLastError(ERROR_WINHTTP_HEADER_NOT_FOUND);
                return 0;
            };
            return writeUtf16QueryResult(val, out_buf, out_len);
        },
        43 => { // WINHTTP_QUERY_SET_COOKIE
            const val = findHeaderValueIgnoreCase(hdrs, "Set-Cookie") orelse {
                os_thunks.thunkSetLastError(ERROR_WINHTTP_HEADER_NOT_FOUND);
                return 0;
            };
            return writeUtf16QueryResult(val, out_buf, out_len);
        },
        65535 => { // WINHTTP_QUERY_CUSTOM
            const nw = name_w orelse {
                os_thunks.thunkSetLastError(ERROR_WINHTTP_HEADER_NOT_FOUND);
                return 0;
            };
            const name_u8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, nw) catch {
                os_thunks.thunkSetLastError(ERROR_WINHTTP_HEADER_NOT_FOUND);
                return 0;
            };
            defer std.heap.c_allocator.free(name_u8);
            const val = findHeaderValueIgnoreCase(hdrs, name_u8) orelse {
                os_thunks.thunkSetLastError(ERROR_WINHTTP_HEADER_NOT_FOUND);
                return 0;
            };
            return writeUtf16QueryResult(val, out_buf, out_len);
        },
        else => {
            os_thunks.thunkSetLastError(ERROR_WINHTTP_HEADER_NOT_FOUND);
            return 0;
        },
    }
}

pub fn thunkWinHttpCloseHandle(h: usize) callconv(win64_cc) i32 {
    if (h == 0) return 0;
    const o: *WinHttpObj = @ptrFromInt(h);
    o.closed.store(true, .release);
    const fd = o.sock_fd.load(.acquire);
    if (fd >= 0) _ = shutdown(fd, 2); // SHUT_RDWR to wake any blocked sync I/O
    o.release();
    return 1;
}

// ============================================================================
// Part 4: SystemInfo, Time, UTF-8/UTF-16, FileMapping, and MinGW/UCRT C++ Runtime
// ============================================================================

pub const SystemInfo = extern struct {
    wProcessorArchitecture: u16,
    wReserved: u16,
    dwPageSize: u32,
    lpMinimumApplicationAddress: usize,
    lpMaximumApplicationAddress: usize,
    dwActiveProcessorMask: usize,
    dwNumberOfProcessors: u32,
    dwProcessorType: u32,
    dwAllocationGranularity: u32,
    wProcessorLevel: u16,
    wProcessorRevision: u16,
};

pub const CpuIdFeatures = cpu_topology.CpuIdFeatures;
pub const parseCpuIdSignature = cpu_topology.parseCpuIdSignature;
pub const probeHostCpuInfo = cpu_topology.probeHostCpuInfo;

pub fn evalProcessorFeature(cpu: CpuIdFeatures, feature: u32) i32 {
    // Checking CPUID for AVX without checking XGETBV(0) is like checking if a horse has legs without checking if the horse is currently glued to the ceiling—always verify XCR0 or enjoy an instant SIGILL.
    return cpu_topology.evalProcessorFeature(cpu, feature);
}

pub fn thunkGetEnabledXStateFeatures() callconv(win64_cc) u64 {
    return cpu_topology.getEnabledXStateFeatures(probeHostCpuInfo());
}

pub fn thunkGetSystemInfo(si: ?*SystemInfo) callconv(win64_cc) void {
    const s = si orelse return;
    const topo = cpu_topology.getHostTopology();
    const ncpu: u32 = if (topo.logical_count > 0) topo.logical_count else blk: {
        const ncpu_raw = sysconf(84); // _SC_NPROCESSORS_ONLN
        break :blk if (ncpu_raw > 0) @intCast(@min(ncpu_raw, 64)) else 4;
    };
    const mask: usize = if (topo.all_online_mask != 0)
        @truncate(topo.all_online_mask)
    else if (ncpu >= 64)
        std.math.maxInt(usize)
    else
        (@as(usize, 1) << @intCast(ncpu)) - 1;
    const cpu = probeHostCpuInfo();
    s.* = .{
        .wProcessorArchitecture = 9, // PROCESSOR_ARCHITECTURE_AMD64
        .wReserved = 0,
        .dwPageSize = 4096,
        .lpMinimumApplicationAddress = 0x10000,
        .lpMaximumApplicationAddress = 0x7FFFFFFEFFFF,
        .dwActiveProcessorMask = mask,
        .dwNumberOfProcessors = ncpu,
        .dwProcessorType = 8664,
        .dwAllocationGranularity = 65536,
        .wProcessorLevel = cpu.level,
        .wProcessorRevision = cpu.revision,
    };
}

const MemoryStatusEx = extern struct {
    dwLength: u32,
    dwMemoryLoad: u32,
    ullTotalPhys: u64,
    ullAvailPhys: u64,
    ullTotalPageFile: u64,
    ullAvailPageFile: u64,
    ullTotalVirtual: u64,
    ullAvailVirtual: u64,
    ullAvailExtendedVirtual: u64,
};

pub fn thunkGlobalMemoryStatusEx(ms: ?*MemoryStatusEx) callconv(win64_cc) i32 {
    const m = ms orelse return 0;
    const pages = sysconf(85); // _SC_PHYS_PAGES
    const av_pages = sysconf(86); // _SC_AVPHYS_PAGES
    const ps = sysconf(30); // _SC_PAGESIZE
    const total: u64 = if (pages > 0 and ps > 0) @as(u64, @intCast(pages)) * @as(u64, @intCast(ps)) else 16 * 1024 * 1024 * 1024;
    const avail: u64 = if (av_pages > 0 and ps > 0) @as(u64, @intCast(av_pages)) * @as(u64, @intCast(ps)) else total / 2;
    m.dwMemoryLoad = if (total > 0) @intCast(((total -| avail) * 100) / total) else 25;
    m.ullTotalPhys = total;
    m.ullAvailPhys = avail;
    m.ullTotalPageFile = total;
    m.ullAvailPageFile = avail;
    m.ullTotalVirtual = 0x7FFFFFFEFFFF;
    m.ullAvailVirtual = 0x7FFFFFFEFFFF;
    m.ullAvailExtendedVirtual = 0;
    return 1;
}

const MemoryStatus = extern struct {
    dwLength: u32,
    dwMemoryLoad: u32,
    dwTotalPhys: usize,
    dwAvailPhys: usize,
    dwTotalPageFile: usize,
    dwAvailPageFile: usize,
    dwTotalVirtual: usize,
    dwAvailVirtual: usize,
};

pub fn thunkGlobalMemoryStatus(ms: ?*MemoryStatus) callconv(win64_cc) void {
    const m = ms orelse return;
    var ex = MemoryStatusEx{
        .dwLength = @sizeOf(MemoryStatusEx),
        .dwMemoryLoad = 0,
        .ullTotalPhys = 0,
        .ullAvailPhys = 0,
        .ullTotalPageFile = 0,
        .ullAvailPageFile = 0,
        .ullTotalVirtual = 0,
        .ullAvailVirtual = 0,
        .ullAvailExtendedVirtual = 0,
    };
    _ = thunkGlobalMemoryStatusEx(&ex);
    m.dwLength = @sizeOf(MemoryStatus);
    m.dwMemoryLoad = ex.dwMemoryLoad;
    m.dwTotalPhys = @truncate(ex.ullTotalPhys);
    m.dwAvailPhys = @truncate(ex.ullAvailPhys);
    m.dwTotalPageFile = @truncate(ex.ullTotalPageFile);
    m.dwAvailPageFile = @truncate(ex.ullAvailPageFile);
    m.dwTotalVirtual = @truncate(ex.ullTotalVirtual);
    m.dwAvailVirtual = @truncate(ex.ullAvailVirtual);
}

pub fn thunkGetTickCount64() callconv(win64_cc) u64 {
    return nowMsMonotonic();
}
pub fn thunkGetTickCount() callconv(win64_cc) u32 {
    return @truncate(nowMsMonotonic());
}

const FileTime = extern struct { dwLowDateTime: u32, dwHighDateTime: u32 };
pub fn thunkGetSystemTimeAsFileTime(ft: ?*FileTime) callconv(win64_cc) void {
    const f = ft orelse return;
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(0, &ts); // CLOCK_REALTIME
    const ticks: u64 = (@as(u64, @intCast(@max(ts.tv_sec, 0))) + 11644473600) * 10_000_000 + @as(u64, @intCast(@max(ts.tv_nsec, 0))) / 100;
    f.dwLowDateTime = @truncate(ticks);
    f.dwHighDateTime = @truncate(ticks >> 32);
}

pub fn thunkIsProcessorFeaturePresent(feature: u32) callconv(win64_cc) i32 {
    return evalProcessorFeature(probeHostCpuInfo(), feature);
}
pub fn thunkEncodePointer(p: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    return p;
}
pub fn thunkOutputDebugStringA(s: ?[*:0]const u8) callconv(win64_cc) void {
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        if (s) |ptr| std.debug.print("vodka-dbg: {s}\n", .{std.mem.span(ptr)});
    }
}
pub fn thunkOutputDebugStringW(w: ?[*:0]const u16) callconv(win64_cc) void {
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        if (w) |ptr| {
            const u = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, ptr) catch return;
            defer std.heap.c_allocator.free(u);
            std.debug.print("vodka-dbg: {s}\n", .{u});
        }
    }
}

// Complete UTF-8 <-> UTF-16LE conversion
pub fn thunkMultiByteToWideChar(_: u32, _: u32, src_ptr: ?[*]const u8, cb_src: i32, dst_ptr: ?[*]u16, cch_dst: i32) callconv(win64_cc) i32 {
    const src = src_ptr orelse return 0;
    const in_len: usize = if (cb_src < 0) std.mem.len(@as([*:0]const u8, @ptrCast(src))) + 1 else @intCast(cb_src);
    if (in_len == 0) return 0;
    const in_slice = src[0..in_len];

    var out_count: usize = 0;
    var i: usize = 0;
    while (i < in_slice.len) {
        const b0 = in_slice[i];
        var cp: u21 = b0;
        if (b0 < 0x80) {
            i += 1;
        } else if ((b0 & 0xE0) == 0xC0 and i + 1 < in_slice.len) {
            cp = (@as(u21, b0 & 0x1F) << 6) | @as(u21, in_slice[i + 1] & 0x3F);
            i += 2;
        } else if ((b0 & 0xF0) == 0xE0 and i + 2 < in_slice.len) {
            cp = (@as(u21, b0 & 0x0F) << 12) | (@as(u21, in_slice[i + 1] & 0x3F) << 6) | @as(u21, in_slice[i + 2] & 0x3F);
            i += 3;
        } else if ((b0 & 0xF8) == 0xF0 and i + 3 < in_slice.len) {
            cp = (@as(u21, b0 & 0x07) << 18) | (@as(u21, in_slice[i + 1] & 0x3F) << 12) | (@as(u21, in_slice[i + 2] & 0x3F) << 6) | @as(u21, in_slice[i + 3] & 0x3F);
            i += 4;
        } else {
            i += 1;
        }
        if (cp <= 0xFFFF) {
            if (dst_ptr != null and cch_dst > 0) {
                if (out_count >= @as(usize, @intCast(cch_dst))) return 0;
                dst_ptr.?[out_count] = @intCast(cp);
            }
            out_count += 1;
        } else {
            const v = cp - 0x10000;
            if (dst_ptr != null and cch_dst > 0) {
                if (out_count + 1 >= @as(usize, @intCast(cch_dst))) return 0;
                dst_ptr.?[out_count] = @intCast(0xD800 | (v >> 10));
                dst_ptr.?[out_count + 1] = @intCast(0xDC00 | (v & 0x3FF));
            }
            out_count += 2;
        }
    }
    return @intCast(out_count);
}

pub fn thunkWideCharToMultiByte(_: u32, _: u32, src_ptr: ?[*]const u16, cch_src: i32, dst_ptr: ?[*]u8, cb_dst: i32, _: ?[*:0]const u8, _: ?*i32) callconv(win64_cc) i32 {
    const src = src_ptr orelse return 0;
    const in_len: usize = if (cch_src < 0) std.mem.len(@as([*:0]const u16, @ptrCast(src))) + 1 else @intCast(cch_src);
    if (in_len == 0) return 0;

    var out_count: usize = 0;
    var i: usize = 0;
    while (i < in_len) : (i += 1) {
        const w = src[i];
        var cp: u21 = w;
        if (w >= 0xD800 and w <= 0xDBFF and i + 1 < in_len and src[i + 1] >= 0xDC00 and src[i + 1] <= 0xDFFF) {
            cp = 0x10000 + ((@as(u21, w - 0xD800) << 10) | @as(u21, src[i + 1] - 0xDC00));
            i += 1;
        }
        var enc: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &enc) catch 1;
        if (dst_ptr != null and cb_dst > 0) {
            if (out_count + n > @as(usize, @intCast(cb_dst))) return 0;
            @memcpy(dst_ptr.?[out_count .. out_count + n], enc[0..n]);
        }
        out_count += n;
    }
    return @intCast(out_count);
}

// File size, FilePointerEx, FlushFileBuffers, FileMapping
pub fn thunkGetFileSizeEx(h: usize, out_sz: ?*i64) callconv(win64_cc) i32 {
    const out = out_sz orelse return 0;
    const fd = os_thunks.unwrapPosixFd(h) orelse return 0;
    const cur = lseek(fd, 0, 1);
    const end = lseek(fd, 0, 2);
    if (cur >= 0) _ = lseek(fd, cur, 0);
    if (end < 0) return 0;
    out.* = end;
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetFileSizeEx(h=0x{x}) -> {d}\n", .{ h, end });
    }
    return 1;
}

pub fn thunkGetFileSize(h: usize, hi: ?*u32) callconv(win64_cc) u32 {
    var sz: i64 = 0;
    if (thunkGetFileSizeEx(h, &sz) == 0) return 0xFFFFFFFF;
    const u: u64 = @intCast(sz);
    if (hi) |hp| hp.* = @truncate(u >> 32);
    return @truncate(u);
}

pub fn thunkSetFilePointerEx(h: usize, dist: i64, new_pos: ?*i64, method: u32) callconv(win64_cc) i32 {
    const fd = os_thunks.unwrapPosixFd(h) orelse return 0;
    const res = lseek(fd, dist, @intCast(method));
    if (res < 0) return 0;
    if (new_pos) |np| np.* = res;
    return 1;
}

pub fn thunkFlushFileBuffers(h: usize) callconv(win64_cc) i32 {
    const fd = os_thunks.unwrapPosixFd(h) orelse return 0;
    _ = fsync(fd);
    return 1;
}

pub fn thunkSetEndOfFile(h: usize) callconv(win64_cc) i32 {
    const fd = os_thunks.unwrapPosixFd(h) orelse return 0;
    const cur = lseek(fd, 0, 1);
    if (cur < 0) return 0;
    return if (ftruncate(fd, cur) == 0) 1 else 0;
}

pub fn thunkGetFileAttributesW(name_w: ?[*:0]const u16) callconv(win64_cc) u32 {
    const w = name_w orelse return os_thunks.INVALID_FILE_ATTRIBUTES;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return os_thunks.INVALID_FILE_ATTRIBUTES;
    defer std.heap.c_allocator.free(utf8);
    const z = std.heap.c_allocator.dupeSentinel(u8, utf8, 0) catch return os_thunks.INVALID_FILE_ATTRIBUTES;
    defer std.heap.c_allocator.free(z);
    const attrs = os_thunks.thunkGetFileAttributesA(z.ptr);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetFileAttributesW(\"{s}\") -> 0x{x}\n", .{ utf8, attrs });
    }
    return attrs;
}

pub fn thunkGetFileType(h: usize) callconv(win64_cc) u32 {
    if (h == 0x100 or h == 0x101 or h == 0x102) return 2; // FILE_TYPE_CHAR
    return if (os_thunks.unwrapPosixFd(h) != null) 1 else 0; // FILE_TYPE_DISK
}

pub fn thunkGetConsoleMode(_: usize, mode: ?*u32) callconv(win64_cc) i32 {
    if (mode) |m| m.* = 0x7;
    return 1;
}
pub fn thunkSetConsoleMode(_: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkGetTempPathA(cap: u32, buf: ?[*]u8) callconv(win64_cc) u32 {
    const p = "Z:\\tmp\\";
    if (buf == null or cap <= p.len) return @intCast(p.len + 1);
    @memcpy(buf.?[0..p.len], p);
    buf.?[p.len] = 0;
    return @intCast(p.len);
}
pub fn thunkGetTempPathW(cap: u32, buf: ?[*]u16) callconv(win64_cc) u32 {
    const p = "Z:\\tmp\\";
    if (buf == null or cap <= p.len) return @intCast(p.len + 1);
    for (p, 0..) |c, i| buf.?[i] = c;
    buf.?[p.len] = 0;
    return @intCast(p.len);
}

pub fn thunkGetModuleFileNameA(h_mod: usize, buf: ?[*]u8, cap: u32) callconv(win64_cc) u32 {
    const dst = buf orelse return 0;
    if (cap == 0) return 0;
    const loader = @import("loader.zig");
    if (!loader.isMainExecutableHandle(h_mod)) {
        var mod_buf: [1024]u8 = undefined;
        if (loader.resolveModuleDosPath(h_mod, &mod_buf)) |mod_len| {
            const copy_len = @min(mod_len, @as(usize, cap) - 1);
            @memcpy(dst[0..copy_len], mod_buf[0..copy_len]);
            dst[copy_len] = 0;
            if (copy_len < mod_len) {
                os_thunks.thunkSetLastError(122);
                return cap;
            }
            if (std.c.getenv("VODKA_TRACE_API") != null) {
                std.debug.print("vodka-api: GetModuleFileNameA(0x{x}) -> \"{s}\"\n", .{ h_mod, dst[0..copy_len] });
            }
            return @intCast(copy_len);
        }
        if (loader.hasActiveLoader()) {
            os_thunks.thunkSetLastError(126);
            if (std.c.getenv("VODKA_TRACE_API") != null) {
                std.debug.print("vodka-api: GetModuleFileNameA(0x{x}) -> ERROR_MOD_NOT_FOUND\n", .{h_mod});
            }
            return 0;
        }
    }
    const wptr = crt_win32_thunks.getModuleFileNameWPtr();
    var i: usize = 0;
    while (wptr[i] != 0 and i + 1 < cap) : (i += 1) {
        dst[i] = if (wptr[i] < 128) @intCast(wptr[i]) else '?';
    }
    dst[i] = 0;
    if (wptr[i] != 0) {
        os_thunks.thunkSetLastError(122);
        return cap;
    }
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetModuleFileNameA(0x{x}) -> \"{s}\"\n", .{ h_mod, dst[0..i] });
    }
    return @intCast(i);
}

const FileMappingObj = struct {
    fd: c_int,
    size: usize,
    writable: bool,
};

pub fn thunkCreateFileMappingW(h_file: usize, _: ?*anyopaque, protect: u32, max_hi: u32, max_lo: u32, _: ?[*:0]const u16) callconv(win64_cc) usize {
    const obj = std.heap.c_allocator.create(FileMappingObj) catch return 0;
    const req_sz: usize = (@as(usize, max_hi) << 32) | @as(usize, max_lo);
    const fd: c_int = if (h_file == os_thunks.INVALID_HANDLE_VALUE) -1 else (os_thunks.unwrapPosixFd(h_file) orelse -1);
    var sz = req_sz;
    if (sz == 0 and fd >= 0) {
        const end = lseek(fd, 0, 2);
        if (end > 0) sz = @intCast(end);
    }
    if (sz == 0) sz = 4096;
    obj.* = .{
        .fd = fd,
        .size = sz,
        .writable = (protect == 0x04 or protect == 0x40),
    };
    return @intFromPtr(obj);
}

pub fn thunkMapViewOfFile(h_map: usize, access: u32, off_hi: u32, off_lo: u32, bytes: usize) callconv(win64_cc) ?*anyopaque {
    if (h_map == 0) return null;
    const obj: *FileMappingObj = @ptrFromInt(h_map);
    const len = if (bytes != 0) bytes else obj.size;
    const off: i64 = @intCast((@as(u64, off_hi) << 32) | @as(u64, off_lo));
    const prot: c_int = if ((access & 2) != 0 or obj.writable) (PROT_READ | PROT_WRITE) else PROT_READ;
    const flags: c_int = if (obj.fd < 0) (MAP_PRIVATE | MAP_ANONYMOUS) else MAP_SHARED;
    const ptr = mmap(null, len, prot, flags, obj.fd, off);
    if (ptr == MAP_FAILED) return null;
    return @ptrFromInt(ptr);
}

pub fn thunkUnmapViewOfFile(base: ?*anyopaque) callconv(win64_cc) i32 {
    const b = base orelse return 0;
    _ = munmap(b, 4096);
    return 1;
}

// Locale / Codepage stubs for UCRT/MinGW C++ <iostream>/<locale>
pub fn thunkGetACP() callconv(win64_cc) u32 {
    return 65001;
}
pub fn thunkIsValidCodePage(_: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkIsValidLocale(_: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}

// MinGW / UCRT C++ runtime thunks
threadlocal var tl_errno: c_int = 0;

pub fn thunkErrnoPtr() callconv(win64_cc) *c_int {
    return &tl_errno;
}
pub fn thunkCrtCalloc(n: usize, sz: usize) callconv(win64_cc) ?*anyopaque {
    return calloc(@max(n, 1), @max(sz, 1));
}
pub fn thunkCrtRealloc(ptr: ?*anyopaque, sz: usize) callconv(win64_cc) ?*anyopaque {
    return realloc(ptr, @max(sz, 1));
}
pub fn thunkAlignedMalloc(sz: usize, alignment: usize) callconv(win64_cc) ?*anyopaque {
    var out: ?*anyopaque = null;
    const align_use = @max(alignment, @sizeOf(usize));
    if (posix_memalign(&out, align_use, @max(sz, 1)) != 0) return null;
    return out;
}
pub fn thunkAlignedFree(ptr: ?*anyopaque) callconv(win64_cc) void {
    if (ptr) |p| free(p);
}

pub fn thunkBeginThreadEx(_: ?*anyopaque, stack_sz: usize, start_addr: usize, arg: u64, flags: u32, tid_out: ?*u32) callconv(win64_cc) usize {
    return os_thunks.thunkCreateThread(null, stack_sz, start_addr, arg, flags, tid_out);
}
pub fn thunkEndThreadEx(code: u32) callconv(win64_cc) noreturn {
    os_thunks.exitCurrentThread(code);
}

pub fn thunkCrtPuts(s: ?[*:0]const u8) callconv(win64_cc) c_int {
    const p = s orelse return -1;
    const slice = std.mem.span(p);
    _ = write(1, slice.ptr, slice.len);
    _ = write(1, "\n", 1);
    return @intCast(slice.len + 1);
}
pub fn thunkCrtPutchar(ch: c_int) callconv(win64_cc) c_int {
    const b = [1]u8{@truncate(@as(u32, @bitCast(ch)))};
    _ = write(1, &b, 1);
    return ch;
}
pub fn thunkCrtFputs(s: ?[*:0]const u8, _: ?*anyopaque) callconv(win64_cc) c_int {
    const p = s orelse return -1;
    const slice = std.mem.span(p);
    _ = write(1, slice.ptr, slice.len);
    return @intCast(slice.len);
}
pub fn thunkCrtFputc(ch: c_int, _: ?*anyopaque) callconv(win64_cc) c_int {
    return thunkCrtPutchar(ch);
}
pub fn thunkCrtFopen(path_c: ?[*:0]const u8, mode_c: ?[*:0]const u8) callconv(win64_cc) ?*anyopaque {
    const p = path_c orelse return null;
    const m = mode_c orelse return null;
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, std.mem.span(p), null) catch return null;
    defer std.heap.c_allocator.free(posix);
    return fopen(posix.ptr, m);
}
pub fn thunkCrtFclose(fp: ?*anyopaque) callconv(win64_cc) c_int {
    const f = fp orelse return -1;
    return fclose(f);
}
pub fn thunkCrtFread(ptr: ?*anyopaque, sz: usize, n: usize, fp: ?*anyopaque) callconv(win64_cc) usize {
    const p = ptr orelse return 0;
    const f = fp orelse return 0;
    return fread(p, sz, n, f);
}
pub fn thunkCrtFseek(fp: ?*anyopaque, off: c_long, whence: c_int) callconv(win64_cc) c_int {
    const f = fp orelse return -1;
    return fseek(f, off, whence);
}
pub fn thunkCrtFtell(fp: ?*anyopaque) callconv(win64_cc) c_long {
    const f = fp orelse return -1;
    return ftell(f);
}
pub fn thunkCrtStrerror(errnum: c_int) callconv(win64_cc) [*:0]const u8 {
    return strerror(errnum);
}
pub fn thunkCrtTime64(out_t: ?*i64) callconv(win64_cc) i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(0, &ts);
    if (out_t) |o| o.* = ts.tv_sec;
    return ts.tv_sec;
}
pub fn thunkCrtClock() callconv(win64_cc) i32 {
    return @truncate(@as(i64, @intCast(nowMsMonotonic())));
}
pub fn thunkCrtSetLocale(_: c_int, _: ?[*:0]const u8) callconv(win64_cc) [*:0]const u8 {
    return "C";
}
pub fn thunkCrtSignal(_: c_int, _: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    return null;
}
pub fn thunkCrtLock(_: c_int) callconv(win64_cc) void {}
pub fn thunkCrtUnlock(_: c_int) callconv(win64_cc) void {}
pub fn thunkCrtIsatty(fd: c_int) callconv(win64_cc) c_int {
    return isatty(fd);
}
pub fn thunkCrtFileno(_: ?*anyopaque) callconv(win64_cc) c_int {
    return 1;
}
pub fn thunkCrtWrite(fd: c_int, buf: ?[*]const u8, count: u32) callconv(win64_cc) c_int {
    const b = buf orelse return -1;
    return @intCast(write(fd, b, count));
}
pub fn thunkCrtRead(fd: c_int, buf: ?[*]u8, count: u32) callconv(win64_cc) c_int {
    const b = buf orelse return -1;
    return @intCast(read(fd, b, count));
}
pub fn thunkCrtClose(fd: c_int) callconv(win64_cc) c_int {
    return close(fd);
}
pub fn thunkCrtLseek64(fd: c_int, off: i64, whence: c_int) callconv(win64_cc) i64 {
    return lseek(fd, off, whence);
}
pub fn thunkCrtLcCodepage() callconv(win64_cc) u32 {
    return 65001;
}

// Memory & string helpers (Win64 ABI)
pub fn thunkMemcpy(dst: ?[*]u8, src: ?[*]const u8, n: usize) callconv(win64_cc) ?[*]u8 {
    if (dst != null and src != null and n > 0) @memcpy(dst.?[0..n], src.?[0..n]);
    return dst;
}
pub fn thunkMemmove(dst: ?[*]u8, src: ?[*]const u8, n: usize) callconv(win64_cc) ?[*]u8 {
    if (dst != null and src != null and n > 0) {
        const d = dst.?[0..n];
        const s = src.?[0..n];
        if (@intFromPtr(dst.?) < @intFromPtr(src.?)) std.mem.copyForwards(u8, d, s) else std.mem.copyBackwards(u8, d, s);
    }
    return dst;
}
pub fn thunkMemset(dst: ?[*]u8, val: c_int, n: usize) callconv(win64_cc) ?[*]u8 {
    if (dst != null and n > 0) @memset(dst.?[0..n], @truncate(@as(u32, @bitCast(val))));
    return dst;
}
pub fn thunkMemcmp(a: ?[*]const u8, b: ?[*]const u8, n: usize) callconv(win64_cc) c_int {
    if (a == null or b == null or n == 0) return 0;
    return switch (std.mem.order(u8, a.?[0..n], b.?[0..n])) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}
pub fn thunkStrlen(s: ?[*:0]const u8) callconv(win64_cc) usize {
    return if (s) |p| std.mem.len(p) else 0;
}
pub fn thunkStrcmp(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(win64_cc) c_int {
    if (a == null or b == null) return 0;
    return switch (std.mem.order(u8, std.mem.span(a.?), std.mem.span(b.?))) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}
pub fn thunkStrncmp(a: ?[*]const u8, b: ?[*]const u8, n: usize) callconv(win64_cc) c_int {
    if (a == null or b == null) return 0;
    for (0..n) |i| {
        const ca = a.?[i];
        const cb = b.?[i];
        if (ca != cb) return if (ca < cb) -1 else 1;
        if (ca == 0) return 0;
    }
    return 0;
}
pub fn thunkStrcpy(dst: ?[*]u8, src: ?[*:0]const u8) callconv(win64_cc) ?[*]u8 {
    const d = dst orelse return null;
    const s = std.mem.span(src orelse return d);
    @memcpy(d[0..s.len], s);
    d[s.len] = 0;
    return d;
}
pub fn thunkStrncpy(dst: ?[*]u8, src: ?[*]const u8, n: usize) callconv(win64_cc) ?[*]u8 {
    const d = dst orelse return null;
    const s = src orelse return d;
    var i: usize = 0;
    while (i < n and s[i] != 0) : (i += 1) d[i] = s[i];
    while (i < n) : (i += 1) d[i] = 0;
    return d;
}
pub fn thunkWcslen(s: ?[*:0]const u16) callconv(win64_cc) usize {
    return if (s) |p| std.mem.len(p) else 0;
}
pub fn thunkWcscmp(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win64_cc) c_int {
    if (a == null or b == null) return 0;
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = a.?[i];
        const cb = b.?[i];
        if (ca != cb) return if (ca < cb) -1 else 1;
        if (ca == 0) return 0;
    }
}

pub fn thunkStdioCommonVsprintf(opts: u64, dst: ?[*]u8, cap: usize, fmt_c: ?[*:0]const u8, locale: ?*anyopaque, va: ?[*]const u64) callconv(win64_cc) c_int {
    return @intCast(ucrt_sys_thunks.thunkStdioCommonVsprintf(opts, dst, cap, fmt_c, locale, va));
}

pub fn thunkVsnprintf(dst: ?[*]u8, cap: usize, fmt_c: ?[*:0]const u8, va: ?[*]const u64) callconv(win64_cc) c_int {
    return @intCast(ucrt_sys_thunks.thunkStdioCommonVsprintf(0, dst, cap, fmt_c, null, va));
}

pub fn thunkVfprintf(stream: ?*anyopaque, fmt_c: ?[*:0]const u8, va: ?[*]const u64) callconv(win64_cc) c_int {
    return @intCast(ucrt_sys_thunks.thunkStdioCommonVfprintf(0, stream, fmt_c, null, va));
}

pub fn thunkCSpecificHandler(_: ?*anyopaque, _: usize, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 1; // ExceptionContinueSearch
}

pub fn thunkRtlCaptureContext(ctx: ?*seh.Context64) callconv(win64_cc) void {
    const c = ctx orelse return;
    c.* = .{};
    c.Rip = @returnAddress();
}

pub fn thunkRtlUnwindEx(_: usize, _: usize, _: ?*anyopaque, _: usize, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) void {}

pub fn thunkFormatMessageA(flags: u32, _: ?*const anyopaque, msg_id: u32, _: u32, buf_raw: ?*anyopaque, size: u32, _: ?*anyopaque) callconv(win64_cc) u32 {
    const b = buf_raw orelse return 0;
    var tmp: [64]u8 = undefined;
    const text = std.fmt.bufPrint(&tmp, "Win32 error {d}", .{msg_id}) catch "Win32 error";
    if ((flags & 0x0100) != 0) { // FORMAT_MESSAGE_ALLOCATE_BUFFER
        const p = malloc(text.len + 1) orelse return 0;
        const dst: [*]u8 = @ptrCast(p);
        @memcpy(dst[0..text.len], text);
        dst[text.len] = 0;
        const out_ptr: *?*anyopaque = @ptrCast(@alignCast(b));
        out_ptr.* = p;
        return @intCast(text.len);
    }
    if (size == 0) return 0;
    const dst: [*]u8 = @ptrCast(b);
    const n = @min(text.len, @as(usize, size) - 1);
    @memcpy(dst[0..n], text[0..n]);
    dst[n] = 0;
    return @intCast(n);
}

pub fn thunkFormatMessageW(flags: u32, _: ?*const anyopaque, msg_id: u32, _: u32, buf_raw: ?*anyopaque, size: u32, _: ?*anyopaque) callconv(win64_cc) u32 {
    const b = buf_raw orelse return 0;
    var tmp: [64]u8 = undefined;
    const text = std.fmt.bufPrint(&tmp, "Win32 error {d}", .{msg_id}) catch "Win32 error";
    if ((flags & 0x0100) != 0) {
        const p = malloc((text.len + 1) * 2) orelse return 0;
        const dst: [*]u16 = @ptrCast(@alignCast(p));
        for (text, 0..) |c, i| dst[i] = c;
        dst[text.len] = 0;
        const out_ptr: *?*anyopaque = @ptrCast(@alignCast(b));
        out_ptr.* = p;
        return @intCast(text.len);
    }
    if (size == 0) return 0;
    const dst: [*]u16 = @ptrCast(@alignCast(b));
    const n = @min(text.len, @as(usize, size) - 1);
    for (0..n) |i| dst[i] = text[i];
    dst[n] = 0;
    return @intCast(n);
}

pub fn thunkLocalAlloc(flags: u32, bytes: usize) callconv(win64_cc) ?*anyopaque {
    const sz = @max(bytes, 1);
    if ((flags & 0x40) != 0) return calloc(1, sz);
    return malloc(sz);
}
pub fn thunkLocalFree(p: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    if (p) |ptr| free(ptr);
    return null;
}

pub fn thunkMemchr(ptr: ?[*]const u8, val: c_int, n: usize) callconv(win64_cc) ?[*]const u8 {
    const p = ptr orelse return null;
    const b: u8 = @truncate(@as(u32, @bitCast(val)));
    for (0..n) |i| {
        if (p[i] == b) return p + i;
    }
    return null;
}

pub fn thunkStrchr(s: ?[*:0]const u8, val: c_int) callconv(win64_cc) ?[*:0]const u8 {
    const p = s orelse return null;
    const b: u8 = @truncate(@as(u32, @bitCast(val)));
    var i: usize = 0;
    while (true) : (i += 1) {
        if (p[i] == b) return p + i;
        if (p[i] == 0) return null;
    }
}

pub fn thunkStrrchr(s: ?[*:0]const u8, val: c_int) callconv(win64_cc) ?[*:0]const u8 {
    const p = s orelse return null;
    const b: u8 = @truncate(@as(u32, @bitCast(val)));
    var last: ?[*:0]const u8 = null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (p[i] == b) last = p + i;
        if (p[i] == 0) return last;
    }
}

pub fn thunkStrstr(hay: ?[*:0]const u8, needle: ?[*:0]const u8) callconv(win64_cc) ?[*:0]const u8 {
    const h = std.mem.span(hay orelse return null);
    const n = std.mem.span(needle orelse return null);
    const idx = std.mem.indexOf(u8, h, n) orelse return null;
    return hay.? + idx;
}

pub fn thunkStrtol(s: ?[*:0]const u8, endp: ?*?[*]u8, base: c_int) callconv(win64_cc) i32 {
    return @truncate(strtol(s orelse return 0, endp, base));
}
pub fn thunkStrtoul(s: ?[*:0]const u8, endp: ?*?[*]u8, base: c_int) callconv(win64_cc) u32 {
    return @truncate(strtoul(s orelse return 0, endp, base));
}
pub fn thunkStrtoll(s: ?[*:0]const u8, endp: ?*?[*]u8, base: c_int) callconv(win64_cc) i64 {
    return @intCast(strtoll(s orelse return 0, endp, base));
}
pub fn thunkStrtoull(s: ?[*:0]const u8, endp: ?*?[*]u8, base: c_int) callconv(win64_cc) u64 {
    return @intCast(strtoull(s orelse return 0, endp, base));
}
pub fn thunkStrtod(s: ?[*:0]const u8, endp: ?*?[*]u8) callconv(win64_cc) f64 {
    return strtod(s orelse return 0.0, endp);
}

pub fn thunkMbrtowc(pwc: ?*u16, s: ?[*]const u8, n: usize, _: ?*anyopaque) callconv(win64_cc) usize {
    const src = s orelse return 0;
    if (n == 0) return 0;
    if (pwc) |p| p.* = src[0];
    return if (src[0] == 0) 0 else 1;
}
pub fn thunkWcrtomb(s: ?[*]u8, wc: u16, _: ?*anyopaque) callconv(win64_cc) usize {
    const dst = s orelse return 1;
    dst[0] = if (wc < 128) @intCast(wc) else '?';
    return 1;
}

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    const is_winhttp = std.mem.startsWith(u8, func_name, "WinHttp");
    const is_crt = switch (func_name.len) {
        0 => false,
        else => std.mem.eql(u8, func_name, "_errno") or
            std.mem.eql(u8, func_name, "calloc") or
            std.mem.eql(u8, func_name, "realloc") or
            std.mem.eql(u8, func_name, "puts") or
            std.mem.eql(u8, func_name, "putchar") or
            std.mem.eql(u8, func_name, "strerror") or
            std.mem.eql(u8, func_name, "time") or
            std.mem.eql(u8, func_name, "clock") or
            std.mem.eql(u8, func_name, "setlocale") or
            std.mem.eql(u8, func_name, "signal") or
            std.mem.eql(u8, func_name, "_lock") or
            std.mem.eql(u8, func_name, "_unlock") or
            std.mem.eql(u8, func_name, "_write") or
            std.mem.eql(u8, func_name, "_read") or
            std.mem.eql(u8, func_name, "_close") or
            std.mem.eql(u8, func_name, "_lseeki64") or
            std.mem.eql(u8, func_name, "___lc_codepage_func") or
            std.mem.eql(u8, func_name, "__iob_func") or
            std.mem.eql(u8, func_name, "memchr") or
            std.mem.eql(u8, func_name, "strcpy") or
            std.mem.eql(u8, func_name, "strncpy") or
            std.mem.eql(u8, func_name, "strtol") or
            std.mem.eql(u8, func_name, "strtoul") or
            std.mem.eql(u8, func_name, "mbrtowc") or
            std.mem.eql(u8, func_name, "wcrtomb") or
            std.mem.eql(u8, func_name, "vsnprintf") or
            std.mem.eql(u8, func_name, "_vsnprintf") or
            std.mem.eql(u8, func_name, "vfprintf") or
            std.mem.eql(u8, func_name, "__C_specific_handler"),
    };

    switch (domain) {
        .winsock_net => return if (is_winhttp) resolveDeepWin32Thunk(func_name) else null,
        .crt => return if (is_crt) resolveDeepWin32Thunk(func_name) else null,
        .ntdll => {
            if (std.mem.startsWith(u8, func_name, "Rtl") or
                std.mem.eql(u8, func_name, "EncodePointer") or
                std.mem.eql(u8, func_name, "DecodePointer") or
                std.mem.eql(u8, func_name, "__C_specific_handler") or
                std.mem.eql(u8, func_name, "_vsnprintf") or
                std.mem.eql(u8, func_name, "vsnprintf") or
                std.mem.eql(u8, func_name, "memchr") or
                std.mem.eql(u8, func_name, "strcpy") or
                std.mem.eql(u8, func_name, "strncpy") or
                std.mem.eql(u8, func_name, "strtol") or
                std.mem.eql(u8, func_name, "strtoul"))
            {
                return resolveDeepWin32Thunk(func_name);
            }
            return null;
        },
        .kernel_advapi_sys => {
            if (is_winhttp or (is_crt and !std.mem.eql(u8, func_name, "__C_specific_handler"))) return null;
            return resolveDeepWin32Thunk(func_name);
        },
        else => return null,
    }
}

pub fn resolveDeepWin32Thunk(func_name: []const u8) ?usize {
    const map = .{
        // Futex-backed Win32 Sync Primitives
        .{ "InitializeSRWLock", @intFromPtr(&thunkInitializeSRWLock) },
        .{ "AcquireSRWLockExclusive", @intFromPtr(&thunkAcquireSRWLockExclusive) },
        .{ "ReleaseSRWLockExclusive", @intFromPtr(&thunkReleaseSRWLockExclusive) },
        .{ "TryAcquireSRWLockExclusive", @intFromPtr(&thunkTryAcquireSRWLockExclusive) },
        .{ "AcquireSRWLockShared", @intFromPtr(&thunkAcquireSRWLockShared) },
        .{ "ReleaseSRWLockShared", @intFromPtr(&thunkReleaseSRWLockShared) },
        .{ "TryAcquireSRWLockShared", @intFromPtr(&thunkTryAcquireSRWLockShared) },
        .{ "InitializeCriticalSection", @intFromPtr(&thunkInitializeCriticalSection) },
        .{ "InitializeCriticalSectionAndSpinCount", @intFromPtr(&thunkInitializeCriticalSectionAndSpinCount) },
        .{ "InitializeCriticalSectionEx", @intFromPtr(&thunkInitializeCriticalSectionEx) },
        .{ "EnterCriticalSection", @intFromPtr(&thunkEnterCriticalSection) },
        .{ "TryEnterCriticalSection", @intFromPtr(&thunkTryEnterCriticalSection) },
        .{ "LeaveCriticalSection", @intFromPtr(&thunkLeaveCriticalSection) },
        .{ "DeleteCriticalSection", @intFromPtr(&thunkDeleteCriticalSection) },
        .{ "RtlInitializeCriticalSection", @intFromPtr(&thunkRtlInitializeCriticalSection) },
        .{ "RtlInitializeCriticalSectionAndSpinCount", @intFromPtr(&thunkRtlInitializeCriticalSectionAndSpinCount) },
        .{ "RtlInitializeCriticalSectionEx", @intFromPtr(&thunkRtlInitializeCriticalSectionEx) },
        .{ "RtlEnterCriticalSection", @intFromPtr(&thunkRtlEnterCriticalSection) },
        .{ "RtlTryEnterCriticalSection", @intFromPtr(&thunkTryEnterCriticalSection) },
        .{ "RtlLeaveCriticalSection", @intFromPtr(&thunkRtlLeaveCriticalSection) },
        .{ "RtlDeleteCriticalSection", @intFromPtr(&thunkRtlDeleteCriticalSection) },
        .{ "InitializeConditionVariable", @intFromPtr(&thunkInitializeConditionVariable) },
        .{ "SleepConditionVariableCS", @intFromPtr(&thunkSleepConditionVariableCS) },
        .{ "SleepConditionVariableSRW", @intFromPtr(&thunkSleepConditionVariableSRW) },
        .{ "WakeConditionVariable", @intFromPtr(&thunkWakeConditionVariable) },
        .{ "WakeAllConditionVariable", @intFromPtr(&thunkWakeAllConditionVariable) },
        .{ "InitOnceExecuteOnce", @intFromPtr(&thunkInitOnceExecuteOnce) },
        .{ "InitOnceBeginInitialize", @intFromPtr(&thunkInitOnceBeginInitialize) },
        .{ "InitOnceComplete", @intFromPtr(&thunkInitOnceComplete) },
        .{ "WaitOnAddress", @intFromPtr(&thunkWaitOnAddress) },
        .{ "WakeByAddressSingle", @intFromPtr(&thunkWakeByAddressSingle) },
        .{ "WakeByAddressAll", @intFromPtr(&thunkWakeByAddressAll) },
        .{ "SwitchToThread", @intFromPtr(&thunkSwitchToThread) },
        .{ "SetThreadPriority", @intFromPtr(&thunkSetThreadPriority) },
        .{ "GetThreadPriority", @intFromPtr(&thunkGetThreadPriority) },
        .{ "SetThreadDescription", @intFromPtr(&thunkSetThreadDescription) },
        .{ "GetCurrentProcess", @intFromPtr(&thunkGetCurrentProcess) },
        .{ "GetCurrentThread", @intFromPtr(&thunkGetCurrentThread) },
        .{ "DuplicateHandle", @intFromPtr(&thunkDuplicateHandle) },
        // Real Per-Thread TLS & FLS
        .{ "TlsAlloc", @intFromPtr(&thunkTlsAlloc) },
        .{ "TlsFree", @intFromPtr(&thunkTlsFree) },
        .{ "TlsGetValue", @intFromPtr(&thunkTlsGetValue) },
        .{ "TlsSetValue", @intFromPtr(&thunkTlsSetValue) },
        .{ "FlsAlloc", @intFromPtr(&thunkFlsAlloc) },
        .{ "FlsFree", @intFromPtr(&thunkFlsFree) },
        .{ "FlsGetValue", @intFromPtr(&thunkFlsGetValue) },
        .{ "FlsSetValue", @intFromPtr(&thunkFlsSetValue) },
        // Real OS-Backed Crypto (bcrypt.dll) & HTTP/TLS (winhttp.dll)
        .{ "BCryptGenRandom", @intFromPtr(&thunkBCryptGenRandom) },
        .{ "BCryptOpenAlgorithmProvider", @intFromPtr(&thunkBCryptOpenAlgorithmProvider) },
        .{ "BCryptCloseAlgorithmProvider", @intFromPtr(&thunkBCryptCloseAlgorithmProvider) },
        .{ "BCryptGetProperty", @intFromPtr(&thunkBCryptGetProperty) },
        .{ "BCryptCreateHash", @intFromPtr(&thunkBCryptCreateHash) },
        .{ "BCryptHashData", @intFromPtr(&thunkBCryptHashData) },
        .{ "BCryptFinishHash", @intFromPtr(&thunkBCryptFinishHash) },
        .{ "BCryptDestroyHash", @intFromPtr(&thunkBCryptDestroyHash) },
        .{ "WinHttpOpen", @intFromPtr(&thunkWinHttpOpen) },
        .{ "WinHttpConnect", @intFromPtr(&thunkWinHttpConnect) },
        .{ "WinHttpOpenRequest", @intFromPtr(&thunkWinHttpOpenRequest) },
        .{ "WinHttpSetOption", @intFromPtr(&thunkWinHttpSetOption) },
        .{ "WinHttpQueryOption", @intFromPtr(&thunkWinHttpQueryOption) },
        .{ "WinHttpSetTimeouts", @intFromPtr(&thunkWinHttpSetTimeouts) },
        .{ "WinHttpAddRequestHeaders", @intFromPtr(&thunkWinHttpAddRequestHeaders) },
        .{ "WinHttpSendRequest", @intFromPtr(&thunkWinHttpSendRequest) },
        .{ "WinHttpWriteData", @intFromPtr(&thunkWinHttpWriteData) },
        .{ "WinHttpReceiveResponse", @intFromPtr(&thunkWinHttpReceiveResponse) },
        .{ "WinHttpQueryDataAvailable", @intFromPtr(&thunkWinHttpQueryDataAvailable) },
        .{ "WinHttpReadData", @intFromPtr(&thunkWinHttpReadData) },
        .{ "WinHttpQueryHeaders", @intFromPtr(&thunkWinHttpQueryHeaders) },
        .{ "WinHttpCloseHandle", @intFromPtr(&thunkWinHttpCloseHandle) },
        // SystemInfo, Time, Unicode, Files, FileMapping
        .{ "GetSystemInfo", @intFromPtr(&thunkGetSystemInfo) },
        .{ "GetNativeSystemInfo", @intFromPtr(&thunkGetSystemInfo) },
        .{ "GlobalMemoryStatus", @intFromPtr(&thunkGlobalMemoryStatus) },
        .{ "GlobalMemoryStatusEx", @intFromPtr(&thunkGlobalMemoryStatusEx) },
        .{ "GetTickCount", @intFromPtr(&thunkGetTickCount) },
        .{ "GetTickCount64", @intFromPtr(&thunkGetTickCount64) },
        .{ "GetSystemTimeAsFileTime", @intFromPtr(&thunkGetSystemTimeAsFileTime) },
        .{ "GetSystemTimePreciseAsFileTime", @intFromPtr(&thunkGetSystemTimeAsFileTime) },
        .{ "IsProcessorFeaturePresent", @intFromPtr(&thunkIsProcessorFeaturePresent) },
        .{ "GetEnabledXStateFeatures", @intFromPtr(&thunkGetEnabledXStateFeatures) },
        .{ "EncodePointer", @intFromPtr(&thunkEncodePointer) },
        .{ "DecodePointer", @intFromPtr(&thunkEncodePointer) },
        .{ "OutputDebugStringA", @intFromPtr(&thunkOutputDebugStringA) },
        .{ "OutputDebugStringW", @intFromPtr(&thunkOutputDebugStringW) },
        .{ "MultiByteToWideChar", @intFromPtr(&thunkMultiByteToWideChar) },
        .{ "WideCharToMultiByte", @intFromPtr(&thunkWideCharToMultiByte) },
        .{ "GetFileSize", @intFromPtr(&thunkGetFileSize) },
        .{ "SetFilePointerEx", @intFromPtr(&thunkSetFilePointerEx) },
        .{ "FlushFileBuffers", @intFromPtr(&thunkFlushFileBuffers) },
        .{ "SetEndOfFile", @intFromPtr(&thunkSetEndOfFile) },
        .{ "GetFileAttributesW", @intFromPtr(&thunkGetFileAttributesW) },
        .{ "GetFileType", @intFromPtr(&thunkGetFileType) },
        .{ "GetConsoleMode", @intFromPtr(&thunkGetConsoleMode) },
        .{ "SetConsoleMode", @intFromPtr(&thunkSetConsoleMode) },
        .{ "GetTempPathA", @intFromPtr(&thunkGetTempPathA) },
        .{ "GetTempPathW", @intFromPtr(&thunkGetTempPathW) },
        .{ "GetTempPath2W", @intFromPtr(&thunkGetTempPathW) },
        .{ "GetModuleFileNameA", @intFromPtr(&thunkGetModuleFileNameA) },
        .{ "CreateFileMappingW", @intFromPtr(&thunkCreateFileMappingW) },
        .{ "CreateFileMappingA", @intFromPtr(&thunkCreateFileMappingW) },
        .{ "MapViewOfFile", @intFromPtr(&thunkMapViewOfFile) },
        .{ "UnmapViewOfFile", @intFromPtr(&thunkUnmapViewOfFile) },
        .{ "GetACP", @intFromPtr(&thunkGetACP) },
        .{ "IsValidCodePage", @intFromPtr(&thunkIsValidCodePage) },
        .{ "IsValidLocale", @intFromPtr(&thunkIsValidLocale) },
        // MinGW / UCRT C++ runtime
        .{ "_errno", @intFromPtr(&thunkErrnoPtr) },
        .{ "calloc", @intFromPtr(&thunkCrtCalloc) },
        .{ "realloc", @intFromPtr(&thunkCrtRealloc) },
        .{ "puts", @intFromPtr(&thunkCrtPuts) },
        .{ "putchar", @intFromPtr(&thunkCrtPutchar) },
        .{ "strerror", @intFromPtr(&thunkCrtStrerror) },
        .{ "time", @intFromPtr(&thunkCrtTime64) },
        .{ "clock", @intFromPtr(&thunkCrtClock) },
        .{ "setlocale", @intFromPtr(&thunkCrtSetLocale) },
        .{ "signal", @intFromPtr(&thunkCrtSignal) },
        .{ "_lock", @intFromPtr(&thunkCrtLock) },
        .{ "_unlock", @intFromPtr(&thunkCrtUnlock) },
        .{ "_write", @intFromPtr(&thunkCrtWrite) },
        .{ "_read", @intFromPtr(&thunkCrtRead) },
        .{ "_close", @intFromPtr(&thunkCrtClose) },
        .{ "_lseeki64", @intFromPtr(&thunkCrtLseek64) },
        .{ "___lc_codepage_func", @intFromPtr(&thunkCrtLcCodepage) },
        .{ "__iob_func", @intFromPtr(&crt_win32_thunks.thunkAcrtIobFunc) },
        .{ "memchr", @intFromPtr(&thunkMemchr) },
        .{ "strcpy", @intFromPtr(&thunkStrcpy) },
        .{ "strncpy", @intFromPtr(&thunkStrncpy) },
        .{ "strtol", @intFromPtr(&thunkStrtol) },
        .{ "strtoul", @intFromPtr(&thunkStrtoul) },
        .{ "mbrtowc", @intFromPtr(&thunkMbrtowc) },
        .{ "wcrtomb", @intFromPtr(&thunkWcrtomb) },
        .{ "FormatMessageA", @intFromPtr(&thunkFormatMessageA) },
        .{ "FormatMessageW", @intFromPtr(&thunkFormatMessageW) },
        .{ "LocalAlloc", @intFromPtr(&thunkLocalAlloc) },
        .{ "LocalFree", @intFromPtr(&thunkLocalFree) },
        .{ "vsnprintf", @intFromPtr(&thunkVsnprintf) },
        .{ "_vsnprintf", @intFromPtr(&thunkVsnprintf) },
        .{ "vfprintf", @intFromPtr(&thunkVfprintf) },
        .{ "__C_specific_handler", @intFromPtr(&thunkCSpecificHandler) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "win32_deep_thunks SRWLock, ConditionVariable, TLS, BCrypt SHA-256 + RNG, and UTF-8/UTF-16" {
    // 1. SRWLock exclusive + shared
    var srw: u64 = 0;
    thunkInitializeSRWLock(&srw);
    try std.testing.expectEqual(@as(u8, 1), thunkTryAcquireSRWLockExclusive(&srw));
    try std.testing.expectEqual(@as(u8, 0), thunkTryAcquireSRWLockShared(&srw));
    thunkReleaseSRWLockExclusive(&srw);
    try std.testing.expectEqual(@as(u8, 1), thunkTryAcquireSRWLockShared(&srw));
    try std.testing.expectEqual(@as(u8, 1), thunkTryAcquireSRWLockShared(&srw));
    thunkReleaseSRWLockShared(&srw);
    thunkReleaseSRWLockShared(&srw);

    // 2. Recursive CRITICAL_SECTION
    var cs: WinCriticalSection = undefined;
    thunkInitializeCriticalSection(&cs);
    thunkEnterCriticalSection(&cs);
    thunkEnterCriticalSection(&cs);
    try std.testing.expectEqual(@as(u32, 2), cs.recursion_count);
    thunkLeaveCriticalSection(&cs);
    thunkLeaveCriticalSection(&cs);
    try std.testing.expectEqual(@as(u32, 0), cs.recursion_count);

    // 3. Per-thread TLS
    const slot = thunkTlsAlloc();
    try std.testing.expect(slot != TLS_OUT_OF_INDEXES);
    var sentinel: u64 = 0x564F444B;
    try std.testing.expectEqual(@as(i32, 1), thunkTlsSetValue(slot, &sentinel));
    try std.testing.expectEqual(@as(?*anyopaque, &sentinel), thunkTlsGetValue(slot));
    try std.testing.expectEqual(@as(i32, 1), thunkTlsFree(slot));

    // 4. BCrypt RNG + SHA-256 ("vodka")
    var rnd: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), thunkBCryptGenRandom(0, &rnd, 16, 0));
    var alg: usize = 0;
    const sha_w = [_:0]u16{ 'S', 'H', 'A', '2', '5', '6' };
    try std.testing.expectEqual(@as(i32, 0), thunkBCryptOpenAlgorithmProvider(&alg, &sha_w, null, 0));
    var h: usize = 0;
    try std.testing.expectEqual(@as(i32, 0), thunkBCryptCreateHash(alg, &h, null, 0, null, 0, 0));
    try std.testing.expectEqual(@as(i32, 0), thunkBCryptHashData(h, "vodka", 5, 0));
    var digest: [32]u8 = undefined;
    try std.testing.expectEqual(@as(i32, 0), thunkBCryptFinishHash(h, &digest, 32, 0));
    _ = thunkBCryptDestroyHash(h);
    var expected: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("vodka", &expected, .{});
    try std.testing.expectEqualSlices(u8, &expected, &digest);

    // 5. UTF-8 <-> UTF-16LE roundtrip
    var wbuf: [32]u16 = undefined;
    const wn = thunkMultiByteToWideChar(65001, 0, "Vodka!", -1, &wbuf, 32);
    try std.testing.expectEqual(@as(i32, 7), wn);
    var abuf: [32]u8 = undefined;
    const an = thunkWideCharToMultiByte(65001, 0, &wbuf, -1, &abuf, 32, null, null);
    try std.testing.expectEqual(@as(i32, 7), an);
    try std.testing.expectEqualStrings("Vodka!", abuf[0..6]);
}
