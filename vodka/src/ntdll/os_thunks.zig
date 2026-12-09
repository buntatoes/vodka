// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka Win32 OS boundary thunks (File I/O, Heap, Virtual Memory, Multi-Threading
// with per-thread TEB64 + ARCH_SET_GS, and /dev/ntsync-accelerated synchronization waits).

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const virtual = @import("virtual.zig");
const teb = @import("teb.zig");
const proc_thunks = @import("proc_thunks.zig");
const seh = @import("seh.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

// INVALID_HANDLE_VALUE is -1 instead of NULL because whoever designed Win32 in 1993 woke up, drank six espressos, and chose pure psychological warfare.
pub const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
pub const STD_INPUT_HANDLE: u32 = 0xFFFFFFF6;
pub const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
pub const STD_ERROR_HANDLE: u32 = 0xFFFFFFF4;

pub const GENERIC_READ: u32 = 0x80000000;
pub const GENERIC_WRITE: u32 = 0x40000000;
pub const CREATE_NEW: u32 = 1;
pub const CREATE_ALWAYS: u32 = 2;
pub const OPEN_EXISTING: u32 = 3;
pub const OPEN_ALWAYS: u32 = 4;
pub const TRUNCATE_EXISTING: u32 = 5;

pub const WAIT_OBJECT_0: u32 = 0x00000000;
pub const WAIT_TIMEOUT: u32 = 0x00000102;
pub const WAIT_FAILED: u32 = 0xFFFFFFFF;
pub const INFINITE: u32 = 0xFFFFFFFF;

pub const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
pub const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;
pub const INVALID_FILE_ATTRIBUTES: u32 = 0xFFFFFFFF;

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_RDWR: c_int = 2;
const O_CREAT: c_int = POSIX_O_CREAT;
const O_EXCL: c_int = POSIX_O_EXCL;
const O_TRUNC: c_int = POSIX_O_TRUNC;
const O_CLOEXEC: c_int = POSIX_O_CLOEXEC;

const S_IFMT: u32 = 0o170000;
const S_IFDIR: u32 = 0o040000;
const AT_FDCWD: c_int = -100;
const STATX_BASIC_STATS: u32 = 0x07ff;

const StatxTimestamp = extern struct { tv_sec: i64, tv_nsec: u32, __reserved: i32 };
const Statx = extern struct {
    stx_mask: u32,
    stx_blksize: u32,
    stx_attributes: u64,
    stx_nlink: u32,
    stx_uid: u32,
    stx_gid: u32,
    stx_mode: u16,
    __spare0: [1]u16,
    stx_ino: u64,
    stx_size: u64,
    stx_blocks: u64,
    stx_attributes_mask: u64,
    stx_atime: StatxTimestamp,
    stx_btime: StatxTimestamp,
    stx_ctime: StatxTimestamp,
    stx_mtime: StatxTimestamp,
    stx_rdev_major: u32,
    stx_rdev_minor: u32,
    stx_dev_major: u32,
    stx_dev_minor: u32,
    stx_mnt_id: u64,
    stx_dio_mem_align: u32,
    stx_dio_offset_align: u32,
    __spare3: [12]u64,
};

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };
const PthreadT = usize;
const PthreadStartFn = *const fn (?*anyopaque) callconv(.c) ?*anyopaque;

extern "c" fn open(p: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn pread(fd: c_int, buf: [*]u8, count: usize, offset: i64) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn pwrite(fd: c_int, buf: [*]const u8, count: usize, offset: i64) isize;
extern "c" fn lseek(fd: c_int, offset: i64, whence: c_int) i64;
extern "c" fn unlink(p: [*:0]const u8) c_int;
extern "c" fn mkdir(p: [*:0]const u8, mode: u32) c_int;
inline fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: anytype) c_int {
    return posixStatx(dirfd, pathname, flags, mask, @ptrCast(buf));
}
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn sched_yield() c_int;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn getpid() c_int;
extern "c" fn pthread_create(thread: *PthreadT, attr: ?*const anyopaque, start_routine: PthreadStartFn, arg: ?*anyopaque) c_int;
extern "c" fn pthread_detach(thread: PthreadT) c_int;
extern "c" fn pthread_exit(retval: ?*anyopaque) noreturn;
extern "c" fn pthread_self() PthreadT;
extern "c" fn pthread_kill(thread: PthreadT, sig: c_int) c_int;
const host_pthread = struct {
    extern "c" fn pthread_getattr_np(thread: PthreadT, attr: *anyopaque) c_int;
    extern "c" fn pthread_attr_init(attr: *anyopaque) c_int;
    extern "c" fn pthread_attr_destroy(attr: *anyopaque) c_int;
    extern "c" fn pthread_attr_get_np(thread: PthreadT, attr: *anyopaque) c_int;
};
fn queryCurrentThreadStack(saddr: *?*anyopaque, ssize: *usize) bool {
    var attr_buf: [128]u8 align(16) = @splat(0);
    if (builtin.os.tag == .linux) {
        if (host_pthread.pthread_getattr_np(pthread_self(), &attr_buf) == 0) {
            return pthread_attr_getstack(&attr_buf, saddr, ssize) == 0 and saddr.* != null and ssize.* > 0;
        }
        return false;
    }
    if (builtin.os.tag == .freebsd) {
        if (host_pthread.pthread_attr_init(&attr_buf) != 0) return false;
        defer _ = host_pthread.pthread_attr_destroy(&attr_buf);
        if (host_pthread.pthread_attr_get_np(pthread_self(), &attr_buf) == 0) {
            return pthread_attr_getstack(&attr_buf, saddr, ssize) == 0 and saddr.* != null and ssize.* > 0;
        }
        return false;
    }
    return false;
}

const SIG_SUSPEND: c_int = if (is_freebsd) 68 else 37; // SIGRTMIN + 3 (avoids runtime signal threads)
const SA_SIGINFO_SUSPEND: c_int = if (is_freebsd) 64 else 4;
const SA_RESTART_SUSPEND: c_int = if (is_freebsd) 2 else 0x10000000;

const SuspendSigSet = if (is_freebsd)
    extern struct { val: [4]u32 = @splat(0) }
else
    extern struct { val: [16]u64 = @splat(0) };

const SuspendSigAction = if (is_freebsd) extern struct {
    sa_sigaction: ?*const fn (c_int, ?*anyopaque, ?*anyopaque) callconv(.c) void = null,
    sa_flags: c_int = 0,
    sa_mask: SuspendSigSet = .{},
} else extern struct {
    sa_sigaction: ?*const fn (c_int, ?*anyopaque, ?*anyopaque) callconv(.c) void = null,
    sa_mask: SuspendSigSet = .{},
    sa_flags: c_int = 0,
    sa_restorer: ?*const fn () callconv(.c) void = null,
};

const SuspendUContext64 = extern struct {
    uc_flags: u64,
    uc_link: ?*anyopaque,
    ss_sp: ?*anyopaque,
    ss_flags: c_int,
    _pad0: c_int,
    ss_size: usize,
    gregs: [23]i64,
};
extern "c" fn sigaction(signum: c_int, act: ?*const SuspendSigAction, oldact: ?*SuspendSigAction) c_int;
extern "c" fn pthread_attr_getstack(attr: *const anyopaque, stackaddr: *?*anyopaque, stacksize: *usize) c_int;
extern "c" fn pthread_attr_getguardsize(attr: *const anyopaque, guardsize: *usize) c_int;
extern "c" fn pthread_attr_destroy(attr: *anyopaque) c_int;
extern "c" fn mprotect(addr: *anyopaque, len: usize, prot: c_int) c_int;
extern "c" fn malloc(size: usize) ?*anyopaque;
extern "c" fn calloc(nmemb: usize, size: usize) ?*anyopaque;
extern "c" fn realloc(ptr: ?*anyopaque, size: usize) ?*anyopaque;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn _exit(status: c_int) noreturn;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn setenv(name: [*:0]const u8, val: [*:0]const u8, overwrite: c_int) c_int;
extern "c" fn unsetenv(name: [*:0]const u8) c_int;
extern "c" fn getcwd(buf: [*]u8, size: usize) ?[*:0]u8;
extern "c" fn chdir(path: [*:0]const u8) c_int;
extern "c" fn gethostname(name: [*]u8, len: usize) c_int;

