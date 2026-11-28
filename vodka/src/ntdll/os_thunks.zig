// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 2: Vodka Win32 OS boundary thunks (File I/O, Heap, Virtual Memory, Multi-Threading
// with per-thread TEB64 + ARCH_SET_GS, and /dev/ntsync-accelerated synchronization waits).

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const virtual = @import("virtual.zig");
const teb = @import("teb.zig");
const proc_thunks = @import("proc_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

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
const O_CREAT: c_int = 0o100;
const O_EXCL: c_int = 0o200;
const O_TRUNC: c_int = 0o1000;
const O_CLOEXEC: c_int = 0o2000000;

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
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn lseek(fd: c_int, offset: i64, whence: c_int) i64;
extern "c" fn unlink(p: [*:0]const u8) c_int;
extern "c" fn mkdir(p: [*:0]const u8, mode: u32) c_int;
extern "c" fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: *Statx) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn getpid() c_int;
extern "c" fn pthread_create(thread: *PthreadT, attr: ?*const anyopaque, start_routine: PthreadStartFn, arg: ?*anyopaque) c_int;
extern "c" fn pthread_detach(thread: PthreadT) c_int;
extern "c" fn pthread_self() PthreadT;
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
};

const ThreadObj = struct {
    done: std.atomic.Value(u32),
    exit_code: std.atomic.Value(u32),
    start_addr: usize,
    param: u64,
    tid: u32,
};

const HandleSlot = union(enum) {
    empty,
    file: c_int,
    event: *EventObj,
    thread: *ThreadObj,
};

const MAX_HANDLES: usize = 512;
const HANDLE_BASE: usize = 0x200;

var g_lock = SpinLock{};
var g_handles: [MAX_HANDLES]HandleSlot = @splat(.empty);
var g_vm: ?virtual.VirtualMemory = null;
var g_next_tid = std.atomic.Value(u32).init(1000);
threadlocal var tls_last_error: u32 = 0;

fn getVm() *virtual.VirtualMemory {
    if (g_vm == null) g_vm = virtual.VirtualMemory.init(std.heap.c_allocator);
    return &g_vm.?;
}

fn allocSlot(slot: HandleSlot) usize {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_handles, 0..) |*entry, idx| {
        if (entry.* == .empty) {
            entry.* = slot;
            return HANDLE_BASE + idx * 4;
        }
    }
    return INVALID_HANDLE_VALUE;
}

