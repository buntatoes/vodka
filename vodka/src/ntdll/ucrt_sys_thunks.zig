// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Win32, UCRT, DirectSound, XInput, GDI, User32, OLE, SetupAPI, Crypt32,
// Threadpool, and Fiber runtime thunks for libvodka_ntdll.so.

const std = @import("std");
const builtin = @import("builtin");
const dll_domain = @import("dll_domain.zig");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");
const teb = @import("teb.zig");
const proc_thunks = @import("proc_thunks.zig");
const reg_thunks = @import("reg_thunks.zig");
const gui_thunks = @import("gui_thunks.zig");
const dxgi_crt_thunks = @import("dxgi_crt_thunks.zig");
const net_input_thunks = @import("net_input_thunks.zig");
const audio_thunks = @import("audio_thunks.zig");
const cpu_topology = @import("cpu_topology.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
const linux = std.os.linux;

// ============================================================================
// Common Constants & C Library Bindings
// ============================================================================

const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const INFINITE: u32 = 0xFFFFFFFF;
const WAIT_OBJECT_0: u32 = 0x00000000;
const WAIT_TIMEOUT: u32 = 0x00000102;
const WAIT_FAILED: u32 = 0xFFFFFFFF;

const ERROR_SUCCESS: u32 = 0;
const ERROR_FILE_NOT_FOUND: u32 = 2;
const ERROR_INVALID_HANDLE: u32 = 6;
const ERROR_NOT_ENOUGH_MEMORY: u32 = 8;
const ERROR_NOT_SUPPORTED: u32 = 50;
const ERROR_INVALID_PARAMETER: u32 = 87;
const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
const ERROR_ALREADY_EXISTS: u32 = 183;
const ERROR_NO_MORE_ITEMS: u32 = 259;
const ERROR_NO_TOKEN: u32 = 1008;
const ERROR_DEVICE_NOT_CONNECTED: u32 = 1167;
const ERROR_NOT_FOUND: u32 = 1168;
const ERROR_ALREADY_FIBER: u32 = 1280;
const ERROR_NOT_A_FIBER: u32 = 1281;

const S_OK: i32 = 0;
const S_FALSE: i32 = 1;
const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
const E_POINTER: i32 = @bitCast(@as(u32, 0x80004003));
const E_FAIL: i32 = @bitCast(@as(u32, 0x80004005));
const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
const CO_E_CLASSSTRING: i32 = @bitCast(@as(u32, 0x800401F3));
const SEC_E_UNSUPPORTED_FUNCTION: i32 = @bitCast(@as(u32, 0x80090302));

const STATUS_SUCCESS: i32 = 0;
const STATUS_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0xC0000023));
const STATUS_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0xC000000D));

const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const PROT_EXEC: c_int = 4;
const MAP_SHARED: c_int = 1;
const MAP_PRIVATE: c_int = 2;
const MAP_ANONYMOUS: c_int = 0x20;
const MAP_FAILED: usize = std.math.maxInt(usize);

const AT_FDCWD: c_int = -100;
const AT_EMPTY_PATH: c_int = 0x1000;
const STATX_BASIC_STATS: u32 = 0x07ff;
const CLOCK_MONOTONIC: c_int = 1;
const CLOCK_REALTIME: c_int = 0;

const FILETIME_EPOCH_DIFF_SECS: i64 = 11644473600;
const TICKS_PER_SEC: i64 = 10_000_000;

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };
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

const PthreadT = usize;
const PthreadStartFn = *const fn (?*anyopaque) callconv(.c) ?*anyopaque;

const LibcTm = extern struct {
    tm_sec: c_int,
    tm_min: c_int,
    tm_hour: c_int,
    tm_mday: c_int,
    tm_mon: c_int,
    tm_year: c_int,
    tm_wday: c_int,
    tm_yday: c_int,
    tm_isdst: c_int,
    tm_gmtoff: c_long,
    tm_zone: ?[*:0]const u8,
};

const WinTm = extern struct {
    tm_sec: i32,
    tm_min: i32,
    tm_hour: i32,
    tm_mday: i32,
    tm_mon: i32,
    tm_year: i32,
    tm_wday: i32,
    tm_yday: i32,
    tm_isdst: i32,
};

const FileTime = extern struct {
    dwLowDateTime: u32,
    dwHighDateTime: u32,
};

const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,
};

const Rect = extern struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
};

const Point = extern struct {
    x: i32,
    y: i32,
};

const Size = extern struct {
    cx: i32,
    cy: i32,
};

extern "c" fn malloc(size: usize) ?*anyopaque;
extern "c" fn calloc(nmemb: usize, size: usize) ?*anyopaque;
extern "c" fn realloc(ptr: ?*anyopaque, size: usize) ?*anyopaque;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn malloc_usable_size(ptr: ?*anyopaque) usize;
extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn munmap(addr: *anyopaque, len: usize) c_int;
extern "c" fn pthread_create(thread: *PthreadT, attr: ?*const anyopaque, start_routine: PthreadStartFn, arg: ?*anyopaque) c_int;
extern "c" fn pthread_detach(thread: PthreadT) c_int;
extern "c" fn pthread_join(thread: PthreadT, retval: ?*?*anyopaque) c_int;
extern "c" fn pthread_exit(retval: ?*anyopaque) noreturn;
extern "c" fn sched_yield() c_int;
extern "c" fn sched_getcpu() c_int;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn getpid() c_int;
extern "c" fn getrandom(buf: [*]u8, buflen: usize, flags: c_uint) isize;
extern "c" fn access(pathname: [*:0]const u8, mode: c_int) c_int;
extern "c" fn unlink(pathname: [*:0]const u8) c_int;
extern "c" fn mkdir(pathname: [*:0]const u8, mode: u32) c_int;
extern "c" fn link(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
extern "c" fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int;
extern "c" fn chdir(path: [*:0]const u8) c_int;
extern "c" fn readlink(pathname: [*:0]const u8, buf: [*]u8, bufsiz: usize) isize;
extern "c" fn ftruncate(fd: c_int, length: i64) c_int;
extern "c" fn lseek(fd: c_int, offset: i64, whence: c_int) i64;
extern "c" fn isatty(fd: c_int) c_int;
extern "c" fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: *Statx) c_int;
extern "c" fn rename(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
extern "c" fn remove(pathname: [*:0]const u8) c_int;
extern "c" fn putenv(string: [*:0]u8) c_int;
extern "c" fn setenv(name: [*:0]const u8, val: [*:0]const u8, overwrite: c_int) c_int;
extern "c" fn unsetenv(name: [*:0]const u8) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn fopen(path: [*:0]const u8, mode: [*:0]const u8) ?*anyopaque;
extern "c" fn fclose(stream: *anyopaque) c_int;
extern "c" fn fread(ptr: *anyopaque, size: usize, nmemb: usize, stream: *anyopaque) usize;
extern "c" fn fwrite(ptr: *const anyopaque, size: usize, nmemb: usize, stream: *anyopaque) usize;
extern "c" fn fflush(stream: ?*anyopaque) c_int;
extern "c" fn fgets(s: [*]u8, size: c_int, stream: *anyopaque) ?[*]u8;
extern "c" fn fputs(s: [*:0]const u8, stream: *anyopaque) c_int;
extern "c" fn fgetc(stream: *anyopaque) c_int;
extern "c" fn fputc(c: c_int, stream: *anyopaque) c_int;
extern "c" fn feof(stream: *anyopaque) c_int;
extern "c" fn ferror(stream: *anyopaque) c_int;
extern "c" fn clearerr(stream: *anyopaque) void;
extern "c" fn fseek(stream: *anyopaque, offset: c_long, whence: c_int) c_int;
extern "c" fn fseeko(stream: *anyopaque, offset: i64, whence: c_int) c_int;
extern "c" fn ftell(stream: *anyopaque) c_long;
extern "c" fn ftello(stream: *anyopaque) i64;
extern "c" fn rewind(stream: *anyopaque) void;
extern "c" fn setvbuf(stream: *anyopaque, buf: ?[*]u8, mode: c_int, size: usize) c_int;
extern "c" fn fileno(stream: *anyopaque) c_int;
extern "c" fn flockfile(stream: *anyopaque) void;
extern "c" fn funlockfile(stream: *anyopaque) void;
extern "c" fn gmtime_r(timep: *const i64, result: *LibcTm) ?*LibcTm;
extern "c" fn localtime_r(timep: *const i64, result: *LibcTm) ?*LibcTm;
extern "c" fn mktime(tm: *LibcTm) i64;
extern "c" fn tzset() void;
extern "c" fn strftime(s: [*]u8, max: usize, format: [*:0]const u8, tm: *const LibcTm) usize;
extern "c" fn strtod(nptr: [*:0]const u8, endptr: ?*?[*]u8) f64;
extern "c" fn strtof(nptr: [*:0]const u8, endptr: ?*?[*]u8) f32;
extern "c" fn strtoll(nptr: [*:0]const u8, endptr: ?*?[*]u8, base: c_int) i64;
extern "c" fn strtoull(nptr: [*:0]const u8, endptr: ?*?[*]u8, base: c_int) u64;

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

fn futexWaitNs(addr: *const std.atomic.Value(u32), expected: u32, timeout_ns: ?u64) void {
    if (builtin.os.tag != .linux) return;
    var ts: linux.timespec = undefined;
    const ts_ptr: ?*const linux.timespec = if (timeout_ns) |ns| blk: {
        ts = .{
            .sec = @intCast(ns / 1_000_000_000),
            .nsec = @intCast(ns % 1_000_000_000),
        };
        break :blk &ts;
    } else null;
    _ = linux.futex_4arg(
        @ptrCast(@constCast(&addr.raw)),
        .{ .cmd = .WAIT, .private = true },
        expected,
        ts_ptr,
    );
}

fn futexWake(addr: *const std.atomic.Value(u32), count: u32) void {
    if (builtin.os.tag != .linux) return;
    const clamped: u32 = @min(count, @as(u32, std.math.maxInt(i32)));
    _ = linux.futex_3arg(
        @ptrCast(@constCast(&addr.raw)),
        .{ .cmd = .WAKE, .private = true },
        clamped,
    );
}

fn monotonicNowNs() u64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(CLOCK_MONOTONIC, &ts);
    const sec: u64 = if (ts.tv_sec > 0) @intCast(ts.tv_sec) else 0;
    const nsec: u64 = if (ts.tv_nsec > 0) @intCast(ts.tv_nsec) else 0;
    return sec * 1_000_000_000 + nsec;
}

fn realtimeNowFiletime() i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(CLOCK_REALTIME, &ts);
    return (ts.tv_sec + FILETIME_EPOCH_DIFF_SECS) * TICKS_PER_SEC + @divTrunc(ts.tv_nsec, 100);
}

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn utf16Len(s: [*:0]const u16) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

fn utf16ToPosixAlloc(wpath: [*:0]const u16) ?[:0]u8 {
    const allocator = std.heap.c_allocator;
    const utf8 = path_mod.utf16ZToUtf8Alloc(allocator, wpath) catch return null;
    defer allocator.free(utf8);
    return path_mod.win32ToPosixAlloc(allocator, utf8, null) catch null;
}

fn narrowToPosixAlloc(npath: [*:0]const u8) ?[:0]u8 {
    return path_mod.win32ToPosixAlloc(std.heap.c_allocator, std.mem.span(npath), null) catch null;
}

fn writeUtf8ToUtf16Buf(src: []const u8, dst: [*]u16, dst_cap: usize) usize {
    if (dst_cap == 0) return 0;
    var out_i: usize = 0;
    var i: usize = 0;
    while (i < src.len and out_i + 1 < dst_cap) {
        const seq_len = std.unicode.utf8ByteSequenceLength(src[i]) catch 1;
        const cp: u21 = if (i + seq_len <= src.len)
            (std.unicode.utf8Decode(src[i .. i + seq_len]) catch src[i])
        else
            src[i];
        i += @min(seq_len, src.len - i);
        if (cp <= 0xFFFF) {
            dst[out_i] = @intCast(cp);
            out_i += 1;
        } else if (out_i + 2 < dst_cap) {
            const v = cp - 0x10000;
            dst[out_i] = @intCast(0xD800 + (v >> 10));
            dst[out_i + 1] = @intCast(0xDC00 + (v & 0x3FF));
            out_i += 2;
        } else {
            break;
        }
    }
    dst[out_i] = 0;
    return out_i;
}

// ============================================================================
// Section 1: Win32 Fibers (x86_64 User-Space Context Switching)
// ============================================================================

const FiberStartFn = *const fn (?*anyopaque) callconv(win64_cc) void;

const FiberContext = extern struct {
    rbx: u64 = 0, // 0x00
    rbp: u64 = 0, // 0x08
    r12: u64 = 0, // 0x10
    r13: u64 = 0, // 0x18
    r14: u64 = 0, // 0x20
    r15: u64 = 0, // 0x28
    rsp: u64 = 0, // 0x30
    rip: u64 = 0, // 0x38
    fxsave_area: [512]u8 align(16) = @splat(0), // 0x40 (512-byte 16-byte-aligned FXSAVE64 region)
};

comptime {
    if (@offsetOf(FiberContext, "fxsave_area") != 0x40) @compileError("FiberContext.fxsave_area must be at offset 0x40");
    if (@alignOf(FiberContext) < 16) @compileError("FiberContext must be 16-byte aligned");
}

const Fiber = extern struct {
    // Offset 0 matches Windows FIBER.FiberData so *(void**)GetCurrentFiber() == GetFiberData().
    param: ?*anyopaque = null,
    start_addr: ?*const anyopaque = null,
    stack_base: usize = 0,
    stack_size: usize = 0,
    is_thread_fiber: bool = false,
    ctx: FiberContext align(16) = .{},
};

fn initDefaultFxsave(area: *[512]u8) void {
    @memset(area, 0);
    // Default x87 FCW = 0x037F (offset 0), MXCSR = 0x1F80 (offset 24)
    area[0] = 0x7F;
    area[1] = 0x03;
    area[24] = 0x80;
    area[25] = 0x1F;
}

threadlocal var tls_current_fiber: ?*Fiber = null;
threadlocal var tls_primary_fiber: ?*Fiber = null;

noinline fn callFiberSwitch(from_ctx: *FiberContext, to_ctx: *FiberContext) void {
    if (comptime builtin.cpu.arch != .x86_64) return;
    asm volatile (
        \\ movq %%rbx, 0x00(%%rdi)
        \\ movq %%rbp, 0x08(%%rdi)
        \\ movq %%r12, 0x10(%%rdi)
        \\ movq %%r13, 0x18(%%rdi)
        \\ movq %%r14, 0x20(%%rdi)
        \\ movq %%r15, 0x28(%%rdi)
        \\ movq %%rsp, 0x30(%%rdi)
        \\ leaq 1f(%%rip), %%rax
        \\ movq %%rax, 0x38(%%rdi)
        \\ fxsave64 0x40(%%rdi)
        \\ movq 0x00(%%rsi), %%rbx
        \\ movq 0x08(%%rsi), %%rbp
        \\ movq 0x10(%%rsi), %%r12
        \\ movq 0x18(%%rsi), %%r13
        \\ movq 0x20(%%rsi), %%r14
        \\ movq 0x28(%%rsi), %%r15
        \\ movq 0x30(%%rsi), %%rsp
        \\ fxrstor64 0x40(%%rsi)
        \\ jmpq *0x38(%%rsi)
        \\ 1:
        :
        : [from] "{rdi}" (from_ctx),
          [to] "{rsi}" (to_ctx),
        : .{
          .rax = true,
          .rcx = true,
          .rdx = true,
          .r8 = true,
          .r9 = true,
          .r10 = true,
          .r11 = true,
          .memory = true,
        });
}

fn fiberEntryC() callconv(.c) noreturn {
    const cur = tls_current_fiber orelse pthread_exit(null);
    if (cur.start_addr) |sa| {
        const start_fn: FiberStartFn = @ptrCast(@alignCast(sa));
        start_fn(cur.param);
    }
    if (tls_primary_fiber) |prim| {
        if (prim != cur) {
            tls_current_fiber = prim;
            callFiberSwitch(&cur.ctx, &prim.ctx);
        }
    }
    pthread_exit(null);
}

pub fn thunkConvertThreadToFiberEx(lpParameter: ?*anyopaque, _: u32) callconv(win64_cc) ?*anyopaque {
    if (tls_current_fiber != null) {
        os_thunks.thunkSetLastError(ERROR_ALREADY_FIBER);
        return null;
    }
    const f = std.heap.c_allocator.create(Fiber) catch {
        os_thunks.thunkSetLastError(ERROR_NOT_ENOUGH_MEMORY);
        return null;
    };
    f.* = .{
        .param = lpParameter,
        .is_thread_fiber = true,
    };
    tls_current_fiber = f;
    tls_primary_fiber = f;
    os_thunks.thunkSetLastError(ERROR_SUCCESS);
    return f;
}

pub fn thunkConvertThreadToFiber(lpParameter: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    return thunkConvertThreadToFiberEx(lpParameter, 0);
}

pub fn thunkConvertFiberToThread() callconv(win64_cc) i32 {
    const cur = tls_current_fiber orelse {
        os_thunks.thunkSetLastError(ERROR_NOT_A_FIBER);
        return 0;
    };
    tls_current_fiber = null;
    if (tls_primary_fiber == cur) tls_primary_fiber = null;
    if (!cur.is_thread_fiber and cur.stack_base != 0 and cur.stack_size != 0) {
        _ = munmap(@ptrFromInt(cur.stack_base), cur.stack_size);
    }
    std.heap.c_allocator.destroy(cur);
    os_thunks.thunkSetLastError(ERROR_SUCCESS);
    return 1;
}

pub fn thunkCreateFiberEx(
    dwStackCommitSize: usize,
    dwStackReserveSize: usize,
    _: u32,
    lpStartAddress: ?*const anyopaque,
    lpParameter: ?*anyopaque,
) callconv(win64_cc) ?*anyopaque {
    const f = std.heap.c_allocator.create(Fiber) catch {
        os_thunks.thunkSetLastError(ERROR_NOT_ENOUGH_MEMORY);
        return null;
    };
    const requested = @max(dwStackCommitSize, dwStackReserveSize);
    const default_size: usize = 1024 * 1024;
    const raw_size = if (requested == 0) default_size else @max(requested, 64 * 1024);
    const stack_size = (raw_size + 4095) & ~@as(usize, 4095);

    const base = mmap(null, stack_size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (base == MAP_FAILED) {
        std.heap.c_allocator.destroy(f);
        os_thunks.thunkSetLastError(ERROR_NOT_ENOUGH_MEMORY);
        return null;
    }

    const stack_top = (base + stack_size) & ~@as(usize, 15);
    const dummy_ret_slot: *u64 = @ptrFromInt(stack_top - 8);
    dummy_ret_slot.* = 0;

    f.* = .{
        .param = lpParameter,
        .start_addr = lpStartAddress,
        .stack_base = base,
        .stack_size = stack_size,
        .is_thread_fiber = false,
        .ctx = .{
            .rsp = stack_top - 8,
            .rip = @intFromPtr(&fiberEntryC),
            .rbp = 0,
        },
    };
    initDefaultFxsave(&f.ctx.fxsave_area);
    os_thunks.thunkSetLastError(ERROR_SUCCESS);
    return f;
}

pub fn thunkCreateFiber(
    dwStackSize: usize,
    lpStartAddress: ?*const anyopaque,
    lpParameter: ?*anyopaque,
) callconv(win64_cc) ?*anyopaque {
    return thunkCreateFiberEx(dwStackSize, dwStackSize, 0, lpStartAddress, lpParameter);
}

pub fn thunkDeleteFiber(lpFiber: ?*anyopaque) callconv(win64_cc) void {
    const raw = lpFiber orelse return;
    const f: *Fiber = @ptrCast(@alignCast(raw));
    if (tls_current_fiber == f) {
        tls_current_fiber = null;
        if (tls_primary_fiber == f) tls_primary_fiber = null;
        if (!f.is_thread_fiber and f.stack_base != 0 and f.stack_size != 0) {
            _ = munmap(@ptrFromInt(f.stack_base), f.stack_size);
        }
        std.heap.c_allocator.destroy(f);
        return;
    }
    if (!f.is_thread_fiber and f.stack_base != 0 and f.stack_size != 0) {
        _ = munmap(@ptrFromInt(f.stack_base), f.stack_size);
    }
    std.heap.c_allocator.destroy(f);
}

pub fn thunkSwitchToFiber(lpFiber: ?*anyopaque) callconv(win64_cc) void {
    const raw = lpFiber orelse return;
    const to: *Fiber = @ptrCast(@alignCast(raw));
    const from = tls_current_fiber orelse return;
    if (from == to) return;
    tls_current_fiber = to;
    if (builtin.cpu.arch == .x86_64) {
        callFiberSwitch(&from.ctx, &to.ctx);
    }
}

pub fn thunkGetCurrentFiber() callconv(win64_cc) ?*anyopaque {
    return tls_current_fiber;
}

pub fn thunkGetFiberData() callconv(win64_cc) ?*anyopaque {
    const cur = tls_current_fiber orelse return null;
    return cur.param;
}

pub fn thunkIsThreadAFiber() callconv(win64_cc) i32 {
    return if (tls_current_fiber != null) 1 else 0;
}

// ============================================================================
// Section 2: Win32 Threadpool (Worker Pthread Pool, Work, Timer, Wait, Cleanup)
// ============================================================================

const TpWorkCallback = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win64_cc) void;
const TpSimpleCallback = *const fn (?*anyopaque, ?*anyopaque) callconv(win64_cc) void;
const TpTimerCallback = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win64_cc) void;
const TpWaitCallback = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque, u32) callconv(win64_cc) void;

const TpCallbackEnviron = extern struct {
    version: u32,
    _pad: u32,
    pool: ?*anyopaque,
    cleanup_group: ?*anyopaque,
    cleanup_group_cancel_callback: ?*const anyopaque,
};

const TpTaskKind = enum(u8) { work, simple, timer };

const TpTask = struct {
    kind: TpTaskKind,
    work: ?*TpWork = null,
    timer: ?*TpTimer = null,
    simple_cb: ?TpSimpleCallback = null,
    simple_ctx: ?*anyopaque = null,
    next: ?*TpTask = null,
};

const TpPool = struct {
    lock: SpinLock = .{},
    head: ?*TpTask = null,
    tail: ?*TpTask = null,
    wake_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    shutdown: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    worker_count: u32 = 0,
    min_threads: u32 = 2,
    max_threads: u32 = 8,
    is_default: bool = false,

    fn ensureWorkers(self: *TpPool) void {
        self.lock.lock();
        const target: u32 = @max(@min(self.min_threads, self.max_threads), 1);
        const clamped_target: u32 = @min(target, 16);
        var to_spawn: u32 = 0;
        if (self.worker_count < clamped_target and self.shutdown.load(.acquire) == 0) {
            to_spawn = clamped_target - self.worker_count;
            self.worker_count += to_spawn;
        }
        self.lock.unlock();

        var i: u32 = 0;
        while (i < to_spawn) : (i += 1) {
            var tid: PthreadT = 0;
            if (pthread_create(&tid, null, tpWorkerMain, self) == 0) {
                _ = pthread_detach(tid);
            }
        }
    }

    fn enqueue(self: *TpPool, task: *TpTask) void {
        self.ensureWorkers();
        self.lock.lock();
        task.next = null;
        if (self.tail) |t| {
            t.next = task;
            self.tail = task;
        } else {
            self.head = task;
            self.tail = task;
        }
        self.lock.unlock();
        _ = self.wake_seq.fetchAdd(1, .release);
        futexWake(&self.wake_seq, 1);
    }

    fn cancelWorkTasks(self: *TpPool, work: *TpWork) u32 {
        self.lock.lock();
        var prev: ?*TpTask = null;
        var cur = self.head;
        var removed: u32 = 0;
        while (cur) |node| {
            const nxt = node.next;
            if (node.kind == .work and node.work == work) {
                if (prev) |p| {
                    p.next = nxt;
                } else {
                    self.head = nxt;
                }
                if (self.tail == node) {
                    self.tail = prev;
                }
                std.heap.c_allocator.destroy(node);
                removed += 1;
            } else {
                prev = node;
            }
            cur = nxt;
        }
        self.lock.unlock();
        return removed;
    }
};

var g_default_pool = TpPool{ .min_threads = 4, .max_threads = 16, .is_default = true };

fn resolvePool(pcbe: ?*const anyopaque) *TpPool {
    if (pcbe) |raw| {
        const env: *const TpCallbackEnviron = @ptrCast(@alignCast(raw));
        if (env.version >= 1 and env.version <= 3) {
            if (env.pool) |p| return @ptrCast(@alignCast(p));
        }
    }
    return &g_default_pool;
}

fn resolveCleanupGroup(pcbe: ?*const anyopaque) ?*TpCleanupGroup {
    if (pcbe) |raw| {
        const env: *const TpCallbackEnviron = @ptrCast(@alignCast(raw));
        if (env.version >= 1 and env.version <= 3) {
            if (env.cleanup_group) |cg| return @ptrCast(@alignCast(cg));
        }
    }
    return null;
}

const TpWork = struct {
    callback: TpWorkCallback,
    context: ?*anyopaque,
    pool: *TpPool,
    cleanup_group: ?*TpCleanupGroup,
    pending: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    active: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    done_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    closed: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
};

const TpTimer = struct {
    callback: TpTimerCallback,
    context: ?*anyopaque,
    pool: *TpPool,
    cleanup_group: ?*TpCleanupGroup,
    is_set: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    active: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    done_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    generation: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    closed: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    due_ns: u64 = 0,
    period_ms: u32 = 0,
};

const TpWait = struct {
    callback: TpWaitCallback,
    context: ?*anyopaque,
    pool: *TpPool,
    cleanup_group: ?*TpCleanupGroup,
    armed: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    active: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    done_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    generation: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    closed: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
};

const TpCleanupMemberKind = enum(u8) { work, timer, wait };
const TpCleanupMember = struct {
    kind: TpCleanupMemberKind,
    ptr: *anyopaque,
};

const TpCleanupGroup = struct {
    lock: SpinLock = .{},
    members: std.ArrayList(TpCleanupMember) = .empty,

    fn add(self: *TpCleanupGroup, kind: TpCleanupMemberKind, ptr: *anyopaque) void {
        self.lock.lock();
        defer self.lock.unlock();
        self.members.append(std.heap.c_allocator, .{ .kind = kind, .ptr = ptr }) catch {};
    }

    fn remove(self: *TpCleanupGroup, ptr: *anyopaque) void {
        self.lock.lock();
        defer self.lock.unlock();
        var i: usize = 0;
        while (i < self.members.items.len) {
            if (self.members.items[i].ptr == ptr) {
                _ = self.members.swapRemove(i);
                return;
            }
            i += 1;
        }
    }
};

fn tpWorkerMain(raw_arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    var thread_teb: teb.Teb64 = .{};
    os_thunks.initWorkerThreadTeb(&thread_teb);
    const pool: *TpPool = @ptrCast(@alignCast(raw_arg.?));
    var dummy_instance: usize = 0;
    while (true) {
        pool.lock.lock();
        const task_opt = pool.head;
        if (task_opt) |task| {
            pool.head = task.next;
            if (pool.head == null) pool.tail = null;
            pool.lock.unlock();

            switch (task.kind) {
                .work => {
                    const w = task.work.?;
                    _ = w.active.fetchAdd(1, .acq_rel);
                    _ = w.pending.fetchSub(1, .acq_rel);
                    w.callback(&dummy_instance, w.context, w);
                    const prev_act = w.active.fetchSub(1, .acq_rel);
                    _ = w.done_seq.fetchAdd(1, .release);
                    futexWake(&w.done_seq, std.math.maxInt(u32));
                    if (prev_act == 1 and w.pending.load(.acquire) == 0 and w.closed.load(.acquire) != 0) {
                        std.heap.c_allocator.destroy(w);
                    }
                },
                .simple => {
                    if (task.simple_cb) |cb| {
                        cb(&dummy_instance, task.simple_ctx);
                    }
                },
                .timer => {
                    const t = task.timer.?;
                    t.callback(&dummy_instance, t.context, t);
                    _ = t.active.fetchSub(1, .acq_rel);
                    _ = t.done_seq.fetchAdd(1, .release);
                    futexWake(&t.done_seq, std.math.maxInt(u32));
                },
            }
            std.heap.c_allocator.destroy(task);
        } else {
            const seq = pool.wake_seq.load(.acquire);
            const is_down = pool.shutdown.load(.acquire) != 0;
            pool.lock.unlock();
            if (is_down) break;
            futexWaitNs(&pool.wake_seq, seq, 50_000_000);
        }
    }
    return null;
}

pub fn thunkCreateThreadpoolWork(
    pfnwk: ?*const anyopaque,
    pv: ?*anyopaque,
    pcbe: ?*const anyopaque,
) callconv(win64_cc) ?*anyopaque {
    const cb_raw = pfnwk orelse return null;
    const w = std.heap.c_allocator.create(TpWork) catch return null;
    const cg = resolveCleanupGroup(pcbe);
    w.* = .{
        .callback = @ptrCast(@alignCast(cb_raw)),
        .context = pv,
        .pool = resolvePool(pcbe),
        .cleanup_group = cg,
    };
    if (cg) |g| g.add(.work, w);
    return w;
}

pub fn thunkSubmitThreadpoolWork(pwk: ?*anyopaque) callconv(win64_cc) void {
    const raw = pwk orelse return;
    const w: *TpWork = @ptrCast(@alignCast(raw));
    const task = std.heap.c_allocator.create(TpTask) catch return;
    task.* = .{ .kind = .work, .work = w };
    _ = w.pending.fetchAdd(1, .acq_rel);
    w.pool.enqueue(task);
}

pub fn thunkWaitForThreadpoolWorkCallbacks(pwk: ?*anyopaque, fCancelPendingCallbacks: i32) callconv(win64_cc) void {
    const raw = pwk orelse return;
    const w: *TpWork = @ptrCast(@alignCast(raw));
    if (fCancelPendingCallbacks != 0) {
        const cancelled = w.pool.cancelWorkTasks(w);
        if (cancelled > 0) {
            _ = w.pending.fetchSub(cancelled, .acq_rel);
            _ = w.done_seq.fetchAdd(1, .release);
            futexWake(&w.done_seq, std.math.maxInt(u32));
        }
    }
    var iters: u32 = 0;
    while (true) {
        const seq = w.done_seq.load(.acquire);
        if (w.pending.load(.acquire) == 0 and w.active.load(.acquire) == 0) break;
        futexWaitNs(&w.done_seq, seq, 10_000_000);
        iters +|= 1;
        if (iters == 300 and os_thunks.traceShutdownEnabled()) {
            std.debug.print("vodka-tp-wait: >3s kind=work pending={d} active={d} tid={d} ret=0x{x}\n", .{
                w.pending.load(.acquire), w.active.load(.acquire), os_thunks.thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
    }
}

pub fn thunkCloseThreadpoolWork(pwk: ?*anyopaque) callconv(win64_cc) void {
    const raw = pwk orelse return;
    const w: *TpWork = @ptrCast(@alignCast(raw));
    if (w.cleanup_group) |g| g.remove(w);
    w.closed.store(1, .release);
    if (w.pending.load(.acquire) == 0 and w.active.load(.acquire) == 0) {
        std.heap.c_allocator.destroy(w);
    }
}

const TimerThreadArgs = struct {
    timer: *TpTimer,
    gen: u32,
    delay_ns: u64,
    period_ms: u32,
};

fn tpTimerThreadMain(raw_arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    var thread_teb: teb.Teb64 = .{};
    os_thunks.initWorkerThreadTeb(&thread_teb);
    const args: *TimerThreadArgs = @ptrCast(@alignCast(raw_arg.?));
    const t = args.timer;
    const gen = args.gen;
    const delay_ns = args.delay_ns;
    const period_ms = args.period_ms;
    std.heap.c_allocator.destroy(args);

    var target_ns = monotonicNowNs() + delay_ns;
    var dummy_instance: usize = 0;

    while (true) {
        while (true) {
            if (t.generation.load(.acquire) != gen or t.closed.load(.acquire) != 0) return null;
            const now = monotonicNowNs();
            if (now >= target_ns) break;
            const rem: u64 = @min(target_ns - now, @as(u64, 10_000_000));
            var ts = Timespec{
                .tv_sec = @intCast(rem / 1_000_000_000),
                .tv_nsec = @intCast(rem % 1_000_000_000),
            };
            _ = nanosleep(&ts, null);
        }

        if (t.generation.load(.acquire) != gen or t.closed.load(.acquire) != 0) return null;

        _ = t.active.fetchAdd(1, .acq_rel);
        t.callback(&dummy_instance, t.context, t);
        _ = t.active.fetchSub(1, .acq_rel);
        _ = t.done_seq.fetchAdd(1, .release);
        futexWake(&t.done_seq, std.math.maxInt(u32));

        if (period_ms == 0) {
            if (t.generation.load(.acquire) == gen) {
                t.is_set.store(0, .release);
            }
            return null;
        }
        target_ns = monotonicNowNs() + @as(u64, period_ms) * 1_000_000;
    }
}

fn filetimePtrToDelayNs(pft: *const FileTime) u64 {
    const raw: u64 = (@as(u64, pft.dwHighDateTime) << 32) | @as(u64, pft.dwLowDateTime);
    const signed: i64 = @bitCast(raw);
    if (signed == 0) return 0;
    if (signed < 0) {
        const ticks: u64 = @intCast(-signed);
        return ticks * 100;
    }
    const now_ft = realtimeNowFiletime();
    if (signed <= now_ft) return 0;
    const diff_ticks: u64 = @intCast(signed - now_ft);
    return diff_ticks * 100;
}

pub fn thunkCreateThreadpoolTimer(
    pfnti: ?*const anyopaque,
    pv: ?*anyopaque,
    pcbe: ?*const anyopaque,
) callconv(win64_cc) ?*anyopaque {
    const cb_raw = pfnti orelse return null;
    const t = std.heap.c_allocator.create(TpTimer) catch return null;
    const cg = resolveCleanupGroup(pcbe);
    t.* = .{
        .callback = @ptrCast(@alignCast(cb_raw)),
        .context = pv,
        .pool = resolvePool(pcbe),
        .cleanup_group = cg,
    };
    if (cg) |g| g.add(.timer, t);
    return t;
}

pub fn thunkSetThreadpoolTimer(
    pti: ?*anyopaque,
    pftDueTime: ?*const FileTime,
    msPeriod: u32,
    _: u32,
) callconv(win64_cc) void {
    const raw = pti orelse return;
    const t: *TpTimer = @ptrCast(@alignCast(raw));
    const gen = t.generation.fetchAdd(1, .acq_rel) +% 1;
    const ft = pftDueTime orelse {
        t.is_set.store(0, .release);
        return;
    };
    const delay_ns = filetimePtrToDelayNs(ft);
    t.due_ns = monotonicNowNs() + delay_ns;
    t.period_ms = msPeriod;
    t.is_set.store(1, .release);

    const args = std.heap.c_allocator.create(TimerThreadArgs) catch return;
    args.* = .{
        .timer = t,
        .gen = gen,
        .delay_ns = delay_ns,
        .period_ms = msPeriod,
    };
    var tid: PthreadT = 0;
    if (pthread_create(&tid, null, tpTimerThreadMain, args) == 0) {
        _ = pthread_detach(tid);
    } else {
        std.heap.c_allocator.destroy(args);
    }
}

pub fn thunkIsThreadpoolTimerSet(pti: ?*anyopaque) callconv(win64_cc) i32 {
    const raw = pti orelse return 0;
    const t: *TpTimer = @ptrCast(@alignCast(raw));
    return if (t.is_set.load(.acquire) != 0) 1 else 0;
}

pub fn thunkWaitForThreadpoolTimerCallbacks(pti: ?*anyopaque, fCancelPendingCallbacks: i32) callconv(win64_cc) void {
    const raw = pti orelse return;
    const t: *TpTimer = @ptrCast(@alignCast(raw));
    if (fCancelPendingCallbacks != 0) {
        _ = t.generation.fetchAdd(1, .acq_rel);
        t.is_set.store(0, .release);
    }
    var iters: u32 = 0;
    while (true) {
        const seq = t.done_seq.load(.acquire);
        if (t.active.load(.acquire) == 0) break;
        futexWaitNs(&t.done_seq, seq, 10_000_000);
        iters +|= 1;
        if (iters == 300 and os_thunks.traceShutdownEnabled()) {
            std.debug.print("vodka-tp-wait: >3s kind=timer active={d} tid={d} ret=0x{x}\n", .{
                t.active.load(.acquire), os_thunks.thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
    }
}

pub fn thunkCloseThreadpoolTimer(pti: ?*anyopaque) callconv(win64_cc) void {
    const raw = pti orelse return;
    const t: *TpTimer = @ptrCast(@alignCast(raw));
    if (t.cleanup_group) |g| g.remove(t);
    _ = t.generation.fetchAdd(1, .acq_rel);
    t.is_set.store(0, .release);
    t.closed.store(1, .release);
    while (t.active.load(.acquire) != 0) {
        _ = sched_yield();
    }
    std.heap.c_allocator.destroy(t);
}

const WaitThreadArgs = struct {
    wait_obj: *TpWait,
    handle: usize,
    gen: u32,
    has_timeout: bool,
    timeout_ns: u64,
};

fn tpWaitThreadMain(raw_arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    var thread_teb: teb.Teb64 = .{};
    os_thunks.initWorkerThreadTeb(&thread_teb);
    const args: *WaitThreadArgs = @ptrCast(@alignCast(raw_arg.?));
    const w = args.wait_obj;
    const h = args.handle;
    const gen = args.gen;
    const has_timeout = args.has_timeout;
    const deadline_ns = if (has_timeout) monotonicNowNs() + args.timeout_ns else std.math.maxInt(u64);
    std.heap.c_allocator.destroy(args);

    var result: u32 = WAIT_TIMEOUT;
    while (true) {
        if (w.generation.load(.acquire) != gen or w.closed.load(.acquire) != 0) return null;
        const r = os_thunks.thunkWaitForSingleObject(h, 10);
        if (r == WAIT_OBJECT_0 or r == WAIT_FAILED) {
            result = r;
            break;
        }
        if (has_timeout and monotonicNowNs() >= deadline_ns) {
            result = WAIT_TIMEOUT;
            break;
        }
    }

    if (w.generation.load(.acquire) != gen or w.closed.load(.acquire) != 0) return null;
    w.armed.store(0, .release);
    _ = w.active.fetchAdd(1, .acq_rel);
    var dummy_instance: usize = 0;
    w.callback(&dummy_instance, w.context, w, result);
    _ = w.active.fetchSub(1, .acq_rel);
    _ = w.done_seq.fetchAdd(1, .release);
    futexWake(&w.done_seq, std.math.maxInt(u32));
    return null;
}

pub fn thunkCreateThreadpoolWait(
    pfnwa: ?*const anyopaque,
    pv: ?*anyopaque,
    pcbe: ?*const anyopaque,
) callconv(win64_cc) ?*anyopaque {
    const cb_raw = pfnwa orelse return null;
    const w = std.heap.c_allocator.create(TpWait) catch return null;
    const cg = resolveCleanupGroup(pcbe);
    w.* = .{
        .callback = @ptrCast(@alignCast(cb_raw)),
        .context = pv,
        .pool = resolvePool(pcbe),
        .cleanup_group = cg,
    };
    if (cg) |g| g.add(.wait, w);
    return w;
}

pub fn thunkSetThreadpoolWait(
    pwa: ?*anyopaque,
    h: usize,
    pftTimeout: ?*const FileTime,
) callconv(win64_cc) void {
    const raw = pwa orelse return;
    const w: *TpWait = @ptrCast(@alignCast(raw));
    const gen = w.generation.fetchAdd(1, .acq_rel) +% 1;
    if (h == 0 or h == INVALID_HANDLE_VALUE) {
        w.armed.store(0, .release);
        return;
    }
    w.armed.store(1, .release);
    const args = std.heap.c_allocator.create(WaitThreadArgs) catch return;
    args.* = .{
        .wait_obj = w,
        .handle = h,
        .gen = gen,
        .has_timeout = pftTimeout != null,
        .timeout_ns = if (pftTimeout) |ft| filetimePtrToDelayNs(ft) else 0,
    };
    var tid: PthreadT = 0;
    if (pthread_create(&tid, null, tpWaitThreadMain, args) == 0) {
        _ = pthread_detach(tid);
    } else {
        std.heap.c_allocator.destroy(args);
    }
}

pub fn thunkWaitForThreadpoolWaitCallbacks(pwa: ?*anyopaque, fCancelPendingCallbacks: i32) callconv(win64_cc) void {
    const raw = pwa orelse return;
    const w: *TpWait = @ptrCast(@alignCast(raw));
    if (fCancelPendingCallbacks != 0) {
        _ = w.generation.fetchAdd(1, .acq_rel);
        w.armed.store(0, .release);
    }
    var iters: u32 = 0;
    while (true) {
        const seq = w.done_seq.load(.acquire);
        if (w.active.load(.acquire) == 0) break;
        futexWaitNs(&w.done_seq, seq, 10_000_000);
        iters +|= 1;
        if (iters == 300 and os_thunks.traceShutdownEnabled()) {
            std.debug.print("vodka-tp-wait: >3s kind=wait active={d} tid={d} ret=0x{x}\n", .{
                w.active.load(.acquire), os_thunks.thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
    }
}

pub fn thunkCloseThreadpoolWait(pwa: ?*anyopaque) callconv(win64_cc) void {
    const raw = pwa orelse return;
    const w: *TpWait = @ptrCast(@alignCast(raw));
    if (w.cleanup_group) |g| g.remove(w);
    _ = w.generation.fetchAdd(1, .acq_rel);
    w.armed.store(0, .release);
    w.closed.store(1, .release);
    while (w.active.load(.acquire) != 0) {
        _ = sched_yield();
    }
    std.heap.c_allocator.destroy(w);
}

pub fn thunkTrySubmitThreadpoolCallback(
    pfns: ?*const anyopaque,
    pv: ?*anyopaque,
    pcbe: ?*const anyopaque,
) callconv(win64_cc) i32 {
    const cb_raw = pfns orelse return 0;
    const pool = resolvePool(pcbe);
    const task = std.heap.c_allocator.create(TpTask) catch return 0;
    task.* = .{
        .kind = .simple,
        .simple_cb = @ptrCast(@alignCast(cb_raw)),
        .simple_ctx = pv,
    };
    pool.enqueue(task);
    return 1;
}

pub fn thunkCreateThreadpool(_: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    const p = std.heap.c_allocator.create(TpPool) catch return null;
    p.* = .{};
    return p;
}

pub fn thunkCloseThreadpool(ptpp: ?*anyopaque) callconv(win64_cc) void {
    const raw = ptpp orelse return;
    const p: *TpPool = @ptrCast(@alignCast(raw));
    if (p.is_default) return;
    p.shutdown.store(1, .release);
    _ = p.wake_seq.fetchAdd(1, .release);
    futexWake(&p.wake_seq, std.math.maxInt(u32));
}

pub fn thunkCreateThreadpoolCleanupGroup() callconv(win64_cc) ?*anyopaque {
    const cg = std.heap.c_allocator.create(TpCleanupGroup) catch return null;
    cg.* = .{};
    return cg;
}

pub fn thunkCloseThreadpoolCleanupGroupMembers(
    ptpcg: ?*anyopaque,
    fCancelPendingCallbacks: i32,
    _: ?*anyopaque,
) callconv(win64_cc) void {
    const raw = ptpcg orelse return;
    const cg: *TpCleanupGroup = @ptrCast(@alignCast(raw));
    cg.lock.lock();
    const list = cg.members.toOwnedSlice(std.heap.c_allocator) catch {
        cg.lock.unlock();
        return;
    };
    cg.lock.unlock();
    defer std.heap.c_allocator.free(list);

    for (list) |m| {
        switch (m.kind) {
            .work => {
                const w: *TpWork = @ptrCast(@alignCast(m.ptr));
                w.cleanup_group = null;
                thunkWaitForThreadpoolWorkCallbacks(w, fCancelPendingCallbacks);
                thunkCloseThreadpoolWork(w);
            },
            .timer => {
                const t: *TpTimer = @ptrCast(@alignCast(m.ptr));
                t.cleanup_group = null;
                thunkWaitForThreadpoolTimerCallbacks(t, fCancelPendingCallbacks);
                thunkCloseThreadpoolTimer(t);
            },
            .wait => {
                const wt: *TpWait = @ptrCast(@alignCast(m.ptr));
                wt.cleanup_group = null;
                thunkWaitForThreadpoolWaitCallbacks(wt, fCancelPendingCallbacks);
                thunkCloseThreadpoolWait(wt);
            },
        }
    }
}

pub fn thunkCloseThreadpoolCleanupGroup(ptpcg: ?*anyopaque) callconv(win64_cc) void {
    const raw = ptpcg orelse return;
    const cg: *TpCleanupGroup = @ptrCast(@alignCast(raw));
    cg.members.deinit(std.heap.c_allocator);
    std.heap.c_allocator.destroy(cg);
}

pub fn thunkSetThreadpoolThreadMaximum(ptpp: ?*anyopaque, cthrdMost: u32) callconv(win64_cc) void {
    const raw = ptpp orelse return;
    const p: *TpPool = @ptrCast(@alignCast(raw));
    p.lock.lock();
    p.max_threads = @max(cthrdMost, 1);
    p.lock.unlock();
}

pub fn thunkSetThreadpoolThreadMinimum(ptpp: ?*anyopaque, cthrdMic: u32) callconv(win64_cc) i32 {
    const raw = ptpp orelse return 0;
    const p: *TpPool = @ptrCast(@alignCast(raw));
    p.lock.lock();
    p.min_threads = @max(cthrdMic, 1);
    p.lock.unlock();
    return 1;
}

// ============================================================================
// Section 3a: UCRT Math Thunks
// ============================================================================

fn roundTiesToEven(comptime T: type, x: T) T {
    if (!std.math.isFinite(x)) return x;
    const fl = @floor(x);
    const diff = x - fl;
    if (diff < 0.5) return if (fl == 0 and std.math.signbit(x)) -@as(T, 0.0) else fl;
    if (diff > 0.5) return fl + 1.0;
    // Exact half: pick even integer
    const half_fl = fl * 0.5;
    if (@floor(half_fl) == half_fl) {
        return if (fl == 0 and std.math.signbit(x)) -@as(T, 0.0) else fl;
    }
    return fl + 1.0;
}

fn fpClassifyUcrt(comptime T: type, x: T) i16 {
    // UCRT <math.h>: FP_INFINITE=1, FP_NAN=2, FP_NORMAL=-1, FP_SUBNORMAL=-2, FP_ZERO=0
    if (std.math.isNan(x)) return 2;
    if (std.math.isInf(x)) return 1;
    if (x == 0) return 0;
    const abs_x = @abs(x);
    if (abs_x < std.math.floatMin(T)) return -2;
    return -1;
}

fn fmodImpl(comptime T: type, x: T, y: T) T {
    if (std.math.isNan(x) or std.math.isNan(y) or std.math.isInf(x) or y == 0) {
        return std.math.nan(T);
    }
    if (std.math.isInf(y)) return x;
    return @rem(x, y);
}

fn remainderImpl(comptime T: type, x: T, y: T) T {
    if (std.math.isNan(x) or std.math.isNan(y) or std.math.isInf(x) or y == 0) {
        return std.math.nan(T);
    }
    if (std.math.isInf(y)) return x;
    const q = roundTiesToEven(T, x / y);
    return x - q * y;
}

fn nextafterImpl(comptime T: type, x: T, y: T) T {
    const U = if (T == f64) u64 else u32;
    if (std.math.isNan(x)) return x;
    if (std.math.isNan(y)) return y;
    if (x == y) return y;
    const sign_mask: U = @as(U, 1) << (@bitSizeOf(U) - 1);
    if (x == 0) {
        const bits: U = if (y < 0) sign_mask | 1 else 1;
        return @bitCast(bits);
    }
    var bits: U = @bitCast(x);
    const inc = (x > 0 and y > x) or (x < 0 and y < x);
    if (inc) {
        bits += 1;
    } else {
        bits -= 1;
    }
    return @bitCast(bits);
}

pub fn thunkAcos(x: f64) callconv(win64_cc) f64 {
    return std.math.acos(x);
}
pub fn thunkAcosf(x: f32) callconv(win64_cc) f32 {
    return std.math.acos(x);
}
pub fn thunkAsin(x: f64) callconv(win64_cc) f64 {
    return std.math.asin(x);
}
pub fn thunkAsinf(x: f32) callconv(win64_cc) f32 {
    return std.math.asin(x);
}
pub fn thunkAtan(x: f64) callconv(win64_cc) f64 {
    return std.math.atan(x);
}
pub fn thunkAtanf(x: f32) callconv(win64_cc) f32 {
    return std.math.atan(x);
}
pub fn thunkAtan2(y: f64, x: f64) callconv(win64_cc) f64 {
    return std.math.atan2(y, x);
}
pub fn thunkAtan2f(y: f32, x: f32) callconv(win64_cc) f32 {
    return std.math.atan2(y, x);
}

pub fn thunkCos(x: f64) callconv(win64_cc) f64 {
    return @cos(x);
}
pub fn thunkCosf(x: f32) callconv(win64_cc) f32 {
    return @cos(x);
}
pub fn thunkCosh(x: f64) callconv(win64_cc) f64 {
    return std.math.cosh(x);
}
pub fn thunkCoshf(x: f32) callconv(win64_cc) f32 {
    return std.math.cosh(x);
}
pub fn thunkSin(x: f64) callconv(win64_cc) f64 {
    return @sin(x);
}
pub fn thunkSinf(x: f32) callconv(win64_cc) f32 {
    return @sin(x);
}
pub fn thunkSinh(x: f64) callconv(win64_cc) f64 {
    return std.math.sinh(x);
}
pub fn thunkSinhf(x: f32) callconv(win64_cc) f32 {
    return std.math.sinh(x);
}
pub fn thunkTan(x: f64) callconv(win64_cc) f64 {
    return @tan(x);
}
pub fn thunkTanf(x: f32) callconv(win64_cc) f32 {
    return @tan(x);
}
pub fn thunkTanh(x: f64) callconv(win64_cc) f64 {
    return std.math.tanh(x);
}
pub fn thunkTanhf(x: f32) callconv(win64_cc) f32 {
    return std.math.tanh(x);
}

pub fn thunkExp(x: f64) callconv(win64_cc) f64 {
    return @exp(x);
}
pub fn thunkExpf(x: f32) callconv(win64_cc) f32 {
    return @exp(x);
}
pub fn thunkExp2(x: f64) callconv(win64_cc) f64 {
    return @exp2(x);
}
pub fn thunkExp2f(x: f32) callconv(win64_cc) f32 {
    return @exp2(x);
}
pub fn thunkLog(x: f64) callconv(win64_cc) f64 {
    return @log(x);
}
pub fn thunkLogf(x: f32) callconv(win64_cc) f32 {
    return @log(x);
}
pub fn thunkLog10(x: f64) callconv(win64_cc) f64 {
    return @log10(x);
}
pub fn thunkLog10f(x: f32) callconv(win64_cc) f32 {
    return @log10(x);
}
pub fn thunkLog2(x: f64) callconv(win64_cc) f64 {
    return @log2(x);
}
pub fn thunkLog2f(x: f32) callconv(win64_cc) f32 {
    return @log2(x);
}

pub fn thunkPow(x: f64, y: f64) callconv(win64_cc) f64 {
    return std.math.pow(f64, x, y);
}
pub fn thunkPowf(x: f32, y: f32) callconv(win64_cc) f32 {
    return std.math.pow(f32, x, y);
}
pub fn thunkSqrt(x: f64) callconv(win64_cc) f64 {
    return @sqrt(x);
}
pub fn thunkSqrtf(x: f32) callconv(win64_cc) f32 {
    return @sqrt(x);
}
pub fn thunkCbrt(x: f64) callconv(win64_cc) f64 {
    return std.math.cbrt(x);
}
pub fn thunkCbrtf(x: f32) callconv(win64_cc) f32 {
    return std.math.cbrt(x);
}

pub fn thunkCeil(x: f64) callconv(win64_cc) f64 {
    return @ceil(x);
}
pub fn thunkCeilf(x: f32) callconv(win64_cc) f32 {
    return @ceil(x);
}
pub fn thunkFloor(x: f64) callconv(win64_cc) f64 {
    return @floor(x);
}
pub fn thunkFloorf(x: f32) callconv(win64_cc) f32 {
    return @floor(x);
}
pub fn thunkTrunc(x: f64) callconv(win64_cc) f64 {
    return @trunc(x);
}
pub fn thunkTruncf(x: f32) callconv(win64_cc) f32 {
    return @trunc(x);
}
pub fn thunkRound(x: f64) callconv(win64_cc) f64 {
    return @round(x);
}
pub fn thunkRoundf(x: f32) callconv(win64_cc) f32 {
    return @round(x);
}

pub fn thunkFmod(x: f64, y: f64) callconv(win64_cc) f64 {
    return fmodImpl(f64, x, y);
}
pub fn thunkFmodf(x: f32, y: f32) callconv(win64_cc) f32 {
    return fmodImpl(f32, x, y);
}
pub fn thunkModf(x: f64, iptr: ?*f64) callconv(win64_cc) f64 {
    const res = std.math.modf(x);
    if (iptr) |p| p.* = res.ipart;
    return res.fpart;
}
pub fn thunkModff(x: f32, iptr: ?*f32) callconv(win64_cc) f32 {
    const res = std.math.modf(x);
    if (iptr) |p| p.* = res.ipart;
    return res.fpart;
}
pub fn thunkFrexp(x: f64, exp_ptr: ?*i32) callconv(win64_cc) f64 {
    const res = std.math.frexp(x);
    if (exp_ptr) |p| p.* = res.exponent;
    return res.significand;
}
pub fn thunkLdexp(x: f64, exp: i32) callconv(win64_cc) f64 {
    return std.math.ldexp(x, exp);
}
pub fn thunkHypot(x: f64, y: f64) callconv(win64_cc) f64 {
    return std.math.hypot(x, y);
}
pub fn thunkHypotf(x: f32, y: f32) callconv(win64_cc) f32 {
    return std.math.hypot(x, y);
}
pub fn thunkFabs(x: f64) callconv(win64_cc) f64 {
    return @abs(x);
}
pub fn thunkFabsf(x: f32) callconv(win64_cc) f32 {
    return @abs(x);
}
pub fn thunkCopysign(x: f64, y: f64) callconv(win64_cc) f64 {
    return std.math.copysign(x, y);
}
pub fn thunkCopysignf(x: f32, y: f32) callconv(win64_cc) f32 {
    return std.math.copysign(x, y);
}
pub fn thunkFma(a: f64, b: f64, c: f64) callconv(win64_cc) f64 {
    return @mulAdd(f64, a, b, c);
}
pub fn thunkFmaf(a: f32, b: f32, c: f32) callconv(win64_cc) f32 {
    return @mulAdd(f32, a, b, c);
}
pub fn thunkRemainder(x: f64, y: f64) callconv(win64_cc) f64 {
    return remainderImpl(f64, x, y);
}
pub fn thunkRemainderf(x: f32, y: f32) callconv(win64_cc) f32 {
    return remainderImpl(f32, x, y);
}
pub fn thunkNextafter(x: f64, y: f64) callconv(win64_cc) f64 {
    return nextafterImpl(f64, x, y);
}
pub fn thunkNextafterf(x: f32, y: f32) callconv(win64_cc) f32 {
    return nextafterImpl(f32, x, y);
}

pub fn thunkIsnan(x: f64) callconv(win64_cc) i32 {
    return if (std.math.isNan(x)) 1 else 0;
}
pub fn thunkFinite(x: f64) callconv(win64_cc) i32 {
    return if (std.math.isFinite(x)) 1 else 0;
}
pub fn thunkDsign(x: f64) callconv(win64_cc) i32 {
    return if (std.math.signbit(x)) 0x8000 else 0;
}
pub fn thunkDtest(px: ?*const f64) callconv(win64_cc) i16 {
    const p = px orelse return 0;
    return fpClassifyUcrt(f64, p.*);
}
pub fn thunkFdclass(x: f32) callconv(win64_cc) i16 {
    return fpClassifyUcrt(f32, x);
}
pub fn thunkDclass(x: f64) callconv(win64_cc) i16 {
    return fpClassifyUcrt(f64, x);
}
pub fn thunkChgsign(x: f64) callconv(win64_cc) f64 {
    const bits: u64 = @bitCast(x);
    return @bitCast(bits ^ (@as(u64, 1) << 63));
}
pub fn thunkChgsignf(x: f32) callconv(win64_cc) f32 {
    const bits: u32 = @bitCast(x);
    return @bitCast(bits ^ (@as(u32, 1) << 31));
}
pub fn thunkScalb(x: f64, exp: i32) callconv(win64_cc) f64 {
    return std.math.ldexp(x, exp);
}

pub fn thunkNearbyint(x: f64) callconv(win64_cc) f64 {
    return roundTiesToEven(f64, x);
}
pub fn thunkNearbyintf(x: f32) callconv(win64_cc) f32 {
    return roundTiesToEven(f32, x);
}
pub fn thunkRint(x: f64) callconv(win64_cc) f64 {
    return roundTiesToEven(f64, x);
}
pub fn thunkRintf(x: f32) callconv(win64_cc) f32 {
    return roundTiesToEven(f32, x);
}

fn floatToSignedClamp(comptime Int: type, comptime F: type, x: F) Int {
    if (!std.math.isFinite(x)) return std.math.minInt(Int);
    const min_f: F = @floatFromInt(std.math.minInt(Int));
    const max_f: F = @floatFromInt(std.math.maxInt(Int));
    if (x <= min_f) return std.math.minInt(Int);
    if (x >= max_f) return std.math.maxInt(Int);
    return @intFromFloat(x);
}

pub fn thunkLrint(x: f64) callconv(win64_cc) i32 {
    return floatToSignedClamp(i32, f64, roundTiesToEven(f64, x));
}
pub fn thunkLrintf(x: f32) callconv(win64_cc) i32 {
    return floatToSignedClamp(i32, f32, roundTiesToEven(f32, x));
}
pub fn thunkLlround(x: f64) callconv(win64_cc) i64 {
    return floatToSignedClamp(i64, f64, @round(x));
}
pub fn thunkLlroundf(x: f32) callconv(win64_cc) i64 {
    return floatToSignedClamp(i64, f32, @round(x));
}
pub fn thunkLround(x: f64) callconv(win64_cc) i32 {
    return floatToSignedClamp(i32, f64, @round(x));
}
pub fn thunkLroundf(x: f32) callconv(win64_cc) i32 {
    return floatToSignedClamp(i32, f32, @round(x));
}

// ============================================================================
// Section 3b: UCRT Conversion Thunks
// ============================================================================

fn wideAsciiTempBuf(s: [*:0]const u16, out: []u8) usize {
    var i: usize = 0;
    while (s[i] != 0 and i + 1 < out.len) : (i += 1) {
        out[i] = if (s[i] < 128) @intCast(s[i]) else ' ';
    }
    out[i] = 0;
    return i;
}

pub fn thunkAtof(s: ?[*:0]const u8) callconv(win64_cc) f64 {
    const p = s orelse return 0.0;
    return strtod(p, null);
}

pub fn thunkWtof(s: ?[*:0]const u16) callconv(win64_cc) f64 {
    const p = s orelse return 0.0;
    var buf: [256]u8 = undefined;
    _ = wideAsciiTempBuf(p, &buf);
    return strtod(@ptrCast(&buf), null);
}

pub fn thunkWtoi(s: ?[*:0]const u16) callconv(win64_cc) i32 {
    return @truncate(thunkWcstoi64(s, null, 10));
}

pub fn thunkWtoi64(s: ?[*:0]const u16) callconv(win64_cc) i64 {
    return thunkWcstoi64(s, null, 10);
}

pub fn thunkStrtoi64(s: ?[*:0]const u8, endptr: ?*?[*]u8, radix: i32) callconv(win64_cc) i64 {
    const p = s orelse return 0;
    return strtoll(p, endptr, radix);
}

pub fn thunkStrtoui64(s: ?[*:0]const u8, endptr: ?*?[*]u8, radix: i32) callconv(win64_cc) u64 {
    const p = s orelse return 0;
    return strtoull(p, endptr, radix);
}

pub fn thunkWcstoi64(s: ?[*:0]const u16, endptr: ?*?[*]u16, radix: i32) callconv(win64_cc) i64 {
    const p = s orelse {
        if (endptr) |ep| ep.* = null;
        return 0;
    };
    var buf: [256]u8 = undefined;
    _ = wideAsciiTempBuf(p, &buf);
    var narrow_end: ?[*]u8 = null;
    const val = strtoll(@ptrCast(&buf), &narrow_end, radix);
    if (endptr) |ep| {
        const consumed: usize = if (narrow_end) |ne| @intFromPtr(ne) - @intFromPtr(&buf) else 0;
        ep.* = @constCast(@as([*]const u16, p) + consumed);
    }
    return val;
}

pub fn thunkWcstoui64(s: ?[*:0]const u16, endptr: ?*?[*]u16, radix: i32) callconv(win64_cc) u64 {
    const p = s orelse {
        if (endptr) |ep| ep.* = null;
        return 0;
    };
    var buf: [256]u8 = undefined;
    _ = wideAsciiTempBuf(p, &buf);
    var narrow_end: ?[*]u8 = null;
    const val = strtoull(@ptrCast(&buf), &narrow_end, radix);
    if (endptr) |ep| {
        const consumed: usize = if (narrow_end) |ne| @intFromPtr(ne) - @intFromPtr(&buf) else 0;
        ep.* = @constCast(@as([*]const u16, p) + consumed);
    }
    return val;
}

pub fn thunkWcstod(s: ?[*:0]const u16, endptr: ?*?[*]u16) callconv(win64_cc) f64 {
    const p = s orelse {
        if (endptr) |ep| ep.* = null;
        return 0.0;
    };
    var buf: [256]u8 = undefined;
    _ = wideAsciiTempBuf(p, &buf);
    var narrow_end: ?[*]u8 = null;
    const val = strtod(@ptrCast(&buf), &narrow_end);
    if (endptr) |ep| {
        const consumed: usize = if (narrow_end) |ne| @intFromPtr(ne) - @intFromPtr(&buf) else 0;
        ep.* = @constCast(@as([*]const u16, p) + consumed);
    }
    return val;
}

pub fn thunkWcstof(s: ?[*:0]const u16, endptr: ?*?[*]u16) callconv(win64_cc) f32 {
    const p = s orelse {
        if (endptr) |ep| ep.* = null;
        return 0.0;
    };
    var buf: [256]u8 = undefined;
    _ = wideAsciiTempBuf(p, &buf);
    var narrow_end: ?[*]u8 = null;
    const val = strtof(@ptrCast(&buf), &narrow_end);
    if (endptr) |ep| {
        const consumed: usize = if (narrow_end) |ne| @intFromPtr(ne) - @intFromPtr(&buf) else 0;
        ep.* = @constCast(@as([*]const u16, p) + consumed);
    }
    return val;
}

pub fn thunkWcstol(s: ?[*:0]const u16, endptr: ?*?[*]u16, radix: i32) callconv(win64_cc) i32 {
    const v = thunkWcstoi64(s, endptr, radix);
    if (v > std.math.maxInt(i32)) return std.math.maxInt(i32);
    if (v < std.math.minInt(i32)) return std.math.minInt(i32);
    return @intCast(v);
}

pub fn thunkWcstoul(s: ?[*:0]const u16, endptr: ?*?[*]u16, radix: i32) callconv(win64_cc) u32 {
    const v = thunkWcstoui64(s, endptr, radix);
    if (v > std.math.maxInt(u32)) return std.math.maxInt(u32);
    return @intCast(v);
}

pub fn thunkWcstombs(dst: ?[*]u8, src: ?[*:0]const u16, max_bytes: usize) callconv(win64_cc) usize {
    const s = src orelse return 0;
    var i: usize = 0;
    var written: usize = 0;
    while (s[i] != 0) {
        var cp: u21 = s[i];
        i += 1;
        if (cp >= 0xD800 and cp <= 0xDBFF and s[i] >= 0xDC00 and s[i] <= 0xDFFF) {
            cp = 0x10000 + (((cp - 0xD800) << 10) | (s[i] - 0xDC00));
            i += 1;
        }
        var enc: [4]u8 = undefined;
        const len = std.unicode.utf8Encode(cp, &enc) catch 1;
        if (dst) |d| {
            if (written + len > max_bytes) break;
            @memcpy(d[written .. written + len], enc[0..len]);
        }
        written += len;
    }
    if (dst) |d| {
        if (written < max_bytes) d[written] = 0;
    }
    return written;
}

pub fn thunkMbstowcs(dst: ?[*]u16, src: ?[*:0]const u8, max_chars: usize) callconv(win64_cc) usize {
    const s = src orelse return 0;
    const span = std.mem.span(s);
    var i: usize = 0;
    var written: usize = 0;
    while (i < span.len) {
        const seq_len = std.unicode.utf8ByteSequenceLength(span[i]) catch 1;
        const cp: u21 = if (i + seq_len <= span.len)
            (std.unicode.utf8Decode(span[i .. i + seq_len]) catch span[i])
        else
            span[i];
        i += @min(seq_len, span.len - i);
        if (cp <= 0xFFFF) {
            if (dst) |d| {
                if (written >= max_chars) break;
                d[written] = @intCast(cp);
            }
            written += 1;
        } else {
            if (dst) |d| {
                if (written + 2 > max_chars) break;
                const v = cp - 0x10000;
                d[written] = @intCast(0xD800 + (v >> 10));
                d[written + 1] = @intCast(0xDC00 + (v & 0x3FF));
            }
            written += 2;
        }
    }
    if (dst) |d| {
        if (written < max_chars) d[written] = 0;
    }
    return written;
}

fn formatUnsignedInt(comptime Char: type, val: u64, buf: [*]Char, radix_in: i32, negative: bool) [*]Char {
    const radix: u64 = if (radix_in >= 2 and radix_in <= 36) @intCast(radix_in) else 10;
    var tmp: [72]Char = undefined;
    var len: usize = 0;
    var v = val;
    if (v == 0) {
        tmp[0] = '0';
        len = 1;
    } else {
        while (v != 0) {
            const d: u8 = @intCast(v % radix);
            tmp[len] = if (d < 10) ('0' + d) else ('a' + (d - 10));
            len += 1;
            v /= radix;
        }
    }
    var out_i: usize = 0;
    if (negative) {
        buf[out_i] = '-';
        out_i += 1;
    }
    while (len > 0) {
        len -= 1;
        buf[out_i] = tmp[len];
        out_i += 1;
    }
    buf[out_i] = 0;
    return buf;
}

pub fn thunkItoa(val: i32, buf: ?[*]u8, radix: i32) callconv(win64_cc) ?[*]u8 {
    const b = buf orelse return null;
    if (radix == 10 and val < 0) {
        const mag: u64 = @intCast(-@as(i64, val));
        return formatUnsignedInt(u8, mag, b, 10, true);
    }
    const uval: u32 = @bitCast(val);
    return formatUnsignedInt(u8, uval, b, radix, false);
}

pub fn thunkItow(val: i32, buf: ?[*]u16, radix: i32) callconv(win64_cc) ?[*]u16 {
    const b = buf orelse return null;
    if (radix == 10 and val < 0) {
        const mag: u64 = @intCast(-@as(i64, val));
        return formatUnsignedInt(u16, mag, b, 10, true);
    }
    const uval: u32 = @bitCast(val);
    return formatUnsignedInt(u16, uval, b, radix, false);
}

pub fn thunkI64toa(val: i64, buf: ?[*]u8, radix: i32) callconv(win64_cc) ?[*]u8 {
    const b = buf orelse return null;
    if (radix == 10 and val < 0) {
        const mag: u64 = @bitCast(-%val);
        return formatUnsignedInt(u8, mag, b, 10, true);
    }
    return formatUnsignedInt(u8, @bitCast(val), b, radix, false);
}

pub fn thunkUi64toa(val: u64, buf: ?[*]u8, radix: i32) callconv(win64_cc) ?[*]u8 {
    const b = buf orelse return null;
    return formatUnsignedInt(u8, val, b, radix, false);
}

// ============================================================================
// Section 3c: UCRT String & Ctype Thunks
// ============================================================================

pub fn thunkStrdup(s: ?[*:0]const u8) callconv(win64_cc) ?[*:0]u8 {
    const p = s orelse return null;
    const span = std.mem.span(p);
    const raw = malloc(span.len + 1) orelse return null;
    const dst: [*]u8 = @ptrCast(raw);
    @memcpy(dst[0..span.len], span);
    dst[span.len] = 0;
    return @ptrCast(dst);
}

pub fn thunkWcsdup(s: ?[*:0]const u16) callconv(win64_cc) ?[*:0]u16 {
    const p = s orelse return null;
    const len = utf16Len(p);
    const raw = malloc((len + 1) * 2) orelse return null;
    const dst: [*]u16 = @ptrCast(@alignCast(raw));
    @memcpy(dst[0..len], p[0..len]);
    dst[len] = 0;
    return @ptrCast(dst);
}

pub fn thunkStricmp(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(win64_cc) i32 {
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = std.ascii.toLower(pa[i]);
        const cb = std.ascii.toLower(pb[i]);
        if (ca != cb) return @as(i32, ca) - @as(i32, cb);
        if (ca == 0) return 0;
    }
}

pub fn thunkStrnicmp(a: ?[*]const u8, b: ?[*]const u8, n: usize) callconv(win64_cc) i32 {
    if (n == 0) return 0;
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const ca = std.ascii.toLower(pa[i]);
        const cb = std.ascii.toLower(pb[i]);
        if (ca != cb) return @as(i32, ca) - @as(i32, cb);
        if (ca == 0) return 0;
    }
    return 0;
}

fn wideToLower(c: u16) u16 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn wideToUpper(c: u16) u16 {
    return if (c >= 'a' and c <= 'z') c - 32 else c;
}

pub fn thunkWcsicmp(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win64_cc) i32 {
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = wideToLower(pa[i]);
        const cb = wideToLower(pb[i]);
        if (ca != cb) return @as(i32, ca) - @as(i32, cb);
        if (ca == 0) return 0;
    }
}

pub fn thunkWcsnicmp(a: ?[*]const u16, b: ?[*]const u16, n: usize) callconv(win64_cc) i32 {
    if (n == 0) return 0;
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const ca = wideToLower(pa[i]);
        const cb = wideToLower(pb[i]);
        if (ca != cb) return @as(i32, ca) - @as(i32, cb);
        if (ca == 0) return 0;
    }
    return 0;
}

pub fn thunkStrlwr(s: ?[*:0]u8) callconv(win64_cc) ?[*:0]u8 {
    const p = s orelse return null;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) p[i] = std.ascii.toLower(p[i]);
    return p;
}

pub fn thunkStrupr(s: ?[*:0]u8) callconv(win64_cc) ?[*:0]u8 {
    const p = s orelse return null;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) p[i] = std.ascii.toUpper(p[i]);
    return p;
}

pub fn thunkWcslwr(s: ?[*:0]u16) callconv(win64_cc) ?[*:0]u16 {
    const p = s orelse return null;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) p[i] = wideToLower(p[i]);
    return p;
}

pub fn thunkWcsupr(s: ?[*:0]u16) callconv(win64_cc) ?[*:0]u16 {
    const p = s orelse return null;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) p[i] = wideToUpper(p[i]);
    return p;
}

fn ctypeByte(c: i32) ?u8 {
    if (c < 0 or c > 255) return null;
    return @intCast(c);
}

pub fn thunkIsalnum(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isAlphanumeric(b)) 1 else 0;
}
pub fn thunkIsalpha(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isAlphabetic(b)) 1 else 0;
}
pub fn thunkIsdigit(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isDigit(b)) 1 else 0;
}
pub fn thunkIsxdigit(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isHex(b)) 1 else 0;
}
pub fn thunkIsprint(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isPrint(b)) 1 else 0;
}
pub fn thunkIsspace(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isWhitespace(b)) 1 else 0;
}
pub fn thunkIspunct(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isPrint(b) and !std.ascii.isAlphanumeric(b) and b != ' ') 1 else 0;
}
pub fn thunkIscntrl(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isControl(b)) 1 else 0;
}
pub fn thunkIsgraph(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (b >= 0x21 and b <= 0x7E) 1 else 0;
}
pub fn thunkIslower(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isLower(b)) 1 else 0;
}
pub fn thunkIsupper(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return 0;
    return if (std.ascii.isUpper(b)) 1 else 0;
}
pub fn thunkTolower(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return c;
    return std.ascii.toLower(b);
}
pub fn thunkToupper(c: i32) callconv(win64_cc) i32 {
    const b = ctypeByte(c) orelse return c;
    return std.ascii.toUpper(b);
}

pub fn thunkIswalnum(c: u16) callconv(win64_cc) i32 {
    return if (c < 128 and std.ascii.isAlphanumeric(@intCast(c))) 1 else 0;
}
pub fn thunkIswalpha(c: u16) callconv(win64_cc) i32 {
    return if (c < 128 and std.ascii.isAlphabetic(@intCast(c))) 1 else 0;
}
pub fn thunkIswdigit(c: u16) callconv(win64_cc) i32 {
    return if (c >= '0' and c <= '9') 1 else 0;
}
pub fn thunkIswxdigit(c: u16) callconv(win64_cc) i32 {
    return if (c < 128 and std.ascii.isHex(@intCast(c))) 1 else 0;
}
pub fn thunkIswprint(c: u16) callconv(win64_cc) i32 {
    return if (c >= 0x20 and c != 0x7F) 1 else 0;
}
pub fn thunkIswpunct(c: u16) callconv(win64_cc) i32 {
    return if (c < 128 and std.ascii.isPrint(@intCast(c)) and !std.ascii.isAlphanumeric(@intCast(c)) and c != ' ') 1 else 0;
}
pub fn thunkIswcntrl(c: u16) callconv(win64_cc) i32 {
    return if (c < 0x20 or c == 0x7F) 1 else 0;
}
pub fn thunkIswlower(c: u16) callconv(win64_cc) i32 {
    return if (c >= 'a' and c <= 'z') 1 else 0;
}
pub fn thunkIswupper(c: u16) callconv(win64_cc) i32 {
    return if (c >= 'A' and c <= 'Z') 1 else 0;
}
pub fn thunkTowlower(c: u16) callconv(win64_cc) u16 {
    return wideToLower(c);
}
pub fn thunkTowupper(c: u16) callconv(win64_cc) u16 {
    return wideToUpper(c);
}

pub fn thunkStrchr(s: ?[*:0]const u8, c: i32) callconv(win64_cc) ?[*]const u8 {
    const p = s orelse return null;
    const ch: u8 = @truncate(@as(u32, @bitCast(c)));
    var i: usize = 0;
    while (true) : (i += 1) {
        if (p[i] == ch) return @as([*]const u8, p) + i;
        if (p[i] == 0) return null;
    }
}

pub fn thunkStrrchr(s: ?[*:0]const u8, c: i32) callconv(win64_cc) ?[*]const u8 {
    const p = s orelse return null;
    const ch: u8 = @truncate(@as(u32, @bitCast(c)));
    var last: ?[*]const u8 = null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (p[i] == ch) last = @as([*]const u8, p) + i;
        if (p[i] == 0) return last;
    }
}

pub fn thunkStrstr(haystack: ?[*:0]const u8, needle: ?[*:0]const u8) callconv(win64_cc) ?[*]const u8 {
    const h = haystack orelse return null;
    const n = needle orelse return h;
    const h_span = std.mem.span(h);
    const n_span = std.mem.span(n);
    const idx = std.mem.indexOf(u8, h_span, n_span) orelse return null;
    return @as([*]const u8, h) + idx;
}

pub fn thunkStrpbrk(s: ?[*:0]const u8, accept: ?[*:0]const u8) callconv(win64_cc) ?[*]const u8 {
    const p = s orelse return null;
    const a = accept orelse return null;
    const a_span = std.mem.span(a);
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        if (std.mem.indexOfScalar(u8, a_span, p[i]) != null) return @as([*]const u8, p) + i;
    }
    return null;
}

pub fn thunkStrspn(s: ?[*:0]const u8, accept: ?[*:0]const u8) callconv(win64_cc) usize {
    const p = s orelse return 0;
    const a = accept orelse return 0;
    const a_span = std.mem.span(a);
    var i: usize = 0;
    while (p[i] != 0 and std.mem.indexOfScalar(u8, a_span, p[i]) != null) : (i += 1) {}
    return i;
}

pub fn thunkStrcspn(s: ?[*:0]const u8, reject: ?[*:0]const u8) callconv(win64_cc) usize {
    const p = s orelse return 0;
    const r = reject orelse return std.mem.span(p).len;
    const r_span = std.mem.span(r);
    var i: usize = 0;
    while (p[i] != 0 and std.mem.indexOfScalar(u8, r_span, p[i]) == null) : (i += 1) {}
    return i;
}

pub fn thunkMbspbrk(s: ?[*:0]const u8, accept: ?[*:0]const u8) callconv(win64_cc) ?[*]const u8 {
    return thunkStrpbrk(s, accept);
}

pub fn thunkWcschr(s: ?[*:0]const u16, c: u16) callconv(win64_cc) ?[*]const u16 {
    const p = s orelse return null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (p[i] == c) return @as([*]const u16, p) + i;
        if (p[i] == 0) return null;
    }
}

pub fn thunkWcsrchr(s: ?[*:0]const u16, c: u16) callconv(win64_cc) ?[*]const u16 {
    const p = s orelse return null;
    var last: ?[*]const u16 = null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (p[i] == c) last = @as([*]const u16, p) + i;
        if (p[i] == 0) return last;
    }
}

pub fn thunkWcsstr(haystack: ?[*:0]const u16, needle: ?[*:0]const u16) callconv(win64_cc) ?[*]const u16 {
    const h = haystack orelse return null;
    const n = needle orelse return h;
    const h_len = utf16Len(h);
    const n_len = utf16Len(n);
    if (n_len == 0) return h;
    if (n_len > h_len) return null;
    const idx = std.mem.indexOf(u16, h[0..h_len], n[0..n_len]) orelse return null;
    return @as([*]const u16, h) + idx;
}

pub fn thunkWcspbrk(s: ?[*:0]const u16, accept: ?[*:0]const u16) callconv(win64_cc) ?[*]const u16 {
    const p = s orelse return null;
    const a = accept orelse return null;
    const a_len = utf16Len(a);
    const a_slice = a[0..a_len];
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        if (std.mem.indexOfScalar(u16, a_slice, p[i]) != null) return @as([*]const u16, p) + i;
    }
    return null;
}

pub fn thunkWcscat(dst: ?[*:0]u16, src: ?[*:0]const u16) callconv(win64_cc) ?[*:0]u16 {
    const d = dst orelse return null;
    const s = src orelse return d;
    var di = utf16Len(d);
    var si: usize = 0;
    while (s[si] != 0) : ({
        di += 1;
        si += 1;
    }) {
        d[di] = s[si];
    }
    d[di] = 0;
    return d;
}

pub fn thunkWcscpy(dst: ?[*]u16, src: ?[*:0]const u16) callconv(win64_cc) ?[*]u16 {
    const d = dst orelse return null;
    const s = src orelse return d;
    var i: usize = 0;
    while (true) : (i += 1) {
        d[i] = s[i];
        if (s[i] == 0) break;
    }
    return d;
}

pub fn thunkWcsncpy(dst: ?[*]u16, src: ?[*]const u16, n: usize) callconv(win64_cc) ?[*]u16 {
    const d = dst orelse return null;
    const s = src orelse return d;
    var i: usize = 0;
    while (i < n and s[i] != 0) : (i += 1) d[i] = s[i];
    while (i < n) : (i += 1) d[i] = 0;
    return d;
}

pub fn thunkWcsncat(dst: ?[*:0]u16, src: ?[*]const u16, n: usize) callconv(win64_cc) ?[*:0]u16 {
    const d = dst orelse return null;
    const s = src orelse return d;
    var di = utf16Len(d);
    var si: usize = 0;
    while (si < n and s[si] != 0) : ({
        di += 1;
        si += 1;
    }) {
        d[di] = s[si];
    }
    d[di] = 0;
    return d;
}

pub fn thunkWcscmp(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win64_cc) i32 {
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (pa[i] != pb[i]) return @as(i32, pa[i]) - @as(i32, pb[i]);
        if (pa[i] == 0) return 0;
    }
}

pub fn thunkWcsncmp(a: ?[*]const u16, b: ?[*]const u16, n: usize) callconv(win64_cc) i32 {
    if (n == 0) return 0;
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (pa[i] != pb[i]) return @as(i32, pa[i]) - @as(i32, pb[i]);
        if (pa[i] == 0) return 0;
    }
    return 0;
}

pub fn thunkWcslen(s: ?[*:0]const u16) callconv(win64_cc) usize {
    const p = s orelse return 0;
    return utf16Len(p);
}

pub fn thunkWcsnlen(s: ?[*]const u16, max_len: usize) callconv(win64_cc) usize {
    const p = s orelse return 0;
    var i: usize = 0;
    while (i < max_len and p[i] != 0) : (i += 1) {}
    return i;
}

// ============================================================================
// Section 3d: UCRT Filesystem & Stdio Thunks (with Win64 va_list Formatter/Scanner)
// ============================================================================

const WinStat64 = extern struct {
    st_dev: u32,
    st_ino: u16,
    st_mode: u16,
    st_nlink: i16,
    st_uid: i16,
    st_gid: i16,
    _pad0: u16 = 0,
    st_rdev: u32,
    _pad1: u32 = 0,
    st_size: i64,
    st_atime: i64,
    st_mtime: i64,
    st_ctime: i64,
};

const WinStat64i32 = extern struct {
    st_dev: u32,
    st_ino: u16,
    st_mode: u16,
    st_nlink: i16,
    st_uid: i16,
    st_gid: i16,
    _pad0: u16 = 0,
    st_rdev: u32,
    st_size: i32,
    st_atime: i64,
    st_mtime: i64,
    st_ctime: i64,
};

fn fillWinStat64(st: *const Statx, out: *WinStat64) void {
    out.* = .{
        .st_dev = (st.stx_dev_major << 8) | (st.stx_dev_minor & 0xFF),
        .st_ino = @truncate(st.stx_ino),
        .st_mode = st.stx_mode,
        .st_nlink = @intCast(@min(st.stx_nlink, @as(u32, std.math.maxInt(i16)))),
        .st_uid = @intCast(@min(st.stx_uid, @as(u32, std.math.maxInt(i16)))),
        .st_gid = @intCast(@min(st.stx_gid, @as(u32, std.math.maxInt(i16)))),
        .st_rdev = (st.stx_rdev_major << 8) | (st.stx_rdev_minor & 0xFF),
        .st_size = @intCast(st.stx_size),
        .st_atime = st.stx_atime.tv_sec,
        .st_mtime = st.stx_mtime.tv_sec,
        .st_ctime = st.stx_ctime.tv_sec,
    };
}

fn fillWinStat64i32(st: *const Statx, out: *WinStat64i32) void {
    out.* = .{
        .st_dev = (st.stx_dev_major << 8) | (st.stx_dev_minor & 0xFF),
        .st_ino = @truncate(st.stx_ino),
        .st_mode = st.stx_mode,
        .st_nlink = @intCast(@min(st.stx_nlink, @as(u32, std.math.maxInt(i16)))),
        .st_uid = @intCast(@min(st.stx_uid, @as(u32, std.math.maxInt(i16)))),
        .st_gid = @intCast(@min(st.stx_gid, @as(u32, std.math.maxInt(i16)))),
        .st_rdev = (st.stx_rdev_major << 8) | (st.stx_rdev_minor & 0xFF),
        .st_size = @intCast(@min(st.stx_size, @as(u64, std.math.maxInt(i32)))),
        .st_atime = st.stx_atime.tv_sec,
        .st_mtime = st.stx_mtime.tv_sec,
        .st_ctime = st.stx_ctime.tv_sec,
    };
}

fn sanitizeFopenMode(raw_mode: []const u8, out: *[32]u8) [*:0]const u8 {
    var len: usize = 0;
    for (raw_mode) |ch| {
        if (ch == 'r' or ch == 'w' or ch == 'a' or ch == '+' or ch == 'b' or ch == 'x') {
            if (len + 1 < out.len) {
                out[len] = ch;
                len += 1;
            }
        }
    }
    if (len == 0) {
        out[0] = 'r';
        len = 1;
    }
    out[len] = 0;
    return @ptrCast(out);
}

pub fn thunkAccess(pathname: ?[*:0]const u8, mode: i32) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const posix = narrowToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    return access(posix.ptr, mode & 6);
}

pub fn thunkWaccess(pathname: ?[*:0]const u16, mode: i32) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const posix = utf16ToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    return access(posix.ptr, mode & 6);
}

pub fn thunkUnlink(pathname: ?[*:0]const u8) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const posix = narrowToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    return unlink(posix.ptr);
}

pub fn thunkWunlink(pathname: ?[*:0]const u16) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const posix = utf16ToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    return unlink(posix.ptr);
}

pub fn thunkStat64(pathname: ?[*:0]const u8, out: ?*WinStat64) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const dst = out orelse return -1;
    const posix = narrowToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    var st = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, posix.ptr, 0, STATX_BASIC_STATS, &st) != 0) return -1;
    fillWinStat64(&st, dst);
    return 0;
}

pub fn thunkStat64i32(pathname: ?[*:0]const u8, out: ?*WinStat64i32) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const dst = out orelse return -1;
    const posix = narrowToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    var st = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, posix.ptr, 0, STATX_BASIC_STATS, &st) != 0) return -1;
    fillWinStat64i32(&st, dst);
    return 0;
}

pub fn thunkWstat64(pathname: ?[*:0]const u16, out: ?*WinStat64) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const dst = out orelse return -1;
    const posix = utf16ToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    var st = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, posix.ptr, 0, STATX_BASIC_STATS, &st) != 0) return -1;
    fillWinStat64(&st, dst);
    return 0;
}

pub fn thunkFstat64(fd: i32, out: ?*WinStat64) callconv(win64_cc) i32 {
    const dst = out orelse return -1;
    if (fd < 0) return -1;
    var st = std.mem.zeroes(Statx);
    if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) != 0) return -1;
    fillWinStat64(&st, dst);
    return 0;
}

pub fn thunkFilelengthi64(fd: i32) callconv(win64_cc) i64 {
    if (fd < 0) return -1;
    var st = std.mem.zeroes(Statx);
    if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) != 0) return -1;
    return @intCast(st.stx_size);
}

pub fn thunkFseeki64(stream: ?*anyopaque, offset: i64, origin: i32) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return fseeko(fp, offset, origin);
}

pub fn thunkFtelli64(stream: ?*anyopaque) callconv(win64_cc) i64 {
    const fp = stream orelse return -1;
    return ftello(fp);
}

pub fn thunkLockFile(stream: ?*anyopaque) callconv(win64_cc) void {
    const fp = stream orelse return;
    flockfile(fp);
}

pub fn thunkUnlockFile(stream: ?*anyopaque) callconv(win64_cc) void {
    const fp = stream orelse return;
    funlockfile(fp);
}

pub fn thunkFileno(stream: ?*anyopaque) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return fileno(fp);
}

pub fn thunkGetOsfhandle(fd: i32) callconv(win64_cc) isize {
    if (fd < 0) return -1;
    if (fd == 0) return 0x100;
    if (fd == 1) return 0x101;
    if (fd == 2) return 0x102;
    const h = os_thunks.wrapPosixFd(fd);
    if (h == INVALID_HANDLE_VALUE) return -1;
    return @bitCast(h);
}

pub fn thunkOpenOsfhandle(osfhandle: isize, _: i32) callconv(win64_cc) i32 {
    const h: usize = @bitCast(osfhandle);
    return os_thunks.unwrapPosixFd(h) orelse -1;
}

pub fn thunkIsatty(fd: i32) callconv(win64_cc) i32 {
    if (fd < 0) return 0;
    return isatty(fd);
}

pub fn thunkSetmode(fd: i32, mode: i32) callconv(win64_cc) i32 {
    if (fd < 0) return -1;
    _ = mode;
    return 0x8000; // _O_BINARY
}

pub fn thunkChsizeS(fd: i32, size: i64) callconv(win64_cc) i32 {
    if (fd < 0 or size < 0) return 22; // EINVAL
    return if (ftruncate(fd, size) == 0) 0 else 5; // EIO
}

pub fn thunkFopen(filename: ?[*:0]const u8, mode: ?[*:0]const u8) callconv(win64_cc) ?*anyopaque {
    const f = filename orelse return null;
    const m = mode orelse return null;
    const posix = narrowToPosixAlloc(f) orelse return null;
    defer std.heap.c_allocator.free(posix);
    var mode_buf: [32]u8 = undefined;
    const clean_mode = sanitizeFopenMode(std.mem.span(m), &mode_buf);
    return fopen(posix.ptr, clean_mode);
}

pub fn thunkWfopen(filename: ?[*:0]const u16, mode: ?[*:0]const u16) callconv(win64_cc) ?*anyopaque {
    const f = filename orelse return null;
    const m = mode orelse return null;
    const posix = utf16ToPosixAlloc(f) orelse return null;
    defer std.heap.c_allocator.free(posix);
    var raw_mode: [32]u8 = undefined;
    const mlen = wideAsciiTempBuf(m, &raw_mode);
    var mode_buf: [32]u8 = undefined;
    const clean_mode = sanitizeFopenMode(raw_mode[0..mlen], &mode_buf);
    return fopen(posix.ptr, clean_mode);
}

pub fn thunkFclose(stream: ?*anyopaque) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return fclose(fp);
}

pub fn thunkFread(ptr: ?*anyopaque, size: usize, count: usize, stream: ?*anyopaque) callconv(win64_cc) usize {
    const p = ptr orelse return 0;
    const fp = stream orelse return 0;
    return fread(p, size, count, fp);
}

pub fn thunkFwrite(ptr: ?*const anyopaque, size: usize, count: usize, stream: ?*anyopaque) callconv(win64_cc) usize {
    const p = ptr orelse return 0;
    const fp = stream orelse return 0;
    return fwrite(p, size, count, fp);
}

pub fn thunkFflush(stream: ?*anyopaque) callconv(win64_cc) i32 {
    return fflush(stream);
}

pub fn thunkFgets(str: ?[*]u8, n: i32, stream: ?*anyopaque) callconv(win64_cc) ?[*]u8 {
    const s = str orelse return null;
    const fp = stream orelse return null;
    return fgets(s, n, fp);
}

pub fn thunkFputs(str: ?[*:0]const u8, stream: ?*anyopaque) callconv(win64_cc) i32 {
    const s = str orelse return -1;
    const fp = stream orelse return -1;
    return fputs(s, fp);
}

pub fn thunkFgetc(stream: ?*anyopaque) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return fgetc(fp);
}

pub fn thunkFputc(c: i32, stream: ?*anyopaque) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return fputc(c, fp);
}

pub fn thunkFeof(stream: ?*anyopaque) callconv(win64_cc) i32 {
    const fp = stream orelse return 0;
    return feof(fp);
}

pub fn thunkFerror(stream: ?*anyopaque) callconv(win64_cc) i32 {
    const fp = stream orelse return 0;
    return ferror(fp);
}

pub fn thunkClearerr(stream: ?*anyopaque) callconv(win64_cc) void {
    const fp = stream orelse return;
    clearerr(fp);
}

pub fn thunkFseek(stream: ?*anyopaque, offset: i32, origin: i32) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return fseek(fp, @intCast(offset), origin);
}

pub fn thunkFtell(stream: ?*anyopaque) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return @truncate(ftell(fp));
}

pub fn thunkRewind(stream: ?*anyopaque) callconv(win64_cc) void {
    const fp = stream orelse return;
    rewind(fp);
}

pub fn thunkRemove(pathname: ?[*:0]const u8) callconv(win64_cc) i32 {
    const p = pathname orelse return -1;
    const posix = narrowToPosixAlloc(p) orelse return -1;
    defer std.heap.c_allocator.free(posix);
    return remove(posix.ptr);
}

pub fn thunkRename(oldpath: ?[*:0]const u8, newpath: ?[*:0]const u8) callconv(win64_cc) i32 {
    const op = oldpath orelse return -1;
    const np = newpath orelse return -1;
    const p_old = narrowToPosixAlloc(op) orelse return -1;
    defer std.heap.c_allocator.free(p_old);
    const p_new = narrowToPosixAlloc(np) orelse return -1;
    defer std.heap.c_allocator.free(p_new);
    return rename(p_old.ptr, p_new.ptr);
}

pub fn thunkSetvbuf(stream: ?*anyopaque, buf: ?[*]u8, mode: i32, size: usize) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    return setvbuf(fp, buf, mode, size);
}

pub fn thunkCputs(str: ?[*:0]const u8) callconv(win64_cc) i32 {
    const s = str orelse return -1;
    const span = std.mem.span(s);
    const n = write(1, span.ptr, span.len);
    return if (n < 0) -1 else 0;
}

fn formatFloatFixedAlloc(allocator: std.mem.Allocator, val: f64, prec: usize) ![]u8 {
    const base_prec = @min(prec, 18);
    var base: []u8 = undefined;
    var found = false;
    inline for (0..19) |p| {
        if (base_prec == p) {
            base = try std.fmt.allocPrint(allocator, "{d:." ++ std.fmt.comptimePrint("{d}", .{p}) ++ "}", .{val});
            found = true;
        }
    }
    if (!found) {
        base = try std.fmt.allocPrint(allocator, "{d:.6}", .{val});
    }
    if (prec <= 18) return base;
    defer allocator.free(base);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(allocator, base);
    try out.appendNTimes(allocator, '0', prec - 18);
    return try out.toOwnedSlice(allocator);
}

fn normalizeSci10(abs_v: f64) struct { mant: f64, exp10: i32 } {
    if (abs_v == 0.0) return .{ .mant = 0.0, .exp10 = 0 };
    var exp10: i32 = @intFromFloat(@floor(@log10(abs_v)));
    var mant: f64 = if (exp10 < -300)
        (abs_v * 1e100) / std.math.pow(f64, 10.0, @floatFromInt(exp10 + 100))
    else
        abs_v / std.math.pow(f64, 10.0, @floatFromInt(exp10));
    while (mant >= 10.0) {
        mant /= 10.0;
        exp10 += 1;
    }
    while (mant < 1.0 and mant > 0.0) {
        mant *= 10.0;
        exp10 -= 1;
    }
    return .{ .mant = mant, .exp10 = exp10 };
}

fn trimTrailingFloatZeros(s: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, s, '.') == null) return s;
    var trimmed = s;
    while (trimmed.len > 0 and trimmed[trimmed.len - 1] == '0') {
        trimmed = trimmed[0 .. trimmed.len - 1];
    }
    if (trimmed.len > 0 and trimmed[trimmed.len - 1] == '.') {
        trimmed = trimmed[0 .. trimmed.len - 1];
    }
    return trimmed;
}

// Win64 va_list (flat array of 64-bit slots) printf formatter.
fn formatWin64PrintfUtf8(
    allocator: std.mem.Allocator,
    fmt: []const u8,
    arglist: ?[*]const u64,
    default_wide_strings: bool,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var arg_idx: usize = 0;
    const nextArg = struct {
        fn get(list: ?[*]const u64, idx: *usize) u64 {
            const p = list orelse return 0;
            const v = p[idx.*];
            idx.* += 1;
            return v;
        }
    }.get;

    var i: usize = 0;
    while (i < fmt.len) {
        if (fmt[i] != '%') {
            try out.append(allocator, fmt[i]);
            i += 1;
            continue;
        }
        i += 1;
        if (i >= fmt.len) break;
        if (fmt[i] == '%') {
            try out.append(allocator, '%');
            i += 1;
            continue;
        }

        // Flags
        var left_align = false;
        var force_sign = false;
        var space_sign = false;
        var alt_form = false;
        var zero_pad = false;
        while (i < fmt.len) : (i += 1) {
            switch (fmt[i]) {
                '-' => left_align = true,
                '+' => force_sign = true,
                ' ' => space_sign = true,
                '#' => alt_form = true,
                '0' => zero_pad = true,
                else => break,
            }
        }

        // Width
        var width: usize = 0;
        if (i < fmt.len and fmt[i] == '*') {
            i += 1;
            const w: i32 = @truncate(@as(i64, @bitCast(nextArg(arglist, &arg_idx))));
            if (w < 0) {
                left_align = true;
                width = @intCast(-w);
            } else {
                width = @intCast(w);
            }
        } else {
            while (i < fmt.len and fmt[i] >= '0' and fmt[i] <= '9') : (i += 1) {
                width = width * 10 + (fmt[i] - '0');
            }
        }

        // Precision
        var has_prec = false;
        var prec: usize = 0;
        if (i < fmt.len and fmt[i] == '.') {
            has_prec = true;
            i += 1;
            if (i < fmt.len and fmt[i] == '*') {
                i += 1;
                const p_val: i32 = @truncate(@as(i64, @bitCast(nextArg(arglist, &arg_idx))));
                if (p_val < 0) {
                    has_prec = false;
                } else {
                    prec = @intCast(p_val);
                }
            } else {
                while (i < fmt.len and fmt[i] >= '0' and fmt[i] <= '9') : (i += 1) {
                    prec = prec * 10 + (fmt[i] - '0');
                }
            }
        }

        // Length modifier
        const LenMod = enum { none, hh, h, l, ll, z };
        var len_mod: LenMod = .none;
        if (i < fmt.len) {
            if (fmt[i] == 'h') {
                i += 1;
                if (i < fmt.len and fmt[i] == 'h') {
                    len_mod = .hh;
                    i += 1;
                } else {
                    len_mod = .h;
                }
            } else if (fmt[i] == 'l') {
                i += 1;
                if (i < fmt.len and fmt[i] == 'l') {
                    len_mod = .ll;
                    i += 1;
                } else {
                    len_mod = .l;
                }
            } else if (fmt[i] == 'z' or fmt[i] == 't' or fmt[i] == 'j') {
                len_mod = .z;
                i += 1;
            } else if (fmt[i] == 'L') {
                i += 1;
            } else if (fmt[i] == 'I') {
                i += 1;
                if (i + 1 < fmt.len and fmt[i] == '6' and fmt[i + 1] == '4') {
                    len_mod = .ll;
                    i += 2;
                } else if (i + 1 < fmt.len and fmt[i] == '3' and fmt[i + 1] == '2') {
                    len_mod = .none;
                    i += 2;
                } else {
                    len_mod = .z;
                }
            }
        }

        if (i >= fmt.len) break;
        const spec = fmt[i];
        i += 1;

        var piece: std.ArrayList(u8) = .empty;
        defer piece.deinit(allocator);

        switch (spec) {
            'd', 'i' => {
                const raw = nextArg(arglist, &arg_idx);
                const val: i64 = switch (len_mod) {
                    .ll, .z => @bitCast(raw),
                    .h => @as(i16, @truncate(@as(i64, @bitCast(raw)))),
                    .hh => @as(i8, @truncate(@as(i64, @bitCast(raw)))),
                    .none, .l => @as(i32, @truncate(@as(i64, @bitCast(raw)))),
                };
                var sign_ch: ?u8 = null;
                var mag: u64 = 0;
                if (val < 0) {
                    sign_ch = '-';
                    mag = @bitCast(-%val);
                } else {
                    if (force_sign) sign_ch = '+' else if (space_sign) sign_ch = ' ';
                    mag = @intCast(val);
                }
                var digs: [32]u8 = undefined;
                var dlen: usize = 0;
                if (mag == 0) {
                    if (!(has_prec and prec == 0)) {
                        digs[0] = '0';
                        dlen = 1;
                    }
                } else {
                    var v = mag;
                    while (v != 0) : (v /= 10) {
                        digs[dlen] = '0' + @as(u8, @intCast(v % 10));
                        dlen += 1;
                    }
                }
                if (sign_ch) |sc| try piece.append(allocator, sc);
                if (has_prec and prec > dlen) {
                    try piece.appendNTimes(allocator, '0', prec - dlen);
                } else if (!has_prec and zero_pad and !left_align) {
                    const prefix_len: usize = if (sign_ch != null) 1 else 0;
                    if (width > prefix_len + dlen) {
                        try piece.appendNTimes(allocator, '0', width - prefix_len - dlen);
                    }
                }
                while (dlen > 0) {
                    dlen -= 1;
                    try piece.append(allocator, digs[dlen]);
                }
            },
            'u', 'x', 'X', 'o', 'p' => {
                const raw = nextArg(arglist, &arg_idx);
                const val: u64 = if (spec == 'p') raw else switch (len_mod) {
                    .ll, .z => raw,
                    .h => @as(u16, @truncate(raw)),
                    .hh => @as(u8, @truncate(raw)),
                    .none, .l => @as(u32, @truncate(raw)),
                };
                const base: u64 = switch (spec) {
                    'o' => 8,
                    'u' => 10,
                    else => 16,
                };
                const upper = (spec == 'X' or spec == 'p');
                var digs: [32]u8 = undefined;
                var dlen: usize = 0;
                if (val == 0) {
                    if (!(has_prec and prec == 0) or spec == 'p') {
                        digs[0] = '0';
                        dlen = 1;
                    }
                } else {
                    var v = val;
                    while (v != 0) : (v /= base) {
                        const d: u8 = @intCast(v % base);
                        digs[dlen] = if (d < 10) ('0' + d) else ((if (upper) @as(u8, 'A') else 'a') + (d - 10));
                        dlen += 1;
                    }
                }
                const prefix: []const u8 = if (spec == 'p') "0x" else if (alt_form and val != 0) switch (spec) {
                    'x' => "0x",
                    'X' => "0X",
                    'o' => "0",
                    else => "",
                } else "";
                try piece.appendSlice(allocator, prefix);
                const min_digs: usize = if (spec == 'p') 16 else if (has_prec) prec else 0;
                if (min_digs > dlen) {
                    try piece.appendNTimes(allocator, '0', min_digs - dlen);
                } else if (!has_prec and spec != 'p' and zero_pad and !left_align) {
                    if (width > prefix.len + dlen) {
                        try piece.appendNTimes(allocator, '0', width - prefix.len - dlen);
                    }
                }
                while (dlen > 0) {
                    dlen -= 1;
                    try piece.append(allocator, digs[dlen]);
                }
            },
            's', 'S' => {
                const raw = nextArg(arglist, &arg_idx);
                const is_wide = if (len_mod == .l) true else if (len_mod == .h) false else if (spec == 'S') !default_wide_strings else default_wide_strings;
                if (raw == 0) {
                    const null_str = "(null)";
                    const take = if (has_prec) @min(prec, null_str.len) else null_str.len;
                    try piece.appendSlice(allocator, null_str[0..take]);
                } else if (is_wide) {
                    const wp: [*:0]const u16 = @ptrFromInt(raw);
                    const wlen = utf16Len(wp);
                    const limit = if (has_prec) @min(prec, wlen) else wlen;
                    var wi: usize = 0;
                    while (wi < limit) {
                        var cp: u21 = wp[wi];
                        wi += 1;
                        if (cp >= 0xD800 and cp <= 0xDBFF and wi < limit and wp[wi] >= 0xDC00 and wp[wi] <= 0xDFFF) {
                            cp = 0x10000 + (((cp - 0xD800) << 10) | (wp[wi] - 0xDC00));
                            wi += 1;
                        }
                        var enc: [4]u8 = undefined;
                        const elen = std.unicode.utf8Encode(cp, &enc) catch 1;
                        try piece.appendSlice(allocator, enc[0..elen]);
                    }
                } else {
                    const np: [*:0]const u8 = @ptrFromInt(raw);
                    var nlen: usize = 0;
                    while (np[nlen] != 0 and (!has_prec or nlen < prec)) : (nlen += 1) {}
                    try piece.appendSlice(allocator, np[0..nlen]);
                }
            },
            'c', 'C' => {
                const raw = nextArg(arglist, &arg_idx);
                const is_wide = if (len_mod == .l) true else if (len_mod == .h) false else if (spec == 'C') !default_wide_strings else default_wide_strings;
                if (is_wide) {
                    const cp: u21 = @truncate(raw & 0xFFFF);
                    var enc: [4]u8 = undefined;
                    const elen = std.unicode.utf8Encode(cp, &enc) catch 1;
                    try piece.appendSlice(allocator, enc[0..elen]);
                } else {
                    try piece.append(allocator, @truncate(raw));
                }
            },
            'f', 'F', 'e', 'E', 'g', 'G' => {
                const raw = nextArg(arglist, &arg_idx);
                const fval: f64 = @bitCast(raw);
                const p_use: usize = if (has_prec) prec else 6;
                if (std.math.isNan(fval)) {
                    try piece.appendSlice(allocator, if (spec == 'F' or spec == 'E' or spec == 'G') "NAN" else "nan");
                } else if (std.math.isInf(fval)) {
                    if (fval < 0) try piece.append(allocator, '-') else if (force_sign) try piece.append(allocator, '+');
                    try piece.appendSlice(allocator, if (spec == 'F' or spec == 'E' or spec == 'G') "INF" else "inf");
                } else {
                    var abs_v = fval;
                    if (std.math.signbit(fval)) {
                        try piece.append(allocator, '-');
                        abs_v = -fval;
                    } else if (force_sign) {
                        try piece.append(allocator, '+');
                    } else if (space_sign) {
                        try piece.append(allocator, ' ');
                    }

                    if (spec == 'e' or spec == 'E') {
                        var norm = normalizeSci10(abs_v);
                        var s = try formatFloatFixedAlloc(allocator, norm.mant, p_use);
                        if (abs_v != 0.0 and s.len >= 2 and s[0] == '1' and s[1] == '0') {
                            allocator.free(s);
                            norm.exp10 += 1;
                            s = try formatFloatFixedAlloc(allocator, 1.0, p_use);
                        }
                        defer allocator.free(s);
                        try piece.appendSlice(allocator, s);
                        if (alt_form and p_use == 0 and std.mem.indexOfScalar(u8, s, '.') == null) {
                            try piece.append(allocator, '.');
                        }
                        try piece.append(allocator, if (spec == 'E') 'E' else 'e');
                        try piece.append(allocator, if (norm.exp10 < 0) '-' else '+');
                        const eabs: u32 = @intCast(if (norm.exp10 < 0) -norm.exp10 else norm.exp10);
                        const es = try std.fmt.allocPrint(allocator, "{d:0>2}", .{eabs});
                        defer allocator.free(es);
                        try piece.appendSlice(allocator, es);
                    } else if (spec == 'g' or spec == 'G') {
                        const p_sig: usize = if (has_prec) @max(prec, 1) else 6;
                        var norm = normalizeSci10(abs_v);
                        var sci_s = try formatFloatFixedAlloc(allocator, norm.mant, p_sig - 1);
                        if (abs_v != 0.0 and sci_s.len >= 2 and sci_s[0] == '1' and sci_s[1] == '0') {
                            allocator.free(sci_s);
                            norm.exp10 += 1;
                            sci_s = try formatFloatFixedAlloc(allocator, 1.0, p_sig - 1);
                        }
                        const use_sci = (abs_v != 0.0) and (norm.exp10 < -4 or norm.exp10 >= @as(i32, @intCast(p_sig)));
                        if (use_sci) {
                            defer allocator.free(sci_s);
                            const body = if (alt_form) sci_s else trimTrailingFloatZeros(sci_s);
                            try piece.appendSlice(allocator, body);
                            if (alt_form and std.mem.indexOfScalar(u8, body, '.') == null) {
                                try piece.append(allocator, '.');
                            }
                            try piece.append(allocator, if (spec == 'G') 'E' else 'e');
                            try piece.append(allocator, if (norm.exp10 < 0) '-' else '+');
                            const eabs: u32 = @intCast(if (norm.exp10 < 0) -norm.exp10 else norm.exp10);
                            const es = try std.fmt.allocPrint(allocator, "{d:0>2}", .{eabs});
                            defer allocator.free(es);
                            try piece.appendSlice(allocator, es);
                        } else {
                            allocator.free(sci_s);
                            const frac_digits: usize = @intCast(@max(@as(i32, @intCast(p_sig)) - 1 - norm.exp10, 0));
                            const fix_s = try formatFloatFixedAlloc(allocator, abs_v, frac_digits);
                            defer allocator.free(fix_s);
                            const body = if (alt_form) fix_s else trimTrailingFloatZeros(fix_s);
                            try piece.appendSlice(allocator, body);
                            if (alt_form and std.mem.indexOfScalar(u8, body, '.') == null) {
                                try piece.append(allocator, '.');
                            }
                        }
                    } else {
                        const s = try formatFloatFixedAlloc(allocator, abs_v, p_use);
                        defer allocator.free(s);
                        try piece.appendSlice(allocator, s);
                        if (alt_form and p_use == 0 and std.mem.indexOfScalar(u8, s, '.') == null) {
                            try piece.append(allocator, '.');
                        }
                    }
                }
            },
            'n' => {
                const raw = nextArg(arglist, &arg_idx);
                if (raw != 0) {
                    const ptr: *i32 = @ptrFromInt(raw);
                    ptr.* = @intCast(out.items.len);
                }
                continue;
            },
            else => {
                try piece.append(allocator, '%');
                try piece.append(allocator, spec);
            },
        }

        if (width > piece.items.len) {
            const pad = width - piece.items.len;
            if (left_align) {
                try out.appendSlice(allocator, piece.items);
                try out.appendNTimes(allocator, ' ', pad);
            } else {
                try out.appendNTimes(allocator, ' ', pad);
                try out.appendSlice(allocator, piece.items);
            }
        } else {
            try out.appendSlice(allocator, piece.items);
        }
    }

    return try out.toOwnedSlice(allocator);
}

pub fn thunkStdioCommonVsprintf(
    _: u64,
    buffer: ?[*]u8,
    buffer_count: usize,
    format: ?[*:0]const u8,
    _: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    const fmt = format orelse return -1;
    const formatted = formatWin64PrintfUtf8(std.heap.c_allocator, std.mem.span(fmt), arglist, false) catch return -1;
    defer std.heap.c_allocator.free(formatted);

    if (buffer == null or buffer_count == 0) {
        return @intCast(formatted.len);
    }
    const dst = buffer.?;
    const copy_len = @min(formatted.len, buffer_count - 1);
    @memcpy(dst[0..copy_len], formatted[0..copy_len]);
    dst[copy_len] = 0;
    return @intCast(formatted.len);
}

pub fn thunkStdioCommonVsprintfS(
    options: u64,
    buffer: ?[*]u8,
    buffer_count: usize,
    format: ?[*:0]const u8,
    locale: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    return thunkStdioCommonVsprintf(options, buffer, buffer_count, format, locale, arglist);
}

pub fn thunkStdioCommonVsnprintfS(
    _: u64,
    buffer: ?[*]u8,
    buffer_count: usize,
    max_count: usize,
    format: ?[*:0]const u8,
    _: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    const fmt = format orelse return -1;
    const formatted = formatWin64PrintfUtf8(std.heap.c_allocator, std.mem.span(fmt), arglist, false) catch return -1;
    defer std.heap.c_allocator.free(formatted);

    if (buffer == null or buffer_count == 0) return @intCast(formatted.len);
    const dst = buffer.?;
    const truncate_flag: usize = std.math.maxInt(usize);
    const effective_cap = if (max_count == truncate_flag) buffer_count - 1 else @min(buffer_count - 1, max_count);
    const copy_len = @min(formatted.len, effective_cap);
    @memcpy(dst[0..copy_len], formatted[0..copy_len]);
    dst[copy_len] = 0;
    return @intCast(copy_len);
}

pub fn thunkStdioCommonVfprintf(
    _: u64,
    stream: ?*anyopaque,
    format: ?[*:0]const u8,
    _: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    const fmt = format orelse return -1;
    const formatted = formatWin64PrintfUtf8(std.heap.c_allocator, std.mem.span(fmt), arglist, false) catch return -1;
    defer std.heap.c_allocator.free(formatted);
    const written = fwrite(formatted.ptr, 1, formatted.len, fp);
    return @intCast(written);
}

pub fn thunkStdioCommonVfprintfS(
    options: u64,
    stream: ?*anyopaque,
    format: ?[*:0]const u8,
    locale: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    return thunkStdioCommonVfprintf(options, stream, format, locale, arglist);
}

pub fn thunkStdioCommonVfwprintf(
    _: u64,
    stream: ?*anyopaque,
    format: ?[*:0]const u16,
    _: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    const fp = stream orelse return -1;
    const fmt = format orelse return -1;
    const fmt_utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, fmt) catch return -1;
    defer std.heap.c_allocator.free(fmt_utf8);
    const formatted = formatWin64PrintfUtf8(std.heap.c_allocator, fmt_utf8, arglist, true) catch return -1;
    defer std.heap.c_allocator.free(formatted);
    const written = fwrite(formatted.ptr, 1, formatted.len, fp);
    return @intCast(written);
}

pub fn thunkStdioCommonVswprintf(
    _: u64,
    buffer: ?[*]u16,
    buffer_count: usize,
    format: ?[*:0]const u16,
    _: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    const fmt = format orelse return -1;
    const fmt_utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, fmt) catch return -1;
    defer std.heap.c_allocator.free(fmt_utf8);
    const formatted = formatWin64PrintfUtf8(std.heap.c_allocator, fmt_utf8, arglist, true) catch return -1;
    defer std.heap.c_allocator.free(formatted);

    var utf16_out: std.ArrayList(u16) = .empty;
    defer utf16_out.deinit(std.heap.c_allocator);
    var i: usize = 0;
    while (i < formatted.len) {
        const seq = std.unicode.utf8ByteSequenceLength(formatted[i]) catch 1;
        const cp: u21 = if (i + seq <= formatted.len) (std.unicode.utf8Decode(formatted[i .. i + seq]) catch formatted[i]) else formatted[i];
        i += @min(seq, formatted.len - i);
        if (cp <= 0xFFFF) {
            utf16_out.append(std.heap.c_allocator, @intCast(cp)) catch return -1;
        } else {
            const v = cp - 0x10000;
            utf16_out.append(std.heap.c_allocator, @intCast(0xD800 + (v >> 10))) catch return -1;
            utf16_out.append(std.heap.c_allocator, @intCast(0xDC00 + (v & 0x3FF))) catch return -1;
        }
    }

    if (buffer == null or buffer_count == 0) {
        return @intCast(utf16_out.items.len);
    }
    const dst = buffer.?;
    const copy_len = @min(utf16_out.items.len, buffer_count - 1);
    @memcpy(dst[0..copy_len], utf16_out.items[0..copy_len]);
    dst[copy_len] = 0;
    return @intCast(utf16_out.items.len);
}

pub fn thunkStdioCommonVswprintfS(
    options: u64,
    buffer: ?[*]u16,
    buffer_count: usize,
    format: ?[*:0]const u16,
    locale: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    return thunkStdioCommonVswprintf(options, buffer, buffer_count, format, locale, arglist);
}

fn scanWin64Utf8(
    input: []const u8,
    fmt: []const u8,
    arglist: ?[*]const u64,
    wide_output: bool,
) i32 {
    var in_i: usize = 0;
    var fmt_i: usize = 0;
    var arg_idx: usize = 0;
    var assigned: i32 = 0;

    const nextPtr = struct {
        fn get(list: ?[*]const u64, idx: *usize) usize {
            const p = list orelse return 0;
            const v: usize = @intCast(p[idx.*]);
            idx.* += 1;
            return v;
        }
    }.get;

    while (fmt_i < fmt.len) {
        if (std.ascii.isWhitespace(fmt[fmt_i])) {
            while (fmt_i < fmt.len and std.ascii.isWhitespace(fmt[fmt_i])) : (fmt_i += 1) {}
            while (in_i < input.len and std.ascii.isWhitespace(input[in_i])) : (in_i += 1) {}
            continue;
        }
        if (fmt[fmt_i] != '%') {
            if (in_i >= input.len or input[in_i] != fmt[fmt_i]) break;
            in_i += 1;
            fmt_i += 1;
            continue;
        }
        fmt_i += 1;
        if (fmt_i >= fmt.len) break;
        if (fmt[fmt_i] == '%') {
            if (in_i >= input.len or input[in_i] != '%') break;
            in_i += 1;
            fmt_i += 1;
            continue;
        }

        var suppress = false;
        if (fmt[fmt_i] == '*') {
            suppress = true;
            fmt_i += 1;
        }

        var max_width: usize = std.math.maxInt(usize);
        if (fmt_i < fmt.len and fmt[fmt_i] >= '0' and fmt[fmt_i] <= '9') {
            max_width = 0;
            while (fmt_i < fmt.len and fmt[fmt_i] >= '0' and fmt[fmt_i] <= '9') : (fmt_i += 1) {
                max_width = max_width * 10 + (fmt[fmt_i] - '0');
            }
        }

        var is_long = false;
        var is_ll = false;
        var is_short = false;
        if (fmt_i < fmt.len and fmt[fmt_i] == 'l') {
            fmt_i += 1;
            if (fmt_i < fmt.len and fmt[fmt_i] == 'l') {
                is_ll = true;
                fmt_i += 1;
            } else {
                is_long = true;
            }
        } else if (fmt_i < fmt.len and fmt[fmt_i] == 'h') {
            is_short = true;
            fmt_i += 1;
            if (fmt_i < fmt.len and fmt[fmt_i] == 'h') fmt_i += 1;
        }

        if (fmt_i >= fmt.len) break;
        const spec = fmt[fmt_i];
        fmt_i += 1;

        if (spec == 'n') {
            if (!suppress) {
                const ptr = nextPtr(arglist, &arg_idx);
                if (ptr != 0) @as(*i32, @ptrFromInt(ptr)).* = @intCast(in_i);
            }
            continue;
        }

        if (spec != 'c') {
            while (in_i < input.len and std.ascii.isWhitespace(input[in_i])) : (in_i += 1) {}
        }
        if (in_i >= input.len) {
            if (assigned == 0) return -1;
            break;
        }

        switch (spec) {
            'd', 'i', 'u', 'x', 'X', 'o' => {
                const base: c_int = switch (spec) {
                    'd', 'u' => 10,
                    'x', 'X' => 16,
                    'o' => 8,
                    else => 0,
                };
                var tmp: [128]u8 = undefined;
                const avail = @min(@min(input.len - in_i, max_width), tmp.len - 1);
                @memcpy(tmp[0..avail], input[in_i .. in_i + avail]);
                tmp[avail] = 0;
                var endp: ?[*]u8 = null;
                const uval = if (spec == 'u' or spec == 'x' or spec == 'X' or spec == 'o')
                    strtoull(@ptrCast(&tmp), &endp, base)
                else
                    @as(u64, @bitCast(strtoll(@ptrCast(&tmp), &endp, base)));
                const consumed = if (endp) |ep| @intFromPtr(ep) - @intFromPtr(&tmp) else 0;
                if (consumed == 0) break;
                in_i += consumed;
                if (!suppress) {
                    const ptr = nextPtr(arglist, &arg_idx);
                    if (ptr != 0) {
                        if (is_ll) {
                            @as(*u64, @ptrFromInt(ptr)).* = uval;
                        } else if (is_short) {
                            @as(*u16, @ptrFromInt(ptr)).* = @truncate(uval);
                        } else {
                            @as(*u32, @ptrFromInt(ptr)).* = @truncate(uval);
                        }
                    }
                    assigned += 1;
                }
            },
            'f', 'e', 'g', 'E', 'G' => {
                var tmp: [128]u8 = undefined;
                const avail = @min(@min(input.len - in_i, max_width), tmp.len - 1);
                @memcpy(tmp[0..avail], input[in_i .. in_i + avail]);
                tmp[avail] = 0;
                var endp: ?[*]u8 = null;
                const fval = strtod(@ptrCast(&tmp), &endp);
                const consumed = if (endp) |ep| @intFromPtr(ep) - @intFromPtr(&tmp) else 0;
                if (consumed == 0) break;
                in_i += consumed;
                if (!suppress) {
                    const ptr = nextPtr(arglist, &arg_idx);
                    if (ptr != 0) {
                        if (is_long) {
                            @as(*f64, @ptrFromInt(ptr)).* = fval;
                        } else {
                            @as(*f32, @ptrFromInt(ptr)).* = @floatCast(fval);
                        }
                    }
                    assigned += 1;
                }
            },
            's' => {
                const start = in_i;
                var taken: usize = 0;
                while (in_i < input.len and taken < max_width and !std.ascii.isWhitespace(input[in_i])) : ({
                    in_i += 1;
                    taken += 1;
                }) {}
                if (taken == 0) break;
                if (!suppress) {
                    const ptr = nextPtr(arglist, &arg_idx);
                    if (ptr != 0) {
                        const tok = input[start..in_i];
                        if (wide_output or is_long) {
                            const dst: [*]u16 = @ptrFromInt(ptr);
                            for (tok, 0..) |ch, k| dst[k] = ch;
                            dst[tok.len] = 0;
                        } else {
                            const dst: [*]u8 = @ptrFromInt(ptr);
                            @memcpy(dst[0..tok.len], tok);
                            dst[tok.len] = 0;
                        }
                    }
                    assigned += 1;
                }
            },
            'c' => {
                const cnt = if (max_width == std.math.maxInt(usize)) 1 else max_width;
                if (in_i + cnt > input.len) break;
                if (!suppress) {
                    const ptr = nextPtr(arglist, &arg_idx);
                    if (ptr != 0) {
                        if (wide_output or is_long) {
                            const dst: [*]u16 = @ptrFromInt(ptr);
                            for (0..cnt) |k| dst[k] = input[in_i + k];
                        } else {
                            const dst: [*]u8 = @ptrFromInt(ptr);
                            @memcpy(dst[0..cnt], input[in_i .. in_i + cnt]);
                        }
                    }
                    assigned += 1;
                }
                in_i += cnt;
            },
            else => break,
        }
    }

    return assigned;
}

pub fn thunkStdioCommonVsscanf(
    _: u64,
    buffer: ?[*]const u8,
    buffer_count: usize,
    format: ?[*:0]const u8,
    _: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    const buf = buffer orelse return -1;
    const fmt = format orelse return -1;
    var len: usize = 0;
    const max_scan = if (buffer_count == std.math.maxInt(usize)) 65536 else buffer_count;
    while (len < max_scan and buf[len] != 0) : (len += 1) {}
    return scanWin64Utf8(buf[0..len], std.mem.span(fmt), arglist, false);
}

pub fn thunkStdioCommonVswscanf(
    _: u64,
    buffer: ?[*]const u16,
    buffer_count: usize,
    format: ?[*:0]const u16,
    _: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    const buf = buffer orelse return -1;
    const fmt = format orelse return -1;
    const allocator = std.heap.c_allocator;
    var wlen: usize = 0;
    const max_scan = if (buffer_count == std.math.maxInt(usize)) 65536 else buffer_count;
    while (wlen < max_scan and buf[wlen] != 0) : (wlen += 1) {}
    var in_utf8: std.ArrayList(u8) = .empty;
    defer in_utf8.deinit(allocator);
    for (buf[0..wlen]) |wc| {
        in_utf8.append(allocator, if (wc < 128) @intCast(wc) else '?') catch return -1;
    }
    const fmt_utf8 = path_mod.utf16ZToUtf8Alloc(allocator, fmt) catch return -1;
    defer allocator.free(fmt_utf8);
    return scanWin64Utf8(in_utf8.items, fmt_utf8, arglist, true);
}

// ============================================================================
// Section 3e: UCRT Time, Heap, Utility, Runtime & Environment Thunks
// ============================================================================

threadlocal var tls_gmtime_buf: WinTm = std.mem.zeroes(WinTm);
threadlocal var tls_localtime_buf: WinTm = std.mem.zeroes(WinTm);
var g_timezone_secs: i32 = 0;
var g_tz_std_name = [_:0]u8{ 'U', 'T', 'C' };
var g_tz_dst_name = [_:0]u8{ 'U', 'T', 'C' };
var g_tzname_ptrs = [2][*:0]u8{ &g_tz_std_name, &g_tz_dst_name };

fn copyLibcToWinTm(src: *const LibcTm, dst: *WinTm) void {
    dst.* = .{
        .tm_sec = @intCast(src.tm_sec),
        .tm_min = @intCast(src.tm_min),
        .tm_hour = @intCast(src.tm_hour),
        .tm_mday = @intCast(src.tm_mday),
        .tm_mon = @intCast(src.tm_mon),
        .tm_year = @intCast(src.tm_year),
        .tm_wday = @intCast(src.tm_wday),
        .tm_yday = @intCast(src.tm_yday),
        .tm_isdst = @intCast(src.tm_isdst),
    };
}

fn copyWinToLibcTm(src: *const WinTm, dst: *LibcTm) void {
    dst.* = .{
        .tm_sec = src.tm_sec,
        .tm_min = src.tm_min,
        .tm_hour = src.tm_hour,
        .tm_mday = src.tm_mday,
        .tm_mon = src.tm_mon,
        .tm_year = src.tm_year,
        .tm_wday = src.tm_wday,
        .tm_yday = src.tm_yday,
        .tm_isdst = src.tm_isdst,
        .tm_gmtoff = 0,
        .tm_zone = null,
    };
}

pub fn thunkGmtime64(timer: ?*const i64) callconv(win64_cc) ?*WinTm {
    const t = timer orelse return null;
    if (t.* < 0) return null;
    var ltm: LibcTm = undefined;
    if (gmtime_r(t, &ltm) == null) return null;
    copyLibcToWinTm(&ltm, &tls_gmtime_buf);
    return &tls_gmtime_buf;
}

pub fn thunkGmtime64S(out_tm: ?*WinTm, timer: ?*const i64) callconv(win64_cc) i32 {
    const dst = out_tm orelse return 22;
    const t = timer orelse return 22;
    if (t.* < 0) return 22;
    var ltm: LibcTm = undefined;
    if (gmtime_r(t, &ltm) == null) return 22;
    copyLibcToWinTm(&ltm, dst);
    return 0;
}

pub fn thunkLocaltime64(timer: ?*const i64) callconv(win64_cc) ?*WinTm {
    const t = timer orelse return null;
    if (t.* < 0) return null;
    var ltm: LibcTm = undefined;
    if (localtime_r(t, &ltm) == null) return null;
    copyLibcToWinTm(&ltm, &tls_localtime_buf);
    return &tls_localtime_buf;
}

pub fn thunkLocaltime64S(out_tm: ?*WinTm, timer: ?*const i64) callconv(win64_cc) i32 {
    const dst = out_tm orelse return 22;
    const t = timer orelse return 22;
    if (t.* < 0) return 22;
    var ltm: LibcTm = undefined;
    if (localtime_r(t, &ltm) == null) return 22;
    copyLibcToWinTm(&ltm, dst);
    return 0;
}

pub fn thunkMktime64(tm_ptr: ?*WinTm) callconv(win64_cc) i64 {
    const wtm = tm_ptr orelse return -1;
    var ltm: LibcTm = undefined;
    copyWinToLibcTm(wtm, &ltm);
    const res = mktime(&ltm);
    copyLibcToWinTm(&ltm, wtm);
    return res;
}

pub fn thunkTime64(timer: ?*i64) callconv(win64_cc) i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(CLOCK_REALTIME, &ts);
    if (timer) |p| p.* = ts.tv_sec;
    return ts.tv_sec;
}

pub fn thunkTzset() callconv(win64_cc) void {
    tzset();
}

pub fn thunkTimezone() callconv(win64_cc) *i32 {
    return &g_timezone_secs;
}

pub fn thunkTzname() callconv(win64_cc) *[2][*:0]u8 {
    return &g_tzname_ptrs;
}

pub fn thunkStrftime(dst: ?[*]u8, maxsize: usize, format: ?[*:0]const u8, tm_ptr: ?*const WinTm) callconv(win64_cc) usize {
    const d = dst orelse return 0;
    const f = format orelse return 0;
    const wtm = tm_ptr orelse return 0;
    if (maxsize == 0) return 0;
    var ltm: LibcTm = undefined;
    copyWinToLibcTm(wtm, &ltm);
    return strftime(d, maxsize, f, &ltm);
}

pub fn thunkWcsftime(dst: ?[*]u16, maxsize: usize, format: ?[*:0]const u16, tm_ptr: ?*const WinTm) callconv(win64_cc) usize {
    const d = dst orelse return 0;
    const f = format orelse return 0;
    const wtm = tm_ptr orelse return 0;
    if (maxsize == 0) return 0;
    const fmt_utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, f) catch return 0;
    defer std.heap.c_allocator.free(fmt_utf8);
    const fmt_z = std.heap.c_allocator.dupeSentinel(u8, fmt_utf8, 0) catch return 0;
    defer std.heap.c_allocator.free(fmt_z);
    const tmp = std.heap.c_allocator.alloc(u8, maxsize * 4 + 1) catch return 0;
    defer std.heap.c_allocator.free(tmp);
    var ltm: LibcTm = undefined;
    copyWinToLibcTm(wtm, &ltm);
    const n = strftime(tmp.ptr, tmp.len, fmt_z.ptr, &ltm);
    if (n == 0) {
        d[0] = 0;
        return 0;
    }
    return writeUtf8ToUtf16Buf(tmp[0..n], d, maxsize);
}

// Aligned heap allocations store a 16-byte header immediately before the aligned pointer.
const AlignedHeader = extern struct {
    raw_ptr: usize,
    user_size: usize,
};

pub fn thunkAlignedMalloc(size: usize, alignment_in: usize) callconv(win64_cc) ?*anyopaque {
    const align_req = @max(alignment_in, @alignOf(AlignedHeader));
    if ((align_req & (align_req - 1)) != 0) return null;
    const total = size + align_req + @sizeOf(AlignedHeader);
    const raw = malloc(total) orelse return null;
    const raw_addr = @intFromPtr(raw);
    const aligned_addr = (raw_addr + @sizeOf(AlignedHeader) + align_req - 1) & ~(align_req - 1);
    const hdr: *AlignedHeader = @ptrFromInt(aligned_addr - @sizeOf(AlignedHeader));
    hdr.* = .{ .raw_ptr = raw_addr, .user_size = size };
    return @ptrFromInt(aligned_addr);
}

pub fn thunkAlignedFree(ptr: ?*anyopaque) callconv(win64_cc) void {
    const p = ptr orelse return;
    const aligned_addr = @intFromPtr(p);
    const hdr: *const AlignedHeader = @ptrFromInt(aligned_addr - @sizeOf(AlignedHeader));
    free(@ptrFromInt(hdr.raw_ptr));
}

pub fn thunkAlignedRealloc(ptr: ?*anyopaque, size: usize, alignment_in: usize) callconv(win64_cc) ?*anyopaque {
    if (ptr == null) return thunkAlignedMalloc(size, alignment_in);
    if (size == 0) {
        thunkAlignedFree(ptr);
        return null;
    }
    const old_addr = @intFromPtr(ptr.?);
    const old_hdr: *const AlignedHeader = @ptrFromInt(old_addr - @sizeOf(AlignedHeader));
    const old_size = old_hdr.user_size;
    const new_ptr = thunkAlignedMalloc(size, alignment_in) orelse return null;
    const copy_n = @min(old_size, size);
    const src: [*]const u8 = @ptrCast(ptr.?);
    const dst: [*]u8 = @ptrCast(new_ptr);
    @memcpy(dst[0..copy_n], src[0..copy_n]);
    thunkAlignedFree(ptr);
    return new_ptr;
}

pub fn thunkGetHeapHandle() callconv(win64_cc) isize {
    return @bitCast(os_thunks.thunkGetProcessHeap());
}

pub fn thunkHeapchk() callconv(win64_cc) i32 {
    return -2; // _HEAPOK
}

pub fn thunkMsize(ptr: ?*anyopaque) callconv(win64_cc) usize {
    const p = ptr orelse return 0;
    return malloc_usable_size(p);
}

const DivT = extern struct { quot: i32, rem: i32 };
const LldivT = extern struct { quot: i64, rem: i64 };

pub fn thunkDiv(numer: i32, denom: i32) callconv(win64_cc) DivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}

pub fn thunkLdiv(numer: i32, denom: i32) callconv(win64_cc) DivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}

pub fn thunkLldiv(numer: i64, denom: i64) callconv(win64_cc) LldivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}

threadlocal var tls_rand_seed: u32 = 1;

pub fn thunkSrand(seed: u32) callconv(win64_cc) void {
    tls_rand_seed = seed;
}

pub fn thunkRand() callconv(win64_cc) i32 {
    tls_rand_seed = tls_rand_seed *% 214013 +% 2531011;
    return @intCast((tls_rand_seed >> 16) & 0x7FFF);
}

pub fn thunkRandS(random_value: ?*u32) callconv(win64_cc) i32 {
    const out = random_value orelse return 22;
    var buf: [4]u8 = undefined;
    if (getrandom(&buf, buf.len, 0) == 4) {
        out.* = std.mem.readInt(u32, &buf, .little);
        return 0;
    }
    const hi: u32 = @intCast(thunkRand());
    const lo: u32 = @intCast(thunkRand());
    out.* = (hi << 16) ^ lo;
    return 0;
}

const Win64CompareFn = *const fn (?*const anyopaque, ?*const anyopaque) callconv(win64_cc) i32;

fn swapBytes(a: [*]u8, b: [*]u8, size: usize) void {
    var i: usize = 0;
    while (i < size) : (i += 1) {
        const t = a[i];
        a[i] = b[i];
        b[i] = t;
    }
}

pub fn thunkQsort(base: ?*anyopaque, num: usize, size: usize, compar: ?*const anyopaque) callconv(win64_cc) void {
    if (num <= 1 or size == 0) return;
    const raw = base orelse return;
    const cmp_raw = compar orelse return;
    const cmp: Win64CompareFn = @ptrCast(@alignCast(cmp_raw));
    const bytes: [*]u8 = @ptrCast(raw);

    // Heapsort: O(n log n) worst-case, O(1) auxiliary space, Win64 callback ABI safe.
    const siftDown = struct {
        fn run(arr: [*]u8, elem_size: usize, start_in: usize, end_idx: usize, f: Win64CompareFn) void {
            var root = start_in;
            while (root * 2 + 1 <= end_idx) {
                const child = root * 2 + 1;
                var swap_idx = root;
                if (f(arr + swap_idx * elem_size, arr + child * elem_size) < 0) {
                    swap_idx = child;
                }
                if (child + 1 <= end_idx and f(arr + swap_idx * elem_size, arr + (child + 1) * elem_size) < 0) {
                    swap_idx = child + 1;
                }
                if (swap_idx == root) return;
                swapBytes(arr + root * elem_size, arr + swap_idx * elem_size, elem_size);
                root = swap_idx;
            }
        }
    }.run;

    var start: usize = num / 2;
    while (start > 0) {
        start -= 1;
        siftDown(bytes, size, start, num - 1, cmp);
    }
    var end: usize = num - 1;
    while (end > 0) {
        swapBytes(bytes, bytes + end * size, size);
        end -= 1;
        siftDown(bytes, size, 0, end, cmp);
    }
}

pub fn thunkBsearch(
    key: ?*const anyopaque,
    base: ?*const anyopaque,
    num: usize,
    size: usize,
    compar: ?*const anyopaque,
) callconv(win64_cc) ?*anyopaque {
    if (num == 0 or size == 0) return null;
    const raw = base orelse return null;
    const cmp_raw = compar orelse return null;
    const cmp: Win64CompareFn = @ptrCast(@alignCast(cmp_raw));
    const bytes: [*]const u8 = @ptrCast(raw);

    var lo: usize = 0;
    var hi: usize = num;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const elem = bytes + mid * size;
        const c = cmp(key, elem);
        if (c == 0) return @ptrCast(@constCast(elem));
        if (c < 0) {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    return null;
}

pub fn thunkPutenv(envstring: ?[*:0]const u8) callconv(win64_cc) i32 {
    const s = envstring orelse return -1;
    const span = std.mem.span(s);
    const eq = std.mem.indexOfScalar(u8, span, '=') orelse return -1;
    const name = std.heap.c_allocator.dupeSentinel(u8, span[0..eq], 0) catch return -1;
    defer std.heap.c_allocator.free(name);
    const val_slice = span[eq + 1 ..];
    if (val_slice.len == 0) {
        return unsetenv(name.ptr);
    }
    const val = std.heap.c_allocator.dupeSentinel(u8, val_slice, 0) catch return -1;
    defer std.heap.c_allocator.free(val);
    return setenv(name.ptr, val.ptr, 1);
}

pub fn thunkWputenv(envstring: ?[*:0]const u16) callconv(win64_cc) i32 {
    const s = envstring orelse return -1;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, s) catch return -1;
    defer std.heap.c_allocator.free(utf8);
    const z = std.heap.c_allocator.dupeSentinel(u8, utf8, 0) catch return -1;
    defer std.heap.c_allocator.free(z);
    return thunkPutenv(z.ptr);
}

pub fn thunkGetpid() callconv(win64_cc) i32 {
    return getpid();
}

pub fn thunkCExit() callconv(win64_cc) void {}
pub fn thunkCexit() callconv(win64_cc) void {}

const BeginThreadVoidFn = *const fn (?*anyopaque) callconv(win64_cc) void;
const BeginThreadWrapperArg = struct {
    start_fn: BeginThreadVoidFn,
    arglist: ?*anyopaque,
};

fn beginThreadShim(raw: ?*anyopaque) callconv(win64_cc) u32 {
    const arg: *BeginThreadWrapperArg = @ptrCast(@alignCast(raw.?));
    const f = arg.start_fn;
    const p = arg.arglist;
    std.heap.c_allocator.destroy(arg);
    f(p);
    return 0;
}

pub fn thunkBeginthread(start_address: ?*const anyopaque, stack_size: u32, arglist: ?*anyopaque) callconv(win64_cc) usize {
    const sa = start_address orelse return INVALID_HANDLE_VALUE;
    const wrap = std.heap.c_allocator.create(BeginThreadWrapperArg) catch return INVALID_HANDLE_VALUE;
    wrap.* = .{
        .start_fn = @ptrCast(@alignCast(sa)),
        .arglist = arglist,
    };
    const h = os_thunks.thunkCreateThread(null, stack_size, @intFromPtr(&beginThreadShim), @intFromPtr(wrap), 0, null);
    if (h == 0) {
        std.heap.c_allocator.destroy(wrap);
        return INVALID_HANDLE_VALUE;
    }
    return h;
}

pub fn thunkBeginthreadex(
    security: ?*anyopaque,
    stack_size: u32,
    start_address: ?*const anyopaque,
    arglist: ?*anyopaque,
    initflag: u32,
    thrdaddr: ?*u32,
) callconv(win64_cc) usize {
    const sa = start_address orelse return 0;
    return os_thunks.thunkCreateThread(security, stack_size, @intFromPtr(sa), @intFromPtr(arglist), initflag, thrdaddr);
}

pub fn thunkEndthread() callconv(win64_cc) noreturn {
    os_thunks.exitCurrentThread(0);
}

pub fn thunkEndthreadex(code: u32) callconv(win64_cc) noreturn {
    os_thunks.exitCurrentThread(code);
}

var g_narrow_winmain_cmd = [_:0]u8{0};
var g_wide_winmain_cmd = [_:0]u16{0};

pub fn thunkGetNarrowWinmainCommandLine() callconv(win64_cc) [*:0]u8 {
    return &g_narrow_winmain_cmd;
}

pub fn thunkGetWideWinmainCommandLine() callconv(win64_cc) [*:0]u16 {
    return &g_wide_winmain_cmd;
}

var g_sys_err0 = [_:0]u8{ 'N', 'o', ' ', 'e', 'r', 'r', 'o', 'r' };
var g_sys_err_generic = [_:0]u8{ 'U', 'n', 'k', 'n', 'o', 'w', 'n', ' ', 'e', 'r', 'r', 'o', 'r' };
var g_sys_errlist = [2][*:0]u8{ &g_sys_err0, &g_sys_err_generic };
var g_sys_nerr: i32 = 2;

pub fn thunkSysErrlist() callconv(win64_cc) [*][*:0]u8 {
    return &g_sys_errlist;
}

pub fn thunkSysNerr() callconv(win64_cc) *i32 {
    return &g_sys_nerr;
}

// ============================================================================
// Section 4: Kernel32 / Ntdll / Registry / Advapi32 / Crypt32 UE5 Additions
// ============================================================================

pub fn thunkAllocConsole() callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkAreFileApisANSI() callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkCancelIoEx(_: usize, _: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return 0;
}

pub fn thunkCompareFileTime(ft1: ?*const FileTime, ft2: ?*const FileTime) callconv(win64_cc) i32 {
    const a = ft1 orelse return 0;
    const b = ft2 orelse return 0;
    const va: u64 = (@as(u64, a.dwHighDateTime) << 32) | a.dwLowDateTime;
    const vb: u64 = (@as(u64, b.dwHighDateTime) << 32) | b.dwLowDateTime;
    if (va < vb) return -1;
    if (va > vb) return 1;
    return 0;
}

pub fn thunkCreateDirectoryExW(
    _: ?[*:0]const u16,
    lpNewDirectory: ?[*:0]const u16,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    const d = lpNewDirectory orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const posix = utf16ToPosixAlloc(d) orelse return 0;
    defer std.heap.c_allocator.free(posix);
    if (mkdir(posix.ptr, 0o755) == 0) return 1;
    os_thunks.thunkSetLastError(ERROR_ALREADY_EXISTS);
    return 0;
}

pub fn thunkCreateFile2(
    lpFileName: ?[*:0]const u16,
    dwDesiredAccess: u32,
    dwShareMode: u32,
    dwCreationDisposition: u32,
    _: ?*anyopaque,
) callconv(win64_cc) usize {
    return os_thunks.thunkCreateFileW(lpFileName, dwDesiredAccess, dwShareMode, null, dwCreationDisposition, 0x80, 0);
}

pub fn thunkCreateHardLinkW(
    lpFileName: ?[*:0]const u16,
    lpExistingFileName: ?[*:0]const u16,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    const new_w = lpFileName orelse return 0;
    const old_w = lpExistingFileName orelse return 0;
    const new_p = utf16ToPosixAlloc(new_w) orelse return 0;
    defer std.heap.c_allocator.free(new_p);
    const old_p = utf16ToPosixAlloc(old_w) orelse return 0;
    defer std.heap.c_allocator.free(old_p);
    return if (link(old_p.ptr, new_p.ptr) == 0) 1 else 0;
}

pub fn thunkCreateMutexExW(
    sec: ?*anyopaque,
    lpName: ?[*:0]const u16,
    dwFlags: u32,
    desired_access: u32,
) callconv(win64_cc) usize {
    return os_thunks.thunkCreateMutexExW(sec, lpName, dwFlags, desired_access);
}

pub fn thunkCreateMutexW(
    lpMutexAttributes: ?*anyopaque,
    bInitialOwner: i32,
    lpName: ?[*:0]const u16,
) callconv(win64_cc) usize {
    return os_thunks.thunkCreateMutexW(lpMutexAttributes, bInitialOwner, lpName);
}

pub fn thunkReleaseMutex(hMutex: usize) callconv(win64_cc) i32 {
    return os_thunks.thunkReleaseMutex(hMutex);
}

pub fn thunkCreateSymbolicLinkW(
    lpSymlinkFileName: ?[*:0]const u16,
    lpTargetFileName: ?[*:0]const u16,
    _: u32,
) callconv(win64_cc) u8 {
    const link_w = lpSymlinkFileName orelse return 0;
    const target_w = lpTargetFileName orelse return 0;
    const link_p = utf16ToPosixAlloc(link_w) orelse return 0;
    defer std.heap.c_allocator.free(link_p);
    const target_p = utf16ToPosixAlloc(target_w) orelse return 0;
    defer std.heap.c_allocator.free(target_p);
    return if (symlink(target_p.ptr, link_p.ptr) == 0) 1 else 0;
}

pub fn thunkDeviceIoControl(
    _: usize,
    _: u32,
    _: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    _: u32,
    lpBytesReturned: ?*u32,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    if (lpBytesReturned) |br| br.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}

pub fn thunkDisableThreadLibraryCalls(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkFlushProcessWriteBuffers() callconv(win64_cc) void {
    var fence_dummy = std.atomic.Value(u32).init(0);
    _ = fence_dummy.fetchAdd(0, .seq_cst);
}

pub fn thunkGetCurrentProcessorNumber() callconv(win64_cc) u32 {
    if (builtin.os.tag == .linux) {
        return cpu_topology.getCurrentCpuLinux();
    }
    const cpu = sched_getcpu();
    return if (cpu >= 0) @intCast(cpu) else 0;
}

pub fn thunkGetExitCodeThread(hThread: usize, lpExitCode: ?*u32) callconv(win64_cc) i32 {
    const out = lpExitCode orelse return 0;
    if (hThread == 0 or hThread == INVALID_HANDLE_VALUE) {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    if (os_thunks.getThreadExitCode(hThread)) |code| {
        out.* = code;
        return 1;
    }
    const r = os_thunks.thunkWaitForSingleObject(hThread, 0);
    if (r == WAIT_FAILED) {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    out.* = if (r == WAIT_TIMEOUT) 259 else 0; // STILL_ACTIVE or 0
    return 1;
}

fn statxTsToFileTime(ts: StatxTimestamp) FileTime {
    const ticks: u64 = @intCast((ts.tv_sec + FILETIME_EPOCH_DIFF_SECS) * TICKS_PER_SEC + @as(i64, @intCast(ts.tv_nsec / 100)));
    return .{
        .dwLowDateTime = @truncate(ticks),
        .dwHighDateTime = @truncate(ticks >> 32),
    };
}

pub fn thunkGetFileTime(
    hFile: usize,
    lpCreationTime: ?*FileTime,
    lpLastAccessTime: ?*FileTime,
    lpLastWriteTime: ?*FileTime,
) callconv(win64_cc) i32 {
    const fd = os_thunks.unwrapPosixFd(hFile) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    };
    var st = std.mem.zeroes(Statx);
    if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) != 0) return 0;
    if (lpCreationTime) |ct| ct.* = statxTsToFileTime(if (st.stx_btime.tv_sec != 0) st.stx_btime else st.stx_ctime);
    if (lpLastAccessTime) |at| at.* = statxTsToFileTime(st.stx_atime);
    if (lpLastWriteTime) |wt| wt.* = statxTsToFileTime(st.stx_mtime);
    return 1;
}

pub fn thunkGetFinalPathNameByHandleW(
    hFile: usize,
    lpszFilePath: ?[*]u16,
    cchFilePath: u32,
    dwFlags: u32,
) callconv(win64_cc) u32 {
    const fd = os_thunks.unwrapPosixFd(hFile) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    };
    var proc_path: [64]u8 = @splat(0);
    const proc_slice = std.fmt.bufPrint(proc_path[0 .. proc_path.len - 1], "/proc/self/fd/{d}", .{fd}) catch return 0;
    proc_path[proc_slice.len] = 0;
    var link_buf: [4096]u8 = undefined;
    const n = readlink(@ptrCast(&proc_path), &link_buf, link_buf.len - 1);
    if (n <= 0) return 0;
    const unix_path = link_buf[0..@intCast(n)];
    const win_path = path_mod.posixToWin32Alloc(std.heap.c_allocator, unix_path, null) catch return 0;
    defer std.heap.c_allocator.free(win_path);

    const volume_none = (dwFlags & 0x08) != 0;
    const full = if (volume_none)
        std.heap.c_allocator.dupe(u8, win_path) catch return 0
    else
        std.fmt.allocPrint(std.heap.c_allocator, "\\\\?\\{s}", .{win_path}) catch return 0;
    defer std.heap.c_allocator.free(full);

    const needed: u32 = @intCast(full.len);
    if (lpszFilePath == null or cchFilePath <= needed) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return needed + 1;
    }
    const written = writeUtf8ToUtf16Buf(full, lpszFilePath.?, cchFilePath);
    return @intCast(written);
}

pub fn thunkGetProcessMitigationPolicy(
    _: usize,
    _: u32,
    lpBuffer: ?*anyopaque,
    dwLength: usize,
) callconv(win64_cc) i32 {
    if (lpBuffer) |buf| {
        const bytes: [*]u8 = @ptrCast(buf);
        @memset(bytes[0..dwLength], 0);
    }
    return 1;
}

const OsVersionInfoA = extern struct {
    dwOSVersionInfoSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformId: u32,
    szCSDVersion: [128]u8,
};

const OsVersionInfoW = extern struct {
    dwOSVersionInfoSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformId: u32,
    szCSDVersion: [128]u16,
};

pub fn thunkGetVersionExA(lpVersionInfo: ?*OsVersionInfoA) callconv(win64_cc) i32 {
    const info = lpVersionInfo orelse return 0;
    if (info.dwOSVersionInfoSize < @sizeOf(OsVersionInfoA)) return 0;
    info.dwMajorVersion = 10;
    info.dwMinorVersion = 0;
    info.dwBuildNumber = 19045;
    info.dwPlatformId = 2; // VER_PLATFORM_WIN32_NT
    @memset(&info.szCSDVersion, 0);
    return 1;
}

pub fn thunkGetVersionExW(lpVersionInfo: ?*OsVersionInfoW) callconv(win64_cc) i32 {
    const info = lpVersionInfo orelse return 0;
    if (info.dwOSVersionInfoSize < @sizeOf(OsVersionInfoW)) return 0;
    info.dwMajorVersion = 10;
    info.dwMinorVersion = 0;
    info.dwBuildNumber = 19045;
    info.dwPlatformId = 2;
    @memset(&info.szCSDVersion, 0);
    return 1;
}

pub fn thunkGetWriteWatch(
    _: u32,
    _: ?*anyopaque,
    _: usize,
    _: ?[*]?*anyopaque,
    lpdwCount: ?*usize,
    lpdwGranularity: ?*u32,
) callconv(win64_cc) u32 {
    if (lpdwCount) |c| c.* = 0;
    if (lpdwGranularity) |g| g.* = 4096;
    return 0;
}

pub fn thunkIsApiSetImplemented(contract: ?[*:0]const u8) callconv(win64_cc) u8 {
    const c = contract orelse return 0;
    const span = std.mem.span(c);
    if (std.mem.startsWith(u8, span, "api-ms-win-") or std.mem.startsWith(u8, span, "ext-ms-win-")) {
        return 1;
    }
    return 0;
}

const ModuleInfo = extern struct {
    lpBaseOfDll: ?*anyopaque,
    SizeOfImage: u32,
    _pad: u32 = 0,
    EntryPoint: ?*anyopaque,
};

pub fn thunkK32GetModuleInformation(
    _: usize,
    hModule: usize,
    lpmodinfo: ?*ModuleInfo,
    cb: u32,
) callconv(win64_cc) i32 {
    const info = lpmodinfo orelse return 0;
    if (cb < @sizeOf(ModuleInfo)) return 0;
    const base_ptr: ?*anyopaque = if (hModule != 0) @ptrFromInt(hModule) else null;
    info.* = .{
        .lpBaseOfDll = base_ptr,
        .SizeOfImage = 0x100000,
        .EntryPoint = base_ptr,
    };
    return 1;
}

pub fn thunkMapViewOfFileEx(
    hFileMappingObject: usize,
    dwDesiredAccess: u32,
    dwFileOffsetHigh: u32,
    dwFileOffsetLow: u32,
    dwNumberOfBytesToMap: usize,
    lpBaseAddress: ?*anyopaque,
) callconv(win64_cc) ?*anyopaque {
    const offset: i64 = (@as(i64, dwFileOffsetHigh) << 32) | @as(i64, dwFileOffsetLow);
    const map_len = if (dwNumberOfBytesToMap != 0) dwNumberOfBytesToMap else 65536;
    var prot: c_int = PROT_READ;
    if ((dwDesiredAccess & 0x02) != 0 or (dwDesiredAccess & 0x000F001F) == 0x000F001F) prot |= PROT_WRITE;
    if ((dwDesiredAccess & 0x20) != 0) prot |= PROT_EXEC;

    if (os_thunks.unwrapPosixFd(hFileMappingObject)) |fd| {
        const flags: c_int = if ((dwDesiredAccess & 0x01) != 0) MAP_PRIVATE else MAP_SHARED;
        const addr = mmap(lpBaseAddress, map_len, prot, flags, fd, offset);
        if (addr == MAP_FAILED) return null;
        return @ptrFromInt(addr);
    }

    const addr = mmap(lpBaseAddress, map_len, prot | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (addr == MAP_FAILED) return null;
    return @ptrFromInt(addr);
}

pub fn thunkOpenSemaphoreW(_: u32, _: i32, _: ?[*:0]const u16) callconv(win64_cc) usize {
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn thunkOpenThreadToken(_: usize, _: u32, _: i32, token_handle: ?*usize) callconv(win64_cc) i32 {
    if (token_handle) |t| t.* = 0;
    os_thunks.thunkSetLastError(ERROR_NO_TOKEN);
    return 0;
}

pub fn thunkQuirkIsEnabled(_: u32) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkSetCurrentDirectoryW(lpPathName: ?[*:0]const u16) callconv(win64_cc) i32 {
    const w = lpPathName orelse return 0;
    const posix = utf16ToPosixAlloc(w) orelse return 0;
    defer std.heap.c_allocator.free(posix);
    return if (chdir(posix.ptr) == 0) 1 else 0;
}

const RtlRunOnceInitFn = *const fn (?*anyopaque, ?*anyopaque, ?*?*anyopaque) callconv(win64_cc) u32;

pub fn thunkRtlRunOnceExecuteOnce(
    run_once: ?*anyopaque,
    init_fn: ?*const anyopaque,
    parameter: ?*anyopaque,
    context: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    const ro_raw = run_once orelse return STATUS_INVALID_PARAMETER;
    const fn_raw = init_fn orelse return STATUS_INVALID_PARAMETER;
    const state: *std.atomic.Value(usize) = @ptrCast(@alignCast(ro_raw));
    const cb: RtlRunOnceInitFn = @ptrCast(@alignCast(fn_raw));

    while (true) {
        const cur = state.load(.acquire);
        // Bit 1 (0x2) = completed; upper bits store aligned context pointer.
        if ((cur & 0x3) == 0x2) {
            if (context) |ctx| ctx.* = @ptrFromInt(cur & ~@as(usize, 0x3));
            return STATUS_SUCCESS;
        }
        if (cur == 0) {
            if (state.cmpxchgStrong(0, 0x1, .acq_rel, .acquire) == null) {
                var out_ctx: ?*anyopaque = null;
                const ok = cb(ro_raw, parameter, &out_ctx);
                if (ok != 0) {
                    const encoded = (@intFromPtr(out_ctx) & ~@as(usize, 0x3)) | 0x2;
                    state.store(encoded, .release);
                    if (context) |ctx| ctx.* = out_ctx;
                    return STATUS_SUCCESS;
                } else {
                    state.store(0, .release);
                    return @bitCast(@as(u32, 0xC0000001)); // STATUS_UNSUCCESSFUL
                }
            }
        }
        _ = sched_yield();
    }
}

pub fn thunkRtlUTF8ToUnicodeN(
    dst: ?[*]u16,
    dst_max_bytes: u32,
    actual_bytes: ?*u32,
    src: ?[*]const u8,
    src_bytes: u32,
) callconv(win64_cc) i32 {
    const s = src orelse return STATUS_INVALID_PARAMETER;
    const in_slice = s[0..src_bytes];
    var total_units: u32 = 0;
    const max_units: u32 = dst_max_bytes / 2;
    var truncated = false;

    var i: usize = 0;
    while (i < in_slice.len) {
        const seq = std.unicode.utf8ByteSequenceLength(in_slice[i]) catch 1;
        const cp: u21 = if (i + seq <= in_slice.len)
            (std.unicode.utf8Decode(in_slice[i .. i + seq]) catch 0xFFFD)
        else
            0xFFFD;
        i += @min(seq, in_slice.len - i);

        if (cp <= 0xFFFF) {
            if (dst) |d| {
                if (total_units < max_units) {
                    d[total_units] = @intCast(cp);
                } else {
                    truncated = true;
                }
            }
            total_units += 1;
        } else {
            const v = cp - 0x10000;
            if (dst) |d| {
                if (total_units + 1 < max_units) {
                    d[total_units] = @intCast(0xD800 + (v >> 10));
                    d[total_units + 1] = @intCast(0xDC00 + (v & 0x3FF));
                } else {
                    truncated = true;
                }
            }
            total_units += 2;
        }
    }

    if (actual_bytes) |ab| {
        ab.* = if (dst != null and truncated) max_units * 2 else total_units * 2;
    }
    return if (dst != null and truncated) STATUS_BUFFER_TOO_SMALL else STATUS_SUCCESS;
}

// Registry / Advapi32 additions

pub fn thunkRegEnumKeyExA(
    _: usize,
    _: u32,
    _: ?[*]u8,
    _: ?*u32,
    _: ?*u32,
    _: ?[*]u8,
    _: ?*u32,
    _: ?*FileTime,
) callconv(win64_cc) i32 {
    return @intCast(ERROR_NO_MORE_ITEMS);
}

pub fn thunkRegEnumKeyExW(
    _: usize,
    _: u32,
    _: ?[*]u16,
    _: ?*u32,
    _: ?*u32,
    _: ?[*]u16,
    _: ?*u32,
    _: ?*FileTime,
) callconv(win64_cc) i32 {
    return @intCast(ERROR_NO_MORE_ITEMS);
}

pub fn thunkRegQueryInfoKeyW(
    _: usize,
    lpClass: ?[*]u16,
    lpcchClass: ?*u32,
    _: ?*u32,
    lpcSubKeys: ?*u32,
    lpcbMaxSubKeyLen: ?*u32,
    lpcbMaxClassLen: ?*u32,
    lpcValues: ?*u32,
    lpcbMaxValueNameLen: ?*u32,
    lpcbMaxValueLen: ?*u32,
    lpcbSecurityDescriptor: ?*u32,
    lpftLastWriteTime: ?*FileTime,
) callconv(win64_cc) i32 {
    if (lpClass != null and lpcchClass != null and lpcchClass.?.* > 0) lpClass.?[0] = 0;
    if (lpcchClass) |p| p.* = 0;
    if (lpcSubKeys) |p| p.* = 0;
    if (lpcbMaxSubKeyLen) |p| p.* = 0;
    if (lpcbMaxClassLen) |p| p.* = 0;
    if (lpcValues) |p| p.* = 0;
    if (lpcbMaxValueNameLen) |p| p.* = 0;
    if (lpcbMaxValueLen) |p| p.* = 0;
    if (lpcbSecurityDescriptor) |p| p.* = 0;
    if (lpftLastWriteTime) |ft| ft.* = .{ .dwLowDateTime = 0, .dwHighDateTime = 0 };
    return 0;
}

pub fn thunkRegGetValueW(
    hkey: usize,
    lpSubKey: ?[*:0]const u16,
    lpValue: ?[*:0]const u16,
    _: u32,
    pdwType: ?*u32,
    pvData: ?*anyopaque,
    pcbData: ?*u32,
) callconv(win64_cc) i32 {
    var target_key = hkey;
    var opened = false;
    if (lpSubKey) |sk| {
        if (sk[0] != 0) {
            var sub_handle: usize = 0;
            const rc = reg_thunks.thunkRegOpenKeyExW(hkey, sk, 0, 0x20019, &sub_handle);
            if (rc != 0) return rc;
            target_key = sub_handle;
            opened = true;
        }
    }
    defer if (opened) {
        _ = reg_thunks.thunkRegCloseKey(target_key);
    };
    const data_ptr: ?[*]u8 = if (pvData) |p| @ptrCast(p) else null;
    return reg_thunks.thunkRegQueryValueExW(target_key, lpValue, null, pdwType, data_ptr, pcbData);
}

pub fn thunkRegNotifyChangeKeyValue(_: usize, _: i32, _: u32, _: usize, _: i32) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkAdjustTokenPrivileges(
    _: usize,
    _: i32,
    _: ?*const anyopaque,
    _: u32,
    _: ?*anyopaque,
    return_length: ?*u32,
) callconv(win64_cc) i32 {
    if (return_length) |rl| rl.* = 0;
    os_thunks.thunkSetLastError(ERROR_SUCCESS);
    return 1;
}

var g_luid_counter = std.atomic.Value(u64).init(1000);

const Luid = extern struct {
    low_part: u32,
    high_part: i32,
};

pub fn thunkAllocateLocallyUniqueId(luid: ?*Luid) callconv(win64_cc) i32 {
    const out = luid orelse return 0;
    const v = g_luid_counter.fetchAdd(1, .monotonic);
    out.low_part = @truncate(v);
    out.high_part = @intCast(@as(u32, @truncate(v >> 32)));
    return 1;
}

pub fn thunkCloseServiceHandle(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkControlService(_: usize, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
    return 0;
}

const CredentialW = extern struct {
    flags: u32,
    cred_type: u32,
    target_name: ?[*:0]u16,
    comment: ?[*:0]u16,
    last_written: FileTime,
    credential_blob_size: u32,
    _pad0: u32 = 0,
    credential_blob: ?[*]u8,
    persist: u32,
    attribute_count: u32,
    attributes: ?*anyopaque,
    target_alias: ?[*:0]u16,
    user_name: ?[*:0]u16,
};

const StoredCred = struct {
    target: []u8,
    cred_type: u32,
    blob: []u8,
    user_name: []u8,
};

var g_cred_lock = SpinLock{};
var g_creds: std.ArrayList(StoredCred) = .empty;

pub fn thunkCredWriteW(credential: ?*const CredentialW, _: u32) callconv(win64_cc) i32 {
    const c = credential orelse return 0;
    const target_w = c.target_name orelse return 0;
    const allocator = std.heap.c_allocator;
    const target = path_mod.utf16ZToUtf8Alloc(allocator, target_w) catch return 0;
    const blob = allocator.alloc(u8, c.credential_blob_size) catch {
        allocator.free(target);
        return 0;
    };
    if (c.credential_blob != null and c.credential_blob_size > 0) {
        @memcpy(blob, c.credential_blob.?[0..c.credential_blob_size]);
    }
    const uname = if (c.user_name) |u| (path_mod.utf16ZToUtf8Alloc(allocator, u) catch allocator.dupe(u8, "") catch return 0) else (allocator.dupe(u8, "") catch return 0);

    g_cred_lock.lock();
    defer g_cred_lock.unlock();
    for (g_creds.items) |*item| {
        if (item.cred_type == c.cred_type and std.mem.eql(u8, item.target, target)) {
            allocator.free(item.blob);
            allocator.free(item.user_name);
            allocator.free(target);
            item.blob = blob;
            item.user_name = uname;
            return 1;
        }
    }
    g_creds.append(allocator, .{ .target = target, .cred_type = c.cred_type, .blob = blob, .user_name = uname }) catch {
        allocator.free(target);
        allocator.free(blob);
        allocator.free(uname);
        return 0;
    };
    return 1;
}

pub fn thunkCredReadW(
    target_name: ?[*:0]const u16,
    cred_type: u32,
    _: u32,
    out_cred: ?*?*CredentialW,
) callconv(win64_cc) i32 {
    const out = out_cred orelse return 0;
    out.* = null;
    const tw = target_name orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const allocator = std.heap.c_allocator;
    const target = path_mod.utf16ZToUtf8Alloc(allocator, tw) catch return 0;
    defer allocator.free(target);

    g_cred_lock.lock();
    defer g_cred_lock.unlock();
    for (g_creds.items) |item| {
        if (item.cred_type == cred_type and std.mem.eql(u8, item.target, target)) {
            const total_size = @sizeOf(CredentialW) + (item.target.len + 1) * 2 + (item.user_name.len + 1) * 2 + item.blob.len + 16;
            const raw = calloc(1, total_size) orelse return 0;
            const cred: *CredentialW = @ptrCast(@alignCast(raw));
            var cursor = @intFromPtr(raw) + @sizeOf(CredentialW);
            cursor = (cursor + 1) & ~@as(usize, 1);
            const t_dst: [*]u16 = @ptrFromInt(cursor);
            _ = writeUtf8ToUtf16Buf(item.target, t_dst, item.target.len + 1);
            cursor += (item.target.len + 1) * 2;
            const u_dst: [*]u16 = @ptrFromInt(cursor);
            _ = writeUtf8ToUtf16Buf(item.user_name, u_dst, item.user_name.len + 1);
            cursor += (item.user_name.len + 1) * 2;
            const b_dst: [*]u8 = @ptrFromInt(cursor);
            if (item.blob.len > 0) @memcpy(b_dst[0..item.blob.len], item.blob);

            cred.cred_type = item.cred_type;
            cred.target_name = @ptrCast(t_dst);
            cred.user_name = @ptrCast(u_dst);
            cred.credential_blob_size = @intCast(item.blob.len);
            cred.credential_blob = if (item.blob.len > 0) b_dst else null;
            out.* = cred;
            return 1;
        }
    }
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return 0;
}

pub fn thunkCredDeleteW(target_name: ?[*:0]const u16, cred_type: u32, _: u32) callconv(win64_cc) i32 {
    const tw = target_name orelse return 0;
    const allocator = std.heap.c_allocator;
    const target = path_mod.utf16ZToUtf8Alloc(allocator, tw) catch return 0;
    defer allocator.free(target);

    g_cred_lock.lock();
    defer g_cred_lock.unlock();
    var i: usize = 0;
    while (i < g_creds.items.len) : (i += 1) {
        if (g_creds.items[i].cred_type == cred_type and std.mem.eql(u8, g_creds.items[i].target, target)) {
            const removed = g_creds.swapRemove(i);
            allocator.free(removed.target);
            allocator.free(removed.blob);
            allocator.free(removed.user_name);
            return 1;
        }
    }
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return 0;
}

pub fn thunkCredFree(buffer: ?*anyopaque) callconv(win64_cc) void {
    if (buffer) |p| free(p);
}

pub fn thunkCryptDecrypt(_: usize, _: usize, _: i32, _: u32, _: ?[*]u8, _: ?*u32) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}

pub fn thunkCryptDestroyKey(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkCryptEnumProvidersW(_: u32, _: ?*u32, _: u32, _: ?*u32, _: ?[*]u16, _: ?*u32) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_ITEMS);
    return 0;
}

pub fn thunkCryptExportKey(_: usize, _: usize, _: u32, _: u32, _: ?[*]u8, pdwDataLen: ?*u32) callconv(win64_cc) i32 {
    if (pdwDataLen) |l| l.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}

pub fn thunkCryptGetProvParam(_: usize, _: u32, _: ?[*]u8, pdwDataLen: ?*u32, _: u32) callconv(win64_cc) i32 {
    if (pdwDataLen) |l| l.* = 0;
    os_thunks.thunkSetLastError(ERROR_NO_MORE_ITEMS);
    return 0;
}

// Crypt32 additions

pub fn thunkCertDuplicateCertificateContext(pCertContext: ?*const anyopaque) callconv(win64_cc) ?*const anyopaque {
    return pCertContext;
}

pub fn thunkCertEnumCertificatesInStore(_: ?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) ?*const anyopaque {
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return null;
}

pub fn thunkCertFindCertificateInStore(
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
) callconv(win64_cc) ?*const anyopaque {
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return null;
}

pub fn thunkCertGetCertificateContextProperty(
    _: ?*const anyopaque,
    _: u32,
    _: ?*anyopaque,
    pcbData: ?*u32,
) callconv(win64_cc) i32 {
    if (pcbData) |p| p.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return 0;
}

pub fn thunkCertGetEnhancedKeyUsage(
    _: ?*const anyopaque,
    _: u32,
    _: ?*anyopaque,
    pcbUsage: ?*u32,
) callconv(win64_cc) i32 {
    if (pcbUsage) |p| p.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return 0;
}

pub fn thunkCertGetIntendedKeyUsage(_: u32, _: ?*const anyopaque, pbKeyUsage: ?[*]u8, cbKeyUsage: u32) callconv(win64_cc) i32 {
    if (pbKeyUsage != null and cbKeyUsage > 0) @memset(pbKeyUsage.?[0..cbKeyUsage], 0);
    return 0;
}

pub fn thunkCertGetNameStringW(
    _: ?*const anyopaque,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    pszNameString: ?[*]u16,
    cchNameString: u32,
) callconv(win64_cc) u32 {
    if (pszNameString != null and cchNameString > 0) pszNameString.?[0] = 0;
    return 1;
}

// ============================================================================
// Section 5a: DirectSound (dsound.dll) & XInput 1.3 (xinput1_3.dll)
// ============================================================================

const DsEnumCallbackA = *const fn (?*const Guid, ?[*:0]const u8, ?[*:0]const u8, ?*anyopaque) callconv(win64_cc) i32;
const DsEnumCallbackW = *const fn (?*const Guid, ?[*:0]const u16, ?[*:0]const u16, ?*anyopaque) callconv(win64_cc) i32;

const DscBufferObj = extern struct {
    vtbl: *const DscBufferVtbl,
    ref_count: u32,
    buf_bytes: u32,
    status: u32,
    channels: u16,
    bits_per_sample: u16,
    sample_rate: u32,
    data: ?[*]u8,
};

const DscBufferVtbl = extern struct {
    QueryInterface: *const fn (*DscBufferObj, *const Guid, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*DscBufferObj) callconv(win64_cc) u32,
    Release: *const fn (*DscBufferObj) callconv(win64_cc) u32,
    GetCaps: *const fn (*DscBufferObj, ?*anyopaque) callconv(win64_cc) i32,
    GetCurrentPosition: *const fn (*DscBufferObj, ?*u32, ?*u32) callconv(win64_cc) i32,
    GetFormat: *const fn (*DscBufferObj, ?*anyopaque, u32, ?*u32) callconv(win64_cc) i32,
    GetStatus: *const fn (*DscBufferObj, ?*u32) callconv(win64_cc) i32,
    Initialize: *const fn (*DscBufferObj, ?*anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    Lock: *const fn (*DscBufferObj, u32, u32, ?*?*anyopaque, ?*u32, ?*?*anyopaque, ?*u32, u32) callconv(win64_cc) i32,
    Start: *const fn (*DscBufferObj, u32) callconv(win64_cc) i32,
    Stop: *const fn (*DscBufferObj) callconv(win64_cc) i32,
    Unlock: *const fn (*DscBufferObj, ?*anyopaque, u32, ?*anyopaque, u32) callconv(win64_cc) i32,
    GetObjectInPath: *const fn (*DscBufferObj, ?*const Guid, u32, ?*const Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    GetFXStatus: *const fn (*DscBufferObj, u32, ?[*]u32) callconv(win64_cc) i32,
};

const IID_IUnknown_DS = Guid{ .data1 = 0x00000000, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
const IID_IDirectSoundNotify = Guid{ .data1 = 0xB0210783, .data2 = 0x89CD, .data3 = 0x11D0, .data4 = .{ 0xAF, 0x08, 0x00, 0xA0, 0xC9, 0x25, 0xCD, 0x16 } };
const IID_IDirectSoundCaptureBuffer = Guid{ .data1 = 0xB0210782, .data2 = 0x89CD, .data3 = 0x11D0, .data4 = .{ 0xAF, 0x08, 0x00, 0xA0, 0xC9, 0x25, 0xCD, 0x16 } };
const IID_IDirectSoundCaptureBuffer8 = Guid{ .data1 = 0x00990DF4, .data2 = 0x0DBB, .data3 = 0x4872, .data4 = .{ 0x83, 0x3E, 0x6D, 0x30, 0x3E, 0x80, 0xAE, 0xB6 } };

fn guidEql(a: *const Guid, b: Guid) bool {
    return a.data1 == b.data1 and a.data2 == b.data2 and a.data3 == b.data3 and std.mem.eql(u8, &a.data4, &b.data4);
}

const DsNotifyObj = extern struct {
    vtbl: *const DsNotifyVtbl,
    ref_count: u32,
};

const DsNotifyVtbl = extern struct {
    QueryInterface: *const fn (*DsNotifyObj, *const Guid, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*DsNotifyObj) callconv(win64_cc) u32,
    Release: *const fn (*DsNotifyObj) callconv(win64_cc) u32,
    SetNotificationPositions: *const fn (*DsNotifyObj, u32, ?*const anyopaque) callconv(win64_cc) i32,
};

fn dsNotifyQI(self: *DsNotifyObj, riid: *const Guid, out: *?*anyopaque) callconv(win64_cc) i32 {
    if (guidEql(riid, IID_IUnknown_DS) or guidEql(riid, IID_IDirectSoundNotify)) {
        self.ref_count += 1;
        out.* = self;
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}
fn dsNotifyAddRef(self: *DsNotifyObj) callconv(win64_cc) u32 {
    self.ref_count += 1;
    return self.ref_count;
}
fn dsNotifyRelease(self: *DsNotifyObj) callconv(win64_cc) u32 {
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    std.heap.c_allocator.destroy(self);
    return 0;
}
fn dsNotifySetPositions(_: *DsNotifyObj, _: u32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}
const g_ds_notify_vtbl = DsNotifyVtbl{
    .QueryInterface = dsNotifyQI,
    .AddRef = dsNotifyAddRef,
    .Release = dsNotifyRelease,
    .SetNotificationPositions = dsNotifySetPositions,
};

fn dscBufQI(self: *DscBufferObj, riid: *const Guid, out: *?*anyopaque) callconv(win64_cc) i32 {
    if (guidEql(riid, IID_IUnknown_DS) or
        guidEql(riid, IID_IDirectSoundCaptureBuffer) or
        guidEql(riid, IID_IDirectSoundCaptureBuffer8))
    {
        self.ref_count += 1;
        out.* = self;
        return S_OK;
    }
    if (guidEql(riid, IID_IDirectSoundNotify)) {
        const notify = std.heap.c_allocator.create(DsNotifyObj) catch {
            out.* = null;
            return E_OUTOFMEMORY;
        };
        notify.* = .{ .vtbl = &g_ds_notify_vtbl, .ref_count = 1 };
        out.* = notify;
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}
fn dscBufAddRef(self: *DscBufferObj) callconv(win64_cc) u32 {
    self.ref_count += 1;
    return self.ref_count;
}
fn dscBufRelease(self: *DscBufferObj) callconv(win64_cc) u32 {
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    if (self.data) |d| free(d);
    std.heap.c_allocator.destroy(self);
    return 0;
}
fn dscBufGetCaps(self: *DscBufferObj, caps_raw: ?*anyopaque) callconv(win64_cc) i32 {
    const c = caps_raw orelse return E_POINTER;
    const words: [*]u32 = @ptrCast(@alignCast(c));
    if (words[0] < 16) return E_INVALIDARG;
    words[1] = 0; // dwFlags
    words[2] = self.buf_bytes; // dwBufferBytes
    words[3] = 0; // dwReserved
    return S_OK;
}
fn dscBufGetCurrentPosition(_: *DscBufferObj, cap_pos: ?*u32, read_pos: ?*u32) callconv(win64_cc) i32 {
    if (cap_pos) |p| p.* = 0;
    if (read_pos) |p| p.* = 0;
    return S_OK;
}
fn dscBufGetFormat(self: *DscBufferObj, wfx_raw: ?*anyopaque, size_alloc: u32, size_written: ?*u32) callconv(win64_cc) i32 {
    if (size_written) |w| w.* = 18;
    if (wfx_raw) |p| {
        if (size_alloc < 18) return E_INVALIDARG;
        const dst: [*]u8 = @ptrCast(p);
        @memset(dst[0..18], 0);
        const ch = if (self.channels != 0) self.channels else 1;
        const bps = if (self.bits_per_sample != 0) self.bits_per_sample else 16;
        const sr = if (self.sample_rate != 0) self.sample_rate else 16000;
        const block_align: u16 = (ch * bps) / 8;
        const avg_bytes: u32 = sr * @as(u32, block_align);
        std.mem.writeInt(u16, dst[0..2], 1, .little); // WAVE_FORMAT_PCM
        std.mem.writeInt(u16, dst[2..4], ch, .little);
        std.mem.writeInt(u32, dst[4..8], sr, .little);
        std.mem.writeInt(u32, dst[8..12], avg_bytes, .little);
        std.mem.writeInt(u16, dst[12..14], block_align, .little);
        std.mem.writeInt(u16, dst[14..16], bps, .little);
        std.mem.writeInt(u16, dst[16..18], 0, .little);
    }
    return S_OK;
}
fn dscBufGetStatus(self: *DscBufferObj, out_status: ?*u32) callconv(win64_cc) i32 {
    if (out_status) |s| s.* = self.status;
    return S_OK;
}
fn dscBufInitialize(_: *DscBufferObj, _: ?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}
fn dscBufLock(
    self: *DscBufferObj,
    offset: u32,
    bytes: u32,
    p1: ?*?*anyopaque,
    l1: ?*u32,
    p2: ?*?*anyopaque,
    l2: ?*u32,
    flags: u32,
) callconv(win64_cc) i32 {
    const cap = self.buf_bytes;
    const data = self.data orelse {
        if (p1) |p| p.* = null;
        if (l1) |l| l.* = 0;
        if (p2) |p| p.* = null;
        if (l2) |l| l.* = 0;
        return E_FAIL;
    };
    if (cap == 0) {
        if (p1) |p| p.* = null;
        if (l1) |l| l.* = 0;
        if (p2) |p| p.* = null;
        if (l2) |l| l.* = 0;
        return S_OK;
    }
    const off = offset % cap;
    const want = if ((flags & 1) != 0) cap else @min(bytes, cap); // DSCBLOCK_ENTIREBUFFER = 1
    const first = @min(want, cap - off);
    const second = want - first;
    if (p1) |p| p.* = @ptrCast(data + off);
    if (l1) |l| l.* = first;
    if (p2) |p| p.* = if (second > 0) @ptrCast(data) else null;
    if (l2) |l| l.* = second;
    return S_OK;
}
fn dscBufStart(self: *DscBufferObj, flags: u32) callconv(win64_cc) i32 {
    self.status = 1 | (if ((flags & 1) != 0) @as(u32, 2) else 0); // DSCBSTATUS_CAPTURING | LOOPING
    return S_OK;
}
fn dscBufStop(self: *DscBufferObj) callconv(win64_cc) i32 {
    self.status = 0;
    return S_OK;
}
fn dscBufUnlock(_: *DscBufferObj, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return S_OK;
}
fn dscBufGetObjectInPath(_: *DscBufferObj, _: ?*const Guid, _: u32, _: ?*const Guid, out: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out) |o| o.* = null;
    return E_NOINTERFACE;
}
fn dscBufGetFXStatus(_: *DscBufferObj, count: u32, statuses: ?[*]u32) callconv(win64_cc) i32 {
    if (statuses) |s| {
        for (0..count) |i| s[i] = 0;
    }
    return S_OK;
}

const g_dsc_buf_vtbl = DscBufferVtbl{
    .QueryInterface = dscBufQI,
    .AddRef = dscBufAddRef,
    .Release = dscBufRelease,
    .GetCaps = dscBufGetCaps,
    .GetCurrentPosition = dscBufGetCurrentPosition,
    .GetFormat = dscBufGetFormat,
    .GetStatus = dscBufGetStatus,
    .Initialize = dscBufInitialize,
    .Lock = dscBufLock,
    .Start = dscBufStart,
    .Stop = dscBufStop,
    .Unlock = dscBufUnlock,
    .GetObjectInPath = dscBufGetObjectInPath,
    .GetFXStatus = dscBufGetFXStatus,
};

const DscDeviceObj = extern struct {
    vtbl: *const DscDeviceVtbl,
    ref_count: u32,
};

const DscDeviceVtbl = extern struct {
    QueryInterface: *const fn (*DscDeviceObj, *const Guid, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*DscDeviceObj) callconv(win64_cc) u32,
    Release: *const fn (*DscDeviceObj) callconv(win64_cc) u32,
    CreateCaptureBuffer: *const fn (*DscDeviceObj, ?*const anyopaque, ?*?*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    GetCaps: *const fn (*DscDeviceObj, ?*anyopaque) callconv(win64_cc) i32,
    Initialize: *const fn (*DscDeviceObj, ?*const Guid) callconv(win64_cc) i32,
};

fn dscDevQI(self: *DscDeviceObj, _: *const Guid, out: *?*anyopaque) callconv(win64_cc) i32 {
    self.ref_count += 1;
    out.* = self;
    return S_OK;
}
fn dscDevAddRef(self: *DscDeviceObj) callconv(win64_cc) u32 {
    self.ref_count += 1;
    return self.ref_count;
}
fn dscDevRelease(self: *DscDeviceObj) callconv(win64_cc) u32 {
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    std.heap.c_allocator.destroy(self);
    return 0;
}
fn dscDevCreateCaptureBuffer(_: *DscDeviceObj, desc_raw: ?*const anyopaque, out_buf: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    const out = out_buf orelse return E_POINTER;
    var req_bytes: u32 = 32768;
    var ch: u16 = 1;
    var bps: u16 = 16;
    var sr: u32 = 16000;
    if (desc_raw) |d| {
        // DSCBUFFERDESC on Win64: dwSize(0), dwFlags(4), dwBufferBytes(8), dwReserved(12), lpwfxFormat(16)
        const bytes_ptr: [*]const u8 = @ptrCast(d);
        const dw_size = std.mem.readInt(u32, bytes_ptr[0..4], .little);
        if (dw_size >= 24) {
            const buf_sz = std.mem.readInt(u32, bytes_ptr[8..12], .little);
            if (buf_sz > 0 and buf_sz <= 64 * 1024 * 1024) req_bytes = buf_sz;
            const wfx_addr = std.mem.readInt(usize, bytes_ptr[16..24], .little);
            if (wfx_addr >= 0x10000) {
                const wfx: [*]const u8 = @ptrFromInt(wfx_addr);
                const w_ch = std.mem.readInt(u16, wfx[2..4], .little);
                const w_sr = std.mem.readInt(u32, wfx[4..8], .little);
                const w_bps = std.mem.readInt(u16, wfx[14..16], .little);
                if (w_ch > 0 and w_ch <= 8) ch = w_ch;
                if (w_sr >= 8000 and w_sr <= 192000) sr = w_sr;
                if (w_bps == 8 or w_bps == 16 or w_bps == 24 or w_bps == 32) bps = w_bps;
            }
        }
    }
    const obj = std.heap.c_allocator.create(DscBufferObj) catch return E_OUTOFMEMORY;
    const raw = calloc(1, req_bytes);
    obj.* = .{
        .vtbl = &g_dsc_buf_vtbl,
        .ref_count = 1,
        .buf_bytes = if (raw != null) req_bytes else 0,
        .status = 0,
        .channels = ch,
        .bits_per_sample = bps,
        .sample_rate = sr,
        .data = if (raw) |r| @ptrCast(r) else null,
    };
    out.* = obj;
    return S_OK;
}
fn dscDevGetCaps(_: *DscDeviceObj, caps_raw: ?*anyopaque) callconv(win64_cc) i32 {
    const c = caps_raw orelse return E_POINTER;
    const words: [*]u32 = @ptrCast(@alignCast(c));
    if (words[0] < 16) return E_INVALIDARG;
    words[1] = 0; // dwFlags
    words[2] = 0x000FFFFF; // dwFormats (all standard 11/22/44/48/96kHz PCM formats)
    words[3] = 2; // dwChannels
    return S_OK;
}
fn dscDevInitialize(_: *DscDeviceObj, _: ?*const Guid) callconv(win64_cc) i32 {
    return S_OK;
}

const g_dsc_dev_vtbl = DscDeviceVtbl{
    .QueryInterface = dscDevQI,
    .AddRef = dscDevAddRef,
    .Release = dscDevRelease,
    .CreateCaptureBuffer = dscDevCreateCaptureBuffer,
    .GetCaps = dscDevGetCaps,
    .Initialize = dscDevInitialize,
};

fn createDscObject(out_dsc: ?*?*anyopaque) i32 {
    const out = out_dsc orelse return E_POINTER;
    const obj = std.heap.c_allocator.create(DscDeviceObj) catch return E_OUTOFMEMORY;
    obj.* = .{
        .vtbl = &g_dsc_dev_vtbl,
        .ref_count = 1,
    };
    out.* = obj;
    return S_OK;
}

const DSBCAPS_PRIMARYBUFFER: u32 = 0x00000001;
const DSBPLAY_LOOPING: u32 = 0x00000001;
const DSBSTATUS_PLAYING: u32 = 0x00000001;
const DSBSTATUS_LOOPING: u32 = 0x00000004;
const DSBLOCK_FROMWRITECURSOR: u32 = 0x00000001;
const DSBLOCK_ENTIREBUFFER: u32 = 0x00000002;

const DsBufferObj = struct {
    vtbl: *const DsBufferVtbl,
    ref_count: u32 = 1,
    buf_bytes: u32 = 0,
    desc_flags: u32 = 0,
    is_primary: bool = false,
    data: ?[*]u8 = null,
    channels: u16 = 2,
    sample_rate: u32 = 48000,
    bits_per_sample: u16 = 16,
    block_align: u16 = 4,
    is_float: bool = false,
    volume_db: i32 = 0,
    pan: i32 = 0,
    play_cursor: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    playing: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    looping: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    destroying: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    thread_started: bool = false,
    thread_handle: PthreadT = 0,
    frames_output: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
};

const DsBufferVtbl = extern struct {
    QueryInterface: *const fn (*DsBufferObj, *const Guid, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*DsBufferObj) callconv(win64_cc) u32,
    Release: *const fn (*DsBufferObj) callconv(win64_cc) u32,
    GetCaps: *const fn (*DsBufferObj, ?*anyopaque) callconv(win64_cc) i32,
    GetCurrentPosition: *const fn (*DsBufferObj, ?*u32, ?*u32) callconv(win64_cc) i32,
    GetFormat: *const fn (*DsBufferObj, ?*anyopaque, u32, ?*u32) callconv(win64_cc) i32,
    GetVolume: *const fn (*DsBufferObj, ?*i32) callconv(win64_cc) i32,
    GetPan: *const fn (*DsBufferObj, ?*i32) callconv(win64_cc) i32,
    GetFrequency: *const fn (*DsBufferObj, ?*u32) callconv(win64_cc) i32,
    GetStatus: *const fn (*DsBufferObj, ?*u32) callconv(win64_cc) i32,
    Initialize: *const fn (*DsBufferObj, ?*anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    Lock: *const fn (*DsBufferObj, u32, u32, ?*?*anyopaque, ?*u32, ?*?*anyopaque, ?*u32, u32) callconv(win64_cc) i32,
    Play: *const fn (*DsBufferObj, u32, u32, u32) callconv(win64_cc) i32,
    SetCurrentPosition: *const fn (*DsBufferObj, u32) callconv(win64_cc) i32,
    SetFormat: *const fn (*DsBufferObj, ?*const anyopaque) callconv(win64_cc) i32,
    SetVolume: *const fn (*DsBufferObj, i32) callconv(win64_cc) i32,
    SetPan: *const fn (*DsBufferObj, i32) callconv(win64_cc) i32,
    SetFrequency: *const fn (*DsBufferObj, u32) callconv(win64_cc) i32,
    Stop: *const fn (*DsBufferObj) callconv(win64_cc) i32,
    Unlock: *const fn (*DsBufferObj, ?*anyopaque, u32, ?*anyopaque, u32) callconv(win64_cc) i32,
    Restore: *const fn (*DsBufferObj) callconv(win64_cc) i32,
    SetFX: *const fn (*DsBufferObj, u32, ?*const anyopaque, ?*u32) callconv(win64_cc) i32,
    AcquireResources: *const fn (*DsBufferObj, u32, u32, ?*u32) callconv(win64_cc) i32,
    GetObjectInPath: *const fn (*DsBufferObj, ?*const Guid, u32, ?*const Guid, ?*?*anyopaque) callconv(win64_cc) i32,
};

fn parseDsWaveFormat(self: *DsBufferObj, fmt_raw: ?*const anyopaque) void {
    const p = fmt_raw orelse return;
    const wfx: *const audio_thunks.WaveFormatEx = @ptrCast(@alignCast(p));
    if (wfx.nChannels >= 1 and wfx.nChannels <= 8) self.channels = wfx.nChannels;
    if (wfx.nSamplesPerSec >= 8000 and wfx.nSamplesPerSec <= 192000) self.sample_rate = wfx.nSamplesPerSec;
    if (wfx.wBitsPerSample == 8 or wfx.wBitsPerSample == 16 or wfx.wBitsPerSample == 24 or wfx.wBitsPerSample == 32) {
        self.bits_per_sample = wfx.wBitsPerSample;
    }
    if (wfx.wFormatTag == 3) {
        self.is_float = true;
    } else if (wfx.wFormatTag == 0xFFFE and wfx.cbSize >= 22) {
        const raw: [*]const u8 = @ptrCast(p);
        self.is_float = (raw[24] == 3);
    } else {
        self.is_float = false;
    }
    const calc_align: u16 = self.channels * @max(self.bits_per_sample / 8, 1);
    self.block_align = if (wfx.nBlockAlign >= calc_align and wfx.nBlockAlign <= 64) wfx.nBlockAlign else calc_align;
}

fn dsPeriodBytes(self: *const DsBufferObj) u32 {
    const ba: u32 = @max(self.block_align, 1);
    const frames_10ms: u32 = @max(self.sample_rate / 100, 128);
    const raw = frames_10ms * ba;
    if (self.buf_bytes == 0) return raw;
    return @min(raw, @max(self.buf_bytes / 2, ba));
}

fn dsPlaybackThread(arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    const self: *DsBufferObj = @ptrCast(@alignCast(arg orelse return null));
    const pcm: ?*anyopaque = if (!builtin.is_test)
        audio_thunks.openDirectAlsaPcm(self.channels, self.sample_rate, self.bits_per_sample, self.is_float, 80_000)
    else
        null;
    defer audio_thunks.closeDirectAlsaPcm(pcm);

    if (std.c.getenv("VODKA_AUDIO_TRACE") != null) {
        std.debug.print("vodka-audio: DirectSound playback thread started sr={d} ch={d} bits={d} float={} buf={d} pcm={*}\n", .{
            self.sample_rate, self.channels, self.bits_per_sample, self.is_float, self.buf_bytes, pcm,
        });
    }

    var chunk_buf: [16384]u8 = @splat(0);
    while (!self.destroying.load(.acquire)) {
        if (!self.playing.load(.acquire) or self.data == null or self.buf_bytes == 0) {
            const ts = Timespec{ .tv_sec = 0, .tv_nsec = 5_000_000 };
            _ = nanosleep(&ts, null);
            continue;
        }
        const ba: usize = @max(self.block_align, 1);
        const max_chunk_frames: usize = chunk_buf.len / ba;
        const target_frames: usize = @min(@max(@as(usize, self.sample_rate) / 100, 128), max_chunk_frames);
        const chunk_bytes: usize = @min(target_frames * ba, self.buf_bytes);
        const frames: usize = chunk_bytes / ba;
        if (frames == 0) {
            const ts = Timespec{ .tv_sec = 0, .tv_nsec = 5_000_000 };
            _ = nanosleep(&ts, null);
            continue;
        }

        const cap: usize = self.buf_bytes;
        const src = self.data.?;
        const cur: usize = @as(usize, self.play_cursor.load(.acquire)) % cap;
        const first: usize = @min(chunk_bytes, cap - cur);
        @memcpy(chunk_buf[0..first], src[cur..][0..first]);
        const rem: usize = chunk_bytes - first;
        if (rem > 0) {
            if (self.looping.load(.acquire)) {
                @memcpy(chunk_buf[first..][0..rem], src[0..rem]);
            } else {
                @memset(chunk_buf[first..][0..rem], 0);
            }
        }

        // Apply DirectSound attenuation when volume_db < 0 (hundredths of dB).
        const vol_db = self.volume_db;
        if (vol_db <= -10000) {
            @memset(chunk_buf[0..chunk_bytes], 0);
        } else if (vol_db < 0) {
            const gain: f32 = std.math.pow(f32, 10.0, @as(f32, @floatFromInt(vol_db)) / 2000.0);
            if (self.is_float and self.bits_per_sample == 32) {
                const samples: [*]align(1) f32 = @ptrCast(&chunk_buf);
                for (0..chunk_bytes / 4) |si| samples[si] = samples[si] * gain;
            } else if (!self.is_float and self.bits_per_sample == 16) {
                const samples: [*]align(1) i16 = @ptrCast(&chunk_buf);
                for (0..chunk_bytes / 2) |si| {
                    const scaled = @as(f32, @floatFromInt(samples[si])) * gain;
                    samples[si] = @intFromFloat(std.math.clamp(scaled, -32768.0, 32767.0));
                }
            }
        }

        const next_cur: u32 = if (cur + chunk_bytes >= cap) blk: {
            if (self.looping.load(.acquire)) {
                break :blk @intCast((cur + chunk_bytes) % cap);
            } else {
                self.playing.store(false, .release);
                break :blk 0;
            }
        } else @intCast(cur + chunk_bytes);
        self.play_cursor.store(next_cur, .release);

        if (pcm != null) {
            _ = audio_thunks.writeDirectAlsaPcm(pcm, &chunk_buf, frames);
        } else {
            const period_ns: isize = @intCast((@as(u64, frames) * 1_000_000_000) / @as(u64, @max(self.sample_rate, 8000)));
            const ts = Timespec{ .tv_sec = 0, .tv_nsec = @min(period_ns, 20_000_000) };
            _ = nanosleep(&ts, null);
        }
        _ = self.frames_output.fetchAdd(frames, .acq_rel);
    }
    return null;
}

fn dsBufQI(self: *DsBufferObj, _: *const Guid, out: *?*anyopaque) callconv(win64_cc) i32 {
    self.ref_count += 1;
    out.* = self;
    return S_OK;
}
fn dsBufAddRef(self: *DsBufferObj) callconv(win64_cc) u32 {
    self.ref_count += 1;
    return self.ref_count;
}
fn dsBufRelease(self: *DsBufferObj) callconv(win64_cc) u32 {
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.playing.store(false, .release);
    self.destroying.store(true, .release);
    if (self.thread_started) {
        _ = pthread_join(self.thread_handle, null);
        self.thread_started = false;
    }
    if (self.data) |d| free(d);
    std.heap.c_allocator.destroy(self);
    return 0;
}
fn dsBufGetCaps(self: *DsBufferObj, caps_raw: ?*anyopaque) callconv(win64_cc) i32 {
    if (caps_raw) |c| {
        const words: [*]u32 = @ptrCast(@alignCast(c));
        if (words[0] >= 20) {
            words[1] = self.desc_flags;
            words[2] = self.buf_bytes;
            words[3] = 0;
            words[4] = 0;
        }
    }
    return S_OK;
}
fn dsBufGetPos(self: *DsBufferObj, play: ?*u32, wr: ?*u32) callconv(win64_cc) i32 {
    const cap = self.buf_bytes;
    const pc: u32 = if (cap > 0) (self.play_cursor.load(.acquire) % cap) else 0;
    const lead: u32 = if (self.playing.load(.acquire)) dsPeriodBytes(self) else 0;
    const wc: u32 = if (cap > 0) ((pc + lead) % cap) else 0;
    if (play) |p| p.* = pc;
    if (wr) |w| w.* = wc;
    return S_OK;
}
fn dsBufGetFormat(self: *DsBufferObj, fmt_raw: ?*anyopaque, size_alloc: u32, written: ?*u32) callconv(win64_cc) i32 {
    const wfx = audio_thunks.WaveFormatEx{
        .wFormatTag = if (self.is_float) 3 else 1,
        .nChannels = self.channels,
        .nSamplesPerSec = self.sample_rate,
        .nAvgBytesPerSec = self.sample_rate * @as(u32, self.block_align),
        .nBlockAlign = self.block_align,
        .wBitsPerSample = self.bits_per_sample,
        .cbSize = 0,
    };
    if (written) |w| w.* = @sizeOf(audio_thunks.WaveFormatEx);
    if (fmt_raw) |dst| {
        if (size_alloc < @sizeOf(audio_thunks.WaveFormatEx)) return E_INVALIDARG;
        const out_bytes: [*]u8 = @ptrCast(dst);
        @memcpy(out_bytes[0..@sizeOf(audio_thunks.WaveFormatEx)], std.mem.asBytes(&wfx));
    }
    return S_OK;
}
fn dsBufGetVolume(self: *DsBufferObj, v: ?*i32) callconv(win64_cc) i32 {
    if (v) |p| p.* = self.volume_db;
    return S_OK;
}
fn dsBufGetPan(self: *DsBufferObj, v: ?*i32) callconv(win64_cc) i32 {
    if (v) |p| p.* = self.pan;
    return S_OK;
}
fn dsBufGetFreq(self: *DsBufferObj, v: ?*u32) callconv(win64_cc) i32 {
    if (v) |p| p.* = self.sample_rate;
    return S_OK;
}
fn dsBufGetStatus(self: *DsBufferObj, v: ?*u32) callconv(win64_cc) i32 {
    if (v) |p| {
        var st: u32 = 0;
        if (self.playing.load(.acquire)) {
            st |= DSBSTATUS_PLAYING;
            if (self.looping.load(.acquire)) st |= DSBSTATUS_LOOPING;
        }
        p.* = st;
    }
    return S_OK;
}
fn dsBufInit(_: *DsBufferObj, _: ?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsBufLock(self: *DsBufferObj, offset: u32, bytes: u32, p1: ?*?*anyopaque, l1: ?*u32, p2: ?*?*anyopaque, l2: ?*u32, flags: u32) callconv(win64_cc) i32 {
    const cap = self.buf_bytes;
    const data = self.data orelse {
        if (p1) |p| p.* = null;
        if (l1) |l| l.* = 0;
        if (p2) |p| p.* = null;
        if (l2) |l| l.* = 0;
        return E_FAIL;
    };
    if (cap == 0) return E_INVALIDARG;
    const off: u32 = if ((flags & DSBLOCK_FROMWRITECURSOR) != 0) blk: {
        var pc: u32 = 0;
        var wc: u32 = 0;
        _ = dsBufGetPos(self, &pc, &wc);
        break :blk wc;
    } else (offset % cap);
    const req: u32 = if ((flags & DSBLOCK_ENTIREBUFFER) != 0) cap else @min(bytes, cap);
    const first: u32 = @min(req, cap - off);
    const second: u32 = req - first;
    if (p1) |p| p.* = @ptrCast(data + off);
    if (l1) |l| l.* = first;
    if (p2) |p| p.* = if (second > 0) @ptrCast(data) else null;
    if (l2) |l| l.* = second;
    return S_OK;
}
fn dsBufPlay(self: *DsBufferObj, _: u32, _: u32, flags: u32) callconv(win64_cc) i32 {
    self.looping.store((flags & DSBPLAY_LOOPING) != 0, .release);
    self.playing.store(true, .release);
    if (!self.is_primary and !self.thread_started and self.buf_bytes > 0 and self.data != null) {
        var tid: PthreadT = 0;
        if (pthread_create(&tid, null, &dsPlaybackThread, self) == 0) {
            self.thread_handle = tid;
            self.thread_started = true;
        }
    }
    return S_OK;
}
fn dsBufSetPos(self: *DsBufferObj, pos: u32) callconv(win64_cc) i32 {
    if (self.buf_bytes > 0) self.play_cursor.store(pos % self.buf_bytes, .release);
    return S_OK;
}
fn dsBufSetFmt(self: *DsBufferObj, fmt_raw: ?*const anyopaque) callconv(win64_cc) i32 {
    parseDsWaveFormat(self, fmt_raw);
    return S_OK;
}
fn dsBufSetVol(self: *DsBufferObj, vol: i32) callconv(win64_cc) i32 {
    self.volume_db = std.math.clamp(vol, -10000, 0);
    return S_OK;
}
fn dsBufSetPan(self: *DsBufferObj, pan: i32) callconv(win64_cc) i32 {
    self.pan = std.math.clamp(pan, -10000, 10000);
    return S_OK;
}
fn dsBufSetFreq(self: *DsBufferObj, freq: u32) callconv(win64_cc) i32 {
    if (freq >= 8000 and freq <= 192000) self.sample_rate = freq;
    return S_OK;
}
fn dsBufStop(self: *DsBufferObj) callconv(win64_cc) i32 {
    self.playing.store(false, .release);
    return S_OK;
}
fn dsBufUnlock(_: *DsBufferObj, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsBufRestore(_: *DsBufferObj) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsBufSetFX(_: *DsBufferObj, _: u32, _: ?*const anyopaque, _: ?*u32) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsBufAcquireResources(_: *DsBufferObj, _: u32, _: u32, _: ?*u32) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsBufGetObjectInPath(_: *DsBufferObj, _: ?*const Guid, _: u32, _: ?*const Guid, out: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out) |o| o.* = null;
    return E_NOINTERFACE;
}

const g_ds_buf_vtbl = DsBufferVtbl{
    .QueryInterface = dsBufQI,
    .AddRef = dsBufAddRef,
    .Release = dsBufRelease,
    .GetCaps = dsBufGetCaps,
    .GetCurrentPosition = dsBufGetPos,
    .GetFormat = dsBufGetFormat,
    .GetVolume = dsBufGetVolume,
    .GetPan = dsBufGetPan,
    .GetFrequency = dsBufGetFreq,
    .GetStatus = dsBufGetStatus,
    .Initialize = dsBufInit,
    .Lock = dsBufLock,
    .Play = dsBufPlay,
    .SetCurrentPosition = dsBufSetPos,
    .SetFormat = dsBufSetFmt,
    .SetVolume = dsBufSetVol,
    .SetPan = dsBufSetPan,
    .SetFrequency = dsBufSetFreq,
    .Stop = dsBufStop,
    .Unlock = dsBufUnlock,
    .Restore = dsBufRestore,
    .SetFX = dsBufSetFX,
    .AcquireResources = dsBufAcquireResources,
    .GetObjectInPath = dsBufGetObjectInPath,
};

const DsDeviceObj = extern struct {
    vtbl: *const DsDeviceVtbl,
    ref_count: u32,
    speaker_config: u32,
};

const DsDeviceVtbl = extern struct {
    QueryInterface: *const fn (*DsDeviceObj, *const Guid, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*DsDeviceObj) callconv(win64_cc) u32,
    Release: *const fn (*DsDeviceObj) callconv(win64_cc) u32,
    CreateSoundBuffer: *const fn (*DsDeviceObj, ?*const anyopaque, ?*?*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    GetCaps: *const fn (*DsDeviceObj, ?*anyopaque) callconv(win64_cc) i32,
    DuplicateSoundBuffer: *const fn (*DsDeviceObj, ?*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    SetCooperativeLevel: *const fn (*DsDeviceObj, usize, u32) callconv(win64_cc) i32,
    Compact: *const fn (*DsDeviceObj) callconv(win64_cc) i32,
    GetSpeakerConfig: *const fn (*DsDeviceObj, ?*u32) callconv(win64_cc) i32,
    SetSpeakerConfig: *const fn (*DsDeviceObj, u32) callconv(win64_cc) i32,
    Initialize: *const fn (*DsDeviceObj, ?*const Guid) callconv(win64_cc) i32,
    VerifyCertification: *const fn (*DsDeviceObj, ?*u32) callconv(win64_cc) i32,
};

fn dsDevQI(self: *DsDeviceObj, _: *const Guid, out: *?*anyopaque) callconv(win64_cc) i32 {
    self.ref_count += 1;
    out.* = self;
    return S_OK;
}
fn dsDevAddRef(self: *DsDeviceObj) callconv(win64_cc) u32 {
    self.ref_count += 1;
    return self.ref_count;
}
fn dsDevRelease(self: *DsDeviceObj) callconv(win64_cc) u32 {
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    std.heap.c_allocator.destroy(self);
    return 0;
}
fn dsDevCreateSoundBuffer(_: *DsDeviceObj, desc_raw: ?*const anyopaque, out_buf: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    const out = out_buf orelse return E_POINTER;
    var req_bytes: u32 = 65536;
    var desc_flags: u32 = 0;
    var wfx_ptr: ?*const anyopaque = null;
    if (desc_raw) |d| {
        const words: [*]const u32 = @ptrCast(@alignCast(d));
        const desc_sz = words[0];
        desc_flags = words[1];
        if (words[2] > 0 and words[2] <= 64 * 1024 * 1024) req_bytes = words[2];
        if (desc_sz >= 24) {
            const ptr_slot: *const usize = @ptrFromInt(@intFromPtr(d) + 16);
            if (ptr_slot.* >= 0x10000) wfx_ptr = @ptrFromInt(ptr_slot.*);
        }
    }
    const is_primary = (desc_flags & DSBCAPS_PRIMARYBUFFER) != 0;
    const obj = std.heap.c_allocator.create(DsBufferObj) catch return E_OUTOFMEMORY;
    const alloc_bytes: u32 = if (is_primary) 0 else req_bytes;
    const raw = if (alloc_bytes > 0) calloc(1, alloc_bytes) else null;
    obj.* = .{
        .vtbl = &g_ds_buf_vtbl,
        .ref_count = 1,
        .buf_bytes = if (raw != null) alloc_bytes else 0,
        .desc_flags = desc_flags,
        .is_primary = is_primary,
        .data = if (raw) |r| @ptrCast(r) else null,
    };
    parseDsWaveFormat(obj, wfx_ptr);
    if (std.c.getenv("VODKA_AUDIO_TRACE") != null) {
        std.debug.print("vodka-audio: DirectSound CreateSoundBuffer primary={} flags=0x{x} bytes={d} sr={d} ch={d} bits={d} float={}\n", .{
            is_primary, desc_flags, obj.buf_bytes, obj.sample_rate, obj.channels, obj.bits_per_sample, obj.is_float,
        });
    }
    out.* = obj;
    return S_OK;
}
fn dsDevGetCaps(_: *DsDeviceObj, caps_raw: ?*anyopaque) callconv(win64_cc) i32 {
    if (caps_raw) |c| {
        const words: [*]u32 = @ptrCast(@alignCast(c));
        if (words[0] >= 96) {
            words[1] = 0x00000F1F; // DSCAPS_PRIMARYSTEREO | PRIMARY16BIT | CONTINUOUSRATE | SECONDARY*
            words[2] = 8000;
            words[3] = 192000;
            words[4] = 1;
        }
    }
    return S_OK;
}
fn dsDevDuplicate(_: *DsDeviceObj, _: ?*anyopaque, out_buf: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out_buf) |o| o.* = null;
    return E_FAIL;
}
fn dsDevSetCoop(_: *DsDeviceObj, _: usize, _: u32) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsDevCompact(_: *DsDeviceObj) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsDevGetSpeaker(self: *DsDeviceObj, out: ?*u32) callconv(win64_cc) i32 {
    if (out) |o| o.* = self.speaker_config;
    return S_OK;
}
fn dsDevSetSpeaker(self: *DsDeviceObj, cfg: u32) callconv(win64_cc) i32 {
    self.speaker_config = cfg;
    return S_OK;
}
fn dsDevInit(_: *DsDeviceObj, _: ?*const Guid) callconv(win64_cc) i32 {
    return S_OK;
}
fn dsDevVerify(_: *DsDeviceObj, cert: ?*u32) callconv(win64_cc) i32 {
    if (cert) |c| c.* = 0; // DS_CERTIFIED
    return S_OK;
}

const g_ds_dev_vtbl = DsDeviceVtbl{
    .QueryInterface = dsDevQI,
    .AddRef = dsDevAddRef,
    .Release = dsDevRelease,
    .CreateSoundBuffer = dsDevCreateSoundBuffer,
    .GetCaps = dsDevGetCaps,
    .DuplicateSoundBuffer = dsDevDuplicate,
    .SetCooperativeLevel = dsDevSetCoop,
    .Compact = dsDevCompact,
    .GetSpeakerConfig = dsDevGetSpeaker,
    .SetSpeakerConfig = dsDevSetSpeaker,
    .Initialize = dsDevInit,
    .VerifyCertification = dsDevVerify,
};

fn createDsObject(out_ds: ?*?*anyopaque) i32 {
    const out = out_ds orelse return E_POINTER;
    const obj = std.heap.c_allocator.create(DsDeviceObj) catch return E_OUTOFMEMORY;
    obj.* = .{
        .vtbl = &g_ds_dev_vtbl,
        .ref_count = 1,
        .speaker_config = 0x00000005, // DSSPEAKER_STEREO
    };
    out.* = obj;
    return S_OK;
}

var g_ds_default_desc_a = [_:0]u8{ 'P', 'r', 'i', 'm', 'a', 'r', 'y', ' ', 'S', 'o', 'u', 'n', 'd', ' ', 'D', 'r', 'i', 'v', 'e', 'r' };
var g_ds_empty_a = [_:0]u8{0};
var g_ds_default_desc_w = [_:0]u16{ 'P', 'r', 'i', 'm', 'a', 'r', 'y', ' ', 'S', 'o', 'u', 'n', 'd', ' ', 'D', 'r', 'i', 'v', 'e', 'r' };
var g_ds_empty_w = [_:0]u16{0};

pub fn thunkDirectSoundCreate(_: ?*const Guid, ppDS: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return createDsObject(ppDS);
}

pub fn thunkDirectSoundCreate8(_: ?*const Guid, ppDS8: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return createDsObject(ppDS8);
}

pub fn thunkDirectSoundEnumerateA(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win64_cc) i32 {
    const cb_raw = lpDSEnumCallback orelse return E_INVALIDARG;
    const cb: DsEnumCallbackA = @ptrCast(@alignCast(cb_raw));
    _ = cb(null, &g_ds_default_desc_a, &g_ds_empty_a, lpContext);
    return S_OK;
}

pub fn thunkDirectSoundEnumerateW(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win64_cc) i32 {
    const cb_raw = lpDSEnumCallback orelse return E_INVALIDARG;
    const cb: DsEnumCallbackW = @ptrCast(@alignCast(cb_raw));
    _ = cb(null, &g_ds_default_desc_w, &g_ds_empty_w, lpContext);
    return S_OK;
}

pub fn thunkDirectSoundCaptureCreate(_: ?*const Guid, ppDSC: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return createDscObject(ppDSC);
}

pub fn thunkDirectSoundCaptureCreate8(_: ?*const Guid, ppDSC8: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return createDscObject(ppDSC8);
}

pub fn thunkDirectSoundCaptureEnumerateA(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win64_cc) i32 {
    const cb_raw = lpDSEnumCallback orelse return E_INVALIDARG;
    const cb: DsEnumCallbackA = @ptrCast(@alignCast(cb_raw));
    _ = cb(null, &g_ds_default_desc_a, &g_ds_empty_a, lpContext);
    return S_OK;
}

pub fn thunkDirectSoundCaptureEnumerateW(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win64_cc) i32 {
    const cb_raw = lpDSEnumCallback orelse return E_INVALIDARG;
    const cb: DsEnumCallbackW = @ptrCast(@alignCast(cb_raw));
    _ = cb(null, &g_ds_default_desc_w, &g_ds_empty_w, lpContext);
    return S_OK;
}

pub fn thunkGetDeviceID(pGuidSrc: ?*const Guid, pGuidDest: ?*Guid) callconv(win64_cc) i32 {
    const dst = pGuidDest orelse return E_INVALIDARG;
    if (pGuidSrc) |src| {
        dst.* = src.*;
    } else {
        dst.* = std.mem.zeroes(Guid);
    }
    return S_OK;
}

// XInput 1.3

const XInputState = extern struct {
    dwPacketNumber: u32,
    wButtons: u16,
    bLeftTrigger: u8,
    bRightTrigger: u8,
    sThumbLX: i16,
    sThumbLY: i16,
    sThumbRX: i16,
    sThumbRY: i16,
};

pub fn thunkXInputGetState(_: u32, pState: ?*XInputState) callconv(win64_cc) u32 {
    if (pState) |st| st.* = std.mem.zeroes(XInputState);
    return ERROR_DEVICE_NOT_CONNECTED;
}

pub fn thunkXInputSetState(_: u32, _: ?*const anyopaque) callconv(win64_cc) u32 {
    return ERROR_DEVICE_NOT_CONNECTED;
}

// ============================================================================
// Section 5b: D3D9 PIX Markers, DWM (dwmapi.dll), WinMM (winmm.dll)
// ============================================================================

var g_d3dperf_depth = std.atomic.Value(i32).init(0);

pub fn thunkD3DPERF_BeginEvent(_: u32, _: ?[*:0]const u16) callconv(win64_cc) i32 {
    return g_d3dperf_depth.fetchAdd(1, .monotonic);
}

pub fn thunkD3DPERF_EndEvent() callconv(win64_cc) i32 {
    const prev = g_d3dperf_depth.fetchSub(1, .monotonic);
    return if (prev > 0) prev - 1 else 0;
}

pub fn thunkD3DPERF_SetMarker(_: u32, _: ?[*:0]const u16) callconv(win64_cc) void {}
pub fn thunkD3DPERF_SetRegion(_: u32, _: ?[*:0]const u16) callconv(win64_cc) void {}
pub fn thunkD3DPERF_QueryRepeatFrame() callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkD3DPERF_SetOptions(_: u32) callconv(win64_cc) void {}
pub fn thunkD3DPERF_GetStatus() callconv(win64_cc) u32 {
    return 0;
}

// dwmapi.dll

pub fn thunkDwmFlush() callconv(win64_cc) i32 {
    return S_OK;
}

pub fn thunkDwmIsCompositionEnabled(pfEnabled: ?*i32) callconv(win64_cc) i32 {
    const p = pfEnabled orelse return E_INVALIDARG;
    p.* = 1;
    return S_OK;
}

pub fn thunkDwmGetCompositionTimingInfo(_: usize, pTimingInfo: ?*anyopaque) callconv(win64_cc) i32 {
    const raw = pTimingInfo orelse return E_INVALIDARG;
    const cb_ptr: *const u32 = @ptrCast(@alignCast(raw));
    const cb = cb_ptr.*;
    if (cb < 40) return E_INVALIDARG;
    const bytes: [*]u8 = @ptrCast(raw);
    @memset(bytes[4..cb], 0);
    // DWM_TIMING_INFO layout: cbSize(0), rateRefresh={num(4),den(8)}, qpcRefreshPeriod(16), rateCompose={num(24),den(28)}
    const hz = @max(gui_thunks.getPrimaryRefreshHz(), 60);
    const u32s: [*]u32 = @ptrCast(@alignCast(raw));
    u32s[1] = hz;
    u32s[2] = 1;
    if (cb >= 24) {
        const qpc_period: *align(4) u64 = @ptrCast(@alignCast(bytes + 16));
        qpc_period.* = 10_000_000 / @as(u64, hz);
    }
    if (cb >= 32) {
        u32s[6] = hz;
        u32s[7] = 1;
    }
    return S_OK;
}

// winmm.dll

const TimeCaps = extern struct {
    wPeriodMin: u32,
    wPeriodMax: u32,
};

var g_mm_timer_id = std.atomic.Value(u32).init(1);

pub fn thunkTimeGetDevCaps(ptc: ?*TimeCaps, cbtc: u32) callconv(win64_cc) u32 {
    const tc = ptc orelse return 96; // TIMERR_STRUCT
    if (cbtc < @sizeOf(TimeCaps)) return 96;
    tc.wPeriodMin = 1;
    tc.wPeriodMax = 1_000_000;
    return 0;
}

pub fn thunkTimeSetEvent(_: u32, _: u32, _: ?*const anyopaque, _: usize, _: u32) callconv(win64_cc) u32 {
    return g_mm_timer_id.fetchAdd(1, .monotonic);
}

pub fn thunkTimeKillEvent(_: u32) callconv(win64_cc) u32 {
    return 0;
}

// ============================================================================
// Section 5c: User32 UE5 Additions
// ============================================================================

const WndProcFn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;

const MonitorInfoA = extern struct {
    cbSize: u32,
    rcMonitor: Rect,
    rcWork: Rect,
    dwFlags: u32,
};

const MonitorInfoExA = extern struct {
    cbSize: u32,
    rcMonitor: Rect,
    rcWork: Rect,
    dwFlags: u32,
    szDevice: [32]u8,
};

const MonitorInfoW = extern struct {
    cbSize: u32,
    rcMonitor: Rect,
    rcWork: Rect,
    dwFlags: u32,
};

const MonitorInfoExW = extern struct {
    cbSize: u32,
    rcMonitor: Rect,
    rcWork: Rect,
    dwFlags: u32,
    szDevice: [32]u16,
};

var g_user_obj_id = std.atomic.Value(usize).init(0x30000);

pub fn thunkActivateKeyboardLayout(hkl: usize, _: u32) callconv(win64_cc) usize {
    return if (hkl != 0) hkl else 0x04090409;
}

pub fn thunkCallNextHookEx(_: usize, _: i32, _: usize, _: isize) callconv(win64_cc) isize {
    return 0;
}

pub fn thunkCallWindowProcW(
    lpPrevWndFunc: ?*const anyopaque,
    hWnd: usize,
    msg: u32,
    wParam: usize,
    lParam: isize,
) callconv(win64_cc) isize {
    const fn_raw = lpPrevWndFunc orelse return 0;
    const proc: WndProcFn = @ptrCast(@alignCast(fn_raw));
    return proc(hWnd, msg, wParam, lParam);
}

pub fn thunkChangeDisplaySettingsW(_: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return 0; // DISP_CHANGE_SUCCESSFUL
}

pub fn thunkChangeDisplaySettingsExW(_: ?[*:0]const u16, _: ?*const anyopaque, _: usize, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkCloseTouchInputHandle(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkCreateIconIndirect(_: ?*const anyopaque) callconv(win64_cc) usize {
    return g_user_obj_id.fetchAdd(1, .monotonic);
}

pub fn thunkCreatePopupMenu() callconv(win64_cc) usize {
    return g_user_obj_id.fetchAdd(1, .monotonic);
}

pub fn thunkDeleteMenu(_: usize, _: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkDisableProcessWindowsGhosting() callconv(win64_cc) void {}
pub fn thunkDrawFocusRect(_: usize, _: ?*const Rect) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkDrawIconEx(_: usize, _: i32, _: i32, _: usize, _: i32, _: i32, _: u32, _: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkFlashWindowEx(_: ?*const anyopaque) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkGetAsyncKeyState(_: i32) callconv(win64_cc) i16 {
    return 0;
}

pub fn thunkGetKeyboardState(lpKeyState: ?[*]u8) callconv(win64_cc) i32 {
    const dst = lpKeyState orelse return 0;
    @memset(dst[0..256], 0);
    return 1;
}

pub fn thunkGetMonitorInfoA(_: usize, lpmi: ?*MonitorInfoA) callconv(win64_cc) i32 {
    const mi = lpmi orelse return 0;
    if (mi.cbSize < @sizeOf(MonitorInfoA)) return 0;
    mi.rcMonitor = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    mi.rcWork = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    mi.dwFlags = 1; // MONITORINFOF_PRIMARY
    if (mi.cbSize >= @sizeOf(MonitorInfoExA)) {
        const ex: *MonitorInfoExA = @ptrCast(mi);
        @memset(&ex.szDevice, 0);
        const dev = "\\\\.\\DISPLAY1";
        @memcpy(ex.szDevice[0..dev.len], dev);
    }
    return 1;
}

pub fn thunkGetMonitorInfoW(_: usize, lpmi: ?*MonitorInfoW) callconv(win64_cc) i32 {
    const mi = lpmi orelse return 0;
    if (mi.cbSize < @sizeOf(MonitorInfoW)) return 0;
    mi.rcMonitor = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    mi.rcWork = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    mi.dwFlags = 1;
    if (mi.cbSize >= @sizeOf(MonitorInfoExW)) {
        const ex: *MonitorInfoExW = @ptrCast(mi);
        @memset(&ex.szDevice, 0);
        _ = writeUtf8ToUtf16Buf("\\\\.\\DISPLAY1", &ex.szDevice, ex.szDevice.len);
    }
    return 1;
}

pub fn thunkGetWindowLongPtrA(_: usize, nIndex: i32) callconv(win64_cc) isize {
    if (nIndex == -16) return 0x10CF0000; // WS_VISIBLE | WS_OVERLAPPEDWINDOW
    return 0;
}

pub fn thunkGetWindowLongPtrW(_: usize, nIndex: i32) callconv(win64_cc) isize {
    if (nIndex == -16) return 0x10CF0000;
    return 0;
}

pub fn thunkInsertMenuItemW(_: usize, _: u32, _: i32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkIsWindowUnicode(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkLoadIconW(_: usize, _: ?*const anyopaque) callconv(win64_cc) usize {
    return 0x30001;
}

pub fn thunkLockSetForegroundWindow(_: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkMonitorFromWindow(_: usize, _: u32) callconv(win64_cc) usize {
    return 0x10001;
}

pub fn thunkRegisterTouchWindow(_: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetLayeredWindowAttributes(_: usize, _: u32, _: u8, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetWindowsHookExW(_: i32, _: ?*const anyopaque, _: usize, _: u32) callconv(win64_cc) usize {
    return g_user_obj_id.fetchAdd(1, .monotonic);
}

fn systemParametersInfoCommon(uiAction: u32, pvParam: ?*anyopaque) i32 {
    const SPI_GETWORKAREA: u32 = 0x0030;
    const SPI_GETSCREENSAVEACTIVE: u32 = 0x0010;
    const SPI_GETBEEP: u32 = 0x0001;
    const SPI_GETKEYBOARDDELAY: u32 = 0x0016;
    const SPI_GETKEYBOARDSPEED: u32 = 0x000A;
    const SPI_GETMOUSEHOVERWIDTH: u32 = 0x0062;
    const SPI_GETMOUSEHOVERHEIGHT: u32 = 0x0064;
    const SPI_GETMOUSEHOVERTIME: u32 = 0x0066;
    const SPI_GETWHEELSCROLLLINES: u32 = 0x0068;

    if (pvParam) |p| {
        switch (uiAction) {
            SPI_GETWORKAREA => {
                const rc: *Rect = @ptrCast(@alignCast(p));
                rc.* = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
            },
            SPI_GETSCREENSAVEACTIVE, SPI_GETBEEP => {
                @as(*i32, @ptrCast(@alignCast(p))).* = 0;
            },
            SPI_GETKEYBOARDDELAY => {
                @as(*u32, @ptrCast(@alignCast(p))).* = 1;
            },
            SPI_GETKEYBOARDSPEED => {
                @as(*u32, @ptrCast(@alignCast(p))).* = 31;
            },
            SPI_GETMOUSEHOVERWIDTH, SPI_GETMOUSEHOVERHEIGHT => {
                @as(*u32, @ptrCast(@alignCast(p))).* = 4;
            },
            SPI_GETMOUSEHOVERTIME => {
                @as(*u32, @ptrCast(@alignCast(p))).* = 400;
            },
            SPI_GETWHEELSCROLLLINES => {
                @as(*u32, @ptrCast(@alignCast(p))).* = 3;
            },
            else => {},
        }
    }
    return 1;
}

pub fn thunkSystemParametersInfoA(uiAction: u32, _: u32, pvParam: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return systemParametersInfoCommon(uiAction, pvParam);
}

pub fn thunkSystemParametersInfoW(uiAction: u32, _: u32, pvParam: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return systemParametersInfoCommon(uiAction, pvParam);
}

pub fn thunkTrackPopupMenu(_: usize, _: u32, _: i32, _: i32, _: i32, _: usize, _: ?*const Rect) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkUnhookWindowsHookEx(_: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkUnregisterTouchWindow(_: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkWindowFromPoint(_: Point) callconv(win64_cc) usize {
    return 0;
}

// ============================================================================
// Section 5d: GDI32 UE5 Additions (Tracked DCs, DIBs, Bitmaps, Regions, Fonts)
// ============================================================================

const GdiObjKind = enum(u8) { empty, dc, bitmap, region, brush, pen, font };

const GdiObj = struct {
    kind: GdiObjKind = .empty,
    width: i32 = 0,
    height: i32 = 0,
    bpp: u16 = 32,
    bits: ?*anyopaque = null,
    rect: Rect = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 },
    color: u32 = 0,
    selected_obj: usize = 0,
    bk_color: u32 = 0xFFFFFF,
    text_color: u32 = 0,
    bk_mode: i32 = 1,
};

const GDI_BASE: usize = 0x50000;
const GDI_MAX: usize = 4096;
var g_gdi_lock = SpinLock{};
var g_gdi_objs: [GDI_MAX]GdiObj = @splat(.{});

fn allocGdiObj(obj: GdiObj) usize {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    for (&g_gdi_objs, 0..) |*slot, i| {
        if (slot.kind == .empty) {
            slot.* = obj;
            return GDI_BASE + i * 4;
        }
    }
    return 0;
}

fn lookupGdiObjLocked(h: usize) ?*GdiObj {
    if (h < GDI_BASE or ((h - GDI_BASE) & 3) != 0) return null;
    const idx = (h - GDI_BASE) >> 2;
    if (idx >= GDI_MAX or g_gdi_objs[idx].kind == .empty) return null;
    return &g_gdi_objs[idx];
}

pub fn thunkCreateCompatibleDC(_: usize) callconv(win64_cc) usize {
    return allocGdiObj(.{ .kind = .dc });
}

pub fn thunkDeleteDC(hdc: usize) callconv(win64_cc) i32 {
    return thunkDeleteObject(hdc);
}

pub fn thunkCreateBitmap(nWidth: i32, nHeight: i32, _: u32, cBitsPerPel: u32, lpvBits: ?*const anyopaque) callconv(win64_cc) usize {
    const w: usize = @intCast(@max(nWidth, 1));
    const h: usize = @intCast(@max(nHeight, 1));
    const bpp: u16 = @intCast(@max(cBitsPerPel, 1));
    const stride = ((w * bpp + 31) / 32) * 4;
    const total = @max(stride * h, 4);
    const buf = calloc(1, total);
    if (buf != null and lpvBits != null) {
        const dst: [*]u8 = @ptrCast(buf.?);
        const src: [*]const u8 = @ptrCast(lpvBits.?);
        @memcpy(dst[0..total], src[0..total]);
    }
    return allocGdiObj(.{ .kind = .bitmap, .width = nWidth, .height = nHeight, .bpp = bpp, .bits = buf });
}

pub fn thunkCreateCompatibleBitmap(_: usize, cx: i32, cy: i32) callconv(win64_cc) usize {
    return thunkCreateBitmap(cx, cy, 1, 32, null);
}

const BitmapInfoHeader = extern struct {
    biSize: u32,
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16,
    biBitCount: u16,
    biCompression: u32,
    biSizeImage: u32,
    biXPelsPerMeter: i32,
    biYPelsPerMeter: i32,
    biClrUsed: u32,
    biClrImportant: u32,
};

pub fn thunkCreateDIBSection(
    _: usize,
    pbmi: ?*const BitmapInfoHeader,
    _: u32,
    ppvBits: ?*?*anyopaque,
    _: usize,
    _: u32,
) callconv(win64_cc) usize {
    const hdr = pbmi orelse return 0;
    const w: i32 = @max(hdr.biWidth, 1);
    const h: i32 = @max(if (hdr.biHeight < 0) -hdr.biHeight else hdr.biHeight, 1);
    const bpp: u16 = if (hdr.biBitCount > 0) hdr.biBitCount else 32;
    const stride = ((@as(usize, @intCast(w)) * bpp + 31) / 32) * 4;
    const total = @max(stride * @as(usize, @intCast(h)), 4);
    const buf = calloc(1, total) orelse return 0;
    if (ppvBits) |p| p.* = buf;
    const handle = allocGdiObj(.{ .kind = .bitmap, .width = w, .height = h, .bpp = bpp, .bits = buf });
    if (handle == 0) {
        free(buf);
        return 0;
    }
    return handle;
}

pub fn thunkCreateFontIndirectW(_: ?*const anyopaque) callconv(win64_cc) usize {
    return allocGdiObj(.{ .kind = .font });
}

pub fn thunkCreateFontW(
    _: i32,
    _: i32,
    _: i32,
    _: i32,
    _: i32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: ?[*:0]const u16,
) callconv(win64_cc) usize {
    return allocGdiObj(.{ .kind = .font });
}

pub fn thunkCreatePen(_: i32, _: i32, color: u32) callconv(win64_cc) usize {
    return allocGdiObj(.{ .kind = .pen, .color = color });
}

pub fn thunkCreateSolidBrush(color: u32) callconv(win64_cc) usize {
    return allocGdiObj(.{ .kind = .brush, .color = color });
}

pub fn thunkCreateRectRgn(x1: i32, y1: i32, x2: i32, y2: i32) callconv(win64_cc) usize {
    return allocGdiObj(.{ .kind = .region, .rect = .{ .left = x1, .top = y1, .right = x2, .bottom = y2 } });
}

pub fn thunkCreateRoundRectRgn(x1: i32, y1: i32, x2: i32, y2: i32, _: i32, _: i32) callconv(win64_cc) usize {
    return allocGdiObj(.{ .kind = .region, .rect = .{ .left = x1, .top = y1, .right = x2, .bottom = y2 } });
}

pub fn thunkCombineRgn(hrgnDst: usize, hrgnSrc1: usize, hrgnSrc2: usize, iMode: i32) callconv(win64_cc) i32 {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const dst = lookupGdiObjLocked(hrgnDst) orelse return 0;
    const s1 = lookupGdiObjLocked(hrgnSrc1) orelse return 0;
    if (iMode == 5) { // RGN_COPY
        dst.rect = s1.rect;
        return 2; // SIMPLEREGION
    }
    const s2 = lookupGdiObjLocked(hrgnSrc2) orelse {
        dst.rect = s1.rect;
        return 2;
    };
    if (iMode == 1) { // RGN_AND
        dst.rect = .{
            .left = @max(s1.rect.left, s2.rect.left),
            .top = @max(s1.rect.top, s2.rect.top),
            .right = @min(s1.rect.right, s2.rect.right),
            .bottom = @min(s1.rect.bottom, s2.rect.bottom),
        };
    } else { // RGN_OR / default bounding union
        dst.rect = .{
            .left = @min(s1.rect.left, s2.rect.left),
            .top = @min(s1.rect.top, s2.rect.top),
            .right = @max(s1.rect.right, s2.rect.right),
            .bottom = @max(s1.rect.bottom, s2.rect.bottom),
        };
    }
    if (dst.rect.left >= dst.rect.right or dst.rect.top >= dst.rect.bottom) return 1; // NULLREGION
    return 2; // SIMPLEREGION
}

pub fn thunkPtInRegion(hrgn: usize, x: i32, y: i32) callconv(win64_cc) i32 {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const obj = lookupGdiObjLocked(hrgn) orelse return 0;
    if (obj.kind != .region) return 0;
    return if (x >= obj.rect.left and x < obj.rect.right and y >= obj.rect.top and y < obj.rect.bottom) 1 else 0;
}

pub fn thunkDeleteObject(ho: usize) callconv(win64_cc) i32 {
    if (ho >= GDI_BASE) {
        g_gdi_lock.lock();
        defer g_gdi_lock.unlock();
        const obj = lookupGdiObjLocked(ho) orelse return 0;
        if (obj.bits) |b| free(b);
        obj.* = .{};
        return 1;
    }
    if ((ho >= 0x3100 and ho < 0x3200) or (ho >= 0x40000 and ho < GDI_BASE)) return 1; // Stock object
    if (dxgi_crt_thunks.thunkDeleteObject(ho) != 0) return 1;
    return gui_thunks.deleteBrushObject(ho);
}

pub fn thunkGetStockObject(i: i32) callconv(win64_cc) usize {
    return 0x40000 + @as(usize, @intCast(@max(i, 0)));
}

pub fn thunkSelectObject(hdc: usize, h: usize) callconv(win64_cc) usize {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const dc = lookupGdiObjLocked(hdc) orelse return 0x40000;
    const prev = if (dc.selected_obj != 0) dc.selected_obj else 0x40000;
    dc.selected_obj = h;
    return prev;
}

const WinBitmap = extern struct {
    bmType: i32,
    bmWidth: i32,
    bmHeight: i32,
    bmWidthBytes: i32,
    bmPlanes: u16,
    bmBitsPixel: u16,
    bmBits: ?*anyopaque,
};

pub fn thunkGetObjectW(h: usize, c: i32, pv: ?*anyopaque) callconv(win64_cc) i32 {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const obj = lookupGdiObjLocked(h) orelse return 0;
    if (obj.kind == .bitmap) {
        if (pv == null) return @sizeOf(WinBitmap);
        if (c < @sizeOf(WinBitmap)) return 0;
        const bm: *WinBitmap = @ptrCast(@alignCast(pv.?));
        const wb: i32 = @intCast(((@as(usize, @intCast(@max(obj.width, 1))) * obj.bpp + 31) / 32) * 4);
        bm.* = .{
            .bmType = 0,
            .bmWidth = obj.width,
            .bmHeight = obj.height,
            .bmWidthBytes = wb,
            .bmPlanes = 1,
            .bmBitsPixel = obj.bpp,
            .bmBits = obj.bits,
        };
        return @sizeOf(WinBitmap);
    }
    if (pv != null and c > 0) {
        const bytes: [*]u8 = @ptrCast(pv.?);
        @memset(bytes[0..@intCast(c)], 0);
    }
    return c;
}

pub fn thunkGetDIBits(
    _: usize,
    hbm: usize,
    _: u32,
    cLines: u32,
    lpvBits: ?*anyopaque,
    lpbmi: ?*BitmapInfoHeader,
    _: u32,
) callconv(win64_cc) i32 {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const obj = lookupGdiObjLocked(hbm) orelse return 0;
    if (obj.kind != .bitmap) return 0;
    if (lpbmi) |bmi| {
        if (lpvBits == null) {
            bmi.biWidth = obj.width;
            bmi.biHeight = obj.height;
            bmi.biPlanes = 1;
            bmi.biBitCount = obj.bpp;
            bmi.biCompression = 0;
            const stride = ((@as(usize, @intCast(@max(obj.width, 1))) * obj.bpp + 31) / 32) * 4;
            bmi.biSizeImage = @intCast(stride * @as(usize, @intCast(@max(obj.height, 1))));
            return 1;
        }
    }
    if (lpvBits != null and obj.bits != null) {
        const lines = @min(cLines, @as(u32, @intCast(@max(obj.height, 0))));
        const stride = ((@as(usize, @intCast(@max(obj.width, 1))) * obj.bpp + 31) / 32) * 4;
        const copy_bytes = stride * lines;
        const dst: [*]u8 = @ptrCast(lpvBits.?);
        const src: [*]const u8 = @ptrCast(obj.bits.?);
        @memcpy(dst[0..copy_bytes], src[0..copy_bytes]);
        return @intCast(lines);
    }
    return 0;
}

pub fn thunkExtTextOutW(_: usize, _: i32, _: i32, _: u32, _: ?*const Rect, _: ?[*]const u16, _: u32, _: ?[*]const i32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkGetTextExtentPoint32W(_: usize, lpString: ?[*]const u16, c: i32, psizl: ?*Size) callconv(win64_cc) i32 {
    const sz = psizl orelse return 0;
    _ = lpString;
    const count = @max(c, 0);
    sz.cx = count * 8;
    sz.cy = 16;
    return 1;
}

pub fn thunkPolygon(_: usize, _: ?[*]const Point, _: i32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetBkColor(hdc: usize, color: u32) callconv(win64_cc) u32 {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const dc = lookupGdiObjLocked(hdc) orelse return 0xFFFFFF;
    const prev = dc.bk_color;
    dc.bk_color = color;
    return prev;
}

pub fn thunkSetBkMode(hdc: usize, mode: i32) callconv(win64_cc) i32 {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const dc = lookupGdiObjLocked(hdc) orelse return 1;
    const prev = dc.bk_mode;
    dc.bk_mode = mode;
    return prev;
}

pub fn thunkSetTextColor(hdc: usize, color: u32) callconv(win64_cc) u32 {
    g_gdi_lock.lock();
    defer g_gdi_lock.unlock();
    const dc = lookupGdiObjLocked(hdc) orelse return 0;
    const prev = dc.text_color;
    dc.text_color = color;
    return prev;
}

// ============================================================================
// Section 5e: HID, IMM32, SetupAPI, CfgMgr32
// ============================================================================

pub fn thunkHidD_GetFeature(_: usize, _: ?*anyopaque, _: u32) callconv(win64_cc) u8 {
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}

pub fn thunkHidD_SetFeature(_: usize, _: ?*anyopaque, _: u32) callconv(win64_cc) u8 {
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}

var g_imm_ctx_id = std.atomic.Value(usize).init(0x60000);

pub fn thunkImmCreateContext() callconv(win64_cc) usize {
    return g_imm_ctx_id.fetchAdd(1, .monotonic);
}
pub fn thunkImmDestroyContext(_: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkImmGetDescriptionW(_: usize, lpszDescription: ?[*]u16, uBufLen: u32) callconv(win64_cc) u32 {
    if (lpszDescription != null and uBufLen > 0) lpszDescription.?[0] = 0;
    return 0;
}
pub fn thunkImmGetIMEFileNameW(_: usize, lpszFileName: ?[*]u16, uBufLen: u32) callconv(win64_cc) u32 {
    if (lpszFileName != null and uBufLen > 0) lpszFileName.?[0] = 0;
    return 0;
}
pub fn thunkImmGetProperty(_: usize, _: u32) callconv(win64_cc) u32 {
    return 0;
}
pub fn thunkImmSetCandidateWindow(_: usize, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkImmSetCompositionWindow(_: usize, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}

// cfgmgr32.dll & setupapi.dll

pub fn thunkCM_Get_Device_IDW(_: u32, buffer: ?[*]u16, buffer_len: u32, _: u32) callconv(win64_cc) u32 {
    if (buffer != null and buffer_len > 0) buffer.?[0] = 0;
    return 5; // CR_INVALID_DEVNODE
}

pub fn thunkCM_Get_Device_ID_ListW(_: ?[*:0]const u16, buffer: ?[*]u16, buffer_len: u32, _: u32) callconv(win64_cc) u32 {
    if (buffer != null and buffer_len >= 2) {
        buffer.?[0] = 0;
        buffer.?[1] = 0;
    }
    return 0; // CR_SUCCESS (empty double-NUL list)
}

pub fn thunkCM_Get_Device_ID_List_SizeW(pulLen: ?*u32, _: ?[*:0]const u16, _: u32) callconv(win64_cc) u32 {
    if (pulLen) |p| p.* = 2;
    return 0; // CR_SUCCESS
}

pub fn thunkCM_Locate_DevNodeW(pdnDevInst: ?*u32, _: ?[*:0]const u16, _: u32) callconv(win64_cc) u32 {
    if (pdnDevInst) |p| p.* = 0;
    return 13; // CR_NO_SUCH_DEVNODE
}

pub fn thunkCM_Get_DevNode_PropertyW(_: u32, _: ?*const anyopaque, _: ?*u32, _: ?[*]u8, pulLength: ?*u32, _: u32) callconv(win64_cc) u32 {
    if (pulLength) |p| p.* = 0;
    return 37; // CR_NO_SUCH_VALUE
}

pub fn thunkCM_MapCrToWin32Err(cr: u32, default_err: u32) callconv(win64_cc) u32 {
    return switch (cr) {
        0 => ERROR_SUCCESS,
        2 => ERROR_NOT_ENOUGH_MEMORY,
        3 => ERROR_INVALID_PARAMETER,
        5, 13, 37 => ERROR_NOT_FOUND,
        26 => ERROR_INSUFFICIENT_BUFFER,
        else => default_err,
    };
}

pub fn thunkSetupDiGetClassDevsExW(_: ?*const Guid, _: ?[*:0]const u16, _: usize, _: u32, _: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win64_cc) usize {
    return 0x70001; // Empty device info set handle
}

pub fn thunkSetupDiGetClassDevsW(_: ?*const Guid, _: ?[*:0]const u16, _: usize, _: u32) callconv(win64_cc) usize {
    return 0x70001;
}

pub fn thunkSetupDiGetDevicePropertyW(_: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*u32, _: ?[*]u8, _: u32, required_size: ?*u32, _: u32) callconv(win64_cc) i32 {
    if (required_size) |rs| rs.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return 0;
}

pub fn thunkSetupDiGetDeviceRegistryPropertyW(_: usize, _: ?*const anyopaque, _: u32, _: ?*u32, _: ?[*]u8, _: u32, required_size: ?*u32) callconv(win64_cc) i32 {
    if (required_size) |rs| rs.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_FOUND);
    return 0;
}

pub fn thunkSetupDiOpenDevRegKey(_: usize, _: ?*const anyopaque, _: u32, _: u32, _: u32, _: u32) callconv(win64_cc) usize {
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return INVALID_HANDLE_VALUE;
}

pub fn thunkSetupGetInfDriverStoreLocationW(_: ?[*:0]const u16, _: ?*const anyopaque, _: ?[*:0]const u16, _: ?[*]u16, _: u32, required_size: ?*u32) callconv(win64_cc) i32 {
    if (required_size) |rs| rs.* = 0;
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

// ============================================================================
// Section 5f: OLE32, OLEAUT32 (#10 VariantCopy), Shell32, Shlwapi
// ============================================================================

fn parseHexDigitW(c: u16) ?u8 {
    if (c >= '0' and c <= '9') return @intCast(c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(c - 'a' + 10);
    if (c >= 'A' and c <= 'F') return @intCast(c - 'A' + 10);
    return null;
}

fn parseHexU32W(s: [*]const u16, n: usize) ?u32 {
    var acc: u32 = 0;
    for (0..n) |i| {
        const d = parseHexDigitW(s[i]) orelse return null;
        acc = (acc << 4) | d;
    }
    return acc;
}

fn parseGuidStringW(s_in: [*:0]const u16, out: *Guid) bool {
    const len = utf16Len(s_in);
    var s: [*]const u16 = s_in;
    var rem = len;
    if (rem == 38 and s[0] == '{' and s[37] == '}') {
        s += 1;
        rem = 36;
    }
    if (rem != 36) return false;
    if (s[8] != '-' or s[13] != '-' or s[18] != '-' or s[23] != '-') return false;

    out.data1 = parseHexU32W(s + 0, 8) orelse return false;
    out.data2 = @intCast(parseHexU32W(s + 9, 4) orelse return false);
    out.data3 = @intCast(parseHexU32W(s + 14, 4) orelse return false);
    out.data4[0] = @intCast(parseHexU32W(s + 19, 2) orelse return false);
    out.data4[1] = @intCast(parseHexU32W(s + 21, 2) orelse return false);
    for (0..6) |i| {
        out.data4[2 + i] = @intCast(parseHexU32W(s + 24 + i * 2, 2) orelse return false);
    }
    return true;
}

pub fn thunkCLSIDFromString(lpsz: ?[*:0]const u16, pclsid: ?*Guid) callconv(win64_cc) i32 {
    const out = pclsid orelse return E_INVALIDARG;
    const s = lpsz orelse {
        out.* = std.mem.zeroes(Guid);
        return S_OK;
    };
    if (!parseGuidStringW(s, out)) return CO_E_CLASSSTRING;
    return S_OK;
}

pub fn thunkIIDFromString(lpsz: ?[*:0]const u16, lpiid: ?*Guid) callconv(win64_cc) i32 {
    return thunkCLSIDFromString(lpsz, lpiid);
}

pub fn thunkOleInitialize(_: ?*anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}
pub fn thunkOleUninitialize() callconv(win64_cc) void {}
pub fn thunkRegisterDragDrop(_: usize, _: ?*anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}
pub fn thunkRevokeDragDrop(_: usize) callconv(win64_cc) i32 {
    return S_OK;
}

const StgMedium = extern struct {
    tymed: u32,
    _pad: u32,
    handle_or_ptr: usize,
    pUnkForRelease: ?*anyopaque,
};

pub fn thunkReleaseStgMedium(pmedium: ?*StgMedium) callconv(win64_cc) void {
    const m = pmedium orelse return;
    m.tymed = 0;
    m.handle_or_ptr = 0;
    m.pUnkForRelease = null;
}

const Variant = extern struct {
    vt: u16,
    wReserved1: u16,
    wReserved2: u16,
    wReserved3: u16,
    data0: u64,
    data1: u64,
};

pub fn thunkVariantCopy(pvargDest: ?*Variant, pvargSrc: ?*const Variant) callconv(win64_cc) i32 {
    const dst = pvargDest orelse return E_INVALIDARG;
    const src = pvargSrc orelse return E_INVALIDARG;
    if (dst == src) return S_OK;
    dst.* = src.*;
    // VT_BSTR (8): duplicate length-prefixed BSTR buffer so caller VariantClear won't double-free.
    if (src.vt == 8 and src.data0 != 0) {
        const bstr_ptr: [*]const u8 = @ptrFromInt(src.data0);
        const len_ptr: *const u32 = @ptrCast(@alignCast(bstr_ptr - 4));
        const byte_len = len_ptr.*;
        if (malloc(4 + byte_len + 2)) |raw| {
            const out_bytes: [*]u8 = @ptrCast(raw);
            const out_len: *u32 = @ptrCast(@alignCast(out_bytes));
            out_len.* = byte_len;
            @memcpy(out_bytes[4 .. 4 + byte_len], bstr_ptr[0..byte_len]);
            out_bytes[4 + byte_len] = 0;
            out_bytes[4 + byte_len + 1] = 0;
            dst.data0 = @intFromPtr(out_bytes + 4);
        }
    }
    return S_OK;
}

// shell32.dll & shlwapi.dll

const ShellExecuteInfoW = extern struct {
    cbSize: u32,
    fMask: u32,
    hwnd: usize,
    lpVerb: ?[*:0]const u16,
    lpFile: ?[*:0]const u16,
    lpParameters: ?[*:0]const u16,
    lpDirectory: ?[*:0]const u16,
    nShow: i32,
    _pad0: u32,
    hInstApp: usize,
    lpIDList: ?*anyopaque,
    lpClass: ?[*:0]const u16,
    hkeyClass: usize,
    dwHotKey: u32,
    _pad1: u32,
    hIconOrMonitor: usize,
    hProcess: usize,
};

comptime {
    if (@sizeOf(ShellExecuteInfoW) != 112) @compileError("Win64 SHELLEXECUTEINFOW must be 112 bytes");
}

pub fn thunkShellExecuteExW(p_sei: ?*anyopaque) callconv(win64_cc) i32 {
    const raw = p_sei orelse return 0;
    const sei: *ShellExecuteInfoW = @ptrCast(@alignCast(raw));
    sei.hProcess = 0;
    sei.hInstApp = 42; // > 32 indicates success
    const file_w = sei.lpFile orelse return 1;
    const allocator = std.heap.c_allocator;
    const file_u = path_mod.utf16ZToUtf8Alloc(allocator, file_w) catch return 0;
    defer allocator.free(file_u);
    if (file_u.len == 0) return 1;
    // Ignore URL launches (http://, https://, steam://, mailto:) gracefully.
    if (std.mem.indexOf(u8, file_u, "://") != null or std.ascii.startsWithIgnoreCase(file_u, "mailto:")) {
        return 1;
    }
    const params_u: ?[]u8 = if (sei.lpParameters) |pw| (path_mod.utf16ZToUtf8Alloc(allocator, pw) catch null) else null;
    defer if (params_u) |p| allocator.free(p);
    const dir_u: ?[]u8 = if (sei.lpDirectory) |dw| (path_mod.utf16ZToUtf8Alloc(allocator, dw) catch null) else null;
    defer if (dir_u) |d| allocator.free(d);

    var pi: proc_thunks.ProcessInformation = .{ .hProcess = 0, .hThread = 0, .dwProcessId = 0, .dwThreadId = 0 };
    const rc = proc_thunks.spawnShellProcess(file_u, params_u, dir_u, &pi);
    if (rc != 0) {
        sei.hProcess = pi.hProcess;
        sei.hInstApp = 42;
        return 1;
    }
    sei.hInstApp = 2; // SE_ERR_FNF
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn thunkPathCombineW(
    pszDest: ?[*]u16,
    pszDir: ?[*:0]const u16,
    pszFile: ?[*:0]const u16,
) callconv(win64_cc) ?[*]u16 {
    const dst = pszDest orelse return null;
    const d_len = if (pszDir) |d| utf16Len(d) else 0;
    const f_len = if (pszFile) |f| utf16Len(f) else 0;
    if (d_len == 0 and f_len == 0) {
        dst[0] = 0;
        return dst;
    }
    // If pszFile is absolute (e.g. X:\... or \\...), return pszFile directly.
    if (pszFile) |f| {
        if ((f_len >= 2 and f[1] == ':') or (f_len >= 2 and f[0] == '\\' and f[1] == '\\')) {
            const n = @min(f_len, 259);
            @memcpy(dst[0..n], f[0..n]);
            dst[n] = 0;
            return dst;
        }
    }
    var pos: usize = 0;
    if (pszDir) |d| {
        var copy_d = @min(d_len, 259);
        while (copy_d > 0 and (d[copy_d - 1] == '\\' or d[copy_d - 1] == '/')) : (copy_d -= 1) {}
        @memcpy(dst[0..copy_d], d[0..copy_d]);
        pos = copy_d;
    }
    if (pszFile) |f| {
        var f_start: usize = 0;
        while (f_start < f_len and (f[f_start] == '\\' or f[f_start] == '/')) : (f_start += 1) {}
        if (pos > 0 and pos < 259) {
            dst[pos] = '\\';
            pos += 1;
        }
        const rem = f_len - f_start;
        const take = @min(rem, 259 - pos);
        @memcpy(dst[pos .. pos + take], f[f_start .. f_start + take]);
        pos += take;
    }
    dst[pos] = 0;
    return dst;
}

pub fn thunkPathRemoveFileSpecW(pszPath: ?[*:0]u16) callconv(win64_cc) i32 {
    const p = pszPath orelse return 0;
    const len = utf16Len(p);
    if (len == 0) return 0;
    var i: usize = len;
    while (i > 0 and (p[i - 1] == '\\' or p[i - 1] == '/')) : (i -= 1) {}
    while (i > 0 and p[i - 1] != '\\' and p[i - 1] != '/') : (i -= 1) {}
    if (i == len) return 0;
    if (i == 0) {
        p[0] = 0;
        return 1;
    }
    // Preserve root slash in "C:\"
    if (i == 3 and p[1] == ':') {
        p[3] = 0;
    } else {
        p[i - 1] = 0;
    }
    return 1;
}

// ============================================================================
// Section 5g: Mswsock, Normaliz, Secur32, UxTheme, WinHTTP, WinINet, WinTrust, VCRuntime140
// ============================================================================

pub fn thunkAcceptEx(_: usize, _: usize, _: ?*anyopaque, _: u32, _: u32, _: u32, lpdwBytesReceived: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (lpdwBytesReceived) |b| b.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}

pub fn thunkGetAcceptExSockaddrs(
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: u32,
    local_addr: ?*?*anyopaque,
    local_len: ?*i32,
    remote_addr: ?*?*anyopaque,
    remote_len: ?*i32,
) callconv(win64_cc) void {
    if (local_addr) |p| p.* = null;
    if (local_len) |p| p.* = 0;
    if (remote_addr) |p| p.* = null;
    if (remote_len) |p| p.* = 0;
}

pub fn thunkIdnToAscii(
    _: u32,
    lpUnicodeCharStr: ?[*]const u16,
    cchUnicodeChar: i32,
    lpASCIICharStr: ?[*]u16,
    cchASCIIChar: i32,
) callconv(win64_cc) i32 {
    const src = lpUnicodeCharStr orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const len: usize = if (cchUnicodeChar < 0) utf16Len(@ptrCast(src)) + 1 else @intCast(cchUnicodeChar);
    if (lpASCIICharStr == null or cchASCIIChar == 0) return @intCast(len);
    if (@as(usize, @intCast(cchASCIIChar)) < len) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    const dst = lpASCIICharStr.?;
    for (0..len) |i| {
        dst[i] = if (src[i] < 128) src[i] else '_';
    }
    return @intCast(len);
}

pub fn thunkAcquireCredentialsHandleA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return SEC_E_UNSUPPORTED_FUNCTION;
}
pub fn thunkCompleteAuthToken(_: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return SEC_E_UNSUPPORTED_FUNCTION;
}
pub fn thunkDeleteSecurityContext(_: ?*anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}
pub fn thunkFreeCredentialsHandle(_: ?*anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}
pub fn thunkInitializeSecurityContextA(_: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u8, _: u32, _: u32, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return SEC_E_UNSUPPORTED_FUNCTION;
}

pub fn thunkSetWindowTheme(_: usize, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win64_cc) i32 {
    return S_OK;
}

const WinHttpProxyInfo = extern struct {
    dwAccessType: u32,
    _pad: u32 = 0,
    lpszProxy: ?[*:0]u16,
    lpszProxyBypass: ?[*:0]u16,
};

pub fn thunkWinHttpGetDefaultProxyConfiguration(pProxyInfo: ?*WinHttpProxyInfo) callconv(win64_cc) i32 {
    const info = pProxyInfo orelse return 0;
    info.* = .{
        .dwAccessType = 1, // WINHTTP_ACCESS_TYPE_NO_PROXY
        .lpszProxy = null,
        .lpszProxyBypass = null,
    };
    return 1;
}

pub fn thunkInternetGetConnectedState(lpdwFlags: ?*u32, _: u32) callconv(win64_cc) i32 {
    if (lpdwFlags) |f| f.* = 0x02; // INTERNET_CONNECTION_LAN
    return 1;
}

pub fn thunkWinVerifyTrust(_: usize, _: ?*const Guid, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0; // ERROR_SUCCESS
}

// vcruntime140.dll

threadlocal var tls_current_exception: ?*anyopaque = null;
threadlocal var tls_current_exception_context: ?*anyopaque = null;

const MsvcTypeInfoData = extern struct {
    undecorated_name: ?[*:0]const u8,
    decorated_name: [1]u8,
};

const MsvcTypeDescriptor = extern struct {
    pVFTable: usize,
    spare: ?*anyopaque,
    name: [1]u8,
};

const RttiPmd = extern struct {
    mdisp: i32,
    pdisp: i32,
    vdisp: i32,
};

const RttiCompleteObjectLocator64 = extern struct {
    signature: u32,
    offset: u32,
    cd_offset: u32,
    type_descriptor_rva: u32,
    class_hierarchy_rva: u32,
    self_rva: u32,
};

const RttiClassHierarchyDescriptor = extern struct {
    signature: u32,
    attributes: u32,
    num_base_classes: u32,
    base_class_array_rva: u32,
};

const RttiBaseClassDescriptor = extern struct {
    type_descriptor_rva: u32,
    num_contained_bases: u32,
    where: RttiPmd,
    attributes: u32,
    class_hierarchy_rva: u32,
};

var g_dummy_type_info_vtbl: [4]usize = @splat(0);
const DummyTypeInfo = extern struct {
    vtbl: *const [4]usize = &g_dummy_type_info_vtbl,
    undecorated_name: ?[*:0]const u8 = null,
    decorated_name: [16]u8 = .{ '.', '?', 'A', 'V', 'v', 'o', 'd', 'k', 'a', '@', '@', 0, 0, 0, 0, 0 },
};
var g_dummy_type_info = DummyTypeInfo{};

fn rttiTypeDescEqual(a: *const MsvcTypeDescriptor, b: *const MsvcTypeDescriptor) bool {
    if (a == b) return true;
    const sa: [*:0]const u8 = @ptrCast(&a.name);
    const sb: [*:0]const u8 = @ptrCast(&b.name);
    var i: usize = 0;
    while (i < 1024) : (i += 1) {
        if (sa[i] != sb[i]) return false;
        if (sa[i] == 0) return true;
    }
    return false;
}

fn rttiPmdAdjust(complete_addr: usize, pmd: RttiPmd) ?usize {
    var base: isize = @intCast(complete_addr);
    if (pmd.pdisp >= 0) {
        const vbptr_addr: usize = @intCast(base + @as(isize, pmd.pdisp));
        if (vbptr_addr < 0x10000) return null;
        const vbtable_addr = @as(*const usize, @ptrFromInt(vbptr_addr)).*;
        if (vbtable_addr < 0x10000) return null;
        const vdisp_addr: usize = @intCast(@as(isize, @intCast(vbtable_addr)) + @as(isize, pmd.vdisp));
        if (vdisp_addr < 0x10000) return null;
        const vbase_off = @as(*const i32, @ptrFromInt(vdisp_addr)).*;
        base += @as(isize, pmd.pdisp) + @as(isize, vbase_off);
    }
    base += @as(isize, pmd.mdisp);
    if (base <= 0) return null;
    return @intCast(base);
}

fn rttiReadLocator64(inptr: *anyopaque) ?struct {
    col: *const RttiCompleteObjectLocator64,
    img_base: usize,
    complete_addr: usize,
} {
    const obj_addr = @intFromPtr(inptr);
    if (obj_addr < 0x10000) return null;
    const vtable_addr = @as(*const usize, @ptrFromInt(obj_addr)).*;
    if (vtable_addr < 0x10000 + @sizeOf(usize)) return null;
    const col_addr = @as(*const usize, @ptrFromInt(vtable_addr - @sizeOf(usize))).*;
    if (col_addr < 0x10000) return null;
    const col: *const RttiCompleteObjectLocator64 = @ptrFromInt(col_addr);
    if (col.signature != 1) return null;
    if (col_addr < @as(usize, col.self_rva)) return null;
    const img_base = col_addr - @as(usize, col.self_rva);
    if (obj_addr < @as(usize, col.offset)) return null;
    var complete_addr = obj_addr - @as(usize, col.offset);
    if (col.cd_offset != 0 and obj_addr >= @as(usize, col.cd_offset)) {
        const cd_val = @as(*const i32, @ptrFromInt(obj_addr - @as(usize, col.cd_offset))).*;
        const adj = @as(isize, @intCast(complete_addr)) - @as(isize, cd_val);
        if (adj <= 0) return null;
        complete_addr = @intCast(adj);
    }
    return .{ .col = col, .img_base = img_base, .complete_addr = complete_addr };
}

pub fn thunkCxxFrameHandler3(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 1; // ExceptionContinueSearch
}

pub fn thunkRTDynamicCast(
    inptr_opt: ?*anyopaque,
    vfdelta: i32,
    src_type_opt: ?*anyopaque,
    target_type_opt: ?*anyopaque,
    _: i32,
) callconv(win64_cc) ?*anyopaque {
    const inptr = inptr_opt orelse return null;
    const target_raw = target_type_opt orelse return null;
    const dst_td: *const MsvcTypeDescriptor = @ptrCast(@alignCast(target_raw));

    if (src_type_opt) |src_raw| {
        const src_td: *const MsvcTypeDescriptor = @ptrCast(@alignCast(src_raw));
        if (rttiTypeDescEqual(src_td, dst_td)) {
            const adj = @as(isize, @intCast(@intFromPtr(inptr))) - @as(isize, vfdelta);
            return if (adj > 0) @ptrFromInt(@as(usize, @intCast(adj))) else null;
        }
    }

    const loc = rttiReadLocator64(inptr) orelse return null;
    const col = loc.col;
    const img_base = loc.img_base;

    if (col.type_descriptor_rva != 0) {
        const dyn_td: *const MsvcTypeDescriptor = @ptrFromInt(img_base + @as(usize, col.type_descriptor_rva));
        if (rttiTypeDescEqual(dyn_td, dst_td)) {
            return @ptrFromInt(loc.complete_addr);
        }
    }

    if (col.class_hierarchy_rva == 0) return null;
    const chd: *const RttiClassHierarchyDescriptor = @ptrFromInt(img_base + @as(usize, col.class_hierarchy_rva));
    if (chd.base_class_array_rva == 0 or chd.num_base_classes == 0) return null;

    const bca: [*]const u32 = @ptrFromInt(img_base + @as(usize, chd.base_class_array_rva));
    const count = @min(chd.num_base_classes, 512);
    const src_addr = @intFromPtr(inptr);
    const src_offset: isize = @as(isize, @intCast(src_addr)) - @as(isize, @intCast(loc.complete_addr)) - @as(isize, vfdelta);

    // Walk MSVC BaseClassArray: prefer a direct public base matching target_type.
    // When multiple-inheritance contains sub-hierarchies, verify accessibility (bit 0 = NOTVISIBLE,
    // bit 1 = AMBIGUOUS, bit 3 = PRIVORPROTINCOMPOBJ) and select matching subobject via PMD.
    var fallback_match: ?usize = null;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const bcd_rva = bca[i];
        if (bcd_rva == 0) continue;
        const bcd: *const RttiBaseClassDescriptor = @ptrFromInt(img_base + @as(usize, bcd_rva));
        if (bcd.type_descriptor_rva == 0) continue;
        const base_td: *const MsvcTypeDescriptor = @ptrFromInt(img_base + @as(usize, bcd.type_descriptor_rva));
        if (!rttiTypeDescEqual(base_td, dst_td)) continue;
        if ((bcd.attributes & 0x0B) != 0) continue; // skip private/protected/ambiguous
        const target_addr = rttiPmdAdjust(loc.complete_addr, bcd.where) orelse continue;
        // If src subobject lies inside this base's contained subtree, return immediately (direct downcast/upcast).
        if (src_type_opt) |src_raw| {
            const src_td: *const MsvcTypeDescriptor = @ptrCast(@alignCast(src_raw));
            const end_idx = @min(i + 1 + bcd.num_contained_bases, count);
            var j: u32 = i;
            while (j < end_idx) : (j += 1) {
                const sub_rva = bca[j];
                if (sub_rva == 0) continue;
                const sub_bcd: *const RttiBaseClassDescriptor = @ptrFromInt(img_base + @as(usize, sub_rva));
                if (sub_bcd.type_descriptor_rva == 0) continue;
                const sub_td: *const MsvcTypeDescriptor = @ptrFromInt(img_base + @as(usize, sub_bcd.type_descriptor_rva));
                if (!rttiTypeDescEqual(sub_td, src_td)) continue;
                const sub_addr = rttiPmdAdjust(loc.complete_addr, sub_bcd.where) orelse continue;
                if (@as(isize, @intCast(sub_addr)) - @as(isize, @intCast(loc.complete_addr)) == src_offset) {
                    return @ptrFromInt(target_addr);
                }
            }
        }
        if (fallback_match == null) fallback_match = target_addr;
    }
    if (fallback_match) |addr| return @ptrFromInt(addr);
    return null;
}

pub fn thunkRTtypeid(inptr_opt: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    if (inptr_opt) |inptr| {
        if (rttiReadLocator64(inptr)) |loc| {
            if (loc.col.type_descriptor_rva != 0) {
                return @ptrFromInt(loc.img_base + @as(usize, loc.col.type_descriptor_rva));
            }
        }
    }
    return &g_dummy_type_info;
}

pub fn thunkCurrentException() callconv(win64_cc) *?*anyopaque {
    return &tls_current_exception;
}

pub fn thunkCurrentExceptionContext() callconv(win64_cc) *?*anyopaque {
    return &tls_current_exception_context;
}

pub fn thunkIntrinsicSetjmp(buf: ?[*]u64, frame: ?*anyopaque) callconv(win64_cc) i32 {
    if (buf) |b| {
        @memset(b[0..32], 0);
        b[0] = @intFromPtr(frame);
    }
    return 0;
}

pub fn thunkStdTypeInfoCompare(lhs: ?*const MsvcTypeInfoData, rhs: ?*const MsvcTypeInfoData) callconv(win64_cc) i32 {
    if (lhs == rhs) return 0;
    const a = lhs orelse return -1;
    const b = rhs orelse return 1;
    const sa: [*:0]const u8 = @ptrCast(&a.decorated_name);
    const sb: [*:0]const u8 = @ptrCast(&b.decorated_name);
    var i: usize = 0;
    while (true) : (i += 1) {
        if (sa[i] != sb[i]) return @as(i32, sa[i]) - @as(i32, sb[i]);
        if (sa[i] == 0) return 0;
    }
}

// ============================================================================
// Public Resolvers (Named & Ordinal)
// ============================================================================

const ResolveEntry = struct {
    name: []const u8,
    addr: usize,
};

fn buildTable() [428]ResolveEntry {
    return .{
        // Win32 Fibers (10)
        .{ .name = "ConvertThreadToFiber", .addr = @intFromPtr(&thunkConvertThreadToFiber) },
        .{ .name = "ConvertThreadToFiberEx", .addr = @intFromPtr(&thunkConvertThreadToFiberEx) },
        .{ .name = "ConvertFiberToThread", .addr = @intFromPtr(&thunkConvertFiberToThread) },
        .{ .name = "CreateFiber", .addr = @intFromPtr(&thunkCreateFiber) },
        .{ .name = "CreateFiberEx", .addr = @intFromPtr(&thunkCreateFiberEx) },
        .{ .name = "DeleteFiber", .addr = @intFromPtr(&thunkDeleteFiber) },
        .{ .name = "SwitchToFiber", .addr = @intFromPtr(&thunkSwitchToFiber) },
        .{ .name = "GetCurrentFiber", .addr = @intFromPtr(&thunkGetCurrentFiber) },
        .{ .name = "GetFiberData", .addr = @intFromPtr(&thunkGetFiberData) },
        .{ .name = "IsThreadAFiber", .addr = @intFromPtr(&thunkIsThreadAFiber) },

        // Win32 Threadpool (21)
        .{ .name = "CreateThreadpoolWork", .addr = @intFromPtr(&thunkCreateThreadpoolWork) },
        .{ .name = "SubmitThreadpoolWork", .addr = @intFromPtr(&thunkSubmitThreadpoolWork) },
        .{ .name = "WaitForThreadpoolWorkCallbacks", .addr = @intFromPtr(&thunkWaitForThreadpoolWorkCallbacks) },
        .{ .name = "CloseThreadpoolWork", .addr = @intFromPtr(&thunkCloseThreadpoolWork) },
        .{ .name = "CreateThreadpoolTimer", .addr = @intFromPtr(&thunkCreateThreadpoolTimer) },
        .{ .name = "SetThreadpoolTimer", .addr = @intFromPtr(&thunkSetThreadpoolTimer) },
        .{ .name = "IsThreadpoolTimerSet", .addr = @intFromPtr(&thunkIsThreadpoolTimerSet) },
        .{ .name = "WaitForThreadpoolTimerCallbacks", .addr = @intFromPtr(&thunkWaitForThreadpoolTimerCallbacks) },
        .{ .name = "CloseThreadpoolTimer", .addr = @intFromPtr(&thunkCloseThreadpoolTimer) },
        .{ .name = "CreateThreadpoolWait", .addr = @intFromPtr(&thunkCreateThreadpoolWait) },
        .{ .name = "SetThreadpoolWait", .addr = @intFromPtr(&thunkSetThreadpoolWait) },
        .{ .name = "WaitForThreadpoolWaitCallbacks", .addr = @intFromPtr(&thunkWaitForThreadpoolWaitCallbacks) },
        .{ .name = "CloseThreadpoolWait", .addr = @intFromPtr(&thunkCloseThreadpoolWait) },
        .{ .name = "TrySubmitThreadpoolCallback", .addr = @intFromPtr(&thunkTrySubmitThreadpoolCallback) },
        .{ .name = "CreateThreadpool", .addr = @intFromPtr(&thunkCreateThreadpool) },
        .{ .name = "CloseThreadpool", .addr = @intFromPtr(&thunkCloseThreadpool) },
        .{ .name = "CreateThreadpoolCleanupGroup", .addr = @intFromPtr(&thunkCreateThreadpoolCleanupGroup) },
        .{ .name = "CloseThreadpoolCleanupGroup", .addr = @intFromPtr(&thunkCloseThreadpoolCleanupGroup) },
        .{ .name = "CloseThreadpoolCleanupGroupMembers", .addr = @intFromPtr(&thunkCloseThreadpoolCleanupGroupMembers) },
        .{ .name = "SetThreadpoolThreadMaximum", .addr = @intFromPtr(&thunkSetThreadpoolThreadMaximum) },
        .{ .name = "SetThreadpoolThreadMinimum", .addr = @intFromPtr(&thunkSetThreadpoolThreadMinimum) },

        // UCRT Math (81)
        .{ .name = "acos", .addr = @intFromPtr(&thunkAcos) },
        .{ .name = "acosf", .addr = @intFromPtr(&thunkAcosf) },
        .{ .name = "asin", .addr = @intFromPtr(&thunkAsin) },
        .{ .name = "asinf", .addr = @intFromPtr(&thunkAsinf) },
        .{ .name = "atan", .addr = @intFromPtr(&thunkAtan) },
        .{ .name = "atanf", .addr = @intFromPtr(&thunkAtanf) },
        .{ .name = "atan2", .addr = @intFromPtr(&thunkAtan2) },
        .{ .name = "atan2f", .addr = @intFromPtr(&thunkAtan2f) },
        .{ .name = "cos", .addr = @intFromPtr(&thunkCos) },
        .{ .name = "cosf", .addr = @intFromPtr(&thunkCosf) },
        .{ .name = "cosh", .addr = @intFromPtr(&thunkCosh) },
        .{ .name = "coshf", .addr = @intFromPtr(&thunkCoshf) },
        .{ .name = "sin", .addr = @intFromPtr(&thunkSin) },
        .{ .name = "sinf", .addr = @intFromPtr(&thunkSinf) },
        .{ .name = "sinh", .addr = @intFromPtr(&thunkSinh) },
        .{ .name = "sinhf", .addr = @intFromPtr(&thunkSinhf) },
        .{ .name = "tan", .addr = @intFromPtr(&thunkTan) },
        .{ .name = "tanf", .addr = @intFromPtr(&thunkTanf) },
        .{ .name = "tanh", .addr = @intFromPtr(&thunkTanh) },
        .{ .name = "tanhf", .addr = @intFromPtr(&thunkTanhf) },
        .{ .name = "exp", .addr = @intFromPtr(&thunkExp) },
        .{ .name = "expf", .addr = @intFromPtr(&thunkExpf) },
        .{ .name = "exp2", .addr = @intFromPtr(&thunkExp2) },
        .{ .name = "exp2f", .addr = @intFromPtr(&thunkExp2f) },
        .{ .name = "log", .addr = @intFromPtr(&thunkLog) },
        .{ .name = "logf", .addr = @intFromPtr(&thunkLogf) },
        .{ .name = "log10", .addr = @intFromPtr(&thunkLog10) },
        .{ .name = "log10f", .addr = @intFromPtr(&thunkLog10f) },
        .{ .name = "log2", .addr = @intFromPtr(&thunkLog2) },
        .{ .name = "log2f", .addr = @intFromPtr(&thunkLog2f) },
        .{ .name = "pow", .addr = @intFromPtr(&thunkPow) },
        .{ .name = "powf", .addr = @intFromPtr(&thunkPowf) },
        .{ .name = "sqrt", .addr = @intFromPtr(&thunkSqrt) },
        .{ .name = "sqrtf", .addr = @intFromPtr(&thunkSqrtf) },
        .{ .name = "cbrt", .addr = @intFromPtr(&thunkCbrt) },
        .{ .name = "cbrtf", .addr = @intFromPtr(&thunkCbrtf) },
        .{ .name = "ceil", .addr = @intFromPtr(&thunkCeil) },
        .{ .name = "ceilf", .addr = @intFromPtr(&thunkCeilf) },
        .{ .name = "floor", .addr = @intFromPtr(&thunkFloor) },
        .{ .name = "floorf", .addr = @intFromPtr(&thunkFloorf) },
        .{ .name = "trunc", .addr = @intFromPtr(&thunkTrunc) },
        .{ .name = "truncf", .addr = @intFromPtr(&thunkTruncf) },
        .{ .name = "round", .addr = @intFromPtr(&thunkRound) },
        .{ .name = "roundf", .addr = @intFromPtr(&thunkRoundf) },
        .{ .name = "fmod", .addr = @intFromPtr(&thunkFmod) },
        .{ .name = "fmodf", .addr = @intFromPtr(&thunkFmodf) },
        .{ .name = "modf", .addr = @intFromPtr(&thunkModf) },
        .{ .name = "modff", .addr = @intFromPtr(&thunkModff) },
        .{ .name = "frexp", .addr = @intFromPtr(&thunkFrexp) },
        .{ .name = "ldexp", .addr = @intFromPtr(&thunkLdexp) },
        .{ .name = "hypot", .addr = @intFromPtr(&thunkHypot) },
        .{ .name = "hypotf", .addr = @intFromPtr(&thunkHypotf) },
        .{ .name = "fabs", .addr = @intFromPtr(&thunkFabs) },
        .{ .name = "fabsf", .addr = @intFromPtr(&thunkFabsf) },
        .{ .name = "copysign", .addr = @intFromPtr(&thunkCopysign) },
        .{ .name = "copysignf", .addr = @intFromPtr(&thunkCopysignf) },
        .{ .name = "fma", .addr = @intFromPtr(&thunkFma) },
        .{ .name = "fmaf", .addr = @intFromPtr(&thunkFmaf) },
        .{ .name = "remainder", .addr = @intFromPtr(&thunkRemainder) },
        .{ .name = "remainderf", .addr = @intFromPtr(&thunkRemainderf) },
        .{ .name = "nextafter", .addr = @intFromPtr(&thunkNextafter) },
        .{ .name = "nextafterf", .addr = @intFromPtr(&thunkNextafterf) },
        .{ .name = "_isnan", .addr = @intFromPtr(&thunkIsnan) },
        .{ .name = "_finite", .addr = @intFromPtr(&thunkFinite) },
        .{ .name = "_dsign", .addr = @intFromPtr(&thunkDsign) },
        .{ .name = "_dtest", .addr = @intFromPtr(&thunkDtest) },
        .{ .name = "_fdclass", .addr = @intFromPtr(&thunkFdclass) },
        .{ .name = "_dclass", .addr = @intFromPtr(&thunkDclass) },
        .{ .name = "_chgsign", .addr = @intFromPtr(&thunkChgsign) },
        .{ .name = "_chgsignf", .addr = @intFromPtr(&thunkChgsignf) },
        .{ .name = "_scalb", .addr = @intFromPtr(&thunkScalb) },
        .{ .name = "nearbyint", .addr = @intFromPtr(&thunkNearbyint) },
        .{ .name = "nearbyintf", .addr = @intFromPtr(&thunkNearbyintf) },
        .{ .name = "rint", .addr = @intFromPtr(&thunkRint) },
        .{ .name = "rintf", .addr = @intFromPtr(&thunkRintf) },
        .{ .name = "lrint", .addr = @intFromPtr(&thunkLrint) },
        .{ .name = "lrintf", .addr = @intFromPtr(&thunkLrintf) },
        .{ .name = "llround", .addr = @intFromPtr(&thunkLlround) },
        .{ .name = "llroundf", .addr = @intFromPtr(&thunkLlroundf) },
        .{ .name = "lround", .addr = @intFromPtr(&thunkLround) },
        .{ .name = "lroundf", .addr = @intFromPtr(&thunkLroundf) },

        // UCRT Convert (18)
        .{ .name = "atof", .addr = @intFromPtr(&thunkAtof) },
        .{ .name = "_wtof", .addr = @intFromPtr(&thunkWtof) },
        .{ .name = "_wtoi", .addr = @intFromPtr(&thunkWtoi) },
        .{ .name = "_wtoi64", .addr = @intFromPtr(&thunkWtoi64) },
        .{ .name = "_strtoi64", .addr = @intFromPtr(&thunkStrtoi64) },
        .{ .name = "_strtoui64", .addr = @intFromPtr(&thunkStrtoui64) },
        .{ .name = "_wcstoi64", .addr = @intFromPtr(&thunkWcstoi64) },
        .{ .name = "_wcstoui64", .addr = @intFromPtr(&thunkWcstoui64) },
        .{ .name = "wcstod", .addr = @intFromPtr(&thunkWcstod) },
        .{ .name = "wcstof", .addr = @intFromPtr(&thunkWcstof) },
        .{ .name = "wcstol", .addr = @intFromPtr(&thunkWcstol) },
        .{ .name = "wcstoul", .addr = @intFromPtr(&thunkWcstoul) },
        .{ .name = "wcstombs", .addr = @intFromPtr(&thunkWcstombs) },
        .{ .name = "mbstowcs", .addr = @intFromPtr(&thunkMbstowcs) },
        .{ .name = "_itoa", .addr = @intFromPtr(&thunkItoa) },
        .{ .name = "_itow", .addr = @intFromPtr(&thunkItow) },
        .{ .name = "_i64toa", .addr = @intFromPtr(&thunkI64toa) },
        .{ .name = "_ui64toa", .addr = @intFromPtr(&thunkUi64toa) },

        // UCRT String & Ctype (53)
        .{ .name = "_strdup", .addr = @intFromPtr(&thunkStrdup) },
        .{ .name = "_wcsdup", .addr = @intFromPtr(&thunkWcsdup) },
        .{ .name = "_stricmp", .addr = @intFromPtr(&thunkStricmp) },
        .{ .name = "_strnicmp", .addr = @intFromPtr(&thunkStrnicmp) },
        .{ .name = "_wcsicmp", .addr = @intFromPtr(&thunkWcsicmp) },
        .{ .name = "_wcsnicmp", .addr = @intFromPtr(&thunkWcsnicmp) },
        .{ .name = "_strlwr", .addr = @intFromPtr(&thunkStrlwr) },
        .{ .name = "_strupr", .addr = @intFromPtr(&thunkStrupr) },
        .{ .name = "_wcslwr", .addr = @intFromPtr(&thunkWcslwr) },
        .{ .name = "_wcsupr", .addr = @intFromPtr(&thunkWcsupr) },
        .{ .name = "isalnum", .addr = @intFromPtr(&thunkIsalnum) },
        .{ .name = "isalpha", .addr = @intFromPtr(&thunkIsalpha) },
        .{ .name = "isdigit", .addr = @intFromPtr(&thunkIsdigit) },
        .{ .name = "isxdigit", .addr = @intFromPtr(&thunkIsxdigit) },
        .{ .name = "isprint", .addr = @intFromPtr(&thunkIsprint) },
        .{ .name = "isspace", .addr = @intFromPtr(&thunkIsspace) },
        .{ .name = "ispunct", .addr = @intFromPtr(&thunkIspunct) },
        .{ .name = "iscntrl", .addr = @intFromPtr(&thunkIscntrl) },
        .{ .name = "isgraph", .addr = @intFromPtr(&thunkIsgraph) },
        .{ .name = "islower", .addr = @intFromPtr(&thunkIslower) },
        .{ .name = "isupper", .addr = @intFromPtr(&thunkIsupper) },
        .{ .name = "tolower", .addr = @intFromPtr(&thunkTolower) },
        .{ .name = "toupper", .addr = @intFromPtr(&thunkToupper) },
        .{ .name = "iswalnum", .addr = @intFromPtr(&thunkIswalnum) },
        .{ .name = "iswalpha", .addr = @intFromPtr(&thunkIswalpha) },
        .{ .name = "iswdigit", .addr = @intFromPtr(&thunkIswdigit) },
        .{ .name = "iswxdigit", .addr = @intFromPtr(&thunkIswxdigit) },
        .{ .name = "iswprint", .addr = @intFromPtr(&thunkIswprint) },
        .{ .name = "iswpunct", .addr = @intFromPtr(&thunkIswpunct) },
        .{ .name = "iswcntrl", .addr = @intFromPtr(&thunkIswcntrl) },
        .{ .name = "iswlower", .addr = @intFromPtr(&thunkIswlower) },
        .{ .name = "iswupper", .addr = @intFromPtr(&thunkIswupper) },
        .{ .name = "towlower", .addr = @intFromPtr(&thunkTowlower) },
        .{ .name = "towupper", .addr = @intFromPtr(&thunkTowupper) },
        .{ .name = "strrchr", .addr = @intFromPtr(&thunkStrrchr) },
        .{ .name = "strpbrk", .addr = @intFromPtr(&thunkStrpbrk) },
        .{ .name = "strspn", .addr = @intFromPtr(&thunkStrspn) },
        .{ .name = "strcspn", .addr = @intFromPtr(&thunkStrcspn) },
        .{ .name = "wcschr", .addr = @intFromPtr(&thunkWcschr) },
        .{ .name = "wcsrchr", .addr = @intFromPtr(&thunkWcsrchr) },
        .{ .name = "wcsstr", .addr = @intFromPtr(&thunkWcsstr) },
        .{ .name = "wcspbrk", .addr = @intFromPtr(&thunkWcspbrk) },
        .{ .name = "wcscat", .addr = @intFromPtr(&thunkWcscat) },
        .{ .name = "wcscpy", .addr = @intFromPtr(&thunkWcscpy) },
        .{ .name = "wcsncat", .addr = @intFromPtr(&thunkWcsncat) },
        .{ .name = "wcsncmp", .addr = @intFromPtr(&thunkWcsncmp) },
        .{ .name = "wcsnlen", .addr = @intFromPtr(&thunkWcsnlen) },
        .{ .name = "_mbspbrk", .addr = @intFromPtr(&thunkMbspbrk) },

        // UCRT Filesystem & Stdio (49)
        .{ .name = "_access", .addr = @intFromPtr(&thunkAccess) },
        .{ .name = "_waccess", .addr = @intFromPtr(&thunkWaccess) },
        .{ .name = "_unlink", .addr = @intFromPtr(&thunkUnlink) },
        .{ .name = "_wunlink", .addr = @intFromPtr(&thunkWunlink) },
        .{ .name = "_stat64", .addr = @intFromPtr(&thunkStat64) },
        .{ .name = "_stat64i32", .addr = @intFromPtr(&thunkStat64i32) },
        .{ .name = "_wstat64", .addr = @intFromPtr(&thunkWstat64) },
        .{ .name = "_fstat64", .addr = @intFromPtr(&thunkFstat64) },
        .{ .name = "_filelengthi64", .addr = @intFromPtr(&thunkFilelengthi64) },
        .{ .name = "_fseeki64", .addr = @intFromPtr(&thunkFseeki64) },
        .{ .name = "_ftelli64", .addr = @intFromPtr(&thunkFtelli64) },
        .{ .name = "_lock_file", .addr = @intFromPtr(&thunkLockFile) },
        .{ .name = "_unlock_file", .addr = @intFromPtr(&thunkUnlockFile) },
        .{ .name = "_fileno", .addr = @intFromPtr(&thunkFileno) },
        .{ .name = "_get_osfhandle", .addr = @intFromPtr(&thunkGetOsfhandle) },
        .{ .name = "_open_osfhandle", .addr = @intFromPtr(&thunkOpenOsfhandle) },
        .{ .name = "_isatty", .addr = @intFromPtr(&thunkIsatty) },
        .{ .name = "_setmode", .addr = @intFromPtr(&thunkSetmode) },
        .{ .name = "_chsize_s", .addr = @intFromPtr(&thunkChsizeS) },
        .{ .name = "fopen", .addr = @intFromPtr(&thunkFopen) },
        .{ .name = "_wfopen", .addr = @intFromPtr(&thunkWfopen) },
        .{ .name = "fclose", .addr = @intFromPtr(&thunkFclose) },
        .{ .name = "fread", .addr = @intFromPtr(&thunkFread) },
        .{ .name = "fwrite", .addr = @intFromPtr(&thunkFwrite) },
        .{ .name = "fflush", .addr = @intFromPtr(&thunkFflush) },
        .{ .name = "fgets", .addr = @intFromPtr(&thunkFgets) },
        .{ .name = "fputs", .addr = @intFromPtr(&thunkFputs) },
        .{ .name = "fgetc", .addr = @intFromPtr(&thunkFgetc) },
        .{ .name = "fputc", .addr = @intFromPtr(&thunkFputc) },
        .{ .name = "feof", .addr = @intFromPtr(&thunkFeof) },
        .{ .name = "ferror", .addr = @intFromPtr(&thunkFerror) },
        .{ .name = "clearerr", .addr = @intFromPtr(&thunkClearerr) },
        .{ .name = "fseek", .addr = @intFromPtr(&thunkFseek) },
        .{ .name = "ftell", .addr = @intFromPtr(&thunkFtell) },
        .{ .name = "rewind", .addr = @intFromPtr(&thunkRewind) },
        .{ .name = "remove", .addr = @intFromPtr(&thunkRemove) },
        .{ .name = "rename", .addr = @intFromPtr(&thunkRename) },
        .{ .name = "setvbuf", .addr = @intFromPtr(&thunkSetvbuf) },
        .{ .name = "__stdio_common_vsprintf", .addr = @intFromPtr(&thunkStdioCommonVsprintf) },
        .{ .name = "__stdio_common_vsprintf_s", .addr = @intFromPtr(&thunkStdioCommonVsprintfS) },
        .{ .name = "__stdio_common_vsnprintf_s", .addr = @intFromPtr(&thunkStdioCommonVsnprintfS) },
        .{ .name = "__stdio_common_vfprintf", .addr = @intFromPtr(&thunkStdioCommonVfprintf) },
        .{ .name = "__stdio_common_vfprintf_s", .addr = @intFromPtr(&thunkStdioCommonVfprintfS) },
        .{ .name = "__stdio_common_vfwprintf", .addr = @intFromPtr(&thunkStdioCommonVfwprintf) },
        .{ .name = "__stdio_common_vswprintf", .addr = @intFromPtr(&thunkStdioCommonVswprintf) },
        .{ .name = "__stdio_common_vswprintf_s", .addr = @intFromPtr(&thunkStdioCommonVswprintfS) },
        .{ .name = "__stdio_common_vsscanf", .addr = @intFromPtr(&thunkStdioCommonVsscanf) },
        .{ .name = "__stdio_common_vswscanf", .addr = @intFromPtr(&thunkStdioCommonVswscanf) },
        .{ .name = "_cputs", .addr = @intFromPtr(&thunkCputs) },

        // UCRT Time, Heap, Utility, Runtime, Env (38)
        .{ .name = "_gmtime64", .addr = @intFromPtr(&thunkGmtime64) },
        .{ .name = "_gmtime64_s", .addr = @intFromPtr(&thunkGmtime64S) },
        .{ .name = "_localtime64", .addr = @intFromPtr(&thunkLocaltime64) },
        .{ .name = "_localtime64_s", .addr = @intFromPtr(&thunkLocaltime64S) },
        .{ .name = "_mktime64", .addr = @intFromPtr(&thunkMktime64) },
        .{ .name = "_time64", .addr = @intFromPtr(&thunkTime64) },
        .{ .name = "_tzset", .addr = @intFromPtr(&thunkTzset) },
        .{ .name = "__timezone", .addr = @intFromPtr(&thunkTimezone) },
        .{ .name = "__tzname", .addr = @intFromPtr(&thunkTzname) },
        .{ .name = "strftime", .addr = @intFromPtr(&thunkStrftime) },
        .{ .name = "wcsftime", .addr = @intFromPtr(&thunkWcsftime) },
        .{ .name = "_aligned_malloc", .addr = @intFromPtr(&thunkAlignedMalloc) },
        .{ .name = "_aligned_realloc", .addr = @intFromPtr(&thunkAlignedRealloc) },
        .{ .name = "_aligned_free", .addr = @intFromPtr(&thunkAlignedFree) },
        .{ .name = "_get_heap_handle", .addr = @intFromPtr(&thunkGetHeapHandle) },
        .{ .name = "_heapchk", .addr = @intFromPtr(&thunkHeapchk) },
        .{ .name = "_msize", .addr = @intFromPtr(&thunkMsize) },
        .{ .name = "div", .addr = @intFromPtr(&thunkDiv) },
        .{ .name = "ldiv", .addr = @intFromPtr(&thunkLdiv) },
        .{ .name = "lldiv", .addr = @intFromPtr(&thunkLldiv) },
        .{ .name = "rand", .addr = @intFromPtr(&thunkRand) },
        .{ .name = "srand", .addr = @intFromPtr(&thunkSrand) },
        .{ .name = "rand_s", .addr = @intFromPtr(&thunkRandS) },
        .{ .name = "_putenv", .addr = @intFromPtr(&thunkPutenv) },
        .{ .name = "_wputenv", .addr = @intFromPtr(&thunkWputenv) },
        .{ .name = "_getpid", .addr = @intFromPtr(&thunkGetpid) },
        .{ .name = "_c_exit", .addr = @intFromPtr(&thunkCExit) },
        .{ .name = "_cexit", .addr = @intFromPtr(&thunkCexit) },
        .{ .name = "_beginthread", .addr = @intFromPtr(&thunkBeginthread) },
        .{ .name = "_beginthreadex", .addr = @intFromPtr(&thunkBeginthreadex) },
        .{ .name = "_endthread", .addr = @intFromPtr(&thunkEndthread) },
        .{ .name = "_endthreadex", .addr = @intFromPtr(&thunkEndthreadex) },
        .{ .name = "_get_narrow_winmain_command_line", .addr = @intFromPtr(&thunkGetNarrowWinmainCommandLine) },
        .{ .name = "_get_wide_winmain_command_line", .addr = @intFromPtr(&thunkGetWideWinmainCommandLine) },
        .{ .name = "__sys_errlist", .addr = @intFromPtr(&thunkSysErrlist) },
        .{ .name = "__sys_nerr", .addr = @intFromPtr(&thunkSysNerr) },

        // Kernel32 / Ntdll (31)
        .{ .name = "AllocConsole", .addr = @intFromPtr(&thunkAllocConsole) },
        .{ .name = "AreFileApisANSI", .addr = @intFromPtr(&thunkAreFileApisANSI) },
        .{ .name = "CancelIoEx", .addr = @intFromPtr(&thunkCancelIoEx) },
        .{ .name = "CompareFileTime", .addr = @intFromPtr(&thunkCompareFileTime) },
        .{ .name = "CreateDirectoryExW", .addr = @intFromPtr(&thunkCreateDirectoryExW) },
        .{ .name = "CreateFile2", .addr = @intFromPtr(&thunkCreateFile2) },
        .{ .name = "CreateHardLinkW", .addr = @intFromPtr(&thunkCreateHardLinkW) },
        .{ .name = "CreateMutexExW", .addr = @intFromPtr(&thunkCreateMutexExW) },
        .{ .name = "CreateMutexW", .addr = @intFromPtr(&thunkCreateMutexW) },
        .{ .name = "CreateSymbolicLinkW", .addr = @intFromPtr(&thunkCreateSymbolicLinkW) },
        .{ .name = "DeviceIoControl", .addr = @intFromPtr(&thunkDeviceIoControl) },
        .{ .name = "FlushProcessWriteBuffers", .addr = @intFromPtr(&thunkFlushProcessWriteBuffers) },
        .{ .name = "GetCurrentProcessorNumber", .addr = @intFromPtr(&thunkGetCurrentProcessorNumber) },
        .{ .name = "GetExitCodeThread", .addr = @intFromPtr(&thunkGetExitCodeThread) },
        .{ .name = "GetFileTime", .addr = @intFromPtr(&thunkGetFileTime) },
        .{ .name = "GetFinalPathNameByHandleW", .addr = @intFromPtr(&thunkGetFinalPathNameByHandleW) },
        .{ .name = "GetProcessMitigationPolicy", .addr = @intFromPtr(&thunkGetProcessMitigationPolicy) },
        .{ .name = "GetVersionExA", .addr = @intFromPtr(&thunkGetVersionExA) },
        .{ .name = "GetVersionExW", .addr = @intFromPtr(&thunkGetVersionExW) },
        .{ .name = "GetWriteWatch", .addr = @intFromPtr(&thunkGetWriteWatch) },
        .{ .name = "IsApiSetImplemented", .addr = @intFromPtr(&thunkIsApiSetImplemented) },
        .{ .name = "K32GetModuleInformation", .addr = @intFromPtr(&thunkK32GetModuleInformation) },
        .{ .name = "MapViewOfFileEx", .addr = @intFromPtr(&thunkMapViewOfFileEx) },
        .{ .name = "OpenSemaphoreW", .addr = @intFromPtr(&thunkOpenSemaphoreW) },
        .{ .name = "OpenThreadToken", .addr = @intFromPtr(&thunkOpenThreadToken) },
        .{ .name = "QuirkIsEnabled", .addr = @intFromPtr(&thunkQuirkIsEnabled) },
        .{ .name = "SetCurrentDirectoryW", .addr = @intFromPtr(&thunkSetCurrentDirectoryW) },
        .{ .name = "RtlRunOnceExecuteOnce", .addr = @intFromPtr(&thunkRtlRunOnceExecuteOnce) },
        .{ .name = "RtlUTF8ToUnicodeN", .addr = @intFromPtr(&thunkRtlUTF8ToUnicodeN) },

        // Registry / Advapi32 (18)
        .{ .name = "RegEnumKeyExA", .addr = @intFromPtr(&thunkRegEnumKeyExA) },
        .{ .name = "RegEnumKeyExW", .addr = @intFromPtr(&thunkRegEnumKeyExW) },
        .{ .name = "RegQueryInfoKeyW", .addr = @intFromPtr(&thunkRegQueryInfoKeyW) },
        .{ .name = "RegGetValueW", .addr = @intFromPtr(&thunkRegGetValueW) },
        .{ .name = "RegNotifyChangeKeyValue", .addr = @intFromPtr(&thunkRegNotifyChangeKeyValue) },
        .{ .name = "AdjustTokenPrivileges", .addr = @intFromPtr(&thunkAdjustTokenPrivileges) },
        .{ .name = "AllocateLocallyUniqueId", .addr = @intFromPtr(&thunkAllocateLocallyUniqueId) },
        .{ .name = "CloseServiceHandle", .addr = @intFromPtr(&thunkCloseServiceHandle) },
        .{ .name = "ControlService", .addr = @intFromPtr(&thunkControlService) },
        .{ .name = "CredReadW", .addr = @intFromPtr(&thunkCredReadW) },
        .{ .name = "CredWriteW", .addr = @intFromPtr(&thunkCredWriteW) },
        .{ .name = "CredDeleteW", .addr = @intFromPtr(&thunkCredDeleteW) },
        .{ .name = "CredFree", .addr = @intFromPtr(&thunkCredFree) },
        .{ .name = "CryptDecrypt", .addr = @intFromPtr(&thunkCryptDecrypt) },
        .{ .name = "CryptDestroyKey", .addr = @intFromPtr(&thunkCryptDestroyKey) },
        .{ .name = "CryptEnumProvidersW", .addr = @intFromPtr(&thunkCryptEnumProvidersW) },
        .{ .name = "CryptExportKey", .addr = @intFromPtr(&thunkCryptExportKey) },
        .{ .name = "CryptGetProvParam", .addr = @intFromPtr(&thunkCryptGetProvParam) },

        // Crypt32 (7)
        .{ .name = "CertDuplicateCertificateContext", .addr = @intFromPtr(&thunkCertDuplicateCertificateContext) },
        .{ .name = "CertEnumCertificatesInStore", .addr = @intFromPtr(&thunkCertEnumCertificatesInStore) },
        .{ .name = "CertFindCertificateInStore", .addr = @intFromPtr(&thunkCertFindCertificateInStore) },
        .{ .name = "CertGetCertificateContextProperty", .addr = @intFromPtr(&thunkCertGetCertificateContextProperty) },
        .{ .name = "CertGetEnhancedKeyUsage", .addr = @intFromPtr(&thunkCertGetEnhancedKeyUsage) },
        .{ .name = "CertGetIntendedKeyUsage", .addr = @intFromPtr(&thunkCertGetIntendedKeyUsage) },
        .{ .name = "CertGetNameStringW", .addr = @intFromPtr(&thunkCertGetNameStringW) },

        // DirectSound, XInput, D3D9 PIX, DWM, WinMM
        .{ .name = "DirectSoundCreate", .addr = @intFromPtr(&thunkDirectSoundCreate) },
        .{ .name = "DirectSoundEnumerateA", .addr = @intFromPtr(&thunkDirectSoundEnumerateA) },
        .{ .name = "DirectSoundEnumerateW", .addr = @intFromPtr(&thunkDirectSoundEnumerateW) },
        .{ .name = "DirectSoundCaptureCreate", .addr = @intFromPtr(&thunkDirectSoundCaptureCreate) },
        .{ .name = "DirectSoundCaptureCreate8", .addr = @intFromPtr(&thunkDirectSoundCaptureCreate8) },
        .{ .name = "DirectSoundCaptureEnumerateA", .addr = @intFromPtr(&thunkDirectSoundCaptureEnumerateA) },
        .{ .name = "DirectSoundCaptureEnumerateW", .addr = @intFromPtr(&thunkDirectSoundCaptureEnumerateW) },
        .{ .name = "DirectSoundCreate8", .addr = @intFromPtr(&thunkDirectSoundCreate8) },
        .{ .name = "GetDeviceID", .addr = @intFromPtr(&thunkGetDeviceID) },
        .{ .name = "D3DPERF_BeginEvent", .addr = @intFromPtr(&thunkD3DPERF_BeginEvent) },
        .{ .name = "D3DPERF_EndEvent", .addr = @intFromPtr(&thunkD3DPERF_EndEvent) },
        .{ .name = "D3DPERF_SetMarker", .addr = @intFromPtr(&thunkD3DPERF_SetMarker) },
        .{ .name = "D3DPERF_SetRegion", .addr = @intFromPtr(&thunkD3DPERF_SetRegion) },
        .{ .name = "D3DPERF_QueryRepeatFrame", .addr = @intFromPtr(&thunkD3DPERF_QueryRepeatFrame) },
        .{ .name = "D3DPERF_SetOptions", .addr = @intFromPtr(&thunkD3DPERF_SetOptions) },
        .{ .name = "D3DPERF_GetStatus", .addr = @intFromPtr(&thunkD3DPERF_GetStatus) },
        .{ .name = "DwmFlush", .addr = @intFromPtr(&thunkDwmFlush) },
        .{ .name = "DwmGetCompositionTimingInfo", .addr = @intFromPtr(&thunkDwmGetCompositionTimingInfo) },
        .{ .name = "DwmIsCompositionEnabled", .addr = @intFromPtr(&thunkDwmIsCompositionEnabled) },
        .{ .name = "timeGetDevCaps", .addr = @intFromPtr(&thunkTimeGetDevCaps) },
        .{ .name = "timeSetEvent", .addr = @intFromPtr(&thunkTimeSetEvent) },
        .{ .name = "timeKillEvent", .addr = @intFromPtr(&thunkTimeKillEvent) },

        // User32
        .{ .name = "ActivateKeyboardLayout", .addr = @intFromPtr(&thunkActivateKeyboardLayout) },
        .{ .name = "CallNextHookEx", .addr = @intFromPtr(&thunkCallNextHookEx) },
        .{ .name = "CallWindowProcW", .addr = @intFromPtr(&thunkCallWindowProcW) },
        .{ .name = "CloseTouchInputHandle", .addr = @intFromPtr(&thunkCloseTouchInputHandle) },
        .{ .name = "CreateIconIndirect", .addr = @intFromPtr(&thunkCreateIconIndirect) },
        .{ .name = "CreatePopupMenu", .addr = @intFromPtr(&thunkCreatePopupMenu) },
        .{ .name = "DeleteMenu", .addr = @intFromPtr(&thunkDeleteMenu) },
        .{ .name = "DisableProcessWindowsGhosting", .addr = @intFromPtr(&thunkDisableProcessWindowsGhosting) },
        .{ .name = "DrawFocusRect", .addr = @intFromPtr(&thunkDrawFocusRect) },
        .{ .name = "DrawIconEx", .addr = @intFromPtr(&thunkDrawIconEx) },
        .{ .name = "FlashWindowEx", .addr = @intFromPtr(&thunkFlashWindowEx) },
        .{ .name = "InsertMenuItemW", .addr = @intFromPtr(&thunkInsertMenuItemW) },
        .{ .name = "IsWindowUnicode", .addr = @intFromPtr(&thunkIsWindowUnicode) },
        .{ .name = "LockSetForegroundWindow", .addr = @intFromPtr(&thunkLockSetForegroundWindow) },
        .{ .name = "RegisterTouchWindow", .addr = @intFromPtr(&thunkRegisterTouchWindow) },
        .{ .name = "SetLayeredWindowAttributes", .addr = @intFromPtr(&thunkSetLayeredWindowAttributes) },
        .{ .name = "SetWindowsHookExW", .addr = @intFromPtr(&thunkSetWindowsHookExW) },
        .{ .name = "TrackPopupMenu", .addr = @intFromPtr(&thunkTrackPopupMenu) },
        .{ .name = "UnhookWindowsHookEx", .addr = @intFromPtr(&thunkUnhookWindowsHookEx) },
        .{ .name = "UnregisterTouchWindow", .addr = @intFromPtr(&thunkUnregisterTouchWindow) },

        // GDI32
        .{ .name = "CombineRgn", .addr = @intFromPtr(&thunkCombineRgn) },
        .{ .name = "CreateBitmap", .addr = @intFromPtr(&thunkCreateBitmap) },
        .{ .name = "CreateCompatibleBitmap", .addr = @intFromPtr(&thunkCreateCompatibleBitmap) },
        .{ .name = "CreateFontIndirectW", .addr = @intFromPtr(&thunkCreateFontIndirectW) },
        .{ .name = "CreateFontW", .addr = @intFromPtr(&thunkCreateFontW) },
        .{ .name = "CreatePen", .addr = @intFromPtr(&thunkCreatePen) },
        .{ .name = "CreateRectRgn", .addr = @intFromPtr(&thunkCreateRectRgn) },
        .{ .name = "CreateRoundRectRgn", .addr = @intFromPtr(&thunkCreateRoundRectRgn) },
        .{ .name = "DeleteObject", .addr = @intFromPtr(&thunkDeleteObject) },
        .{ .name = "ExtTextOutW", .addr = @intFromPtr(&thunkExtTextOutW) },
        .{ .name = "GetDIBits", .addr = @intFromPtr(&thunkGetDIBits) },
        .{ .name = "GetObjectW", .addr = @intFromPtr(&thunkGetObjectW) },
        .{ .name = "GetTextExtentPoint32W", .addr = @intFromPtr(&thunkGetTextExtentPoint32W) },
        .{ .name = "Polygon", .addr = @intFromPtr(&thunkPolygon) },
        .{ .name = "PtInRegion", .addr = @intFromPtr(&thunkPtInRegion) },
        .{ .name = "SetBkColor", .addr = @intFromPtr(&thunkSetBkColor) },
        .{ .name = "SetBkMode", .addr = @intFromPtr(&thunkSetBkMode) },
        .{ .name = "SetTextColor", .addr = @intFromPtr(&thunkSetTextColor) },

        // HID, IMM32, CfgMgr32, SetupAPI (21)
        .{ .name = "HidD_GetFeature", .addr = @intFromPtr(&thunkHidD_GetFeature) },
        .{ .name = "HidD_SetFeature", .addr = @intFromPtr(&thunkHidD_SetFeature) },
        .{ .name = "ImmCreateContext", .addr = @intFromPtr(&thunkImmCreateContext) },
        .{ .name = "ImmDestroyContext", .addr = @intFromPtr(&thunkImmDestroyContext) },
        .{ .name = "ImmGetDescriptionW", .addr = @intFromPtr(&thunkImmGetDescriptionW) },
        .{ .name = "ImmGetIMEFileNameW", .addr = @intFromPtr(&thunkImmGetIMEFileNameW) },
        .{ .name = "ImmGetProperty", .addr = @intFromPtr(&thunkImmGetProperty) },
        .{ .name = "ImmSetCandidateWindow", .addr = @intFromPtr(&thunkImmSetCandidateWindow) },
        .{ .name = "ImmSetCompositionWindow", .addr = @intFromPtr(&thunkImmSetCompositionWindow) },
        .{ .name = "CM_Get_Device_IDW", .addr = @intFromPtr(&thunkCM_Get_Device_IDW) },
        .{ .name = "CM_Get_Device_ID_ListW", .addr = @intFromPtr(&thunkCM_Get_Device_ID_ListW) },
        .{ .name = "CM_Get_Device_ID_List_SizeW", .addr = @intFromPtr(&thunkCM_Get_Device_ID_List_SizeW) },
        .{ .name = "CM_Locate_DevNodeW", .addr = @intFromPtr(&thunkCM_Locate_DevNodeW) },
        .{ .name = "CM_Get_DevNode_PropertyW", .addr = @intFromPtr(&thunkCM_Get_DevNode_PropertyW) },
        .{ .name = "CM_MapCrToWin32Err", .addr = @intFromPtr(&thunkCM_MapCrToWin32Err) },
        .{ .name = "SetupDiGetClassDevsExW", .addr = @intFromPtr(&thunkSetupDiGetClassDevsExW) },
        .{ .name = "SetupDiGetClassDevsW", .addr = @intFromPtr(&thunkSetupDiGetClassDevsW) },
        .{ .name = "SetupDiGetDevicePropertyW", .addr = @intFromPtr(&thunkSetupDiGetDevicePropertyW) },
        .{ .name = "SetupDiGetDeviceRegistryPropertyW", .addr = @intFromPtr(&thunkSetupDiGetDeviceRegistryPropertyW) },
        .{ .name = "SetupDiOpenDevRegKey", .addr = @intFromPtr(&thunkSetupDiOpenDevRegKey) },
        .{ .name = "SetupGetInfDriverStoreLocationW", .addr = @intFromPtr(&thunkSetupGetInfDriverStoreLocationW) },

        // OLE32, OLEAUT32, Shell32, Shlwapi (11)
        .{ .name = "CLSIDFromString", .addr = @intFromPtr(&thunkCLSIDFromString) },
        .{ .name = "IIDFromString", .addr = @intFromPtr(&thunkIIDFromString) },
        .{ .name = "OleInitialize", .addr = @intFromPtr(&thunkOleInitialize) },
        .{ .name = "OleUninitialize", .addr = @intFromPtr(&thunkOleUninitialize) },
        .{ .name = "RegisterDragDrop", .addr = @intFromPtr(&thunkRegisterDragDrop) },
        .{ .name = "RevokeDragDrop", .addr = @intFromPtr(&thunkRevokeDragDrop) },
        .{ .name = "ReleaseStgMedium", .addr = @intFromPtr(&thunkReleaseStgMedium) },
        .{ .name = "VariantCopy", .addr = @intFromPtr(&thunkVariantCopy) },
        .{ .name = "ShellExecuteExW", .addr = @intFromPtr(&thunkShellExecuteExW) },
        .{ .name = "PathCombineW", .addr = @intFromPtr(&thunkPathCombineW) },
        .{ .name = "PathRemoveFileSpecW", .addr = @intFromPtr(&thunkPathRemoveFileSpecW) },

        // Mswsock, Normaliz, Secur32, UxTheme, WinHTTP, WinINet, WinTrust, VCRuntime140 (19)
        .{ .name = "AcceptEx", .addr = @intFromPtr(&thunkAcceptEx) },
        .{ .name = "GetAcceptExSockaddrs", .addr = @intFromPtr(&thunkGetAcceptExSockaddrs) },
        .{ .name = "IdnToAscii", .addr = @intFromPtr(&thunkIdnToAscii) },
        .{ .name = "AcquireCredentialsHandleA", .addr = @intFromPtr(&thunkAcquireCredentialsHandleA) },
        .{ .name = "CompleteAuthToken", .addr = @intFromPtr(&thunkCompleteAuthToken) },
        .{ .name = "DeleteSecurityContext", .addr = @intFromPtr(&thunkDeleteSecurityContext) },
        .{ .name = "FreeCredentialsHandle", .addr = @intFromPtr(&thunkFreeCredentialsHandle) },
        .{ .name = "InitializeSecurityContextA", .addr = @intFromPtr(&thunkInitializeSecurityContextA) },
        .{ .name = "SetWindowTheme", .addr = @intFromPtr(&thunkSetWindowTheme) },
        .{ .name = "WinHttpGetDefaultProxyConfiguration", .addr = @intFromPtr(&thunkWinHttpGetDefaultProxyConfiguration) },
        .{ .name = "InternetGetConnectedState", .addr = @intFromPtr(&thunkInternetGetConnectedState) },
        .{ .name = "WinVerifyTrust", .addr = @intFromPtr(&thunkWinVerifyTrust) },
        .{ .name = "__CxxFrameHandler3", .addr = @intFromPtr(&thunkCxxFrameHandler3) },
        .{ .name = "__RTDynamicCast", .addr = @intFromPtr(&thunkRTDynamicCast) },
        .{ .name = "__RTtypeid", .addr = @intFromPtr(&thunkRTtypeid) },
        .{ .name = "__current_exception", .addr = @intFromPtr(&thunkCurrentException) },
        .{ .name = "__current_exception_context", .addr = @intFromPtr(&thunkCurrentExceptionContext) },
        .{ .name = "__intrinsic_setjmp", .addr = @intFromPtr(&thunkIntrinsicSetjmp) },
        .{ .name = "__std_type_info_compare", .addr = @intFromPtr(&thunkStdTypeInfoCompare) },
    };
}

fn searchRange(table: []const ResolveEntry, first_name: []const u8, last_name: []const u8, target: []const u8) ?usize {
    var in_range = false;
    for (table) |entry| {
        if (!in_range and std.mem.eql(u8, entry.name, first_name)) in_range = true;
        if (in_range) {
            if (std.mem.eql(u8, entry.name, target)) return entry.addr;
            if (std.mem.eql(u8, entry.name, last_name)) break;
        }
    }
    return null;
}

pub fn resolveForDomain(domain: dll_domain.DllDomain, name: []const u8) ?usize {
    const table = buildTable();
    switch (domain) {
        .crt => {
            if (searchRange(&table, "acos", "__sys_nerr", name)) |a| return a;
            if (searchRange(&table, "__CxxFrameHandler3", "__std_type_info_compare", name)) |a| return a;
            return null;
        },
        .ntdll => {
            if (std.mem.eql(u8, name, "RtlRunOnceExecuteOnce") or std.mem.eql(u8, name, "RtlUTF8ToUnicodeN")) {
                return resolve(name);
            }
            const ntdll_c = [_][]const u8{
                "_stricmp", "_strnicmp", "_wcsicmp", "_wcsnicmp",
                "tolower",  "toupper",   "isdigit",  "isspace",
                "isxdigit", "strrchr",   "wcschr",   "wcsrchr",
                "wcsstr",   "wcscat",    "wcscpy",   "wcsncmp",
            };
            for (ntdll_c) |fn_c| {
                if (std.mem.eql(u8, name, fn_c)) return resolve(name);
            }
            return null;
        },
        .audio_mm => {
            if (searchRange(&table, "DirectSoundCreate", "GetDeviceID", name)) |a| return a;
            if (searchRange(&table, "timeGetDevCaps", "timeKillEvent", name)) |a| return a;
            return null;
        },
        .dxgi_d3d => return searchRange(&table, "D3DPERF_BeginEvent", "D3DPERF_GetStatus", name),
        .gdi_dwm => {
            if (searchRange(&table, "DwmFlush", "DwmIsCompositionEnabled", name)) |a| return a;
            if (searchRange(&table, "CombineRgn", "SetTextColor", name)) |a| return a;
            if (std.mem.eql(u8, name, "SetWindowTheme")) return @intFromPtr(&thunkSetWindowTheme);
            return null;
        },
        .user_imm_uia => {
            if (searchRange(&table, "ActivateKeyboardLayout", "UnregisterTouchWindow", name)) |a| return a;
            if (searchRange(&table, "ImmCreateContext", "ImmSetCompositionWindow", name)) |a| return a;
            return null;
        },
        .xinput_hid => return searchRange(&table, "HidD_GetFeature", "HidD_SetFeature", name),
        .ole_com_shell => return searchRange(&table, "CLSIDFromString", "PathRemoveFileSpecW", name),
        .winsock_net => {
            if (std.mem.eql(u8, name, "AcceptEx") or
                std.mem.eql(u8, name, "GetAcceptExSockaddrs") or
                std.mem.eql(u8, name, "WinHttpGetDefaultProxyConfiguration") or
                std.mem.eql(u8, name, "InternetGetConnectedState"))
            {
                return resolve(name);
            }
            return null;
        },
        .kernel_advapi_sys => {
            if (searchRange(&table, "ConvertThreadToFiber", "SetThreadpoolThreadMinimum", name)) |a| return a;
            if (searchRange(&table, "AllocConsole", "CertGetNameStringW", name)) |a| return a;
            if (searchRange(&table, "CM_Get_Device_IDW", "SetupGetInfDriverStoreLocationW", name)) |a| return a;
            if (searchRange(&table, "IdnToAscii", "InitializeSecurityContextA", name)) |a| return a;
            if (std.mem.eql(u8, name, "WinVerifyTrust") or
                std.mem.eql(u8, name, "PathCombineW") or
                std.mem.eql(u8, name, "PathRemoveFileSpecW"))
            {
                return resolve(name);
            }
            return null;
        },
        else => return null,
    }
}

pub fn resolve(name: []const u8) ?usize {
    const table = buildTable();
    for (&table) |entry| {
        if (std.mem.eql(u8, name, entry.name)) return entry.addr;
    }
    return null;
}

fn normalizeDllBase(dll_name: []const u8) []const u8 {
    var s = dll_name;
    if (std.mem.lastIndexOfAny(u8, s, "/\\")) |sep| {
        s = s[sep + 1 ..];
    }
    if (s.len >= 4 and asciiEqlIgnoreCase(s[s.len - 4 ..], ".dll")) {
        s = s[0 .. s.len - 4];
    }
    return s;
}

pub fn resolveOrdinal(dll_name: []const u8, ordinal: u16) ?usize {
    const base = normalizeDllBase(dll_name);
    if (asciiEqlIgnoreCase(base, "dsound")) {
        return switch (ordinal) {
            1 => @intFromPtr(&thunkDirectSoundCreate),
            2 => @intFromPtr(&thunkDirectSoundEnumerateA),
            3 => @intFromPtr(&thunkDirectSoundEnumerateW),
            6 => @intFromPtr(&thunkDirectSoundCaptureCreate),
            7 => @intFromPtr(&thunkDirectSoundCaptureEnumerateA),
            8 => @intFromPtr(&thunkDirectSoundCaptureEnumerateW),
            9 => @intFromPtr(&thunkGetDeviceID),
            11 => @intFromPtr(&thunkDirectSoundCreate8),
            12 => @intFromPtr(&thunkDirectSoundCaptureCreate8),
            else => null,
        };
    }
    if (asciiEqlIgnoreCase(base, "xinput1_3") or asciiEqlIgnoreCase(base, "xinput1_4") or asciiEqlIgnoreCase(base, "xinput9_1_0")) {
        return switch (ordinal) {
            2 => @intFromPtr(&net_input_thunks.thunkXInputGetState),
            3 => @intFromPtr(&net_input_thunks.thunkXInputSetState),
            else => null,
        };
    }
    if (asciiEqlIgnoreCase(base, "oleaut32")) {
        return switch (ordinal) {
            10 => @intFromPtr(&thunkVariantCopy),
            else => null,
        };
    }
    return null;
}

// ============================================================================
// Unit Tests
// ============================================================================

const FiberTestState = struct {
    main_fiber: ?*anyopaque = null,
    worker_fiber: ?*anyopaque = null,
    log: [8]u32 = @splat(0),
    count: usize = 0,
    seen_data: ?*anyopaque = null,
};

fn testFiberProc(param: ?*anyopaque) callconv(win64_cc) void {
    const st: *FiberTestState = @ptrCast(@alignCast(param.?));
    st.seen_data = thunkGetFiberData();
    st.log[st.count] = 10;
    st.count += 1;
    thunkSwitchToFiber(st.main_fiber);

    st.log[st.count] = 30;
    st.count += 1;
    thunkSwitchToFiber(st.main_fiber);
}

test "Win32 fibers perform real x86_64 user-space context switching" {
    try std.testing.expectEqual(@as(i32, 0), thunkIsThreadAFiber());
    var state = FiberTestState{};
    const main_f = thunkConvertThreadToFiber(&state).?;
    state.main_fiber = main_f;

    try std.testing.expectEqual(@as(i32, 1), thunkIsThreadAFiber());
    try std.testing.expectEqual(main_f, thunkGetCurrentFiber().?);
    try std.testing.expectEqual(@as(?*anyopaque, &state), thunkGetFiberData());
    // Converting an already-fiber thread returns null with ERROR_ALREADY_FIBER
    try std.testing.expect(thunkConvertThreadToFiber(null) == null);
    try std.testing.expectEqual(ERROR_ALREADY_FIBER, os_thunks.thunkGetLastError());

    const worker_f = thunkCreateFiber(128 * 1024, &testFiberProc, &state).?;
    state.worker_fiber = worker_f;

    state.log[state.count] = 1;
    state.count += 1;
    thunkSwitchToFiber(worker_f);

    state.log[state.count] = 20;
    state.count += 1;
    thunkSwitchToFiber(worker_f);

    state.log[state.count] = 40;
    state.count += 1;

    try std.testing.expectEqual(@as(usize, 5), state.count);
    try std.testing.expectEqualSlices(u32, &.{ 1, 10, 20, 30, 40 }, state.log[0..5]);
    try std.testing.expectEqual(@as(?*anyopaque, &state), state.seen_data);

    thunkDeleteFiber(worker_f);
    try std.testing.expectEqual(@as(i32, 1), thunkConvertFiberToThread());
    try std.testing.expectEqual(@as(i32, 0), thunkIsThreadAFiber());
}

const TpTestCtx = struct {
    work_runs: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    simple_runs: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    timer_runs: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
};

fn testTpWorkCb(_: ?*anyopaque, ctx_raw: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) void {
    const ctx: *TpTestCtx = @ptrCast(@alignCast(ctx_raw.?));
    _ = ctx.work_runs.fetchAdd(1, .acq_rel);
}

fn testTpSimpleCb(_: ?*anyopaque, ctx_raw: ?*anyopaque) callconv(win64_cc) void {
    const ctx: *TpTestCtx = @ptrCast(@alignCast(ctx_raw.?));
    _ = ctx.simple_runs.fetchAdd(1, .acq_rel);
}

fn testTpTimerCb(_: ?*anyopaque, ctx_raw: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) void {
    const ctx: *TpTestCtx = @ptrCast(@alignCast(ctx_raw.?));
    _ = ctx.timer_runs.fetchAdd(1, .acq_rel);
}

test "Win32 threadpool executes work items, simple callbacks, timers, and cleanup groups" {
    var ctx = TpTestCtx{};
    const pool = thunkCreateThreadpool(null).?;
    thunkSetThreadpoolThreadMaximum(pool, 4);
    try std.testing.expectEqual(@as(i32, 1), thunkSetThreadpoolThreadMinimum(pool, 2));

    const cg = thunkCreateThreadpoolCleanupGroup().?;
    var env = TpCallbackEnviron{
        .version = 3,
        ._pad = 0,
        .pool = pool,
        .cleanup_group = cg,
        .cleanup_group_cancel_callback = null,
    };

    const work = thunkCreateThreadpoolWork(&testTpWorkCb, &ctx, &env).?;
    for (0..8) |_| thunkSubmitThreadpoolWork(work);
    thunkWaitForThreadpoolWorkCallbacks(work, 0);
    try std.testing.expectEqual(@as(u32, 8), ctx.work_runs.load(.acquire));

    try std.testing.expectEqual(@as(i32, 1), thunkTrySubmitThreadpoolCallback(&testTpSimpleCb, &ctx, &env));
    var spins: usize = 0;
    while (ctx.simple_runs.load(.acquire) == 0 and spins < 200) : (spins += 1) {
        var ts = Timespec{ .tv_sec = 0, .tv_nsec = 5_000_000 };
        _ = nanosleep(&ts, null);
    }
    try std.testing.expectEqual(@as(u32, 1), ctx.simple_runs.load(.acquire));

    const timer = thunkCreateThreadpoolTimer(&testTpTimerCb, &ctx, &env).?;
    const rel_5ms: u64 = @bitCast(@as(i64, -50_000)); // 5 ms relative
    const ft = FileTime{ .dwLowDateTime = @truncate(rel_5ms), .dwHighDateTime = @truncate(rel_5ms >> 32) };
    thunkSetThreadpoolTimer(timer, &ft, 0, 0);
    try std.testing.expectEqual(@as(i32, 1), thunkIsThreadpoolTimerSet(timer));
    spins = 0;
    while (ctx.timer_runs.load(.acquire) == 0 and spins < 200) : (spins += 1) {
        var ts = Timespec{ .tv_sec = 0, .tv_nsec = 5_000_000 };
        _ = nanosleep(&ts, null);
    }
    try std.testing.expect(ctx.timer_runs.load(.acquire) >= 1);

    thunkCloseThreadpoolCleanupGroupMembers(cg, 1, null);
    thunkCloseThreadpoolCleanupGroup(cg);
    thunkCloseThreadpool(pool);
}

test "UCRT math, convert, string, and ctype thunks behave accurately" {
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), thunkAcos(1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 5.0), thunkHypot(3.0, 4.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 3.0), thunkCbrt(27.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1.5), thunkFmod(7.5, 3.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 14.0), thunkFma(3.0, 4.0, 2.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 2.0), thunkRint(2.5), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 4.0), thunkRint(3.5), 1e-12);
    try std.testing.expectEqual(@as(i32, 3), thunkLround(2.5));
    try std.testing.expectEqual(@as(i64, -3), thunkLlround(-2.5));
    try std.testing.expectEqual(@as(i32, 1), thunkIsnan(std.math.nan(f64)));
    try std.testing.expectEqual(@as(i32, 1), thunkFinite(42.0));
    try std.testing.expectEqual(@as(i32, 0), thunkFinite(std.math.inf(f64)));
    try std.testing.expectEqual(@as(i16, 0), thunkDclass(0.0));
    try std.testing.expectEqual(@as(i16, 2), thunkFdclass(std.math.nan(f32)));
    try std.testing.expectApproxEqAbs(@as(f64, -3.5), thunkChgsign(3.5), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 12.0), thunkScalb(3.0, 2), 1e-12);

    var ipart: f64 = 0;
    const fpart = thunkModf(3.75, &ipart);
    try std.testing.expectApproxEqAbs(@as(f64, 3.0), ipart, 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 0.75), fpart, 1e-12);

    var exp_out: i32 = 0;
    const sig = thunkFrexp(8.0, &exp_out);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), sig, 1e-12);
    try std.testing.expectEqual(@as(i32, 4), exp_out);
    try std.testing.expectApproxEqAbs(@as(f64, 8.0), thunkLdexp(sig, exp_out), 1e-12);

    // Convert
    try std.testing.expectApproxEqAbs(@as(f64, -12.5), thunkAtof("-12.5"), 1e-9);
    const wnum = [_:0]u16{ '-', '4', '2', '9', '9' };
    try std.testing.expectEqual(@as(i32, -4299), thunkWtoi(&wnum));
    try std.testing.expectEqual(@as(i64, -4299), thunkWtoi64(&wnum));
    try std.testing.expectEqual(@as(i64, 0xFF), thunkStrtoi64("0xFF", null, 16));

    var ibuf: [32]u8 = undefined;
    _ = thunkItoa(-1234, &ibuf, 10);
    try std.testing.expectEqualStrings("-1234", std.mem.span(@as([*:0]const u8, @ptrCast(&ibuf))));
    _ = thunkUi64toa(255, &ibuf, 16);
    try std.testing.expectEqualStrings("ff", std.mem.span(@as([*:0]const u8, @ptrCast(&ibuf))));

    // String & ctype
    try std.testing.expectEqual(@as(i32, 0), thunkStricmp("Unreal", "UNREAL"));
    try std.testing.expectEqual(@as(i32, 0), thunkStrnicmp("Engine5", "engXXX", 3));
    const dup = thunkStrdup("hello").?;
    defer free(dup);
    try std.testing.expectEqualStrings("hello", std.mem.span(dup));
    _ = thunkStrupr(dup);
    try std.testing.expectEqualStrings("HELLO", std.mem.span(dup));
    _ = thunkStrlwr(dup);
    try std.testing.expectEqualStrings("hello", std.mem.span(dup));
    try std.testing.expectEqual(@as(i32, 1), thunkIsxdigit('F'));
    try std.testing.expectEqual(@as(i32, 'a'), thunkTolower('A'));
    try std.testing.expectEqual(@as(u16, 'Z'), thunkTowupper('z'));
}

fn testIntCmpWin64(a: ?*const anyopaque, b: ?*const anyopaque) callconv(win64_cc) i32 {
    const va = @as(*const i32, @ptrCast(@alignCast(a.?))).*;
    const vb = @as(*const i32, @ptrCast(@alignCast(b.?))).*;
    if (va < vb) return -1;
    if (va > vb) return 1;
    return 0;
}

test "UCRT stdio Win64 va_list formatting/scanning, file I/O, aligned heap, and qsort/bsearch" {
    // Win64 va_list vsprintf
    var out_buf: [128]u8 = @splat(0);
    const label = "UE5";
    const f_bits: u64 = @bitCast(@as(f64, 3.25));
    const args = [_]u64{ @intFromPtr(label.ptr), 42, 0x2A, f_bits };
    const n = thunkStdioCommonVsprintf(0, &out_buf, out_buf.len, "%s:%04d:0x%X:%.2f", null, &args);
    try std.testing.expect(n > 0);
    try std.testing.expectEqualStrings("UE5:0042:0x2A:3.25", std.mem.span(@as([*:0]const u8, @ptrCast(&out_buf))));

    // LuaJIT-style %.14g and general %g/%G formatting
    const g_args = [_]u64{
        @bitCast(@as(f64, 1.0)),
        @bitCast(@as(f64, 2.5)),
        @bitCast(@as(f64, 1e-5)),
        @bitCast(@as(f64, 1.5e15)),
        @bitCast(@as(f64, 0.0)),
        @bitCast(@as(f64, 123456.789)),
    };
    const gn = thunkStdioCommonVsprintf(0, &out_buf, out_buf.len, "%.14g|%.14g|%.14g|%.14g|%.14g|%g", null, &g_args);
    try std.testing.expect(gn > 0);
    try std.testing.expectEqualStrings("1|2.5|1e-05|1.5e+15|0|123457", std.mem.span(@as([*:0]const u8, @ptrCast(&out_buf))));

    // Win64 va_list vsscanf
    var out_int: i32 = 0;
    var out_hex: u32 = 0;
    var out_word: [32]u8 = @splat(0);
    const scan_args = [_]u64{ @intFromPtr(&out_int), @intFromPtr(&out_hex), @intFromPtr(&out_word) };
    const scanned = thunkStdioCommonVsscanf(0, "123 1A silent", 13, "%d %x %s", null, &scan_args);
    try std.testing.expectEqual(@as(i32, 3), scanned);
    try std.testing.expectEqual(@as(i32, 123), out_int);
    try std.testing.expectEqual(@as(u32, 0x1A), out_hex);
    try std.testing.expectEqualStrings("silent", std.mem.span(@as([*:0]const u8, @ptrCast(&out_word))));

    // File I/O + stat64 + access + unlink
    const test_path = "Z:\\tmp\\vodka_ue5_thunks_test.tmp";
    const fp = thunkFopen(test_path, "wb").?;
    const payload = "VodkaUE5Data";
    try std.testing.expectEqual(payload.len, thunkFwrite(payload.ptr, 1, payload.len, fp));
    try std.testing.expectEqual(@as(i32, 0), thunkFclose(fp));
    try std.testing.expectEqual(@as(i32, 0), thunkAccess(test_path, 0));

    var st = std.mem.zeroes(WinStat64);
    try std.testing.expectEqual(@as(i32, 0), thunkStat64(test_path, &st));
    try std.testing.expectEqual(@as(i64, payload.len), st.st_size);
    try std.testing.expectEqual(@as(i32, 0), thunkUnlink(test_path));

    // Aligned malloc / realloc / free
    const p1 = thunkAlignedMalloc(64, 64).?;
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p1) % 64);
    @as(*u64, @ptrCast(@alignCast(p1))).* = 0xDEADBEEFCAFEBABE;
    const p2 = thunkAlignedRealloc(p1, 256, 64).?;
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p2) % 64);
    try std.testing.expectEqual(@as(u64, 0xDEADBEEFCAFEBABE), @as(*const u64, @ptrCast(@alignCast(p2))).*);
    thunkAlignedFree(p2);

    // qsort + bsearch with Win64 comparator
    var nums = [_]i32{ 9, 2, 7, 1, 5, 3 };
    thunkQsort(&nums, nums.len, @sizeOf(i32), &testIntCmpWin64);
    try std.testing.expectEqualSlices(i32, &.{ 1, 2, 3, 5, 7, 9 }, &nums);
    const key: i32 = 7;
    const found = thunkBsearch(&key, &nums, nums.len, @sizeOf(i32), &testIntCmpWin64).?;
    try std.testing.expectEqual(@as(i32, 7), @as(*const i32, @ptrCast(@alignCast(found))).*);

    // div / ldiv / lldiv / gmtime64_s
    const d = thunkDiv(17, 5);
    try std.testing.expectEqual(@as(i32, 3), d.quot);
    try std.testing.expectEqual(@as(i32, 2), d.rem);
    var epoch: i64 = 0;
    var wtm = std.mem.zeroes(WinTm);
    try std.testing.expectEqual(@as(i32, 0), thunkGmtime64S(&wtm, &epoch));
    try std.testing.expectEqual(@as(i32, 70), wtm.tm_year);
}

fn testRunOnceInit(_: ?*anyopaque, param: ?*anyopaque, ctx: ?*?*anyopaque) callconv(win64_cc) u32 {
    const cnt: *u32 = @ptrCast(@alignCast(param.?));
    cnt.* += 1;
    if (ctx) |c| c.* = @ptrFromInt(0x12340);
    return 1;
}

test "Kernel32, Ntdll, OLE, Shlwapi, GDI32, DirectSound, XInput, D3D9 PIX, DWM, VCRuntime behaviors" {
    // RtlRunOnceExecuteOnce executes initializer exactly once
    var ro: usize = 0;
    var calls: u32 = 0;
    var out_ctx: ?*anyopaque = null;
    try std.testing.expectEqual(STATUS_SUCCESS, thunkRtlRunOnceExecuteOnce(&ro, &testRunOnceInit, &calls, &out_ctx));
    try std.testing.expectEqual(STATUS_SUCCESS, thunkRtlRunOnceExecuteOnce(&ro, &testRunOnceInit, &calls, &out_ctx));
    try std.testing.expectEqual(@as(u32, 1), calls);
    try std.testing.expectEqual(@as(usize, 0x12340), @intFromPtr(out_ctx.?));

    // RtlUTF8ToUnicodeN
    var u16_buf: [16]u16 = @splat(0);
    var u16_bytes: u32 = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, thunkRtlUTF8ToUnicodeN(&u16_buf, 32, &u16_bytes, "ABC", 3));
    try std.testing.expectEqual(@as(u32, 6), u16_bytes);
    try std.testing.expectEqualSlices(u16, &.{ 'A', 'B', 'C' }, u16_buf[0..3]);

    // CLSIDFromString
    const guid_w = [_:0]u16{ '{', '1', '2', '3', '4', '5', '6', '7', '8', '-', '9', 'A', 'B', 'C', '-', 'D', 'E', 'F', '0', '-', '1', '2', '3', '4', '-', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F', '0', '}' };
    var parsed_guid = std.mem.zeroes(Guid);
    try std.testing.expectEqual(S_OK, thunkCLSIDFromString(&guid_w, &parsed_guid));
    try std.testing.expectEqual(@as(u32, 0x12345678), parsed_guid.data1);
    try std.testing.expectEqual(@as(u16, 0x9ABC), parsed_guid.data2);
    try std.testing.expectEqual(@as(u16, 0xDEF0), parsed_guid.data3);
    try std.testing.expectEqual(@as(u8, 0xF0), parsed_guid.data4[7]);

    // PathCombineW + PathRemoveFileSpecW
    const dir_w = [_:0]u16{ 'C', ':', '\\', 'G', 'a', 'm', 'e' };
    const file_w = [_:0]u16{ 'b', 'i', 'n', '\\', 'a', '.', 'e', 'x', 'e' };
    var combined: [64]u16 = @splat(0);
    _ = thunkPathCombineW(&combined, &dir_w, &file_w);
    try std.testing.expectEqual(@as(usize, 17), utf16Len(@ptrCast(&combined)));
    try std.testing.expectEqual(@as(i32, 1), thunkPathRemoveFileSpecW(@ptrCast(&combined)));
    try std.testing.expectEqual(@as(usize, 11), utf16Len(@ptrCast(&combined)));

    // GDI32 CreateDIBSection + Region + DeleteObject
    var bmi = std.mem.zeroes(BitmapInfoHeader);
    bmi.biSize = @sizeOf(BitmapInfoHeader);
    bmi.biWidth = 16;
    bmi.biHeight = 16;
    bmi.biPlanes = 1;
    bmi.biBitCount = 32;
    var dib_bits: ?*anyopaque = null;
    const hbm = thunkCreateDIBSection(0, &bmi, 0, &dib_bits, 0, 0);
    try std.testing.expect(hbm != 0);
    try std.testing.expect(dib_bits != null);
    try std.testing.expectEqual(@as(i32, 1), thunkDeleteObject(hbm));

    const rgn = thunkCreateRectRgn(10, 20, 100, 200);
    try std.testing.expectEqual(@as(i32, 1), thunkPtInRegion(rgn, 50, 50));
    try std.testing.expectEqual(@as(i32, 0), thunkPtInRegion(rgn, 5, 50));
    try std.testing.expectEqual(@as(i32, 1), thunkDeleteObject(rgn));

    // DirectSound + DirectSoundCapture8 + XInput + D3D9 PIX + DWM
    var ds_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, thunkDirectSoundCreate8(null, &ds_ptr, null));
    const ds_obj: *DsDeviceObj = @ptrCast(@alignCast(ds_ptr.?));
    try std.testing.expectEqual(@as(u32, 0), ds_obj.vtbl.Release(ds_obj));

    var dsc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, thunkDirectSoundCaptureCreate8(null, &dsc_ptr, null));
    const dsc_obj: *DscDeviceObj = @ptrCast(@alignCast(dsc_ptr.?));
    var dsc_caps = [_]u32{ 16, 0, 0, 0 };
    try std.testing.expectEqual(S_OK, dsc_obj.vtbl.GetCaps(dsc_obj, &dsc_caps));
    try std.testing.expect(dsc_caps[2] != 0);
    try std.testing.expectEqual(@as(u32, 2), dsc_caps[3]);
    var dsc_desc: [40]u8 = @splat(0);
    std.mem.writeInt(u32, dsc_desc[0..4], 40, .little);
    std.mem.writeInt(u32, dsc_desc[8..12], 16000, .little);
    var dsc_buf_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, dsc_obj.vtbl.CreateCaptureBuffer(dsc_obj, &dsc_desc, &dsc_buf_ptr, null));
    const dsc_buf: *DscBufferObj = @ptrCast(@alignCast(dsc_buf_ptr.?));
    var dscb_caps = [_]u32{ 16, 0, 0, 0 };
    try std.testing.expectEqual(S_OK, dsc_buf.vtbl.GetCaps(dsc_buf, &dscb_caps));
    try std.testing.expectEqual(@as(u32, 16000), dscb_caps[2]);
    try std.testing.expectEqual(S_OK, dsc_buf.vtbl.Start(dsc_buf, 1));
    var cap_st: u32 = 0;
    try std.testing.expectEqual(S_OK, dsc_buf.vtbl.GetStatus(dsc_buf, &cap_st));
    try std.testing.expectEqual(@as(u32, 3), cap_st);
    var p1: ?*anyopaque = null;
    var l1: u32 = 0;
    try std.testing.expectEqual(S_OK, dsc_buf.vtbl.Lock(dsc_buf, 0, 1024, &p1, &l1, null, null, 0));
    try std.testing.expect(p1 != null);
    try std.testing.expectEqual(@as(u32, 1024), l1);
    try std.testing.expectEqual(S_OK, dsc_buf.vtbl.Unlock(dsc_buf, p1, l1, null, 0));
    try std.testing.expectEqual(S_OK, dsc_buf.vtbl.Stop(dsc_buf));
    try std.testing.expectEqual(@as(u32, 0), dsc_buf.vtbl.Release(dsc_buf));
    try std.testing.expectEqual(@as(u32, 0), dsc_obj.vtbl.Release(dsc_obj));

    var xi = std.mem.zeroes(XInputState);
    try std.testing.expectEqual(ERROR_DEVICE_NOT_CONNECTED, thunkXInputGetState(0, &xi));
    try std.testing.expectEqual(ERROR_DEVICE_NOT_CONNECTED, thunkXInputSetState(0, null));

    const d0 = thunkD3DPERF_BeginEvent(0, null);
    try std.testing.expectEqual(d0, thunkD3DPERF_EndEvent());
    var dwm_on: i32 = 0;
    try std.testing.expectEqual(S_OK, thunkDwmIsCompositionEnabled(&dwm_on));
    try std.testing.expectEqual(@as(i32, 1), dwm_on);
}

test "resolve and resolveOrdinal cover all named and ordinal exports" {
    const table = buildTable();
    const all_domains = [_]dll_domain.DllDomain{
        .ntdll, .kernel_advapi_sys, .user_imm_uia, .gdi_dwm, .ole_com_shell,
        .crt,   .winsock_net,       .audio_mm,     .xinput_hid, .dxgi_d3d,
    };
    for (&table) |entry| {
        const resolved = resolve(entry.name);
        try std.testing.expect(resolved != null);
        try std.testing.expectEqual(entry.addr, resolved.?);
        var domain_hit = false;
        for (all_domains) |d| {
            if (resolveForDomain(d, entry.name)) |addr| {
                try std.testing.expectEqual(entry.addr, addr);
                domain_hit = true;
                break;
            }
        }
        try std.testing.expect(domain_hit);
    }
    try std.testing.expect(resolve("__nonexistent_symbol__") == null);

    // DirectSound ordinals (Windows dsound.dll canonical export table)
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundCreate), resolveOrdinal("dsound.dll", 1).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundEnumerateA), resolveOrdinal("dsound.dll", 2).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundEnumerateW), resolveOrdinal("DSOUND.DLL", 3).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundCaptureCreate), resolveOrdinal("dsound.dll", 6).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundCaptureEnumerateA), resolveOrdinal("dsound.dll", 7).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundCaptureEnumerateW), resolveOrdinal("dsound", 8).?);
    try std.testing.expectEqual(@intFromPtr(&thunkGetDeviceID), resolveOrdinal("dsound.dll", 9).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundCreate8), resolveOrdinal("dsound.dll", 11).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDirectSoundCaptureCreate8), resolveOrdinal("dsound.dll", 12).?);
    try std.testing.expect(resolveOrdinal("dsound.dll", 99) == null);

    // XInput 1.3 ordinals
    try std.testing.expectEqual(@intFromPtr(&net_input_thunks.thunkXInputGetState), resolveOrdinal("xinput1_3.dll", 2).?);
    try std.testing.expectEqual(@intFromPtr(&net_input_thunks.thunkXInputSetState), resolveOrdinal("XINPUT1_3.DLL", 3).?);
    try std.testing.expect(resolveOrdinal("xinput1_3.dll", 99) == null);

    // OLEAUT32 #10
    try std.testing.expectEqual(@intFromPtr(&thunkVariantCopy), resolveOrdinal("oleaut32.dll", 10).?);
    try std.testing.expect(resolveOrdinal("oleaut32.dll", 999) == null);
    try std.testing.expect(resolveOrdinal("unknown.dll", 1) == null);
}