// Minimal spin/atomic lock (safe without libc pthread_mutex_t size assumptions)
const SpinLock = struct {
    locked: std.atomic.Value(u8) = std.atomic.Value(u8).init(0),
    fn lock(self: *SpinLock) void {
        while (self.locked.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }
    fn unlock(self: *SpinLock) void {
        self.locked.store(0, .release);
    }
};

const EventObj = struct {
    manual_reset: bool,
    signaled: std.atomic.Value(u32),
    waiters: std.atomic.Value(u32),
};

const ThreadObj = struct {
    done: std.atomic.Value(u32),
    exit_code: std.atomic.Value(u32),
    stack_top: std.atomic.Value(usize),
    ref_count: std.atomic.Value(u32),
    pt: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
    suspend_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    suspend_ack: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    resume_go: std.atomic.Value(u32) = std.atomic.Value(u32).init(1),
    has_saved_ctx: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    saved_ctx: seh.Context64 = .{},
    start_addr: usize,
    param: u64,
    tid: u32,
};

var g_suspend_sig_installed = std.atomic.Value(u32).init(0);

fn suspendSignalHandler(_: c_int, _: ?*anyopaque, uctx_raw: ?*anyopaque) callconv(.c) void {
    if ((builtin.os.tag != .linux and builtin.os.tag != .freebsd) or builtin.cpu.arch != .x86_64) return;
    const th = tl_current_thread orelse return;
    if (uctx_raw) |raw_u| {
        if (builtin.os.tag == .freebsd) {
            const base: [*]const u8 = @ptrCast(raw_u);
            const readU64 = struct {
                inline fn at(b: [*]const u8, off: usize) u64 {
                    return std.mem.readInt(u64, b[off..][0..8], .little);
                }
            }.at;
            th.saved_ctx.Rdi = readU64(base, 16 + 8);
            th.saved_ctx.Rsi = readU64(base, 16 + 16);
            th.saved_ctx.Rdx = readU64(base, 16 + 24);
            th.saved_ctx.Rcx = readU64(base, 16 + 32);
            th.saved_ctx.R8 = readU64(base, 16 + 40);
            th.saved_ctx.R9 = readU64(base, 16 + 48);
            th.saved_ctx.Rax = readU64(base, 16 + 56);
            th.saved_ctx.Rbx = readU64(base, 16 + 64);
            th.saved_ctx.Rbp = readU64(base, 16 + 72);
            th.saved_ctx.R10 = readU64(base, 16 + 80);
            th.saved_ctx.R11 = readU64(base, 16 + 88);
            th.saved_ctx.R12 = readU64(base, 16 + 96);
            th.saved_ctx.R13 = readU64(base, 16 + 104);
            th.saved_ctx.R14 = readU64(base, 16 + 112);
            th.saved_ctx.R15 = readU64(base, 16 + 120);
            th.saved_ctx.Rip = readU64(base, 16 + 160);
            th.saved_ctx.EFlags = @truncate(readU64(base, 16 + 176));
            th.saved_ctx.Rsp = readU64(base, 16 + 184);
        } else {
            const uc: *const SuspendUContext64 = @ptrCast(@alignCast(raw_u));
            th.saved_ctx.R8 = @bitCast(uc.gregs[0]);
            th.saved_ctx.R9 = @bitCast(uc.gregs[1]);
            th.saved_ctx.R10 = @bitCast(uc.gregs[2]);
            th.saved_ctx.R11 = @bitCast(uc.gregs[3]);
            th.saved_ctx.R12 = @bitCast(uc.gregs[4]);
            th.saved_ctx.R13 = @bitCast(uc.gregs[5]);
            th.saved_ctx.R14 = @bitCast(uc.gregs[6]);
            th.saved_ctx.R15 = @bitCast(uc.gregs[7]);
            th.saved_ctx.Rdi = @bitCast(uc.gregs[8]);
            th.saved_ctx.Rsi = @bitCast(uc.gregs[9]);
            th.saved_ctx.Rbp = @bitCast(uc.gregs[10]);
            th.saved_ctx.Rbx = @bitCast(uc.gregs[11]);
            th.saved_ctx.Rdx = @bitCast(uc.gregs[12]);
            th.saved_ctx.Rax = @bitCast(uc.gregs[13]);
            th.saved_ctx.Rcx = @bitCast(uc.gregs[14]);
            th.saved_ctx.Rsp = @bitCast(uc.gregs[15]);
            th.saved_ctx.Rip = @bitCast(uc.gregs[16]);
            th.saved_ctx.EFlags = @truncate(@as(u64, @bitCast(uc.gregs[17])));
        }
        th.has_saved_ctx.store(1, .release);
    }
    th.suspend_ack.store(1, .seq_cst);
    futexWakeU32(&th.suspend_ack.raw, std.math.maxInt(i32));
    while (th.resume_go.load(.acquire) == 0) {
        futexWaitU32(&th.resume_go.raw, 0, null);
    }
}

fn ensureSuspendSignalInstalled() void {
    if ((builtin.os.tag != .linux and builtin.os.tag != .freebsd) or builtin.cpu.arch != .x86_64) return;
    if (g_suspend_sig_installed.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
        const sa = SuspendSigAction{
            .sa_sigaction = &suspendSignalHandler,
            .sa_flags = SA_SIGINFO_SUSPEND | SA_RESTART_SUSPEND,
        };
        _ = sigaction(SIG_SUSPEND, &sa, null);
    }
}

fn getThreadObjRetained(h: usize) ?*ThreadObj {
    if (h == std.math.maxInt(usize) - 1) {
        const cur = ensureCurrentThreadObj() orelse return null;
        _ = cur.ref_count.fetchAdd(1, .acq_rel);
        return cur;
    }
    if (h < HANDLE_BASE or ((h - HANDLE_BASE) & 3) != 0) return null;
    const idx = (h - HANDLE_BASE) >> 2;
    const chunk_idx = idx >> HANDLE_CHUNK_SHIFT;
    g_handle_lock.lock();
    defer g_handle_lock.unlock();
    if (chunk_idx >= g_handle_chunk_count) return null;
    const chunk = g_handle_chunks[chunk_idx] orelse return null;
    const slot = chunk[idx & HANDLE_CHUNK_MASK];
    if (slot == .thread) {
        _ = slot.thread.ref_count.fetchAdd(1, .acq_rel);
        return slot.thread;
    }
    return null;
}

pub fn suspendThread(h: usize) u32 {
    const th = getThreadObjRetained(h) orelse return std.math.maxInt(u32);
    defer releaseThreadObj(th);
    if (th.done.load(.acquire) != 0) return 0;
    if (th == tl_current_thread) {
        const prev = th.suspend_count.fetchAdd(1, .seq_cst);
        if (prev == 0) {
            th.resume_go.store(0, .seq_cst);
            if (th.suspend_count.load(.seq_cst) == 0) {
                th.resume_go.store(1, .seq_cst);
                return 0;
            }
        }
        var local_anchor: usize = 0;
        th.saved_ctx = .{};
        th.saved_ctx.Rsp = @intFromPtr(&local_anchor);
        th.saved_ctx.Rip = @returnAddress();
        th.has_saved_ctx.store(1, .release);
        while (th.suspend_count.load(.acquire) > 0 and th.done.load(.acquire) == 0) {
            futexWaitU32(&th.resume_go.raw, 0, 50);
        }
        return prev;
    }

    ensureSuspendSignalInstalled();
    const prev = th.suspend_count.fetchAdd(1, .acq_rel);
    if (prev == 0 and (builtin.os.tag == .linux or builtin.os.tag == .freebsd) and builtin.cpu.arch == .x86_64) {
        // Wait briefly if the thread has not yet stored its pthread handle.
        var spins: u32 = 0;
        while (th.pt.load(.acquire) == 0 and th.done.load(.acquire) == 0 and spins < 200) : (spins += 1) {
            _ = sched_yield();
        }
        const target_pt = th.pt.load(.acquire);
        if (target_pt != 0 and th.done.load(.acquire) == 0) {
            th.suspend_ack.store(0, .release);
            th.has_saved_ctx.store(0, .release);
            th.resume_go.store(0, .seq_cst);
            if (pthread_kill(target_pt, SIG_SUSPEND) == 0) {
                var waits: u32 = 0;
                while (th.suspend_ack.load(.acquire) == 0 and th.done.load(.acquire) == 0 and waits < 40) : (waits += 1) {
                    futexWaitU32(&th.suspend_ack.raw, 0, 10);
                }
            } else {
                th.resume_go.store(1, .release);
            }
        }
    }
    return prev;
}

pub fn resumeThread(h: usize) u32 {
    const th = getThreadObjRetained(h) orelse return std.math.maxInt(u32);
    defer releaseThreadObj(th);
    var cur = th.suspend_count.load(.acquire);
    while (cur > 0) {
        if (th.suspend_count.cmpxchgWeak(cur, cur - 1, .acq_rel, .acquire)) |actual| {
            cur = actual;
            continue;
        }
        if (cur == 1) {
            th.has_saved_ctx.store(0, .release);
            th.resume_go.store(1, .seq_cst);
            futexWakeU32(&th.resume_go.raw, std.math.maxInt(i32));
        }
        return cur;
    }
    return 0;
}

pub fn getThreadContext(h: usize, out: *seh.Context64) bool {
    const th = getThreadObjRetained(h) orelse return false;
    defer releaseThreadObj(th);
    if (th.has_saved_ctx.load(.acquire) == 0) return false;
    const flags = out.ContextFlags;
    out.* = th.saved_ctx;
    out.ContextFlags = flags;
    return true;
}

var g_thread_reg_lock = SpinLock{};
var g_thread_reg: std.ArrayListUnmanaged(*ThreadObj) = .empty;

fn registerThreadObj(th: *ThreadObj) void {
    g_thread_reg_lock.lock();
    defer g_thread_reg_lock.unlock();
    g_thread_reg.append(std.heap.c_allocator, th) catch {};
}

fn unregisterThreadObj(th: *ThreadObj) void {
    g_thread_reg_lock.lock();
    defer g_thread_reg_lock.unlock();
    for (g_thread_reg.items, 0..) |entry, i| {
        if (entry == th) {
            _ = g_thread_reg.swapRemove(i);
            break;
        }
    }
}

pub fn openThreadByTid(tid: u32) ?usize {
    if (tid == 0) return null;
    if (tid == thunkGetCurrentThreadId()) {
        _ = ensureCurrentThreadObj();
    }
    var found: ?*ThreadObj = null;
    g_thread_reg_lock.lock();
    for (g_thread_reg.items) |entry| {
        if (entry.tid == tid) {
            var cur = entry.ref_count.load(.acquire);
            while (cur > 0) {
                if (entry.ref_count.cmpxchgWeak(cur, cur + 1, .acq_rel, .acquire)) |actual| {
                    cur = actual;
                } else {
                    found = entry;
                    break;
                }
            }
            break;
        }
    }
    g_thread_reg_lock.unlock();
    const th = found orelse return null;
    const h = allocSlot(.{ .thread = th });
    if (h == INVALID_HANDLE_VALUE) {
        releaseThreadObj(th);
        return null;
    }
    return h;
}

pub fn getThreadExitCode(h: usize) ?u32 {
    const th = getThreadObjRetained(h) orelse return null;
    defer releaseThreadObj(th);
    if (th.done.load(.acquire) == 0) return 259; // STILL_ACTIVE
    return th.exit_code.load(.acquire);
}

fn releaseThreadObj(th: *ThreadObj) void {
    if (th.ref_count.fetchSub(1, .acq_rel) == 1) {
        unregisterThreadObj(th);
        std.heap.c_allocator.destroy(th);
    }
}

const SemaphoreObj = struct {
    count: std.atomic.Value(i32),
    waiters: std.atomic.Value(u32),
    max_count: i32,
};

const MutexObj = struct {
    owner_tid: std.atomic.Value(u32),
    recursion_count: u32,
    waiters: std.atomic.Value(u32),
    ref_count: std.atomic.Value(u32),
    named_slot: i32 = -1,
};

const NamedMutexSlot = struct {
    mtx: ?*MutexObj = null,
    name: [256]u8 = @splat(0),
    name_len: usize = 0,
};

var g_named_mutex_lock = SpinLock{};
var g_named_mutexes: [256]NamedMutexSlot = @splat(.{});

fn closeMutexObj(mtx: *MutexObj) void {
    if (mtx.named_slot >= 0) {
        g_named_mutex_lock.lock();
        if (mtx.ref_count.fetchSub(1, .acq_rel) == 1) {
            const idx: usize = @intCast(mtx.named_slot);
            if (idx < g_named_mutexes.len and g_named_mutexes[idx].mtx == mtx) {
                g_named_mutexes[idx] = .{};
            }
            g_named_mutex_lock.unlock();
            std.heap.c_allocator.destroy(mtx);
            return;
        }
        g_named_mutex_lock.unlock();
        return;
    }
    if (mtx.ref_count.fetchSub(1, .acq_rel) == 1) {
        std.heap.c_allocator.destroy(mtx);
    }
}

var g_wait_multi_waiters = std.atomic.Value(u32).init(0);
var g_wait_multi_epoch = std.atomic.Value(u32).init(0);

pub inline fn notifyMultiWaiters() void {
    if (g_wait_multi_waiters.load(.acquire) != 0) {
        _ = g_wait_multi_epoch.fetchAdd(1, .release);
        futexWakeU32(&g_wait_multi_epoch.raw, std.math.maxInt(i32));
    }
}

pub fn beginMultiWait() void {
    _ = g_wait_multi_waiters.fetchAdd(1, .acq_rel);
}

pub fn endMultiWait() void {
    _ = g_wait_multi_waiters.fetchSub(1, .release);
}

pub fn loadMultiWaitEpoch() u32 {
    return g_wait_multi_epoch.load(.acquire);
}

pub fn waitMultiEpoch(expected: u32, timeout_ms: ?u32) void {
    futexWaitU32(&g_wait_multi_epoch.raw, expected, timeout_ms);
}

const FREE_NONE: u32 = std.math.maxInt(u32);

const HandleSlot = union(enum) {
    empty: u32,
    file: c_int,
    event: *EventObj,
    semaphore: *SemaphoreObj,
    mutex: *MutexObj,
    thread: *ThreadObj,
};

// 262,144 kernel handles because modern game engines hoard event objects like a doomsday prepper hoarding expired canned beans.
const HANDLE_CHUNK_SHIFT: u5 = 12;
const HANDLE_CHUNK_SIZE: usize = @as(usize, 1) << HANDLE_CHUNK_SHIFT; // 4096 slots/chunk
const HANDLE_CHUNK_MASK: usize = HANDLE_CHUNK_SIZE - 1;
const HANDLE_MAX_CHUNKS: usize = 64; // 262,144 concurrent kernel handles
pub const MAX_HANDLES: usize = HANDLE_MAX_CHUNKS * HANDLE_CHUNK_SIZE;
const HANDLE_BASE: usize = 0x1000_0000;

const HandleChunk = [HANDLE_CHUNK_SIZE]HandleSlot;

var g_lock = SpinLock{};
var g_handle_lock = SpinLock{};
var g_handle_chunks: [HANDLE_MAX_CHUNKS]?*HandleChunk = @splat(null);
var g_handle_chunk_count: usize = 0;
var g_handle_free_head: u32 = FREE_NONE;
var g_vm: ?virtual.VirtualMemory = null;
pub var g_vm_epoch = std.atomic.Value(u32).init(1);
var g_next_tid = std.atomic.Value(u32).init(1000);
threadlocal var tls_last_error: u32 = 0;

fn getVm() *virtual.VirtualMemory {
    if (g_vm == null) g_vm = virtual.VirtualMemory.init(std.heap.c_allocator);
    return &g_vm.?;
}

fn growHandleTableLocked() bool {
    if (g_handle_chunk_count >= HANDLE_MAX_CHUNKS) return false;
    const chunk = std.heap.c_allocator.create(HandleChunk) catch return false;
    const chunk_idx = g_handle_chunk_count;
    const base_idx: u32 = @intCast(chunk_idx << HANDLE_CHUNK_SHIFT);
    // Link slots in ascending handle order onto the O(1) freelist.
    var i: usize = HANDLE_CHUNK_SIZE;
    var next_free = g_handle_free_head;
    while (i > 0) {
        i -= 1;
        chunk[i] = .{ .empty = next_free };
        next_free = base_idx + @as(u32, @intCast(i));
    }
    g_handle_chunks[chunk_idx] = chunk;
    g_handle_chunk_count = chunk_idx + 1;
    g_handle_free_head = next_free;
    return true;
}

fn allocSlot(slot: HandleSlot) usize {
    g_handle_lock.lock();
    defer g_handle_lock.unlock();
    if (g_handle_free_head == FREE_NONE) {
        if (!growHandleTableLocked()) return INVALID_HANDLE_VALUE;
    }
    const idx: usize = g_handle_free_head;
    const chunk = g_handle_chunks[idx >> HANDLE_CHUNK_SHIFT].?;
    const entry = &chunk[idx & HANDLE_CHUNK_MASK];
    g_handle_free_head = entry.empty;
    entry.* = slot;
    return HANDLE_BASE + idx * 4;
}

fn getSlot(h: usize) ?HandleSlot {
    if (h < HANDLE_BASE or ((h - HANDLE_BASE) & 3) != 0) return null;
    const idx = (h - HANDLE_BASE) >> 2;
    const chunk_idx = idx >> HANDLE_CHUNK_SHIFT;
    g_handle_lock.lock();
    defer g_handle_lock.unlock();
    if (chunk_idx >= g_handle_chunk_count) return null;
    const chunk = g_handle_chunks[chunk_idx] orelse return null;
    const slot = chunk[idx & HANDLE_CHUNK_MASK];
    return if (slot == .empty) null else slot;
}

pub fn wrapPosixFd(fd: c_int) usize {
    return allocSlot(.{ .file = fd });
}

pub fn unwrapPosixFd(h: usize) ?c_int {
    if (h == 0x10 or h == 0x100) return 0;
    if (h == 0x11 or h == 0x101) return 1;
    if (h == 0x12 or h == 0x102) return 2;
    return switch (getSlot(h) orelse return null) {
        .file => |fd| fd,
        else => null,
    };
}

// ============================================================================
// Win64 OS Thunks (Files, Heap, Virtual Memory, Threads, Events, Waits)
// ============================================================================

pub fn thunkGetStdHandle(nStdHandle: u32) callconv(win64_cc) usize {
    return switch (nStdHandle) {
        STD_INPUT_HANDLE => 0x100,
        STD_OUTPUT_HANDLE => 0x101,
        STD_ERROR_HANDLE => 0x102,
        else => INVALID_HANDLE_VALUE,
    };
}

pub fn thunkGetLastError() callconv(win64_cc) u32 {
    return tls_last_error;
}

pub fn thunkSetLastError(err: u32) callconv(win64_cc) void {
    tls_last_error = err;
}

pub fn thunkGetVersion() callconv(win64_cc) u32 {
    return (19045 << 16) | 10;
}

pub fn thunkGetCurrentProcessId() callconv(win64_cc) u32 {
    return @intCast(getpid());
}

threadlocal var tls_win_tid: u32 = 0;
threadlocal var tl_current_thread: ?*ThreadObj = null;
threadlocal var tl_detach_notified: bool = false;

pub const ThreadLifecycleFn = *const fn () void;
var g_thread_attach_cb: ?ThreadLifecycleFn = null;
var g_thread_detach_cb: ?ThreadLifecycleFn = null;

pub fn setThreadLifecycleCallbacks(on_attach: ?ThreadLifecycleFn, on_detach: ?ThreadLifecycleFn) void {
    g_thread_attach_cb = on_attach;
    g_thread_detach_cb = on_detach;
}

pub const ThreadStackBounds = struct {
    guard_low: usize = 0,
    low: usize = 0,
    high: usize = 0,
};

const MAX_TRACKED_STACKS: usize = 512;
var g_stacks_lock = SpinLock{};
var g_tracked_stacks: [MAX_TRACKED_STACKS]ThreadStackBounds = @splat(.{});
threadlocal var tl_stack_low: usize = 0;

fn registerThreadStackBounds(bounds: ThreadStackBounds) void {
    if (bounds.high <= bounds.low) return;
    g_stacks_lock.lock();
    defer g_stacks_lock.unlock();
    var free_idx: ?usize = null;
    for (&g_tracked_stacks, 0..) |*slot, i| {
        if (slot.low == bounds.low and slot.high == bounds.high) {
            slot.* = bounds;
            return;
        }
        if (slot.high == 0 and free_idx == null) free_idx = i;
    }
    if (free_idx) |idx| g_tracked_stacks[idx] = bounds;
}

pub fn unregisterThreadStackBounds(low: usize) void {
    if (low == 0) return;
    g_stacks_lock.lock();
    defer g_stacks_lock.unlock();
    for (&g_tracked_stacks) |*slot| {
        if (slot.low == low) {
            slot.* = .{};
            return;
        }
    }
}

pub fn lookupThreadStackBounds(addr: usize) ?ThreadStackBounds {
    g_stacks_lock.lock();
    defer g_stacks_lock.unlock();
    for (g_tracked_stacks) |slot| {
        if (slot.high == 0) continue;
        if (addr >= slot.guard_low and addr < slot.high) return slot;
    }
    return null;
}

/// Splits Linux 6.13+ / glibc 2.41+ MADV_GUARD_INSTALL thread stack guard pages with an
/// explicit mprotect(PROT_NONE) so /proc/self/maps VMAs never merge across adjacent stacks,
/// and registers exact [guard_low, low, high) bounds for VirtualQuery clamping.
pub fn splitCurrentThreadGuardPage() ThreadStackBounds {
    var stack_anchor: usize = 0;
    const sp_approx = @intFromPtr(&stack_anchor);
    var stack_top = (sp_approx + 0xFFF) & ~@as(usize, 0xFFF);
    var stack_low = if (stack_top > 0x100000) stack_top - 0x100000 else 0x1000;
    var guard_low = stack_low;

    if (builtin.os.tag == .linux or builtin.os.tag == .freebsd) {
        var attr_buf: [128]u8 align(16) = @splat(0);
        const attr_ok = if (builtin.os.tag == .linux)
            host_pthread.pthread_getattr_np(pthread_self(), &attr_buf) == 0
        else
            (host_pthread.pthread_attr_init(&attr_buf) == 0 and host_pthread.pthread_attr_get_np(pthread_self(), &attr_buf) == 0);
        if (attr_ok) {
            defer if (builtin.os.tag == .freebsd) {
                _ = host_pthread.pthread_attr_destroy(&attr_buf);
            };
            var saddr: ?*anyopaque = null;
            var ssize: usize = 0;
            var gsize: usize = 0;
            if (pthread_attr_getstack(&attr_buf, &saddr, &ssize) == 0 and saddr != null and ssize > 0) {
                const sb = @intFromPtr(saddr.?);
                stack_low = sb;
                stack_top = sb + ssize;
                guard_low = sb;
                if (pthread_attr_getguardsize(&attr_buf, &gsize) == 0 and gsize > 0 and sb >= gsize) {
                    guard_low = sb - gsize;
                    _ = mprotect(@ptrFromInt(guard_low), gsize, 0); // PROT_NONE
                    _ = g_vm_epoch.fetchAdd(1, .release);
                }
            }
            if (builtin.os.tag == .linux) _ = pthread_attr_destroy(&attr_buf);
        }
    }

    const bounds = ThreadStackBounds{ .guard_low = guard_low, .low = stack_low, .high = stack_top };
    tl_stack_low = stack_low;
    registerThreadStackBounds(bounds);
    return bounds;
}

pub fn notifyCurrentThreadExit(exit_code: u32) void {
    if (!tl_detach_notified) {
        tl_detach_notified = true;
        if (g_thread_detach_cb) |cb| cb();
    }
    if (tl_stack_low != 0) {
        unregisterThreadStackBounds(tl_stack_low);
        tl_stack_low = 0;
    }
    if (tl_current_thread) |th| {
        tl_current_thread = null;
        th.exit_code.store(exit_code, .release);
        th.done.store(1, .seq_cst);
        th.suspend_ack.store(1, .seq_cst);
        futexWakeU32(&th.suspend_ack.raw, std.math.maxInt(i32));
        futexWakeU32(&th.done.raw, std.math.maxInt(i32));
        notifyMultiWaiters();
        releaseThreadObj(th);
    }
}

pub fn exitCurrentThread(exit_code: u32) noreturn {
    notifyCurrentThreadExit(exit_code);
    pthread_exit(@ptrFromInt(@as(usize, exit_code)));
}

var g_main_tid = std.atomic.Value(u32).init(0);
var g_main_stack_top = std.atomic.Value(usize).init(0);

pub fn setMainThreadStackTop(stack_top: usize) void {
    g_main_stack_top.store(stack_top, .release);
}

fn ensureCurrentThreadObj() ?*ThreadObj {
    if (tl_current_thread) |th| return th;
    const tid = thunkGetCurrentThreadId();
    var stack_anchor: usize = 0;
    const sp_approx = @intFromPtr(&stack_anchor);
    var top = (sp_approx + 0xFFF) & ~@as(usize, 0xFFF);
    if (isMainThread()) {
        const main_top = g_main_stack_top.load(.acquire);
        if (main_top != 0) top = main_top;
    } else if (builtin.os.tag == .linux or builtin.os.tag == .freebsd) {
        var saddr: ?*anyopaque = null;
        var ssize: usize = 0;
        if (queryCurrentThreadStack(&saddr, &ssize)) {
            top = @intFromPtr(saddr.?) + ssize;
        }
    }
    ensureSuspendSignalInstalled();
    const th = std.heap.c_allocator.create(ThreadObj) catch return null;
    th.* = .{
        .done = std.atomic.Value(u32).init(0),
        .exit_code = std.atomic.Value(u32).init(0),
        .stack_top = std.atomic.Value(usize).init(top),
        .ref_count = std.atomic.Value(u32).init(1), // owned by current thread
        .pt = std.atomic.Value(usize).init(if (builtin.os.tag == .linux or builtin.os.tag == .freebsd) pthread_self() else 0),
        .start_addr = 0,
        .param = 0,
        .tid = tid,
    };
    tl_current_thread = th;
    registerThreadObj(th);
    return th;
}

pub fn duplicateHandle(src_h: usize) ?usize {
    const pseudo_current_thread: usize = std.math.maxInt(usize) - 1;
    if (src_h == pseudo_current_thread) {
        const th = ensureCurrentThreadObj() orelse return null;
        _ = th.ref_count.fetchAdd(1, .acq_rel);
        const h = allocSlot(.{ .thread = th });
        if (h == INVALID_HANDLE_VALUE) {
            releaseThreadObj(th);
            return null;
        }
        return h;
    }
    if (getSlot(src_h)) |slot| {
        switch (slot) {
            .thread => |th| {
                _ = th.ref_count.fetchAdd(1, .acq_rel);
                const h = allocSlot(.{ .thread = th });
                if (h == INVALID_HANDLE_VALUE) {
                    releaseThreadObj(th);
                    return null;
                }
                return h;
            },
            .mutex => |mtx| {
                _ = mtx.ref_count.fetchAdd(1, .acq_rel);
                const h = allocSlot(.{ .mutex = mtx });
                if (h == INVALID_HANDLE_VALUE) {
                    closeMutexObj(mtx);
                    return null;
                }
                return h;
            },
            else => {},
        }
    }
    return src_h;
}

pub fn setCurrentThreadId(tid: u32) void {
    tls_win_tid = tid;
    _ = g_main_tid.cmpxchgStrong(0, tid, .acq_rel, .monotonic);
}

pub fn isMainThread() bool {
    const main_tid = g_main_tid.load(.acquire);
    return main_tid != 0 and tls_win_tid == main_tid;
}

pub fn allocThreadId() u32 {
    return g_next_tid.fetchAdd(4, .monotonic);
}

pub fn thunkGetCurrentThreadId() callconv(win64_cc) u32 {
    if (tls_win_tid == 0) {
        tls_win_tid = g_next_tid.fetchAdd(4, .monotonic);
        _ = g_main_tid.cmpxchgStrong(0, tls_win_tid, .acq_rel, .monotonic);
    }
    return tls_win_tid;
}

pub fn thunkGetThreadId(h: usize) callconv(win64_cc) u32 {
    if (h == std.math.maxInt(usize) - 1) return thunkGetCurrentThreadId();
    return switch (getSlot(h) orelse return thunkGetCurrentThreadId()) {
        .thread => |th| th.tid,
        else => thunkGetCurrentThreadId(),
    };
}

pub fn getThreadStackTop(h: usize) ?usize {
    return switch (getSlot(h) orelse return null) {
        .thread => |th| {
            const top = th.stack_top.load(.acquire);
            return if (top != 0) top else null;
        },
        else => null,
    };
}

var g_main_sleep_streak = std.atomic.Value(u32).init(0);
var g_main_poll_handle = std.atomic.Value(usize).init(0);
var g_main_poll_streak = std.atomic.Value(u32).init(0);

pub fn noteMainLoopProgress() void {
    g_main_sleep_streak.store(0, .monotonic);
    g_main_poll_streak.store(0, .monotonic);
}

var g_trace_shutdown_checked = std.atomic.Value(u8).init(0);
var g_trace_shutdown_enabled = std.atomic.Value(bool).init(false);

pub fn traceShutdownEnabled() bool {
    if (g_trace_shutdown_checked.load(.acquire) == 0) {
        const on = std.c.getenv("VODKA_TRACE_SHUTDOWN") != null or
            std.c.getenv("VODKA_TRACE_THUNK") != null or
            std.c.getenv("BITTERS_TRACE") != null;
        g_trace_shutdown_enabled.store(on, .release);
        g_trace_shutdown_checked.store(1, .release);
    }
    return g_trace_shutdown_enabled.load(.acquire);
}

var g_exit_cleanup_cb: ?*const fn () void = null;

pub fn setExitCleanupCallback(cb: *const fn () void) void {
    g_exit_cleanup_cb = cb;
}

pub fn runExitCleanup() void {
    if (g_exit_cleanup_cb) |cb| cb();
}

pub fn thunkExitProcess(code: u32) callconv(win64_cc) noreturn {
    if (traceShutdownEnabled()) {
        std.debug.print("vodka-shutdown: ExitProcess({d}) tid={d}\n", .{ code, thunkGetCurrentThreadId() });
    }
    runExitCleanup();
    _exit(@intCast(code & 0xff));
}

pub const is_freebsd = builtin.os.tag == .freebsd;
pub const POSIX_O_CREAT: c_int = if (is_freebsd) 0x200 else 0o100;
pub const POSIX_O_EXCL: c_int = if (is_freebsd) 0x800 else 0o200;
pub const POSIX_O_TRUNC: c_int = if (is_freebsd) 0x400 else 0o1000;
pub const POSIX_O_APPEND: c_int = if (is_freebsd) 0x8 else 0o2000;
pub const POSIX_O_NONBLOCK: c_int = if (is_freebsd) 0x4 else 0o4000;
pub const POSIX_O_CLOEXEC: c_int = if (is_freebsd) 0x100000 else 0o2000000;
pub const POSIX_MAP_ANON: c_int = if (is_freebsd) 0x1000 else 0x20;
pub const POSIX_MAP_32BIT: c_int = if (is_freebsd) 0x80000 else 0x40;
pub const POSIX_MAP_FIXED_NOREPLACE: c_int = if (is_freebsd) (0x10 | 0x4000) else 0x100000;
pub const POSIX_CLOCK_MONOTONIC: c_int = if (is_freebsd) 4 else 1;
pub const POSIX_CLOCK_REALTIME: c_int = 0;
pub const POSIX_UTIME_OMIT: i64 = if (is_freebsd) -2 else 0x3ffffffe;
pub const POSIX_FIONREAD: c_ulong = if (is_freebsd) 0x4004667F else 0x541B;
pub const POSIX_ETIMEDOUT: c_int = if (is_freebsd) 60 else 110;
pub const POSIX_MADV_DONTNEED: c_int = 4;

const os_priv = struct {
    const UmtxTime = extern struct {
        sec: i64,
        nsec: i64,
        flags: u32,
        clockid: c_int,
    };
    extern "c" fn _umtx_op(obj: usize, op: c_int, val: c_ulong, uaddr: usize, uaddr2: usize) c_int;
    extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
    extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
    extern "c" fn close(fd: c_int) c_int;
    extern "c" fn readlink(path: [*:0]const u8, buf: [*]u8, bufsiz: usize) isize;
    extern "c" fn fcntl(fd: c_int, cmd: c_int, ...) c_int;
    extern "c" fn sysarch(number: c_int, args: ?*anyopaque) c_int;
    extern "c" fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: *anyopaque) c_int;
};