fn getSlot(h: usize) ?HandleSlot {
    if (h < HANDLE_BASE or ((h - HANDLE_BASE) & 3) != 0) return null;
    const idx = (h - HANDLE_BASE) >> 2;
    if (idx >= MAX_HANDLES) return null;
    g_lock.lock();
    defer g_lock.unlock();
    return g_handles[idx];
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

pub fn thunkGetCurrentThreadId() callconv(win64_cc) u32 {
    return @truncate(pthread_self());
}

pub fn thunkExitProcess(code: u32) callconv(win64_cc) noreturn {
    _exit(@intCast(code & 0xff));
}

fn openWinPath(win_path: []const u8, access: u32, disp: u32) usize {
    const allocator = std.heap.c_allocator;
    const posix = path_mod.win32ToPosixAlloc(allocator, win_path, null) catch return INVALID_HANDLE_VALUE;
    defer allocator.free(posix);

    const want_r = (access & GENERIC_READ) != 0;
    const want_w = (access & GENERIC_WRITE) != 0;
    var flags: c_int = if (want_r and want_w) O_RDWR else if (want_w) O_WRONLY else O_RDONLY;
    flags |= O_CLOEXEC;
    switch (disp) {
        CREATE_NEW => flags |= O_CREAT | O_EXCL,
        CREATE_ALWAYS => flags |= O_CREAT | O_TRUNC,
        OPEN_EXISTING => {},
        OPEN_ALWAYS => flags |= O_CREAT,
        TRUNCATE_EXISTING => flags |= O_TRUNC,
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
    return openWinPath(utf8, access, disp);
}

pub fn thunkReadFile(
    hFile: usize,
    lpBuffer: ?[*]u8,
    nBytes: u32,
    lpRead: ?*u32,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    const buf = lpBuffer orelse return 0;
    const fd: c_int = if (hFile == 0x100) 0 else switch (getSlot(hFile) orelse return 0) {
        .file => |f| f,
        else => return 0,
    };
    const n = read(fd, buf, nBytes);
    if (n < 0) return 0;
    if (lpRead) |out| out.* = @intCast(n);
    return 1;
}

pub fn thunkWriteFile(
    hFile: usize,
    lpBuffer: ?[*]const u8,
    nBytes: u32,
    lpWritten: ?*u32,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    const buf = lpBuffer orelse return 0;
    const fd: c_int = if (hFile == 0x101) 1 else if (hFile == 0x102) 2 else switch (getSlot(hFile) orelse return 0) {
        .file => |f| f,
        else => return 0,
    };
    const n = write(fd, buf, nBytes);
    if (n < 0) return 0;
    if (lpWritten) |out| out.* = @intCast(n);
    return 1;
}

pub fn thunkSetFilePointer(hFile: usize, dist: i32, _: ?*i32, method: u32) callconv(win64_cc) u32 {
    const fd: c_int = switch (getSlot(hFile) orelse return 0xFFFFFFFF) {
        .file => |f| f,
        else => return 0xFFFFFFFF,
    };
    const res = lseek(fd, dist, @intCast(method));
    return if (res < 0) 0xFFFFFFFF else @intCast(res);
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
    if (h >= 0x4000 and h < 0x6000) return 1; // child process, thread, or semaphore handle
    if (h < HANDLE_BASE or ((h - HANDLE_BASE) & 3) != 0) return 0;
    const idx = (h - HANDLE_BASE) >> 2;
    if (idx >= MAX_HANDLES) return 0;
    g_lock.lock();
    const slot = g_handles[idx];
    g_handles[idx] = .empty;
    g_lock.unlock();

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
        .thread => |th| {
            // Only free once worker thread has finished.
            if (th.done.load(.acquire) != 0) std.heap.c_allocator.destroy(th);
            return 1;
        },
    }
}

// Heap & Virtual Memory
pub fn thunkGetProcessHeap() callconv(win64_cc) usize {
    return 0x1000;
}

pub fn thunkHeapCreate(_: u32, _: usize, _: usize) callconv(win64_cc) usize {
    return 0x1000;
}

pub fn thunkHeapAlloc(_: usize, flags: u32, bytes: usize) callconv(win64_cc) ?*anyopaque {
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
    g_lock.lock();
    defer g_lock.unlock();
    const pref = if (addr) |a| @intFromPtr(a) else 0;
    const reg = getVm().allocate(pref, size, alloc_type, protect) catch return null;
    return @ptrFromInt(reg.base);
}

pub fn thunkVirtualFree(addr: ?*anyopaque, _: usize, free_type: u32) callconv(win64_cc) i32 {
    const a = addr orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    getVm().freeRegion(@intFromPtr(a), free_type) catch return 0;
    return 1;
}

pub fn thunkVirtualProtect(addr: ?*anyopaque, size: usize, new_prot: u32, old_prot: ?*u32) callconv(win64_cc) i32 {
    const a = addr orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const old = getVm().protectRegion(@intFromPtr(a), size, new_prot) catch return 0;
    if (old_prot) |out| out.* = old;
    return 1;
}

var g_main_peb: u64 = 0;
var g_main_tls_ptr: u64 = 0;

pub fn setThreadInheritPebTls(peb_addr: u64, tls_ptr: u64) void {
    g_main_peb = peb_addr;
    g_main_tls_ptr = tls_ptr;
}

// Multi-Threading + Events + Waits
fn vodkaThreadTrampoline(raw_arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    const th: *ThreadObj = @ptrCast(@alignCast(raw_arg.?));
    var thread_teb = teb.Teb64{};
    thread_teb.tib.self = @intFromPtr(&thread_teb);
    thread_teb.client_id.unique_process = @intCast(getpid());
    thread_teb.client_id.unique_thread = th.tid;
    thread_teb.peb = g_main_peb;
    thread_teb.thread_local_storage_pointer = g_main_tls_ptr;
    _ = teb.setUserGsBase(&thread_teb);

    const rc = teb.callWin64_1(th.start_addr, th.param);
    th.exit_code.store(@truncate(rc), .release);
    th.done.store(1, .release);
    return null;
}

pub fn thunkCreateThread(
    _: ?*anyopaque,
    _: usize,
    start_addr: usize,
    param: u64,
    _: u32,
    out_tid: ?*u32,
) callconv(win64_cc) usize {
    const th = std.heap.c_allocator.create(ThreadObj) catch return 0;
    const tid = g_next_tid.fetchAdd(4, .monotonic);
    th.* = .{
        .done = std.atomic.Value(u32).init(0),
        .exit_code = std.atomic.Value(u32).init(0),
        .start_addr = start_addr,
        .param = param,
        .tid = tid,
    };
    const h = allocSlot(.{ .thread = th });
    if (h == INVALID_HANDLE_VALUE) {
        std.heap.c_allocator.destroy(th);
        return 0;
    }
    var pt: PthreadT = 0;
    if (pthread_create(&pt, null, vodkaThreadTrampoline, th) != 0) {
        _ = thunkCloseHandle(h);
        return 0;
    }
    _ = pthread_detach(pt);
    if (out_tid) |t| t.* = tid;
    return h;
}

pub fn thunkCreateEventA(_: ?*anyopaque, manual_reset: i32, init_state: i32, _: ?[*:0]const u8) callconv(win64_cc) usize {
    const ev = std.heap.c_allocator.create(EventObj) catch return 0;
    ev.* = .{
        .manual_reset = manual_reset != 0,
        .signaled = std.atomic.Value(u32).init(if (init_state != 0) 1 else 0),
    };
    const h = allocSlot(.{ .event = ev });
    if (h == INVALID_HANDLE_VALUE) {
        std.heap.c_allocator.destroy(ev);
        return 0;
    }
    return h;
}

pub fn thunkSetEvent(h: usize) callconv(win64_cc) i32 {
    switch (getSlot(h) orelse return 0) {
        .event => |ev| {
            ev.signaled.store(1, .release);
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

pub fn thunkSleep(ms: u32) callconv(win64_cc) void {
    const req = Timespec{
        .tv_sec = @intCast(ms / 1000),
        .tv_nsec = @intCast((ms % 1000) * 1_000_000),
    };
    _ = nanosleep(&req, null);
}

pub fn thunkWaitForSingleObject(h: usize, timeout_ms: u32) callconv(win64_cc) u32 {
    if (proc_thunks.isProcessHandle(h)) {
        return proc_thunks.waitProcessHandle(h, timeout_ms);
    }
    const slot = getSlot(h) orelse return WAIT_FAILED;
    var waited_ms: u32 = 0;
    while (true) {
        switch (slot) {
            .event => |ev| {
                if (ev.manual_reset) {
                    if (ev.signaled.load(.acquire) != 0) return WAIT_OBJECT_0;
                } else {
                    if (ev.signaled.cmpxchgStrong(1, 0, .acq_rel, .monotonic) == null) return WAIT_OBJECT_0;
                }
            },
            .thread => |th| {
                if (th.done.load(.acquire) != 0) return WAIT_OBJECT_0;
            },
            else => return WAIT_FAILED,
        }
        if (timeout_ms != INFINITE and waited_ms >= timeout_ms) return WAIT_TIMEOUT;
        const step = Timespec{ .tv_sec = 0, .tv_nsec = 1_000_000 }; // 1ms
        _ = nanosleep(&step, null);
        if (timeout_ms != INFINITE) waited_ms +|= 1;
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

pub fn thunkGetEnvironmentVariableA(name_c: ?[*:0]const u8, buf: ?[*]u8, size: u32) callconv(win64_cc) u32 {
    const n = name_c orelse return 0;
    const val_c = getenv(n) orelse {
        thunkSetLastError(203); // ERROR_ENVVAR_NOT_FOUND
        return 0;
    };
    const val = std.mem.span(val_c);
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
    const val_c = getenv(name_z.ptr) orelse {
        thunkSetLastError(203);
        return 0;
    };
    const val = std.mem.span(val_c);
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
        .{ "VirtualFree", @intFromPtr(&thunkVirtualFree) },
        .{ "VirtualProtect", @intFromPtr(&thunkVirtualProtect) },
        .{ "CreateThread", @intFromPtr(&thunkCreateThread) },
        .{ "CreateEventA", @intFromPtr(&thunkCreateEventA) },
        .{ "SetEvent", @intFromPtr(&thunkSetEvent) },
        .{ "ResetEvent", @intFromPtr(&thunkResetEvent) },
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

test "OS thunks map file, heap, event, and thread primitives" {
    try std.testing.expect(resolveOsThunk("CreateFileW") != null);
    try std.testing.expect(resolveOsThunk("CreateThread") != null);
    try std.testing.expect(resolveOsThunk("WaitForSingleObject") != null);
    try std.testing.expect(resolveOsThunk("HeapAlloc") != null);
    try std.testing.expect(resolveOsThunk("VirtualAlloc") != null);
}