pub const PosixStatxTimestamp = extern struct { tv_sec: i64 = 0, tv_nsec: u32 = 0, __reserved: i32 = 0 };
pub const PosixStatx = extern struct {
    stx_mask: u32 = 0,
    stx_blksize: u32 = 0,
    stx_attributes: u64 = 0,
    stx_nlink: u32 = 0,
    stx_uid: u32 = 0,
    stx_gid: u32 = 0,
    stx_mode: u16 = 0,
    __spare0: [1]u16 = .{0},
    stx_ino: u64 = 0,
    stx_size: u64 = 0,
    stx_blocks: u64 = 0,
    stx_attributes_mask: u64 = 0,
    stx_atime: PosixStatxTimestamp = .{},
    stx_btime: PosixStatxTimestamp = .{},
    stx_ctime: PosixStatxTimestamp = .{},
    stx_mtime: PosixStatxTimestamp = .{},
    stx_rdev_major: u32 = 0,
    stx_rdev_minor: u32 = 0,
    stx_dev_major: u32 = 0,
    stx_dev_minor: u32 = 0,
    stx_mnt_id: u64 = 0,
    stx_dio_mem_align: u32 = 0,
    stx_dio_offset_align: u32 = 0,
    __spare3: [12]u64 = @splat(0),
};

pub fn posixStatx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, out_ptr: *anyopaque) c_int {
    if (builtin.os.tag == .linux) {
        return os_priv.statx(dirfd, pathname, flags, mask, out_ptr);
    }
    if (builtin.os.tag == .freebsd) {
        var st: std.c.Stat = undefined;
        const rc: c_int = if ((flags & 0x1000) != 0 and pathname[0] == 0)
            std.c.fstat(dirfd, &st)
        else
            std.c.fstatat(dirfd, pathname, &st, if ((flags & 0x100) != 0) std.c.AT.SYMLINK_NOFOLLOW else 0);
        if (rc != 0) return -1;
        const out: *PosixStatx = @ptrCast(@alignCast(out_ptr));
        out.* = .{
            .stx_mask = mask,
            .stx_blksize = @intCast(st.blksize),
            .stx_nlink = @intCast(st.nlink),
            .stx_uid = st.uid,
            .stx_gid = st.gid,
            .stx_mode = @truncate(st.mode),
            .stx_ino = st.ino,
            .stx_size = @intCast(@max(st.size, 0)),
            .stx_blocks = @intCast(@max(st.blocks, 0)),
            .stx_atime = .{ .tv_sec = st.atim.sec, .tv_nsec = @intCast(@max(st.atim.nsec, 0)) },
            .stx_btime = .{ .tv_sec = st.birthtim.sec, .tv_nsec = @intCast(@max(st.birthtim.nsec, 0)) },
            .stx_ctime = .{ .tv_sec = st.ctim.sec, .tv_nsec = @intCast(@max(st.ctim.nsec, 0)) },
            .stx_mtime = .{ .tv_sec = st.mtim.sec, .tv_nsec = @intCast(@max(st.mtim.nsec, 0)) },
            .stx_dev_major = @truncate(@as(u64, @intCast(st.dev)) >> 32),
            .stx_dev_minor = @truncate(@as(u64, @intCast(st.dev))),
        };
        return 0;
    }
    return -1;
}

pub fn posixErrno() c_int {
    return std.c._errno().*;
}

/// Blocks while `addr.* == expected`, up to `timeout_ns` (or indefinitely if null).
/// Returns POSIX_ETIMEDOUT on timeout, 0 otherwise.
pub fn futexWaitNsRaw(addr: *const u32, expected: u32, timeout_ns: ?u64) i32 {
    if (builtin.os.tag == .linux) {
        const linux = std.os.linux;
        var ts: linux.timespec = undefined;
        const ts_ptr: ?*const linux.timespec = if (timeout_ns) |ns| blk: {
            ts = .{
                .sec = @intCast(ns / 1_000_000_000),
                .nsec = @intCast(ns % 1_000_000_000),
            };
            break :blk &ts;
        } else null;
        const rc = linux.futex_4arg(
            addr,
            .{ .cmd = .WAIT, .private = true },
            expected,
            ts_ptr,
        );
        return if (linux.errno(rc) == .TIMEDOUT) POSIX_ETIMEDOUT else 0;
    }
    if (builtin.os.tag == .freebsd) {
        const UMTX_OP_WAIT_UINT_PRIVATE: c_int = 15;
        if (timeout_ns) |ns| {
            var ut: os_priv.UmtxTime = .{
                .sec = @intCast(ns / 1_000_000_000),
                .nsec = @intCast(ns % 1_000_000_000),
                .flags = 0,
                .clockid = POSIX_CLOCK_MONOTONIC,
            };
            const rc = os_priv._umtx_op(
                @intFromPtr(addr),
                UMTX_OP_WAIT_UINT_PRIVATE,
                expected,
                @sizeOf(os_priv.UmtxTime),
                @intFromPtr(&ut),
            );
            if (rc != 0 and posixErrno() == POSIX_ETIMEDOUT) return POSIX_ETIMEDOUT;
        } else {
            _ = os_priv._umtx_op(
                @intFromPtr(addr),
                UMTX_OP_WAIT_UINT_PRIVATE,
                expected,
                0,
                0,
            );
        }
        return 0;
    }
    return 0;
}

pub fn futexWaitMsRaw(addr: *const u32, expected: u32, timeout_ms: u32) i32 {
    const ns: ?u64 = if (timeout_ms == 0xFFFFFFFF) null else @as(u64, timeout_ms) * 1_000_000;
    return futexWaitNsRaw(addr, expected, ns);
}

pub fn futexWakeRaw(addr: *const u32, count: u32) void {
    const clamped: u32 = @min(count, @as(u32, std.math.maxInt(i32)));
    if (builtin.os.tag == .linux) {
        _ = std.os.linux.futex_3arg(
            addr,
            .{ .cmd = .WAKE, .private = true },
            clamped,
        );
    } else if (builtin.os.tag == .freebsd) {
        const UMTX_OP_WAKE_PRIVATE: c_int = 16;
        _ = os_priv._umtx_op(
            @intFromPtr(addr),
            UMTX_OP_WAKE_PRIVATE,
            clamped,
            0,
            0,
        );
    }
}

pub fn selfExePathZ(buf: *[4096]u8) ?[:0]const u8 {
    if (builtin.os.tag == .freebsd) {
        const mib = [_]c_int{ 1, 14, 12, -1 }; // CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, self
        var len: usize = buf.len;
        if (std.c.sysctl(&mib, mib.len, buf, &len, null, 0) != 0 or len <= 1) return null;
        const slen = @min(len - 1, buf.len - 1);
        buf[slen] = 0;
        return buf[0..slen :0];
    }
    const n = os_priv.readlink("/proc/self/exe", buf, buf.len - 1);
    if (n <= 0) return null;
    const un: usize = @intCast(n);
    buf[un] = 0;
    return buf[0..un :0];
}

pub fn fdPathZ(fd: c_int, buf: *[4096]u8) ?[:0]const u8 {
    if (builtin.os.tag == .freebsd) {
        var kf: [1392]u8 = @splat(0);
        std.mem.writeInt(i32, kf[0..4], @intCast(kf.len), .little);
        if (os_priv.fcntl(fd, 22, &kf) != 0) return null; // F_KINFO = 22
        const path_bytes = kf[368..];
        const nul = std.mem.indexOfScalar(u8, path_bytes, 0) orelse path_bytes.len;
        if (nul == 0 or nul >= buf.len) return null;
        @memcpy(buf[0..nul], path_bytes[0..nul]);
        buf[nul] = 0;
        return buf[0..nul :0];
    }
    var proc_path: [64]u8 = @splat(0);
    const proc_slice = std.fmt.bufPrint(proc_path[0 .. proc_path.len - 1], "/proc/self/fd/{d}", .{fd}) catch return null;
    proc_path[proc_slice.len] = 0;
    const n = os_priv.readlink(@ptrCast(&proc_path), buf, buf.len - 1);
    if (n <= 0) return null;
    const un: usize = @intCast(n);
    buf[un] = 0;
    return buf[0..un :0];
}

pub const ExternalVmaInfo = struct {
    start: usize,
    end: usize,
    prot: u32, // R=1, W=2, X=4
    shared: bool,
};

pub fn collectExternalVmasFreeBSD(allocator: std.mem.Allocator) ?[]ExternalVmaInfo {
    if (builtin.os.tag != .freebsd) return null;
    const mib = [_]c_int{ 1, 14, 32, -1 }; // CTL_KERN, KERN_PROC, KERN_PROC_VMMAP, self
    var len: usize = 0;
    if (std.c.sysctl(&mib, mib.len, null, &len, null, 0) != 0 or len == 0) return null;
    len += 4096;
    const raw = allocator.alloc(u8, len) catch return null;
    defer allocator.free(raw);
    if (std.c.sysctl(&mib, mib.len, raw.ptr, &len, null, 0) != 0) return null;

    var out: std.ArrayListUnmanaged(ExternalVmaInfo) = .empty;
    var off: usize = 0;
    while (off + 64 <= len) {
        const struct_sz_raw = std.mem.readInt(i32, raw[off..][0..4], .little);
        if (struct_sz_raw <= 0) break;
        const struct_sz: usize = @intCast(struct_sz_raw);
        if (off + struct_sz > len) break;
        const kve_type = std.mem.readInt(i32, raw[off + 4 ..][0..4], .little);
        const start: usize = @truncate(std.mem.readInt(u64, raw[off + 8 ..][0..8], .little));
        const end: usize = @truncate(std.mem.readInt(u64, raw[off + 16 ..][0..8], .little));
        const prot: u32 = std.mem.readInt(u32, raw[off + 56 ..][0..4], .little);
        if (end > start) {
            out.append(allocator, .{
                .start = start,
                .end = end,
                .prot = prot,
                .shared = (kve_type == 2),
            }) catch break;
        }
        off += struct_sz;
    }
    return out.toOwnedSlice(allocator) catch null;
}

pub fn queryExternalVmaFreeBSD(page_addr: usize) ?ExternalVmaInfo {
    const list = collectExternalVmasFreeBSD(std.heap.c_allocator) orelse return null;
    defer std.heap.c_allocator.free(list);
    for (list) |entry| {
        if (page_addr >= entry.start and page_addr < entry.end) return entry;
    }
    return null;
}

pub fn freeBsdSetGsBase(base: usize) bool {
    if (builtin.os.tag != .freebsd or builtin.cpu.arch != .x86_64) return false;
    var val: usize = base;
    return os_priv.sysarch(131, &val) == 0; // AMD64_SET_GSBASE = 131
}

pub fn queryPhysicalCpuCountPosix() u32 {
    if (builtin.os.tag == .freebsd) {
        const mib = [_]c_int{ 6, 3 }; // CTL_HW, HW_NCPU
        var ncpu: c_int = 1;
        var sz: usize = @sizeOf(c_int);
        if (std.c.sysctl(&mib, mib.len, &ncpu, &sz, null, 0) == 0 and ncpu > 0) {
            return @intCast(ncpu);
        }
    }
    return 0;
}

fn openWinPath(win_path: []const u8, access: u32, disp: u32) usize {
    const allocator = std.heap.c_allocator;
    const posix = path_mod.win32ToPosixAlloc(allocator, win_path, null) catch return INVALID_HANDLE_VALUE;
    defer allocator.free(posix);

    const want_r = (access & (GENERIC_READ | 0x00000001)) != 0;
    const want_w = (access & (GENERIC_WRITE | 0x00000002 | 0x00000004)) != 0;
    var flags: c_int = if (want_r and want_w) O_RDWR else if (want_w) O_WRONLY else O_RDONLY;
    flags |= POSIX_O_CLOEXEC;
    switch (disp) {
        CREATE_NEW => flags |= POSIX_O_CREAT | POSIX_O_EXCL,
        CREATE_ALWAYS => flags |= POSIX_O_CREAT | POSIX_O_TRUNC,
        OPEN_EXISTING => {},
        OPEN_ALWAYS => flags |= POSIX_O_CREAT,
        TRUNCATE_EXISTING => flags |= POSIX_O_TRUNC,
        else => {},
    }

    const fd = open(posix.ptr, flags, @as(u32, 0o644));
    if (fd < 0) {
        tls_last_error = 2; // ERROR_FILE_NOT_FOUND
        return INVALID_HANDLE_VALUE;
    }
    return allocSlot(.{ .file = fd });
}

pub fn thunkCreateFileA(
    name: ?[*:0]const u8,
    access: u32,
    _: u32,
    _: ?*anyopaque,
    disp: u32,
    _: u32,
    _: usize,
) callconv(win64_cc) usize {
    const n = name orelse return INVALID_HANDLE_VALUE;
    return openWinPath(std.mem.span(n), access, disp);
}

pub fn thunkCreateFileW(
    name: ?[*:0]const u16,
    access: u32,
    _: u32,
    _: ?*anyopaque,
    disp: u32,
    _: u32,
    _: usize,
) callconv(win64_cc) usize {
    const w = name orelse return INVALID_HANDLE_VALUE;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return INVALID_HANDLE_VALUE;
    defer std.heap.c_allocator.free(utf8);
    const h = openWinPath(utf8, access, disp);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: CreateFileW(\"{s}\", acc=0x{x}, disp={d}) -> 0x{x}\n", .{ utf8, access, disp, h });
    }
    return h;
}

const Overlapped = extern struct {
    Internal: usize,
    InternalHigh: usize,
    Offset: u32,
    OffsetHigh: u32,
    hEvent: usize,
};

comptime {
    if (@sizeOf(Overlapped) != 32) @compileError("Win64 OVERLAPPED must be 32 bytes");
}

pub fn thunkReadFile(
    hFile: usize,
    lpBuffer: ?[*]u8,
    nBytes: u32,
    lpRead: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(win64_cc) i32 {
    const buf = lpBuffer orelse return 0;
    const fd: c_int = if (hFile == 0x100) 0 else switch (getSlot(hFile) orelse return 0) {
        .file => |f| f,
        else => return 0,
    };
    const n: isize = if (lpOverlapped) |ov_raw| blk: {
        const ov: *Overlapped = @ptrCast(@alignCast(ov_raw));
        const off: i64 = @intCast((@as(u64, ov.OffsetHigh) << 32) | @as(u64, ov.Offset));
        const r = pread(fd, buf, nBytes, off);
        if (r >= 0) {
            ov.Internal = 0;
            ov.InternalHigh = @intCast(r);
            _ = lseek(fd, off + @as(i64, @intCast(r)), 0);
            if (ov.hEvent != 0) _ = thunkSetEvent(ov.hEvent);
        }
        break :blk r;
    } else read(fd, buf, nBytes);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: ReadFile(h=0x{x}, want={d}, ov={}) -> {d}\n", .{ hFile, nBytes, lpOverlapped != null, n });
    }
    if (n < 0) return 0;
    if (lpRead) |out| out.* = @intCast(n);
    return 1;
}

pub fn thunkWriteFile(
    hFile: usize,
    lpBuffer: ?[*]const u8,
    nBytes: u32,
    lpWritten: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(win64_cc) i32 {
    const buf = lpBuffer orelse return 0;
    if (std.c.getenv("VODKA_TRACE_THUNK") != null and nBytes > 0 and std.mem.indexOf(u8, buf[0..nBytes], "SIGABRT") != null) {
        const last_name: []const u8 = if (seh.g_last_thunk_name) |p| std.mem.span(p) else "<none>";
        std.debug.print("vodka-trace: SIGABRT written! last_thunk={s}\n", .{last_name});
    }
    const fd: c_int = if (hFile == 0x101) 1 else if (hFile == 0x102) 2 else switch (getSlot(hFile) orelse return 0) {
        .file => |f| f,
        else => return 0,
    };
    const n: isize = if (lpOverlapped) |ov_raw| blk: {
        const ov: *Overlapped = @ptrCast(@alignCast(ov_raw));
        const off: i64 = @intCast((@as(u64, ov.OffsetHigh) << 32) | @as(u64, ov.Offset));
        const r = pwrite(fd, buf, nBytes, off);
        if (r >= 0) {
            ov.Internal = 0;
            ov.InternalHigh = @intCast(r);
            _ = lseek(fd, off + @as(i64, @intCast(r)), 0);
            if (ov.hEvent != 0) _ = thunkSetEvent(ov.hEvent);
        }
        break :blk r;
    } else write(fd, buf, nBytes);
    if (n < 0) return 0;
    if (lpWritten) |out| out.* = @intCast(n);
    return 1;
}

pub fn thunkSetFilePointer(hFile: usize, dist: i32, dist_high: ?*i32, method: u32) callconv(win64_cc) u32 {
    const fd: c_int = switch (getSlot(hFile) orelse return 0xFFFFFFFF) {
        .file => |f| f,
        else => return 0xFFFFFFFF,
    };
    const full_dist: i64 = if (dist_high) |hi|
        (@as(i64, hi.*) << 32) | @as(i64, @as(u32, @bitCast(dist)))
    else
        @as(i64, dist);
    const res = lseek(fd, full_dist, @intCast(method));
    if (res < 0) {
        thunkSetLastError(131); // ERROR_NEGATIVE_SEEK
        return 0xFFFFFFFF;
    }
    const ures: u64 = @intCast(res);
    if (dist_high) |hi| hi.* = @bitCast(@as(u32, @truncate(ures >> 32)));
    thunkSetLastError(0);
    return @truncate(ures);
}

pub fn thunkDeleteFileA(name: ?[*:0]const u8) callconv(win64_cc) i32 {
    const n = name orelse return 0;
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, std.mem.span(n), null) catch return 0;
    defer std.heap.c_allocator.free(posix);
    return if (unlink(posix.ptr) == 0) 1 else 0;
}

pub fn thunkDeleteFileW(name: ?[*:0]const u16) callconv(win64_cc) i32 {
    const w = name orelse return 0;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return 0;
    defer std.heap.c_allocator.free(utf8);
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, utf8, null) catch return 0;
    defer std.heap.c_allocator.free(posix);
    return if (unlink(posix.ptr) == 0) 1 else 0;
}

pub fn thunkGetFileAttributesA(name: ?[*:0]const u8) callconv(win64_cc) u32 {
    const n = name orelse return INVALID_FILE_ATTRIBUTES;
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, std.mem.span(n), null) catch return INVALID_FILE_ATTRIBUTES;
    defer std.heap.c_allocator.free(posix);
    var st: Statx = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, posix.ptr, 0, STATX_BASIC_STATS, &st) != 0) return INVALID_FILE_ATTRIBUTES;
    return if ((st.stx_mode & S_IFMT) == S_IFDIR) FILE_ATTRIBUTE_DIRECTORY else FILE_ATTRIBUTE_NORMAL;
}

pub fn thunkCreateDirectoryA(name: ?[*:0]const u8, _: ?*anyopaque) callconv(win64_cc) i32 {
    const n = name orelse return 0;
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, std.mem.span(n), null) catch return 0;
    defer std.heap.c_allocator.free(posix);
    return if (mkdir(posix.ptr, 0o755) == 0) 1 else 0;
}

pub fn thunkCloseHandle(h: usize) callconv(win64_cc) i32 {
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: CloseHandle(0x{x})\n", .{h});
    }
    if (@import("kernel_rpc_thunks.zig").tryCloseHandle(h)) return 1;
    if (h >= 0x4000 and h < 0x6000) return 1; // child process, thread, or semaphore handle
    if (h < HANDLE_BASE or ((h - HANDLE_BASE) & 3) != 0) return 0;
    const idx = (h - HANDLE_BASE) >> 2;
    const chunk_idx = idx >> HANDLE_CHUNK_SHIFT;
    g_handle_lock.lock();
    if (chunk_idx >= g_handle_chunk_count) {
        g_handle_lock.unlock();
        return 0;
    }
    const chunk = g_handle_chunks[chunk_idx] orelse {
        g_handle_lock.unlock();
        return 0;
    };
    const entry = &chunk[idx & HANDLE_CHUNK_MASK];
    const slot = entry.*;
    if (slot == .empty) {
        g_handle_lock.unlock();
        return 0;
    }
    entry.* = .{ .empty = g_handle_free_head };
    g_handle_free_head = @intCast(idx);
    g_handle_lock.unlock();

    switch (slot) {
        .empty => return 0,
        .file => |fd| {
            _ = close(fd);
            return 1;
        },
        .event => |ev| {
            std.heap.c_allocator.destroy(ev);
            return 1;
        },
        .semaphore => |sem| {
            std.heap.c_allocator.destroy(sem);
            return 1;
        },
        .mutex => |mtx| {
            closeMutexObj(mtx);
            return 1;
        },
        .thread => |th| {
            releaseThreadObj(th);
            return 1;
        },
    }
}

// Heap & Virtual Memory
pub fn thunkGetProcessHeap() callconv(win64_cc) usize {
    return teb.defaultProcessHeapHandle();
}

pub fn thunkHeapCreate(_: u32, _: usize, _: usize) callconv(win64_cc) usize {
    return teb.defaultProcessHeapHandle();
}

pub const ProfMetric = enum(usize) {
    sleep0 = 0,
    sleep_pos,
    wfso,
    wfso_ex,
    wfmo,
    set_event,
    enter_cs,
    acq_srw,
    sleep_cv,
    woa,
    switch_thread,
    qpc,
    valloc,
    halloc,
    tls_get,
    count,
};

const PROF_COUNT = @intFromEnum(ProfMetric.count);
var g_prof_checked = std.atomic.Value(u8).init(0);
var g_prof_on = std.atomic.Value(bool).init(false);
var g_prof_calls: [PROF_COUNT]std.atomic.Value(u64) = @splat(std.atomic.Value(u64).init(0));
var g_prof_ns: [PROF_COUNT]std.atomic.Value(u64) = @splat(std.atomic.Value(u64).init(0));
var g_prof_last_dump_ms = std.atomic.Value(i64).init(0);

pub inline fn profEnabled() bool {
    if (g_prof_checked.load(.monotonic) == 0) {
        const on = getenv("VODKA_PROFILE") != null;
        g_prof_on.store(on, .monotonic);
        g_prof_checked.store(1, .release);
        return on;
    }
    return g_prof_on.load(.monotonic);
}

pub fn profNowNs() u64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(POSIX_CLOCK_MONOTONIC, &ts);
    return @as(u64, @intCast(@max(ts.tv_sec, 0))) * 1_000_000_000 + @as(u64, @intCast(@max(ts.tv_nsec, 0)));
}

pub fn profRecord(m: ProfMetric, dt_ns: u64) void {
    const idx = @intFromEnum(m);
    const n = g_prof_calls[idx].fetchAdd(1, .monotonic) + 1;
    _ = g_prof_ns[idx].fetchAdd(dt_ns, .monotonic);
    if ((n & 4095) == 0) {
        const now = nowMonoMs();
        const prev = g_prof_last_dump_ms.load(.monotonic);
        if (now - prev >= 2000 and g_prof_last_dump_ms.cmpxchgStrong(prev, now, .acq_rel, .monotonic) == null) {
            if (prev != 0) {
                var c: [PROF_COUNT]u64 = undefined;
                var ms: [PROF_COUNT]u64 = undefined;
                for (0..PROF_COUNT) |i| {
                    c[i] = g_prof_calls[i].swap(0, .monotonic);
                    ms[i] = g_prof_ns[i].swap(0, .monotonic) / 1_000_000;
                }
                std.debug.print(
                    "vodka-prof: slp0={d}({d}ms) slp+={d}({d}ms) wfso={d}({d}ms) wfsoEx={d}({d}ms) wfmo={d}({d}ms) setEv={d}({d}ms) cs={d}({d}ms) srw={d}({d}ms) cv={d}({d}ms) woa={d}({d}ms) sw={d}({d}ms) qpc={d}({d}ms) va={d}({d}ms) ha={d} tls={d}\n",
                    .{
                        c[0], ms[0], c[1], ms[1], c[2], ms[2], c[3], ms[3], c[4], ms[4],
                        c[5], ms[5], c[6], ms[6], c[7], ms[7], c[8], ms[8], c[9], ms[9],
                        c[10], ms[10], c[11], ms[11], c[12], ms[12], c[13], c[14],
                    },
                );
            }
        }
    }
}

pub fn thunkHeapAlloc(_: usize, flags: u32, bytes: usize) callconv(win64_cc) ?*anyopaque {
    if (profEnabled()) profRecord(.halloc, 0);
    const sz = @max(bytes, 1);
    if ((flags & 0x08) != 0) return calloc(1, sz); // HEAP_ZERO_MEMORY
    return malloc(sz);
}

pub fn thunkHeapReAlloc(_: usize, _: u32, ptr: ?*anyopaque, bytes: usize) callconv(win64_cc) ?*anyopaque {
    return realloc(ptr, @max(bytes, 1));
}

pub fn thunkHeapFree(_: usize, _: u32, ptr: ?*anyopaque) callconv(win64_cc) i32 {
    if (ptr) |p| free(p);
    return 1;
}

pub fn thunkVirtualAlloc(addr: ?*anyopaque, size: usize, alloc_type: u32, protect: u32) callconv(win64_cc) ?*anyopaque {
    const pon = profEnabled();
    const t0 = if (pon) profNowNs() else 0;
    defer if (pon) profRecord(.valloc, profNowNs() -| t0);
    g_lock.lock();
    defer g_lock.unlock();
    const pref = if (addr) |a| @intFromPtr(a) else 0;
    const reg = getVm().allocate(pref, size, alloc_type, protect) catch {
        if (std.c.getenv("VODKA_TRACE_API") != null) {
            std.debug.print("vodka-api: VirtualAlloc(0x{x}, sz=0x{x}, type=0x{x}, prot=0x{x}) -> NULL\n", .{ pref, size, alloc_type, protect });
        }
        return null;
    };
    _ = g_vm_epoch.fetchAdd(1, .release);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: VirtualAlloc(0x{x}, sz=0x{x}, type=0x{x}, prot=0x{x}) -> 0x{x}\n", .{ pref, size, alloc_type, protect, reg.base });
    }
    return @ptrFromInt(reg.base);
}

pub fn thunkVirtualFree(addr: ?*anyopaque, size: usize, free_type: u32) callconv(win64_cc) i32 {
    const a = addr orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    getVm().freeRegionSized(@intFromPtr(a), size, free_type) catch return 0;
    _ = g_vm_epoch.fetchAdd(1, .release);
    return 1;
}

pub fn thunkVirtualProtect(addr: ?*anyopaque, size: usize, new_prot: u32, old_prot: ?*u32) callconv(win64_cc) i32 {
    const a = addr orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const old = getVm().protectRegion(@intFromPtr(a), size, new_prot) catch return 0;
    _ = g_vm_epoch.fetchAdd(1, .release);
    if (old_prot) |out| out.* = old;
    return 1;
}

pub fn thunkVirtualAllocEx(h_proc: usize, addr: ?*anyopaque, size: usize, alloc_type: u32, protect: u32) callconv(win64_cc) ?*anyopaque {
    if (h_proc == 0) {
        thunkSetLastError(6); // ERROR_INVALID_HANDLE
        return null;
    }
    if (proc_thunks.isProcessHandle(h_proc)) {
        thunkSetLastError(5); // ERROR_ACCESS_DENIED
        return null;
    }
    return thunkVirtualAlloc(addr, size, alloc_type, protect);
}

pub fn thunkVirtualFreeEx(h_proc: usize, addr: ?*anyopaque, size: usize, free_type: u32) callconv(win64_cc) i32 {
    if (h_proc == 0) {
        thunkSetLastError(6);
        return 0;
    }
    if (proc_thunks.isProcessHandle(h_proc)) {
        thunkSetLastError(5);
        return 0;
    }
    return thunkVirtualFree(addr, size, free_type);
}

pub fn thunkVirtualProtectEx(h_proc: usize, addr: ?*anyopaque, size: usize, new_prot: u32, old_prot: ?*u32) callconv(win64_cc) i32 {
    if (h_proc == 0) {
        thunkSetLastError(6);
        return 0;
    }
    if (proc_thunks.isProcessHandle(h_proc)) {
        thunkSetLastError(5);
        return 0;
    }
    return thunkVirtualProtect(addr, size, new_prot, old_prot);
}

var g_main_peb: u64 = 0;
var g_main_tls_ptr: u64 = 0;
pub const ThreadTlsAllocFn = *const fn () ?u64;
var g_thread_tls_alloc: ?ThreadTlsAllocFn = null;

pub fn setThreadInheritPebTls(peb_addr: u64, tls_ptr: u64) void {
    g_main_peb = peb_addr;
    g_main_tls_ptr = tls_ptr;
}

pub fn setThreadTlsAllocator(cb: ?ThreadTlsAllocFn) void {
    g_thread_tls_alloc = cb;
}

/// Initializes a per-thread Windows TEB64, Win32 TID, TLS array, and GS base on a
/// worker pthread (e.g. Win32 threadpool work/timer/wait threads) before it invokes
/// any Windows callback.
pub fn initWorkerThreadTeb(thread_teb: *teb.Teb64) void {
    const tid = g_next_tid.fetchAdd(4, .monotonic);
    tls_win_tid = tid;
    const bounds = splitCurrentThreadGuardPage();
    thread_teb.* = .{
        .tib = .{
            .stack_base = bounds.high,
            .stack_limit = bounds.low,
        },
    };
    thread_teb.tib.self = @intFromPtr(thread_teb);
    thread_teb.client_id.unique_process = @intCast(getpid());
    thread_teb.client_id.unique_thread = tid;
    thread_teb.peb = g_main_peb;
    thread_teb.thread_local_storage_pointer = if (g_thread_tls_alloc) |alloc_fn|
        (alloc_fn() orelse g_main_tls_ptr)
    else
        g_main_tls_ptr;
    _ = teb.setUserGsBase(thread_teb);
    _ = ensureCurrentThreadObj();
    if (g_thread_attach_cb) |cb| cb();
}

// Multi-Threading + Events + Waits
fn vodkaThreadTrampoline(raw_arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    ensureSuspendSignalInstalled();
    const th: *ThreadObj = @ptrCast(@alignCast(raw_arg.?));
    tls_win_tid = th.tid;
    tl_current_thread = th;
    if (builtin.os.tag == .linux or builtin.os.tag == .freebsd) th.pt.store(pthread_self(), .release);
    const bounds = splitCurrentThreadGuardPage();
    const stack_low = bounds.low;
    const stack_top = bounds.high;

    th.stack_top.store(stack_top, .release);
    var thread_teb = teb.Teb64{
        .tib = .{
            .stack_base = stack_top,
            .stack_limit = stack_low,
        },
    };
    thread_teb.tib.self = @intFromPtr(&thread_teb);
    thread_teb.client_id.unique_process = @intCast(getpid());
    thread_teb.client_id.unique_thread = th.tid;
    thread_teb.peb = g_main_peb;
    thread_teb.thread_local_storage_pointer = if (g_thread_tls_alloc) |alloc_fn|
        (alloc_fn() orelse g_main_tls_ptr)
    else
        g_main_tls_ptr;
    _ = teb.setUserGsBase(&thread_teb);

    if (g_thread_attach_cb) |cb| cb();

    while (th.resume_go.load(.acquire) == 0) {
        futexWaitU32(&th.resume_go.raw, 0, null);
    }

    const rc = teb.callWin64_1(th.start_addr, th.param);
    notifyCurrentThreadExit(@truncate(rc));
    return null;
}

pub fn thunkCreateThread(
    _: ?*anyopaque,
    _: usize,
    start_addr: usize,
    param: u64,
    creation_flags: u32,
    out_tid: ?*u32,
) callconv(win64_cc) usize {
    const suspended = (creation_flags & 0x0000_0004) != 0; // CREATE_SUSPENDED
    const th = std.heap.c_allocator.create(ThreadObj) catch return 0;
    const tid = g_next_tid.fetchAdd(4, .monotonic);
    th.* = .{
        .done = std.atomic.Value(u32).init(0),
        .exit_code = std.atomic.Value(u32).init(0),
        .stack_top = std.atomic.Value(usize).init(0),
        .ref_count = std.atomic.Value(u32).init(2), // 1 for handle + 1 for running thread
        .suspend_count = std.atomic.Value(u32).init(if (suspended) 1 else 0),
        .resume_go = std.atomic.Value(u32).init(if (suspended) 0 else 1),
        .start_addr = start_addr,
        .param = param,
        .tid = tid,
    };
    const h = allocSlot(.{ .thread = th });
    if (h == INVALID_HANDLE_VALUE) {
        std.heap.c_allocator.destroy(th);
        return 0;
    }
    registerThreadObj(th);
    var pt: PthreadT = 0;
    if (pthread_create(&pt, null, vodkaThreadTrampoline, th) != 0) {
        releaseThreadObj(th); // thread never started
        _ = thunkCloseHandle(h);
        return 0;
    }
    _ = pthread_detach(pt);
    if (out_tid) |t| t.* = tid;
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: CreateThread(start=0x{x}) -> h=0x{x} tid={d}\n", .{ start_addr, h, tid });
    }
    return h;
}

fn nowMonoMs() i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(POSIX_CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000 + @divTrunc(ts.tv_nsec, 1_000_000);
}

fn futexWaitU32(raw_ptr: *const u32, expected: u32, timeout_ms: ?u32) void {
    _ = futexWaitMsRaw(raw_ptr, expected, timeout_ms orelse 0xFFFFFFFF);
}

fn futexWakeU32(raw_ptr: *const u32, count: u32) void {
    futexWakeRaw(raw_ptr, count);
}

pub fn thunkTerminateThread(h: usize, exit_code: u32) callconv(win64_cc) i32 {
    if (getSlot(h)) |slot| {
        if (slot == .thread) {
            const th = slot.thread;
            th.exit_code.store(exit_code, .release);
            th.done.store(1, .release);
            futexWakeU32(&th.done.raw, std.math.maxInt(u32));
        }
    }
    return 1;
}

var g_shutting_down = std.atomic.Value(bool).init(false);
var g_shutdown_wake_cb: ?*const fn () void = null;

pub fn setShutdownWakeCallback(cb: ?*const fn () void) void {
    g_shutdown_wake_cb = cb;
}

pub fn markShuttingDown() void {
    g_shutting_down.store(true, .release);
    if (g_shutdown_wake_cb) |cb| cb();
}

pub fn isShuttingDown() bool {
    return g_shutting_down.load(.acquire);
}

var g_main_image_base: std.atomic.Value(usize) = std.atomic.Value(usize).init(0);

pub fn setMainImageBase(base: usize) void {
    g_main_image_base.store(base, .release);
}

pub fn getMainImageBase() usize {
    return g_main_image_base.load(.acquire);
}

pub fn resetShuttingDownForTest() void {
    g_shutting_down.store(false, .release);
}

pub fn createSemaphoreHandle(init_count: i32, max_count: i32) usize {
    const sem = std.heap.c_allocator.create(SemaphoreObj) catch return 0;
    sem.* = .{
        .count = std.atomic.Value(i32).init(init_count),
        .waiters = std.atomic.Value(u32).init(0),
        .max_count = @max(max_count, 1),
    };
    const h = allocSlot(.{ .semaphore = sem });
    if (h == INVALID_HANDLE_VALUE) {
        std.heap.c_allocator.destroy(sem);
        return 0;
    }
    return h;
}

pub fn releaseSemaphoreHandle(h: usize, release_count: i32, prev_count: ?*i32) i32 {
    switch (getSlot(h) orelse return 0) {
        .semaphore => |sem| {
            const old = sem.count.fetchAdd(release_count, .seq_cst);
            if (prev_count) |pc| pc.* = old;
            if (release_count > 0) {
                if (sem.waiters.load(.seq_cst) != 0) {
                    futexWakeU32(@ptrCast(&sem.count.raw), @intCast(release_count));
                }
                notifyMultiWaiters();
            }
            return 1;
        },
        else => return 0,
    }
}

pub fn thunkCreateEventA(_: ?*anyopaque, manual_reset: i32, init_state: i32, _: ?[*:0]const u8) callconv(win64_cc) usize {
    const ev = std.heap.c_allocator.create(EventObj) catch return 0;
    ev.* = .{
        .manual_reset = manual_reset != 0,
        .signaled = std.atomic.Value(u32).init(if (init_state != 0) 1 else 0),
        .waiters = std.atomic.Value(u32).init(0),
    };
    const h = allocSlot(.{ .event = ev });
    if (h == INVALID_HANDLE_VALUE) {
        std.heap.c_allocator.destroy(ev);
        return 0;
    }
    return h;
}

pub fn thunkSetEvent(h: usize) callconv(win64_cc) i32 {
    const pon = profEnabled();
    const t0 = if (pon) profNowNs() else 0;
    defer if (pon) profRecord(.set_event, profNowNs() -| t0);
    switch (getSlot(h) orelse return 0) {
        .event => |ev| {
            ev.signaled.store(1, .seq_cst);
            if (ev.waiters.load(.seq_cst) != 0) {
                futexWakeU32(&ev.signaled.raw, if (ev.manual_reset) std.math.maxInt(i32) else 1);
            }
            notifyMultiWaiters();
            return 1;
        },
        else => return 0,
    }
}

pub fn thunkResetEvent(h: usize) callconv(win64_cc) i32 {
    switch (getSlot(h) orelse return 0) {
        .event => |ev| {
            ev.signaled.store(0, .release);
            return 1;
        },
        else => return 0,
    }
}

pub fn thunkPulseEvent(h: usize) callconv(win64_cc) i32 {
    switch (getSlot(h) orelse return 0) {
        .event => |ev| {
            ev.signaled.store(1, .seq_cst);
            if (ev.waiters.load(.seq_cst) != 0) {
                futexWakeU32(&ev.signaled.raw, if (ev.manual_reset) std.math.maxInt(i32) else 1);
            }
            notifyMultiWaiters();
            ev.signaled.store(0, .release);
            return 1;
        },
        else => return 0,
    }
}

pub fn createMutexInternal(initial_owner: bool, name_opt: ?[]const u8) usize {
    if (name_opt) |nm| {
        if (nm.len > 0) {
            g_named_mutex_lock.lock();
            for (&g_named_mutexes) |*entry| {
                if (entry.mtx) |existing| {
                    if (entry.name_len == nm.len and std.mem.eql(u8, entry.name[0..entry.name_len], nm)) {
                        _ = existing.ref_count.fetchAdd(1, .acq_rel);
                        g_named_mutex_lock.unlock();
                        const h = allocSlot(.{ .mutex = existing });
                        if (h == INVALID_HANDLE_VALUE) {
                            closeMutexObj(existing);
                            thunkSetLastError(8); // ERROR_NOT_ENOUGH_MEMORY
                            return 0;
                        }
                        thunkSetLastError(183); // ERROR_ALREADY_EXISTS
                        return h;
                    }
                }
            }
            const mtx = std.heap.c_allocator.create(MutexObj) catch {
                g_named_mutex_lock.unlock();
                thunkSetLastError(8);
                return 0;
            };
            const owner: u32 = if (initial_owner) thunkGetCurrentThreadId() else 0;
            var slot_idx: i32 = -1;
            for (&g_named_mutexes, 0..) |*entry, i| {
                if (entry.mtx == null and nm.len <= entry.name.len) {
                    entry.mtx = mtx;
                    @memcpy(entry.name[0..nm.len], nm);
                    entry.name_len = nm.len;
                    slot_idx = @intCast(i);
                    break;
                }
            }
            mtx.* = .{
                .owner_tid = std.atomic.Value(u32).init(owner),
                .recursion_count = if (initial_owner) 1 else 0,
                .waiters = std.atomic.Value(u32).init(0),
                .ref_count = std.atomic.Value(u32).init(1),
                .named_slot = slot_idx,
            };
            g_named_mutex_lock.unlock();
            const h = allocSlot(.{ .mutex = mtx });
            if (h == INVALID_HANDLE_VALUE) {
                closeMutexObj(mtx);
                thunkSetLastError(8);
                return 0;
            }
            thunkSetLastError(0);
            return h;
        }
    }
    const mtx = std.heap.c_allocator.create(MutexObj) catch {
        thunkSetLastError(8);
        return 0;
    };
    const owner: u32 = if (initial_owner) thunkGetCurrentThreadId() else 0;
    mtx.* = .{
        .owner_tid = std.atomic.Value(u32).init(owner),
        .recursion_count = if (initial_owner) 1 else 0,
        .waiters = std.atomic.Value(u32).init(0),
        .ref_count = std.atomic.Value(u32).init(1),
        .named_slot = -1,
    };
    const h = allocSlot(.{ .mutex = mtx });
    if (h == INVALID_HANDLE_VALUE) {
        std.heap.c_allocator.destroy(mtx);
        thunkSetLastError(8);
        return 0;
    }
    thunkSetLastError(0);
    return h;
}

pub fn openMutexInternal(nm: []const u8) usize {
    if (nm.len == 0) {
        thunkSetLastError(87); // ERROR_INVALID_PARAMETER
        return 0;
    }
    g_named_mutex_lock.lock();
    for (&g_named_mutexes) |*entry| {
        if (entry.mtx) |existing| {
            if (entry.name_len == nm.len and std.mem.eql(u8, entry.name[0..entry.name_len], nm)) {
                _ = existing.ref_count.fetchAdd(1, .acq_rel);
                g_named_mutex_lock.unlock();
                const h = allocSlot(.{ .mutex = existing });
                if (h == INVALID_HANDLE_VALUE) {
                    closeMutexObj(existing);
                    thunkSetLastError(8);
                    return 0;
                }
                return h;
            }
        }
    }
    g_named_mutex_lock.unlock();
    thunkSetLastError(2); // ERROR_FILE_NOT_FOUND
    return 0;
}

pub fn thunkCreateMutexExA(_: ?*anyopaque, name_c: ?[*:0]const u8, flags: u32, _: u32) callconv(win64_cc) usize {
    const nm: ?[]const u8 = if (name_c) |nc| (if (nc[0] != 0) std.mem.span(nc) else null) else null;
    return createMutexInternal((flags & 0x1) != 0, nm);
}

pub fn thunkCreateMutexA(sec: ?*anyopaque, initial_owner: i32, name_c: ?[*:0]const u8) callconv(win64_cc) usize {
    return thunkCreateMutexExA(sec, name_c, if (initial_owner != 0) 1 else 0, 0x001F0001);
}

pub fn thunkCreateMutexExW(_: ?*anyopaque, name_w: ?[*:0]const u16, flags: u32, _: u32) callconv(win64_cc) usize {
    var name_utf8: ?[]u8 = null;
    defer if (name_utf8) |n| std.heap.c_allocator.free(n);
    if (name_w) |wn| {
        if (wn[0] != 0) {
            name_utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, wn) catch return 0;
        }
    }
    return createMutexInternal((flags & 0x1) != 0, name_utf8);
}

pub fn thunkCreateMutexW(sec: ?*anyopaque, initial_owner: i32, name_w: ?[*:0]const u16) callconv(win64_cc) usize {
    return thunkCreateMutexExW(sec, name_w, if (initial_owner != 0) 1 else 0, 0x001F0001);
}

pub fn thunkOpenMutexA(_: u32, _: i32, name_c: ?[*:0]const u8) callconv(win64_cc) usize {
    const nc = name_c orelse {
        thunkSetLastError(87);
        return 0;
    };
    return openMutexInternal(std.mem.span(nc));
}

pub fn thunkOpenMutexW(_: u32, _: i32, name_w: ?[*:0]const u16) callconv(win64_cc) usize {
    const wn = name_w orelse {
        thunkSetLastError(87);
        return 0;
    };
    const nm = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, wn) catch {
        thunkSetLastError(8);
        return 0;
    };
    defer std.heap.c_allocator.free(nm);
    return openMutexInternal(nm);
}

pub fn thunkReleaseMutex(h: usize) callconv(win64_cc) i32 {
    switch (getSlot(h) orelse {
        thunkSetLastError(6); // ERROR_INVALID_HANDLE
        return 0;
    }) {
        .mutex => |mtx| {
            const cur_tid = thunkGetCurrentThreadId();
            if (mtx.owner_tid.load(.acquire) != cur_tid) {
                thunkSetLastError(288); // ERROR_NOT_OWNER
                return 0;
            }
            if (mtx.recursion_count > 1) {
                mtx.recursion_count -= 1;
                return 1;
            }
            mtx.recursion_count = 0;
            mtx.owner_tid.store(0, .seq_cst);
            if (mtx.waiters.load(.seq_cst) != 0) {
                futexWakeU32(&mtx.owner_tid.raw, 1);
            }
            notifyMultiWaiters();
            return 1;
        },
        else => {
            thunkSetLastError(6);
            return 0;
        },
    }
}

pub fn thunkSignalObjectAndWait(h_signal: usize, h_wait: usize, timeout_ms: u32, _: i32) callconv(win64_cc) u32 {
    switch (getSlot(h_signal) orelse return WAIT_FAILED) {
        .event => {
            if (thunkSetEvent(h_signal) == 0) return WAIT_FAILED;
        },
        .semaphore => {
            if (releaseSemaphoreHandle(h_signal, 1, null) == 0) return WAIT_FAILED;
        },
        .mutex => {
            if (thunkReleaseMutex(h_signal) == 0) return WAIT_FAILED;
        },
        else => return WAIT_FAILED,
    }
    return thunkWaitForSingleObject(h_wait, timeout_ms);
}

var g_next_reg_wait_handle = std.atomic.Value(usize).init(0x7E000001);

pub fn thunkRegisterWaitForSingleObject(
    out_wait_handle: ?*usize,
    _: usize,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: u32,
) callconv(win64_cc) i32 {
    if (out_wait_handle) |out| {
        out.* = g_next_reg_wait_handle.fetchAdd(1, .monotonic);
    }
    return 1;
}

pub fn thunkUnregisterWait(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkUnregisterWaitEx(_: usize, completion_event: usize) callconv(win64_cc) i32 {
    if (completion_event != 0 and completion_event != INVALID_HANDLE_VALUE) {
        _ = thunkSetEvent(completion_event);
    }
    return 1;
}

pub fn thunkSleep(ms: u32) callconv(win64_cc) void {
    const pon = profEnabled();
    const t0 = if (pon) profNowNs() else 0;
    defer if (pon) profRecord(if (ms == 0) .sleep0 else .sleep_pos, profNowNs() -| t0);
    if (ms > 0 and traceShutdownEnabled() and isMainThread()) {
        const n = g_main_sleep_streak.fetchAdd(1, .monotonic) + 1;
        if (n == 300) {
            std.debug.print("vodka-sleep-loop: 300x Sleep({d}) tid={d} ret=0x{x}\n", .{
                ms, thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
    }
    if (ms == 0) {
        _ = sched_yield();
        return;
    }
    const req = Timespec{
        .tv_sec = @intCast(ms / 1000),
        .tv_nsec = @intCast((ms % 1000) * 1_000_000),
    };
    _ = nanosleep(&req, null);
}

pub fn thunkWaitForSingleObject(h: usize, timeout_ms: u32) callconv(win64_cc) u32 {
    const pon = profEnabled();
    const t0 = if (pon) profNowNs() else 0;
    defer if (pon) profRecord(.wfso, profNowNs() -| t0);
    if (proc_thunks.isProcessHandle(h)) {
        return proc_thunks.waitProcessHandle(h, timeout_ms);
    }
    const slot = getSlot(h) orelse return WAIT_FAILED;
    const deadline: i64 = if (timeout_ms == INFINITE or timeout_ms == 0) 0 else nowMonoMs() + @as(i64, timeout_ms);
    const trace_stall = timeout_ms == INFINITE and traceShutdownEnabled() and (slot == .thread or isShuttingDown() or isMainThread());
    var wait_start_ms: i64 = if (trace_stall) nowMonoMs() else 0;
    var stall_logged = false;
    while (true) {
        var wait_ptr: ?*const u32 = null;
        var expected: u32 = 0;
        switch (slot) {
            .event => |ev| {
                if (ev.manual_reset) {
                    if (ev.signaled.load(.acquire) != 0) return WAIT_OBJECT_0;
                } else {
                    if (ev.signaled.cmpxchgStrong(1, 0, .acq_rel, .monotonic) == null) return WAIT_OBJECT_0;
                }
                wait_ptr = &ev.signaled.raw;
                expected = 0;
            },
            .semaphore => |sem| {
                while (true) {
                    const cur = sem.count.load(.acquire);
                    if (cur <= 0) {
                        wait_ptr = @ptrCast(&sem.count.raw);
                        expected = @bitCast(cur);
                        break;
                    }
                    if (sem.count.cmpxchgWeak(cur, cur - 1, .acq_rel, .monotonic) == null) return WAIT_OBJECT_0;
                }
            },
            .mutex => |mtx| {
                const cur_tid = thunkGetCurrentThreadId();
                while (true) {
                    const owner = mtx.owner_tid.load(.acquire);
                    if (owner == cur_tid) {
                        mtx.recursion_count += 1;
                        return WAIT_OBJECT_0;
                    }
                    if (owner != 0) {
                        wait_ptr = &mtx.owner_tid.raw;
                        expected = owner;
                        break;
                    }
                    if (mtx.owner_tid.cmpxchgWeak(0, cur_tid, .acq_rel, .acquire) == null) {
                        mtx.recursion_count = 1;
                        return WAIT_OBJECT_0;
                    }
                }
            },
            .thread => |th| {
                if (th.done.load(.acquire) != 0) return WAIT_OBJECT_0;
                wait_ptr = &th.done.raw;
                expected = 0;
            },
            else => return WAIT_FAILED,
        }
        if (timeout_ms == 0) return WAIT_TIMEOUT;
        var rem_opt: ?u32 = null;
        if (timeout_ms != INFINITE) {
            const rem = deadline - nowMonoMs();
            if (rem <= 0) {
                if (timeout_ms > 0 and traceShutdownEnabled() and isMainThread()) {
                    const prev_h = g_main_poll_handle.swap(h, .monotonic);
                    const n = if (prev_h == h) g_main_poll_streak.fetchAdd(1, .monotonic) + 1 else blk: {
                        g_main_poll_streak.store(1, .monotonic);
                        break :blk @as(u32, 1);
                    };
                    if (n == 300) {
                        std.debug.print("vodka-wait-poll: 300x timeout h=0x{x} tag={s} timeout={d} tid={d} ret=0x{x}\n", .{
                            h, @tagName(slot), timeout_ms, thunkGetCurrentThreadId(), @returnAddress(),
                        });
                    }
                }
                return WAIT_TIMEOUT;
            }
            rem_opt = @intCast(@min(rem, std.math.maxInt(u32) - 1));
        } else if ((trace_stall or isShuttingDown()) and !stall_logged) {
            if (wait_start_ms == 0) wait_start_ms = nowMonoMs();
            rem_opt = 3000;
        }
        if (wait_ptr) |wp| {
            const waiter_counter: ?*std.atomic.Value(u32) = switch (slot) {
                .event => |ev| &ev.waiters,
                .semaphore => |sem| &sem.waiters,
                .mutex => |mtx| &mtx.waiters,
                else => null,
            };
            if (waiter_counter) |wc| {
                _ = wc.fetchAdd(1, .seq_cst);
            }
            defer if (waiter_counter) |wc| {
                _ = wc.fetchSub(1, .release);
            };
            // Re-check after registering as waiter (Dekker store-load ordering prevents lost wakeups).
            const still_unsignaled = switch (slot) {
                .event => |ev| ev.signaled.load(.seq_cst) == 0,
                .semaphore => |sem| sem.count.load(.seq_cst) <= 0,
                .mutex => |mtx| mtx.owner_tid.load(.seq_cst) == expected,
                .thread => |th| th.done.load(.seq_cst) == 0,
                else => true,
            };
            if (still_unsignaled) {
                futexWaitU32(wp, expected, rem_opt);
            }
            if ((trace_stall or isShuttingDown()) and !stall_logged and wait_start_ms != 0 and nowMonoMs() - wait_start_ms >= 2900) {
                stall_logged = true;
                if (slot == .thread) {
                    const th = slot.thread;
                    std.debug.print("vodka-wait: >3s on h=0x{x} tag=thread tid={d} target_tid={d} start=0x{x} ret=0x{x}\n", .{ h, thunkGetCurrentThreadId(), th.tid, th.start_addr, @returnAddress() });
                } else if (slot == .mutex) {
                    const mtx = slot.mutex;
                    std.debug.print("vodka-wait: >3s on h=0x{x} tag=mutex tid={d} owner_tid={d} rec={d} ret=0x{x}\n", .{ h, thunkGetCurrentThreadId(), mtx.owner_tid.load(.acquire), mtx.recursion_count, @returnAddress() });
                } else {
                    std.debug.print("vodka-wait: >3s on h=0x{x} tag={s} tid={d} ret=0x{x}\n", .{ h, @tagName(slot), thunkGetCurrentThreadId(), @returnAddress() });
                }
            }
        } else {
            const step = Timespec{ .tv_sec = 0, .tv_nsec = 1_000_000 };
            _ = nanosleep(&step, null);
        }
    }
}

var g_cmdline_a: [4096]u8 = @splat(0);
var g_cmdline_w: [4096]u16 = @splat(0);
var g_cmdline_set: bool = false;

pub fn setProcessCommandLine(cmdline_utf8: []const u8) void {
    const n = @min(cmdline_utf8.len, g_cmdline_a.len - 1);
    @memcpy(g_cmdline_a[0..n], cmdline_utf8[0..n]);
    g_cmdline_a[n] = 0;
    for (0..n) |i| g_cmdline_w[i] = cmdline_utf8[i];
    g_cmdline_w[n] = 0;
    g_cmdline_set = true;
}

pub fn thunkGetCommandLineA() callconv(win64_cc) [*:0]const u8 {
    if (!g_cmdline_set) setProcessCommandLine("vodka.exe");
    return @ptrCast(&g_cmdline_a);
}

pub fn thunkGetCommandLineW() callconv(win64_cc) [*:0]const u16 {
    if (!g_cmdline_set) setProcessCommandLine("vodka.exe");
    return @ptrCast(&g_cmdline_w);
}

pub fn fallbackWinEnvVar(name: []const u8) ?[:0]const u8 {
    if (std.ascii.eqlIgnoreCase(name, "USERPROFILE")) return "C:\\users\\steamuser";
    if (std.ascii.eqlIgnoreCase(name, "LOCALAPPDATA")) return "C:\\users\\steamuser\\AppData\\Local";
    if (std.ascii.eqlIgnoreCase(name, "APPDATA")) return "C:\\users\\steamuser\\AppData\\Roaming";
    if (std.ascii.eqlIgnoreCase(name, "TEMP") or std.ascii.eqlIgnoreCase(name, "TMP")) return "Z:\\tmp";
    if (std.ascii.eqlIgnoreCase(name, "SystemRoot") or std.ascii.eqlIgnoreCase(name, "WINDIR")) return "C:\\Windows";
    if (std.ascii.eqlIgnoreCase(name, "ProgramData") or std.ascii.eqlIgnoreCase(name, "ALLUSERSPROFILE")) return "C:\\ProgramData";
    if (std.ascii.eqlIgnoreCase(name, "ProgramFiles")) return "C:\\Program Files";
    if (std.ascii.eqlIgnoreCase(name, "ProgramFiles(x86)")) return "C:\\Program Files (x86)";
    if (std.ascii.eqlIgnoreCase(name, "PUBLIC")) return "C:\\users\\Public";
    if (std.ascii.eqlIgnoreCase(name, "USERNAME")) return "steamuser";
    if (std.ascii.eqlIgnoreCase(name, "COMPUTERNAME")) return "VODKA-PC";
    if (std.ascii.eqlIgnoreCase(name, "HOMEDRIVE")) return "C:";
    if (std.ascii.eqlIgnoreCase(name, "HOMEPATH")) return "\\users\\steamuser";
    return null;
}

pub fn thunkGetEnvironmentVariableA(name_c: ?[*:0]const u8, buf: ?[*]u8, size: u32) callconv(win64_cc) u32 {
    const n = name_c orelse return 0;
    const name_s = std.mem.span(n);
    const val: []const u8 = if (getenv(n)) |val_c|
        std.mem.span(val_c)
    else if (fallbackWinEnvVar(name_s)) |fb|
        fb
    else {
        if (std.c.getenv("VODKA_TRACE_API") != null) {
            std.debug.print("vodka-api: GetEnvironmentVariableA(\"{s}\") -> 0\n", .{name_s});
        }
        thunkSetLastError(203); // ERROR_ENVVAR_NOT_FOUND
        return 0;
    };
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetEnvironmentVariableA(\"{s}\") -> \"{s}\"\n", .{ name_s, val });
    }
    if (buf == null or size == 0) return @intCast(val.len + 1);
    if (size <= val.len) return @intCast(val.len + 1);
    @memcpy(buf.?[0..val.len], val);
    buf.?[val.len] = 0;
    return @intCast(val.len);
}

pub fn thunkGetEnvironmentVariableW(name_w: ?[*:0]const u16, buf: ?[*]u16, size: u32) callconv(win64_cc) u32 {
    const w = name_w orelse return 0;
    const name_u = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return 0;
    defer std.heap.c_allocator.free(name_u);
    const name_z = std.heap.c_allocator.dupeSentinel(u8, name_u, 0) catch return 0;
    defer std.heap.c_allocator.free(name_z);
    const val: []const u8 = if (getenv(name_z.ptr)) |val_c|
        std.mem.span(val_c)
    else if (fallbackWinEnvVar(name_u)) |fb|
        fb
    else {
        if (std.c.getenv("VODKA_TRACE_API") != null) {
            std.debug.print("vodka-api: GetEnvironmentVariableW(\"{s}\") -> 0\n", .{name_u});
        }
        thunkSetLastError(203);
        return 0;
    };
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetEnvironmentVariableW(\"{s}\") -> \"{s}\"\n", .{ name_u, val });
    }
    if (buf == null or size == 0 or size <= val.len) return @intCast(val.len + 1);
    for (val, 0..) |c, i| buf.?[i] = c;
    buf.?[val.len] = 0;
    return @intCast(val.len);
}

pub fn thunkSetEnvironmentVariableA(name_c: ?[*:0]const u8, val_c: ?[*:0]const u8) callconv(win64_cc) i32 {
    const n = name_c orelse return 0;
    if (val_c) |v| {
        return if (setenv(n, v, 1) == 0) 1 else 0;
    }
    return if (unsetenv(n) == 0) 1 else 0;
}

pub fn thunkGetCurrentDirectoryA(cap: u32, buf: ?[*]u8) callconv(win64_cc) u32 {
    var cwd_buf: [2048]u8 = @splat(0);
    if (getcwd(&cwd_buf, cwd_buf.len) == null) return 0;
    const cwd = std.mem.span(@as([*:0]const u8, @ptrCast(&cwd_buf)));
    const win_path = path_mod.posixToWin32Alloc(std.heap.c_allocator, cwd, null) catch return 0;
    defer std.heap.c_allocator.free(win_path);
    if (buf == null or cap <= win_path.len) return @intCast(win_path.len + 1);
    @memcpy(buf.?[0..win_path.len], win_path);
    buf.?[win_path.len] = 0;
    return @intCast(win_path.len);
}

pub fn thunkSetCurrentDirectoryA(path_c: ?[*:0]const u8) callconv(win64_cc) i32 {
    const p = path_c orelse return 0;
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, std.mem.span(p), null) catch return 0;
    defer std.heap.c_allocator.free(posix);
    return if (chdir(posix.ptr) == 0) 1 else 0;
}

pub fn thunkGetComputerNameA(buf: ?[*]u8, size_ptr: ?*u32) callconv(win64_cc) i32 {
    const sp = size_ptr orelse return 0;
    var host_buf: [256]u8 = @splat(0);
    if (gethostname(&host_buf, host_buf.len - 1) != 0) {
        @memcpy(host_buf[0..5], "vodka");
    }
    const host = std.mem.span(@as([*:0]const u8, @ptrCast(&host_buf)));
    if (buf == null or sp.* <= host.len) {
        sp.* = @intCast(host.len + 1);
        return 0;
    }
    @memcpy(buf.?[0..host.len], host);
    buf.?[host.len] = 0;
    sp.* = @intCast(host.len);
    return 1;
}

pub fn thunkGetComputerNameW(buf: ?[*]u16, size_ptr: ?*u32) callconv(win64_cc) i32 {
    const sp = size_ptr orelse return 0;
    var host_buf: [256]u8 = @splat(0);
    if (gethostname(&host_buf, host_buf.len - 1) != 0) {
        @memcpy(host_buf[0..5], "vodka");
    }
    const host = std.mem.span(@as([*:0]const u8, @ptrCast(&host_buf)));
    if (buf == null or sp.* <= host.len) {
        sp.* = @intCast(host.len + 1);
        return 0;
    }
    for (host, 0..) |c, i| buf.?[i] = c;
    buf.?[host.len] = 0;
    sp.* = @intCast(host.len);
    return 1;
}

pub fn thunkWriteConsoleW(h: usize, buf: ?[*]const u16, n_chars: u32, written: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    const b = buf orelse return 0;
    const fd: c_int = switch (h) {
        0x11 => 1,
        0x12 => 2,
        else => 1,
    };
    var tmp: [1024]u8 = undefined;
    var out_n: usize = 0;
    const count = @min(@as(usize, n_chars), tmp.len);
    for (0..count) |i| {
        tmp[out_n] = if (b[i] < 128) @intCast(b[i]) else '?';
        out_n += 1;
    }
    const n = write(fd, &tmp, out_n);
    if (n < 0) return 0;
    if (written) |w| w.* = @intCast(n);
    return 1;
}

pub fn thunkGetOEMCP() callconv(win64_cc) u32 {
    return 65001; // UTF-8
}

pub fn resolveOsThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "GetStdHandle", @intFromPtr(&thunkGetStdHandle) },
        .{ "GetLastError", @intFromPtr(&thunkGetLastError) },
        .{ "SetLastError", @intFromPtr(&thunkSetLastError) },
        .{ "GetVersion", @intFromPtr(&thunkGetVersion) },
        .{ "GetCurrentProcessId", @intFromPtr(&thunkGetCurrentProcessId) },
        .{ "GetCurrentThreadId", @intFromPtr(&thunkGetCurrentThreadId) },
        .{ "GetThreadId", @intFromPtr(&thunkGetThreadId) },
        .{ "ExitProcess", @intFromPtr(&thunkExitProcess) },
        .{ "CreateFileA", @intFromPtr(&thunkCreateFileA) },
        .{ "CreateFileW", @intFromPtr(&thunkCreateFileW) },
        .{ "ReadFile", @intFromPtr(&thunkReadFile) },
        .{ "WriteFile", @intFromPtr(&thunkWriteFile) },
        .{ "SetFilePointer", @intFromPtr(&thunkSetFilePointer) },
        .{ "DeleteFileA", @intFromPtr(&thunkDeleteFileA) },
        .{ "DeleteFileW", @intFromPtr(&thunkDeleteFileW) },
        .{ "GetFileAttributesA", @intFromPtr(&thunkGetFileAttributesA) },
        .{ "CreateDirectoryA", @intFromPtr(&thunkCreateDirectoryA) },
        .{ "CloseHandle", @intFromPtr(&thunkCloseHandle) },
        .{ "GetProcessHeap", @intFromPtr(&thunkGetProcessHeap) },
        .{ "HeapCreate", @intFromPtr(&thunkHeapCreate) },
        .{ "HeapAlloc", @intFromPtr(&thunkHeapAlloc) },
        .{ "HeapReAlloc", @intFromPtr(&thunkHeapReAlloc) },
        .{ "HeapFree", @intFromPtr(&thunkHeapFree) },
        .{ "VirtualAlloc", @intFromPtr(&thunkVirtualAlloc) },
        .{ "VirtualAllocEx", @intFromPtr(&thunkVirtualAllocEx) },
        .{ "VirtualFree", @intFromPtr(&thunkVirtualFree) },
        .{ "VirtualFreeEx", @intFromPtr(&thunkVirtualFreeEx) },
        .{ "VirtualProtect", @intFromPtr(&thunkVirtualProtect) },
        .{ "VirtualProtectEx", @intFromPtr(&thunkVirtualProtectEx) },
        .{ "CreateThread", @intFromPtr(&thunkCreateThread) },
        .{ "TerminateThread", @intFromPtr(&thunkTerminateThread) },
        .{ "CreateEventA", @intFromPtr(&thunkCreateEventA) },
        .{ "CreateMutexA", @intFromPtr(&thunkCreateMutexA) },
        .{ "CreateMutexW", @intFromPtr(&thunkCreateMutexW) },
        .{ "CreateMutexExA", @intFromPtr(&thunkCreateMutexExA) },
        .{ "CreateMutexExW", @intFromPtr(&thunkCreateMutexExW) },
        .{ "OpenMutexA", @intFromPtr(&thunkOpenMutexA) },
        .{ "OpenMutexW", @intFromPtr(&thunkOpenMutexW) },
        .{ "ReleaseMutex", @intFromPtr(&thunkReleaseMutex) },
        .{ "SetEvent", @intFromPtr(&thunkSetEvent) },
        .{ "ResetEvent", @intFromPtr(&thunkResetEvent) },
        .{ "PulseEvent", @intFromPtr(&thunkPulseEvent) },
        .{ "SignalObjectAndWait", @intFromPtr(&thunkSignalObjectAndWait) },
        .{ "RegisterWaitForSingleObject", @intFromPtr(&thunkRegisterWaitForSingleObject) },
        .{ "UnregisterWait", @intFromPtr(&thunkUnregisterWait) },
        .{ "UnregisterWaitEx", @intFromPtr(&thunkUnregisterWaitEx) },
        .{ "WaitForSingleObject", @intFromPtr(&thunkWaitForSingleObject) },
        .{ "Sleep", @intFromPtr(&thunkSleep) },
        .{ "GetCommandLineA", @intFromPtr(&thunkGetCommandLineA) },
        .{ "GetCommandLineW", @intFromPtr(&thunkGetCommandLineW) },
        .{ "GetEnvironmentVariableA", @intFromPtr(&thunkGetEnvironmentVariableA) },
        .{ "GetEnvironmentVariableW", @intFromPtr(&thunkGetEnvironmentVariableW) },
        .{ "SetEnvironmentVariableA", @intFromPtr(&thunkSetEnvironmentVariableA) },
        .{ "GetCurrentDirectoryA", @intFromPtr(&thunkGetCurrentDirectoryA) },
        .{ "SetCurrentDirectoryA", @intFromPtr(&thunkSetCurrentDirectoryA) },
        .{ "GetComputerNameA", @intFromPtr(&thunkGetComputerNameA) },
        .{ "GetComputerNameW", @intFromPtr(&thunkGetComputerNameW) },
        .{ "WriteConsoleW", @intFromPtr(&thunkWriteConsoleW) },
        .{ "GetOEMCP", @intFromPtr(&thunkGetOEMCP) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

fn testExitThreadEntry(param: u64) callconv(win64_cc) usize {
    _ = param;
    exitCurrentThread(42);
}

test "OS thunks map file, heap, event, and thread primitives" {
    try std.testing.expect(resolveOsThunk("CreateFileW") != null);
    try std.testing.expect(resolveOsThunk("CreateThread") != null);
    try std.testing.expect(resolveOsThunk("WaitForSingleObject") != null);
    try std.testing.expect(resolveOsThunk("HeapAlloc") != null);
    try std.testing.expect(resolveOsThunk("VirtualAlloc") != null);

    var tid: u32 = 0;
    const th = thunkCreateThread(null, 0, @intFromPtr(&testExitThreadEntry), 0, 0, &tid);
    try std.testing.expect(th != 0);
    try std.testing.expectEqual(WAIT_OBJECT_0, thunkWaitForSingleObject(th, 2000));
    const exit_code: u32 = switch (getSlot(th).?) {
        .thread => |t| t.exit_code.load(.acquire),
        else => unreachable,
    };
    try std.testing.expectEqual(@as(u32, 42), exit_code);
    try std.testing.expectEqual(@as(i32, 1), thunkCloseHandle(th));
}

fn testEventPingPongWorker(param: u64) callconv(win64_cc) usize {
    const pair: *[2]usize = @ptrFromInt(param);
    for (0..100) |_| {
        if (thunkWaitForSingleObject(pair[0], 5000) != WAIT_OBJECT_0) exitCurrentThread(1);
        _ = thunkSetEvent(pair[1]);
    }
    exitCurrentThread(0);
}

test "Event Dekker waiter tracking has zero lost wakeups and Sleep(0) yields cleanly" {
    thunkSleep(0);
    const ev_ping = thunkCreateEventA(null, 0, 0, null);
    const ev_pong = thunkCreateEventA(null, 0, 0, null);
    try std.testing.expect(ev_ping != 0 and ev_pong != 0);
    defer _ = thunkCloseHandle(ev_ping);
    defer _ = thunkCloseHandle(ev_pong);

    // Uncontended SetEvent (0 waiters) followed by immediate acquire must succeed without syscall stall.
    try std.testing.expectEqual(@as(i32, 1), thunkSetEvent(ev_ping));
    try std.testing.expectEqual(WAIT_OBJECT_0, thunkWaitForSingleObject(ev_ping, 0));

    var pair = [2]usize{ ev_ping, ev_pong };
    const th = thunkCreateThread(null, 0, @intFromPtr(&testEventPingPongWorker), @intFromPtr(&pair), 0, null);
    try std.testing.expect(th != 0);
    defer _ = thunkCloseHandle(th);

    for (0..100) |_| {
        try std.testing.expectEqual(@as(i32, 1), thunkSetEvent(ev_ping));
        try std.testing.expectEqual(WAIT_OBJECT_0, thunkWaitForSingleObject(ev_pong, 5000));
    }
    try std.testing.expectEqual(WAIT_OBJECT_0, thunkWaitForSingleObject(th, 5000));
}

const SuspendTestCtx = struct {
    ready: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    stop: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    sentinel_addr: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
};

noinline fn testSuspendWorkerDeep(st: *SuspendTestCtx) void {
    var pad: [12288]u8 = @splat(0x5A);
    std.mem.doNotOptimizeAway(&pad);
    var sentinel: u64 = 0x1337_CAFE_BABE_F00D;
    std.mem.doNotOptimizeAway(&sentinel);
    st.sentinel_addr.store(@intFromPtr(&sentinel), .release);
    st.ready.store(1, .release);
    while (st.stop.load(.acquire) == 0) {
        thunkSleep(1);
    }
    std.mem.doNotOptimizeAway(&sentinel);
}

fn testSuspendWorkerEntry(param: u64) callconv(win64_cc) usize {
    const st: *SuspendTestCtx = @ptrFromInt(param);
    testSuspendWorkerDeep(st);
    exitCurrentThread(0);
}

test "SuspendThread, GetThreadContext, and ResumeThread capture real deep-stack Rsp and GC roots" {
    if ((builtin.os.tag != .linux and builtin.os.tag != .freebsd) or builtin.cpu.arch != .x86_64) return;
    var st = SuspendTestCtx{};
    const th = thunkCreateThread(null, 0, @intFromPtr(&testSuspendWorkerEntry), @intFromPtr(&st), 0, null);
    try std.testing.expect(th != 0);
    defer _ = thunkCloseHandle(th);

    while (st.ready.load(.acquire) == 0) thunkSleep(1);

    const prev_susp = suspendThread(th);
    try std.testing.expectEqual(@as(u32, 0), prev_susp);

    var ctx = seh.Context64{};
    try std.testing.expect(getThreadContext(th, &ctx));
    const top = getThreadStackTop(th) orelse unreachable;
    const s_addr = st.sentinel_addr.load(.acquire);

    // Captured Rsp must cover the deep >12 KiB stack frame where Boehm GC scans for live roots.
    try std.testing.expect(ctx.Rsp != 0);
    try std.testing.expect(ctx.Rsp <= s_addr);
    try std.testing.expect(s_addr < top);
    try std.testing.expectEqual(@as(u64, 0x1337_CAFE_BABE_F00D), @as(*const u64, @ptrFromInt(s_addr)).*);

    const prev_res = resumeThread(th);
    try std.testing.expectEqual(@as(u32, 1), prev_res);

    st.stop.store(1, .release);
    try std.testing.expectEqual(WAIT_OBJECT_0, thunkWaitForSingleObject(th, 5000));
}
