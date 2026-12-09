// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Real UCRT/MinGW C runtime startup thunks, Win32 process/sync/registry
// compatibility thunks, and NT native (ntdll.dll) thunks for libvodka_ntdll.so.
// Enables MinGW/MSVC/Zig-for-Windows PE64 executables (including Pisco's steam.exe)
// to initialize, spawn child Windows processes, and exit cleanly under Vodka.

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");
const proc_thunks = @import("proc_thunks.zig");
const reg_thunks = @import("reg_thunks.zig");
const syscall = @import("syscall.zig");
const cpu_topology = @import("cpu_topology.zig");
const virtual = @import("virtual.zig");
const loader = @import("loader.zig");
const win32_base_thunks = @import("win32_base_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const STATUS_SUCCESS: i32 = 0;
const STATUS_OBJECT_NAME_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0000034));
const STATUS_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0xC0000008));
const STATUS_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0xC000000D));
const STATUS_END_OF_FILE: i32 = @bitCast(@as(u32, 0xC0000011));
const STATUS_NO_MEMORY: i32 = @bitCast(@as(u32, 0xC0000017));
const STATUS_NOT_IMPLEMENTED: i32 = @bitCast(@as(u32, 0xC0000002));
const STATUS_PROCEDURE_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC000007A));
const STATUS_NO_MORE_FILES: i32 = @bitCast(@as(u32, 0x80000006));
const WAIT_OBJECT_0: u32 = 0x00000000;
const WAIT_TIMEOUT: u32 = 0x00000102;
const WAIT_FAILED: u32 = 0xFFFFFFFF;
const INFINITE: u32 = 0xFFFFFFFF;

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_RDWR: c_int = 2;
const O_CREAT: c_int = os_thunks.POSIX_O_CREAT;
const O_EXCL: c_int = os_thunks.POSIX_O_EXCL;
const O_TRUNC: c_int = os_thunks.POSIX_O_TRUNC;
const O_CLOEXEC: c_int = os_thunks.POSIX_O_CLOEXEC;

const AT_FDCWD: c_int = -100;
const AT_EMPTY_PATH: c_int = 0x1000;
const STATX_BASIC_STATS: u32 = 0x07ff;
const S_IFMT: u32 = 0o170000;
const S_IFDIR: u32 = 0o040000;
const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const PROT_EXEC: c_int = 4;
const MAP_PRIVATE: c_int = 2;
const MAP_SHARED: c_int = 1;
const MAP_ANONYMOUS: c_int = os_thunks.POSIX_MAP_ANON;
const MAP_FAILED: usize = std.math.maxInt(usize);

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

extern "c" fn malloc(size: usize) ?*anyopaque;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn setenv(name: [*:0]const u8, val: [*:0]const u8, overwrite: c_int) c_int;
extern "c" fn unsetenv(name: [*:0]const u8) c_int;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn pread(fd: c_int, buf: [*]u8, count: usize, offset: i64) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn pwrite(fd: c_int, buf: [*]const u8, count: usize, offset: i64) isize;
extern "c" fn fsync(fd: c_int) c_int;
extern "c" fn lseek(fd: c_int, offset: i64, whence: c_int) i64;
inline fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: anytype) c_int {
    return os_thunks.posixStatx(dirfd, pathname, flags, mask, @ptrCast(buf));
}
extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn munmap(addr: *anyopaque, len: usize) c_int;
extern "c" fn mkdir(path: [*:0]const u8, mode: u32) c_int;
extern "c" fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int;
extern "c" fn _exit(status: c_int) noreturn;
extern "c" fn getpid() c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn getcwd(buf: [*]u8, size: usize) ?[*:0]u8;
extern "c" fn chdir(path: [*:0]const u8) c_int;

extern var environ: [*:null]?[*:0]u8;

// ============================================================================
// Process argv / module path state (populated by vodka_main before PE entry)
// ============================================================================

const MAX_ARGV: usize = 128;
var g_argc: c_int = 1;
var g_argv_ptrs: [MAX_ARGV + 1]?[*:0]u8 = @splat(null);
var g_argv_ptr: [*]?[*:0]u8 = &g_argv_ptrs;
var g_default_arg0 = [_:0]u8{ 'v', 'o', 'd', 'k', 'a', '.', 'e', 'x', 'e' };
var g_module_path_w: [1024]u16 = @splat(0);
var g_module_path_len: usize = 0;
var g_current_peb: usize = 0;

pub fn setCurrentPeb(peb_addr: usize) void {
    g_current_peb = peb_addr;
}

pub fn getModuleFileNameWPtr() [*:0]const u16 {
    if (g_module_path_len == 0) {
        setModuleFileName("/windows/system32/vodka.exe");
    }
    return @ptrCast(&g_module_path_w);
}

var g_commode: c_int = 0;
var g_fmode: c_int = 0;
var g_environ_ptr: ?[*]?[*:0]u8 = null;

// Standard distillation proof benchmark: 80 US proof corresponds to 40% ABV,
// which is also the classic threshold around which grain-spirit clarity stabilizes.
const MAX_ATEXIT: usize = 64;
const AtExitFn = *const fn () callconv(win64_cc) void;
var g_atexit_fns: [MAX_ATEXIT]?AtExitFn = @splat(null);
var g_atexit_count: usize = 0;

pub fn setProcessArgv(args: []const [*:0]const u8) void {
    const allocator = std.heap.c_allocator;
    const count = @min(args.len, MAX_ARGV);
    if (count == 0) {
        g_argc = 1;
        g_argv_ptrs[0] = &g_default_arg0;
        g_argv_ptrs[1] = null;
        return;
    }
    for (0..count) |i| {
        const s = std.mem.span(args[i]);
        const dup = allocator.dupeSentinel(u8, s, 0) catch continue;
        g_argv_ptrs[i] = dup.ptr;
    }
    g_argv_ptrs[count] = null;
    g_argc = @intCast(count);
    g_argv_ptr = &g_argv_ptrs;
}

extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;

pub fn setModuleFileName(posix_path: []const u8) void {
    const allocator = std.heap.c_allocator;
    var resolved_buf: ?[*:0]u8 = null;
    defer if (resolved_buf) |rb| free(@ptrCast(rb));
    const abs_posix: []const u8 = blk: {
        if (posix_path.len > 0 and posix_path[0] != '/') {
            if (allocator.dupeSentinel(u8, posix_path, 0)) |z| {
                defer allocator.free(z);
                if (realpath(z.ptr, null)) |rp| {
                    resolved_buf = rp;
                    break :blk std.mem.span(rp);
                }
            } else |_| {}
        }
        break :blk posix_path;
    };
    const win_path = path_mod.posixToWin32Alloc(allocator, abs_posix, null) catch abs_posix;
    defer if (win_path.ptr != abs_posix.ptr) allocator.free(win_path);
    const n = @min(win_path.len, g_module_path_w.len - 1);
    for (0..n) |i| g_module_path_w[i] = win_path[i];
    g_module_path_w[n] = 0;
    g_module_path_len = n;
}

// ============================================================================
// Part 1: UCRT / MinGW C Runtime Startup & Stdio Thunks (Win64 ABI)
// ============================================================================

const InitTermFn = *const fn () callconv(win64_cc) void;
const InitTermEFn = *const fn () callconv(win64_cc) c_int;

pub fn thunkInitTerm(first: ?[*]const ?InitTermFn, last: ?[*]const ?InitTermFn) callconv(win64_cc) void {
    const a = first orelse return;
    const b = last orelse return;
    const start_addr = @intFromPtr(a);
    const end_addr = @intFromPtr(b);
    if (end_addr <= start_addr) return;
    const count = (end_addr - start_addr) / @sizeOf(?InitTermFn);
    for (0..count) |i| {
        if (a[i]) |fn_ptr| fn_ptr();
    }
}

pub fn thunkInitTermE(first: ?[*]const ?InitTermEFn, last: ?[*]const ?InitTermEFn) callconv(win64_cc) c_int {
    const a = first orelse return 0;
    const b = last orelse return 0;
    const start_addr = @intFromPtr(a);
    const end_addr = @intFromPtr(b);
    if (end_addr <= start_addr) return 0;
    const count = (end_addr - start_addr) / @sizeOf(?InitTermEFn);
    for (0..count) |i| {
        if (a[i]) |fn_ptr| {
            const rc = fn_ptr();
            if (rc != 0) return rc;
        }
    }
    return 0;
}

pub fn thunkPArc() callconv(win64_cc) *c_int {
    if (g_argv_ptrs[0] == null) {
        g_argc = 1;
        g_argv_ptrs[0] = &g_default_arg0;
        g_argv_ptrs[1] = null;
    }
    return &g_argc;
}

pub fn thunkPArgv() callconv(win64_cc) *[*]?[*:0]u8 {
    if (g_argv_ptrs[0] == null) {
        g_argc = 1;
        g_argv_ptrs[0] = &g_default_arg0;
        g_argv_ptrs[1] = null;
    }
    return &g_argv_ptr;
}

pub fn thunkPEnviron() callconv(win64_cc) *?[*]?[*:0]u8 {
    g_environ_ptr = @ptrCast(environ);
    return &g_environ_ptr;
}

pub fn thunkPCommode() callconv(win64_cc) *c_int {
    return &g_commode;
}

pub fn thunkPFmode() callconv(win64_cc) *c_int {
    return &g_fmode;
}

pub fn thunkConfigureNarrowArgv(_: c_int) callconv(win64_cc) c_int {
    return 0;
}

pub fn thunkInitializeNarrowEnvironment() callconv(win64_cc) c_int {
    g_environ_ptr = @ptrCast(environ);
    return 0;
}

pub fn thunkSetAppType(_: c_int) callconv(win64_cc) void {}
pub fn thunkSetNewMode(_: c_int) callconv(win64_cc) c_int {
    return 0;
}
pub fn thunkConfigThreadLocale(_: c_int) callconv(win64_cc) c_int {
    return 0;
}
pub fn thunkSetInvalidParamHandler(_: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    return null;
}
pub fn thunkSetUserMathErr(_: ?*anyopaque) callconv(win64_cc) void {}
pub fn thunkSehFilterExe(_: u32, _: ?*anyopaque) callconv(win64_cc) c_int {
    return 0;
}

pub fn thunkCrtAtExit(fn_ptr: ?AtExitFn) callconv(win64_cc) c_int {
    const f = fn_ptr orelse return -1;
    if (g_atexit_count < MAX_ATEXIT) {
        g_atexit_fns[g_atexit_count] = f;
        g_atexit_count += 1;
        return 0;
    }
    return -1;
}

pub fn thunkCExit() callconv(win64_cc) void {
    while (g_atexit_count > 0) {
        g_atexit_count -= 1;
        if (g_atexit_fns[g_atexit_count]) |f| f();
        g_atexit_fns[g_atexit_count] = null;
    }
}

pub fn thunkCrtExit(code: c_int) callconv(win64_cc) noreturn {
    thunkCExit();
    os_thunks.runExitCleanup();
    _exit(code & 0xff);
}

pub fn thunkCrtQuickExit(code: c_int) callconv(win64_cc) noreturn {
    os_thunks.runExitCleanup();
    _exit(code & 0xff);
}

pub fn thunkCrtAbort() callconv(win64_cc) noreturn {
    if (std.c.getenv("VODKA_TRACE_THUNK") != null) {
        std.debug.print("vodka-exit3: abort() rip=0x{x}\n", .{@returnAddress()});
    }
    os_thunks.runExitCleanup();
    _exit(3);
}

pub fn thunkCrtGetenv(name: ?[*:0]const u8) callconv(win64_cc) ?[*:0]const u8 {
    const n = name orelse return null;
    if (getenv(n)) |v| return v;
    if (os_thunks.fallbackWinEnvVar(std.mem.span(n))) |fb| return fb.ptr;
    return null;
}

pub fn thunkCrtMalloc(sz: usize) callconv(win64_cc) ?*anyopaque {
    return malloc(@max(sz, 1));
}

pub fn thunkCrtFree(ptr: ?*anyopaque) callconv(win64_cc) void {
    if (ptr) |p| free(p);
}

const stdio_linux = struct {
    extern "c" var stdin: ?*anyopaque;
    extern "c" var stdout: ?*anyopaque;
    extern "c" var stderr: ?*anyopaque;
};
const stdio_bsd = struct {
    extern "c" var __stdinp: ?*anyopaque;
    extern "c" var __stdoutp: ?*anyopaque;
    extern "c" var __stderrp: ?*anyopaque;
};
fn hostStdin() ?*anyopaque {
    return if (builtin.os.tag == .freebsd) stdio_bsd.__stdinp else stdio_linux.stdin;
}
fn hostStdout() ?*anyopaque {
    return if (builtin.os.tag == .freebsd) stdio_bsd.__stdoutp else stdio_linux.stdout;
}
fn hostStderr() ?*anyopaque {
    return if (builtin.os.tag == .freebsd) stdio_bsd.__stderrp else stdio_linux.stderr;
}
extern "c" fn fileno(stream: ?*anyopaque) c_int;

pub fn thunkAcrtIobFunc(idx: u32) callconv(win64_cc) ?*anyopaque {
    return switch (idx) {
        0 => hostStdin(),
        1 => hostStdout(),
        2 => hostStderr(),
        else => hostStdout(),
    };
}

fn streamToFd(stream: ?*anyopaque) c_int {
    const s = stream orelse return 1;
    if (s == hostStdin()) return 0;
    if (s == hostStdout()) return 1;
    if (s == hostStderr()) return 2;
    const fd = fileno(s);
    return if (fd >= 0) fd else 1;
}

pub fn thunkCrtFflush(_: ?*anyopaque) callconv(win64_cc) c_int {
    return 0;
}

pub fn thunkCrtSetvbuf(_: ?*anyopaque, _: ?[*]u8, _: c_int, _: usize) callconv(win64_cc) c_int {
    return 0;
}

pub fn thunkCrtFwrite(ptr: ?[*]const u8, size: usize, nmemb: usize, stream: ?*anyopaque) callconv(win64_cc) usize {
    const p = ptr orelse return 0;
    const total = size * nmemb;
    if (total == 0) return 0;
    const fd = streamToFd(stream);
    const n = write(fd, p, total);
    if (n <= 0) return 0;
    return @divTrunc(@as(usize, @intCast(n)), @max(size, 1));
}

pub fn thunkStdioCommonVfprintf(_: u64, stream: ?*anyopaque, fmt: ?[*:0]const u8, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) c_int {
    const f = fmt orelse return 0;
    const s = std.mem.span(f);
    const fd = streamToFd(stream);
    _ = write(fd, s.ptr, s.len);
    return @intCast(s.len);
}

// ============================================================================
// Part 2: Win32 Compatibility Thunks (Filesystem, Events, Semaphores, Registry)
// ============================================================================

const NamedEventEntry = struct {
    in_use: bool = false,
    handle: usize = 0,
    name: [256]u8 = @splat(0),
    name_len: usize = 0,
};

const SemaphoreObj = struct {
    count: std.atomic.Value(i32),
    max_count: i32,
};

var g_named_events_lock: std.atomic.Value(u8) = std.atomic.Value(u8).init(0);
var g_named_events: [256]NamedEventEntry = @splat(.{});
var g_semaphores: [64]?*SemaphoreObj = @splat(null);
const SEM_HANDLE_BASE: usize = 0x5000;

fn lockNamedEvents() void {
    while (g_named_events_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}
fn unlockNamedEvents() void {
    g_named_events_lock.store(0, .release);
}

pub fn thunkCreateDirectoryW(name_w: ?[*:0]const u16, _: ?*anyopaque) callconv(win64_cc) i32 {
    const w = name_w orelse return 0;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return 0;
    defer std.heap.c_allocator.free(utf8);
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, utf8, null) catch return 0;
    defer std.heap.c_allocator.free(posix);
    const ok: i32 = if (mkdir(posix.ptr, 0o755) == 0) 1 else 0;
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: CreateDirectoryW(\"{s}\") -> {d}\n", .{ utf8, ok });
    }
    return ok;
}

pub fn thunkCreateSymbolicLinkA(link_c: ?[*:0]const u8, target_c: ?[*:0]const u8, _: u32) callconv(win64_cc) u8 {
    const l = link_c orelse return 0;
    const t = target_c orelse return 0;
    const allocator = std.heap.c_allocator;
    const link_p = path_mod.win32ToPosixAlloc(allocator, std.mem.span(l), null) catch return 0;
    defer allocator.free(link_p);
    const target_p = path_mod.win32ToPosixAlloc(allocator, std.mem.span(t), null) catch return 0;
    defer allocator.free(target_p);
    return if (symlink(target_p.ptr, link_p.ptr) == 0) 1 else 0;
}

pub fn thunkSetEnvironmentVariableW(name_w: ?[*:0]const u16, val_w: ?[*:0]const u16) callconv(win64_cc) i32 {
    const nw = name_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const name_u = path_mod.utf16ZToUtf8Alloc(allocator, nw) catch return 0;
    defer allocator.free(name_u);
    const name_z = allocator.dupeSentinel(u8, name_u, 0) catch return 0;
    defer allocator.free(name_z);
    if (val_w) |vw| {
        const val_u = path_mod.utf16ZToUtf8Alloc(allocator, vw) catch return 0;
        defer allocator.free(val_u);
        const val_z = allocator.dupeSentinel(u8, val_u, 0) catch return 0;
        defer allocator.free(val_z);
        return if (setenv(name_z.ptr, val_z.ptr, 1) == 0) 1 else 0;
    }
    return if (unsetenv(name_z.ptr) == 0) 1 else 0;
}

pub fn thunkGetModuleFileNameW(h_mod: usize, buf: ?[*]u16, n_size: u32) callconv(win64_cc) u32 {
    const dst = buf orelse return 0;
    if (n_size == 0) return 0;
    if (!loader.isMainExecutableHandle(h_mod)) {
        var mod_buf: [1024]u8 = undefined;
        if (loader.resolveModuleDosPath(h_mod, &mod_buf)) |mod_len| {
            const copy_len = @min(mod_len, @as(usize, n_size) - 1);
            for (0..copy_len) |i| dst[i] = mod_buf[i];
            dst[copy_len] = 0;
            if (copy_len < mod_len) {
                os_thunks.thunkSetLastError(122); // ERROR_INSUFFICIENT_BUFFER
                return n_size;
            }
            if (std.c.getenv("VODKA_TRACE_API") != null) {
                std.debug.print("vodka-api: GetModuleFileNameW(0x{x}) -> \"{s}\"\n", .{ h_mod, mod_buf[0..copy_len] });
            }
            return @intCast(copy_len);
        }
        if (loader.hasActiveLoader()) {
            os_thunks.thunkSetLastError(126); // ERROR_MOD_NOT_FOUND
            if (std.c.getenv("VODKA_TRACE_API") != null) {
                std.debug.print("vodka-api: GetModuleFileNameW(0x{x}) -> ERROR_MOD_NOT_FOUND\n", .{h_mod});
            }
            return 0;
        }
    }
    if (g_module_path_len == 0) {
        setModuleFileName("/windows/system32/vodka.exe");
    }
    const copy_len = @min(g_module_path_len, @as(usize, n_size) - 1);
    for (0..copy_len) |i| dst[i] = g_module_path_w[i];
    dst[copy_len] = 0;
    if (copy_len < g_module_path_len) {
        os_thunks.thunkSetLastError(122);
        return n_size;
    }
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetModuleFileNameW(0x{x}) -> main len={d}\n", .{ h_mod, copy_len });
    }
    return @intCast(copy_len);
}

pub fn thunkGetProcessId(h: usize) callconv(win64_cc) u32 {
    if (proc_thunks.getProcessPid(h)) |pid| return pid;
    return @intCast(@max(getpid(), 1));
}

pub fn thunkCreateEventW(sec: ?*anyopaque, manual_reset: i32, init_state: i32, name_w: ?[*:0]const u16) callconv(win64_cc) usize {
    if (name_w) |nw| {
        const allocator = std.heap.c_allocator;
        if (path_mod.utf16ZToUtf8Alloc(allocator, nw)) |utf8| {
            defer allocator.free(utf8);
            lockNamedEvents();
            defer unlockNamedEvents();
            for (&g_named_events) |*e| {
                if (e.in_use and e.name_len == utf8.len and std.mem.eql(u8, e.name[0..e.name_len], utf8)) {
                    os_thunks.thunkSetLastError(183); // ERROR_ALREADY_EXISTS
                    return e.handle;
                }
            }
            const h = os_thunks.thunkCreateEventA(sec, manual_reset, init_state, null);
            if (h != 0) {
                for (&g_named_events) |*e| {
                    if (!e.in_use) {
                        e.in_use = true;
                        e.handle = h;
                        const n = @min(utf8.len, e.name.len - 1);
                        @memcpy(e.name[0..n], utf8[0..n]);
                        e.name_len = n;
                        break;
                    }
                }
            }
            return h;
        } else |_| {}
    }
    return os_thunks.thunkCreateEventA(sec, manual_reset, init_state, null);
}

pub fn thunkOpenEventW(_: u32, _: i32, name_w: ?[*:0]const u16) callconv(win64_cc) usize {
    const nw = name_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const utf8 = path_mod.utf16ZToUtf8Alloc(allocator, nw) catch return 0;
    defer allocator.free(utf8);
    lockNamedEvents();
    defer unlockNamedEvents();
    for (&g_named_events) |*e| {
        if (e.in_use and e.name_len == utf8.len and std.mem.eql(u8, e.name[0..e.name_len], utf8)) {
            return e.handle;
        }
    }
    os_thunks.thunkSetLastError(2); // ERROR_FILE_NOT_FOUND
    return 0;
}

pub fn thunkOpenEventA(_: u32, _: i32, name_a: ?[*:0]const u8) callconv(win64_cc) usize {
    const na = name_a orelse return 0;
    const utf8 = std.mem.span(na);
    lockNamedEvents();
    defer unlockNamedEvents();
    for (&g_named_events) |*e| {
        if (e.in_use and e.name_len == utf8.len and std.mem.eql(u8, e.name[0..e.name_len], utf8)) {
            return e.handle;
        }
    }
    os_thunks.thunkSetLastError(2); // ERROR_FILE_NOT_FOUND
    return 0;
}

pub fn thunkCreateSemaphoreW(_: ?*anyopaque, init_count: i32, max_count: i32, _: ?[*:0]const u16) callconv(win64_cc) usize {
    return os_thunks.createSemaphoreHandle(init_count, max_count);
}

pub fn thunkReleaseSemaphore(h: usize, release_count: i32, prev_count: ?*i32) callconv(win64_cc) i32 {
    return os_thunks.releaseSemaphoreHandle(h, release_count, prev_count);
}

fn tryAcquireHandle(h: usize) bool {
    if (proc_thunks.isProcessHandle(h)) {
        return proc_thunks.waitProcessHandle(h, 0) == WAIT_OBJECT_0;
    }
    return os_thunks.thunkWaitForSingleObject(h, 0) == WAIT_OBJECT_0;
}

pub fn thunkWaitForMultipleObjects(count: u32, handles_ptr: ?[*]const usize, wait_all: i32, timeout_ms: u32) callconv(win64_cc) u32 {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.wfmo, os_thunks.profNowNs() -| t0);
    const handles = handles_ptr orelse return WAIT_FAILED;
    if (count == 0 or count > 64) return WAIT_FAILED;
    if (count == 1) {
        return os_thunks.thunkWaitForSingleObject(handles[0], timeout_ms);
    }

    var done_mask: u64 = 0;
    const all_mask: u64 = if (count == 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(count)) - 1;
    const start_ms: u64 = if (timeout_ms != 0) blk: {
        var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
        _ = clock_gettime(os_thunks.POSIX_CLOCK_MONOTONIC, &ts);
        break :blk @as(u64, @intCast(@max(ts.tv_sec, 0))) * 1000 + @as(u64, @intCast(@max(ts.tv_nsec, 0))) / 1_000_000;
    } else 0;
    var stall_logged = false;

    os_thunks.beginMultiWait();
    defer os_thunks.endMultiWait();

    while (true) {
        const epoch_snap = os_thunks.loadMultiWaitEpoch();
        for (0..count) |i| {
            const bit = @as(u64, 1) << @intCast(i);
            if ((done_mask & bit) != 0) continue;
            if (tryAcquireHandle(handles[i])) {
                if (wait_all == 0) return WAIT_OBJECT_0 + @as(u32, @intCast(i));
                done_mask |= bit;
            }
        }
        if (wait_all != 0 and done_mask == all_mask) return WAIT_OBJECT_0;
        if (timeout_ms == 0) return WAIT_TIMEOUT;

        var ts_now: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
        _ = clock_gettime(os_thunks.POSIX_CLOCK_MONOTONIC, &ts_now);
        const now_ms: u64 = @as(u64, @intCast(@max(ts_now.tv_sec, 0))) * 1000 + @as(u64, @intCast(@max(ts_now.tv_nsec, 0))) / 1_000_000;
        const elapsed_ms = now_ms -| start_ms;

        if (timeout_ms != INFINITE and elapsed_ms >= timeout_ms) return WAIT_TIMEOUT;
        if (timeout_ms == INFINITE and !stall_logged and elapsed_ms >= 3000 and os_thunks.traceShutdownEnabled() and (os_thunks.isShuttingDown() or os_thunks.isMainThread())) {
            stall_logged = true;
            std.debug.print("vodka-wait-multi: >3s count={d} wait_all={d} h0=0x{x} tid={d} ret=0x{x}\n", .{
                count, wait_all, handles[0], os_thunks.thunkGetCurrentThreadId(), @returnAddress(),
            });
        }
        const rem_ms: u32 = if (timeout_ms == INFINITE)
            100 // bounded wakeup for external process handles or shutdown tracing
        else
            @intCast(@min(timeout_ms - elapsed_ms, 100));
        os_thunks.waitMultiEpoch(epoch_snap, rem_ms);
    }
}

pub fn thunkFreeConsole() callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetConsoleCtrlHandler(_: ?*anyopaque, _: i32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetUnhandledExceptionFilter(_: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    return null;
}

pub const MemoryBasicInfo = extern struct {
    BaseAddress: usize,
    AllocationBase: usize,
    AllocationProtect: u32,
    PartitionId: u16,
    _pad0: u16,
    RegionSize: usize,
    State: u32,
    Protect: u32,
    Type: u32,
    _pad1: u32,
};

extern "c" fn close(fd: c_int) c_int;

fn parseHexSlice(s: []const u8) ?usize {
    if (s.len == 0) return null;
    var val: usize = 0;
    for (s) |c| {
        const d: usize = if (c >= '0' and c <= '9')
            c - '0'
        else if (c >= 'a' and c <= 'f')
            c - 'a' + 10
        else if (c >= 'A' and c <= 'F')
            c - 'A' + 10
        else
            return null;
        val = (val << 4) | d;
    }
    return val;
}

fn permsToWinProtect(perms: []const u8) u32 {
    if (perms.len < 3) return 0x01;
    const r = perms[0] == 'r';
    const w = perms[1] == 'w';
    const x = perms[2] == 'x';
    if (x and w) return 0x40; // PAGE_EXECUTE_READWRITE
    if (x and r) return 0x20; // PAGE_EXECUTE_READ
    if (x) return 0x10; // PAGE_EXECUTE
    if (w) return 0x04; // PAGE_READWRITE
    if (r) return 0x02; // PAGE_READONLY
    return 0x01; // PAGE_NOACCESS
}

pub const ImageBaseLookupFn = *const fn (usize) ?usize;
var g_image_base_lookup: ?ImageBaseLookupFn = null;

pub fn setImageBaseLookup(cb: ?ImageBaseLookupFn) void {
    g_image_base_lookup = cb;
}

const VmaEntry = struct {
    start: usize,
    end: usize,
    prot: u32,
    shared: bool,
};

const VmaSpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    fn lock(self: *VmaSpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) std.atomic.spinLoopHint();
    }
    fn unlock(self: *VmaSpinLock) void {
        self.state.store(0, .release);
    }
};

var g_vma_lock = VmaSpinLock{};
var g_vma_list: std.ArrayList(VmaEntry) = .empty;
var g_vma_epoch: u32 = 0;
var g_vma_refresh_ms: i64 = 0;

fn nowMonoMsLocal() i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(1, &ts);
    return ts.tv_sec * 1000 + @divTrunc(ts.tv_nsec, 1_000_000);
}

fn refreshVmaCacheLocked(now_ms: i64, cur_epoch: u32) bool {
    if (builtin.os.tag == .freebsd) {
        const list = os_thunks.collectExternalVmasFreeBSD(std.heap.c_allocator) orelse return false;
        defer std.heap.c_allocator.free(list);
        g_vma_list.clearRetainingCapacity();
        for (list) |entry| {
            const r = (entry.prot & 1) != 0;
            const w = (entry.prot & 2) != 0;
            const x = (entry.prot & 4) != 0;
            const win_p: u32 = if (x and w) 0x40 else if (x and r) 0x20 else if (x) 0x10 else if (w) 0x04 else if (r) 0x02 else 0x01;
            g_vma_list.append(std.heap.c_allocator, .{
                .start = entry.start,
                .end = entry.end,
                .prot = win_p,
                .shared = entry.shared,
            }) catch {};
        }
        g_vma_epoch = cur_epoch;
        g_vma_refresh_ms = now_ms;
        return g_vma_list.items.len > 0;
    }
    const fd = open("/proc/self/maps", 0);
    if (fd < 0) return false;
    defer _ = close(fd);

    g_vma_list.clearRetainingCapacity();
    var line_buf: [512]u8 = undefined;
    var line_len: usize = 0;
    var tmp: [16384]u8 = undefined;
    while (true) {
        const n = read(fd, &tmp, tmp.len);
        if (n <= 0) break;
        for (tmp[0..@intCast(n)]) |c| {
            if (c == '\n') {
                const line = line_buf[0..line_len];
                if (line.len >= 10) {
                    if (std.mem.indexOfScalar(u8, line, '-')) |dash| {
                        if (std.mem.indexOfScalarPos(u8, line, dash + 1, ' ')) |sp1| {
                            const start = parseHexSlice(line[0..dash]) orelse 0;
                            const end = parseHexSlice(line[dash + 1 .. sp1]) orelse 0;
                            if (end > start) {
                                const perms_end = @min(sp1 + 5, line.len);
                                const perms = line[sp1 + 1 .. perms_end];
                                g_vma_list.append(std.heap.c_allocator, .{
                                    .start = start,
                                    .end = end,
                                    .prot = permsToWinProtect(perms),
                                    .shared = perms.len >= 4 and perms[3] == 's',
                                }) catch {};
                            }
                        }
                    }
                }
                line_len = 0;
            } else if (line_len < line_buf.len) {
                line_buf[line_len] = c;
                line_len += 1;
            }
        }
    }
    g_vma_epoch = cur_epoch;
    g_vma_refresh_ms = now_ms;
    return g_vma_list.items.len > 0;
}

pub fn thunkVirtualQuery(addr: ?*const anyopaque, out_buf: ?*MemoryBasicInfo, len: usize) callconv(win64_cc) usize {
    const buf = out_buf orelse return 0;
    if (len < @sizeOf(MemoryBasicInfo)) return 0;
    const a = if (addr) |p| @intFromPtr(p) & ~@as(usize, 0xFFF) else 0;

    // Cached O(log N) binary search over /proc/self/maps (refreshed on VM mutation or 20ms TTL)
    // so Boehm GC / IL2CPP address-space walks complete in <1ms even with thousands of VMAs.
    g_vma_lock.lock();
    defer g_vma_lock.unlock();

    const cur_epoch = os_thunks.g_vm_epoch.load(.acquire);
    const now_ms = nowMonoMsLocal();
    const have_cache = if (g_vma_list.items.len == 0 or g_vma_epoch != cur_epoch or (now_ms - g_vma_refresh_ms) >= 20)
        refreshVmaCacheLocked(now_ms, cur_epoch)
    else
        true;

    if (have_cache) {
        const items = g_vma_list.items;
        // Binary search for the first VMA with entry.end > a.
        var lo: usize = 0;
        var hi: usize = items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (items[mid].end <= a) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        if (lo >= items.len) {
            // Above all mappings -> end of user space.
            return 0;
        }
        const entry = items[lo];
        if (a < entry.start) {
            buf.* = .{
                .BaseAddress = a,
                .AllocationBase = 0,
                .AllocationProtect = 0,
                .PartitionId = 0,
                ._pad0 = 0,
                .RegionSize = entry.start - a,
                .State = 0x10000, // MEM_FREE
                .Protect = 0x01, // PAGE_NOACCESS
                .Type = 0,
                ._pad1 = 0,
            };
            return @sizeOf(MemoryBasicInfo);
        }

        var prot = entry.prot;
        var state: u32 = if (prot == 0x01) 0x2000 else 0x1000; // MEM_RESERVE vs MEM_COMMIT
        var alloc_base: usize = entry.start;
        var region_size: usize = entry.end - a;
        var mem_type: u32 = if (entry.shared) 0x40000 else 0x20000;

        if (g_image_base_lookup) |lookup| {
            if (lookup(a)) |img_base| {
                alloc_base = img_base;
                mem_type = 0x1000000; // MEM_IMAGE
            }
        }

        // Clamp queries inside registered Win32/Vodka thread stacks strictly to [low, high)
        // and expose [guard_low, low) as PAGE_NOACCESS even if an adjacent native library
        // thread created a Linux 6.13+ MADV_GUARD_INSTALL stack that merged with this VMA.
        if (os_thunks.lookupThreadStackBounds(a)) |tb| {
            if (a < tb.low) {
                prot = 0x01; // PAGE_NOACCESS
                state = 0x2000; // MEM_RESERVE
                alloc_base = tb.guard_low;
                region_size = tb.low - a;
            } else {
                alloc_base = tb.low;
                region_size = @min(region_size, tb.high - a);
            }
        } else {
            // Linux 6.13+ / glibc 2.41+ installs thread stack guard pages using MADV_GUARD_INSTALL
            // without splitting the VMA in /proc/self/maps (0x801000 rw-p with a 4 KiB guard page
            // at `start`). Report that bottom guard page as PAGE_NOACCESS / MEM_RESERVE so callers
            // such as Boehm GC never read into a PTE guard marker.
            const vma_len = entry.end - entry.start;
            const is_guarded_stack_vma = mem_type == 0x20000 and prot == 0x04 and
                vma_len >= 0x101000 and (vma_len & 0xFFFF) == 0x1000 and (entry.end & 0xFFFF) == 0;
            if (is_guarded_stack_vma and a < entry.start + 0x1000) {
                prot = 0x01; // PAGE_NOACCESS
                state = 0x2000; // MEM_RESERVE
                region_size = (entry.start + 0x1000) - a;
            }
        }

        buf.* = .{
            .BaseAddress = a,
            .AllocationBase = alloc_base,
            .AllocationProtect = prot,
            .PartitionId = 0,
            ._pad0 = 0,
            .RegionSize = region_size,
            .State = state,
            .Protect = prot,
            .Type = mem_type,
            ._pad1 = 0,
        };
        return @sizeOf(MemoryBasicInfo);
    }

    // Fallback when /proc/self/maps is unavailable
    buf.* = .{
        .BaseAddress = a,
        .AllocationBase = a,
        .AllocationProtect = 0x04,
        .PartitionId = 0,
        ._pad0 = 0,
        .RegionSize = 0x10000,
        .State = 0x1000,
        .Protect = 0x04,
        .Type = 0x20000,
        ._pad1 = 0,
    };
    return @sizeOf(MemoryBasicInfo);
}

pub fn thunkVirtualQueryEx(_: usize, addr: ?*const anyopaque, out_buf: ?*MemoryBasicInfo, len: usize) callconv(win64_cc) usize {
    return thunkVirtualQuery(addr, out_buf, len);
}

pub fn thunkGetThreadDesktop(_: u32) callconv(win64_cc) usize {
    return 0xD001;
}
pub fn thunkSetUserObjectInformationA(_: usize, _: i32, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkRegSetKeyValueW(
    hkey: usize,
    subkey_w: ?[*:0]const u16,
    val_name_w: ?[*:0]const u16,
    val_type: u32,
    data: ?[*]const u8,
    cb_data: u32,
) callconv(win64_cc) i32 {
    var opened: usize = hkey;
    var need_close = false;
    if (subkey_w) |sk| {
        var disp: u32 = 0;
        const rc = reg_thunks.thunkRegCreateKeyExW(hkey, sk, 0, null, 0, 0xF003F, null, &opened, &disp);
        if (rc != 0) return rc;
        need_close = true;
    }
    const set_rc = reg_thunks.thunkRegSetValueExW(opened, val_name_w, 0, val_type, data, cb_data);
    if (need_close) _ = reg_thunks.thunkRegCloseKey(opened);
    return set_rc;
}

pub fn thunkRegDeleteTreeW(_: usize, _: ?[*:0]const u16) callconv(win64_cc) i32 {
    return 0; // ERROR_SUCCESS
}

pub fn thunkRegDeleteTreeA(_: usize, _: ?[*:0]const u8) callconv(win64_cc) i32 {
    return 0; // ERROR_SUCCESS
}

pub fn thunkMsiConfigureProductExW(_: ?[*:0]const u16, _: i32, _: i32, _: ?[*:0]const u16) callconv(win64_cc) u32 {
    return 0; // ERROR_SUCCESS
}

pub fn thunkVodkaGetDosFileName(unix_path: ?[*:0]const u8) callconv(win64_cc) ?[*:0]u16 {
    const up = unix_path orelse return null;
    const allocator = std.heap.c_allocator;
    const win_utf8 = path_mod.posixToWin32Alloc(allocator, std.mem.span(up), null) catch return null;
    defer allocator.free(win_utf8);
    const bytes_needed = (win_utf8.len + 1) * @sizeOf(u16);
    const raw = malloc(bytes_needed) orelse return null;
    const out: [*]u16 = @ptrCast(@alignCast(raw));
    for (win_utf8, 0..) |c, i| out[i] = c;
    out[win_utf8.len] = 0;
    return @ptrCast(out);
}

// ============================================================================
// Part 3: NT Native (ntdll.dll) Thunks for Zig/Win32 PE64 stdlib
// ============================================================================

pub fn thunkRtlExitUserProcess(code: u32) callconv(win64_cc) noreturn {
    os_thunks.runExitCleanup();
    _exit(@intCast(code & 0xff));
}

pub fn thunkRtlGetSystemTimePrecise() callconv(win64_cc) i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(0, &ts); // CLOCK_REALTIME
    // Windows FILETIME epoch: 100ns ticks since 1601-01-01
    return (@as(i64, ts.tv_sec) + 11644473600) * 10_000_000 + @divTrunc(ts.tv_nsec, 100);
}

pub fn thunkRtlGetCurrentDirectoryU(buf_bytes: u32, buf: ?[*]u16) callconv(win64_cc) u32 {
    var cwd_buf: [2048]u8 = @splat(0);
    if (getcwd(&cwd_buf, cwd_buf.len) == null) return 0;
    const cwd = std.mem.span(@as([*:0]const u8, @ptrCast(&cwd_buf)));
    const win_path = path_mod.posixToWin32Alloc(std.heap.c_allocator, cwd, null) catch return 0;
    defer std.heap.c_allocator.free(win_path);
    const needed_bytes: u32 = @intCast((win_path.len + 1) * 2);
    if (buf == null or buf_bytes < needed_bytes) return needed_bytes;
    for (win_path, 0..) |c, i| buf.?[i] = c;
    buf.?[win_path.len] = 0;
    return @intCast(win_path.len * 2);
}

pub const UnicodeString = extern struct {
    length: u16,
    max_length: u16,
    _pad: u32 = 0,
    buffer: ?[*]const u16,
};

pub const AnsiString = extern struct {
    length: u16,
    max_length: u16,
    _pad: u32 = 0,
    buffer: ?[*]const u8,
};

const ObjectAttributes = extern struct {
    length: u32,
    _pad0: u32 = 0,
    root_directory: usize,
    object_name: ?*const UnicodeString,
    attributes: u32,
    _pad1: u32 = 0,
    security_descriptor: ?*anyopaque,
    security_qos: ?*anyopaque,
};

const IoStatusBlock = extern struct {
    status: i32,
    _pad: u32 = 0,
    information: usize,
};

const FileBasicInformation = extern struct {
    creation_time: i64,
    last_access_time: i64,
    last_write_time: i64,
    change_time: i64,
    file_attributes: u32,
    _pad: u32 = 0,
};

const FileStandardInformation = extern struct {
    allocation_size: i64,
    end_of_file: i64,
    number_of_links: u32,
    delete_pending: u8,
    directory: u8,
    _pad: u16 = 0,
};

const ProcessBasicInformation = extern struct {
    exit_status: i32,
    _pad0: u32 = 0,
    peb_base_address: usize,
    affinity_mask: usize,
    base_priority: i32,
    _pad1: u32 = 0,
    unique_process_id: usize,
    inherited_from_pid: usize,
};

const SystemBasicInformation = extern struct {
    reserved: u32,
    timer_resolution: u32,
    page_size: u32,
    number_of_physical_pages: u32,
    lowest_physical_page_number: u32,
    highest_physical_page_number: u32,
    allocation_granularity: u32,
    minimum_user_mode_address: usize,
    maximum_user_mode_address: usize,
    active_processors_affinity_mask: usize,
    number_of_processors: u8,
    _pad: [7]u8 = @splat(0),
};

const SectionObj = struct {
    in_use: bool = false,
    fd: c_int = -1,
    size: usize = 0,
    protect: u32 = virtual.PAGE_READWRITE,
};

const SECTION_HANDLE_BASE: usize = 0x6000;
var g_sections: [64]SectionObj = @splat(.{});

fn unixSecToFiletime(sec: i64, nsec: u32) i64 {
    return (sec + 11644473600) * 10_000_000 + @as(i64, @intCast(nsec / 100));
}

fn objectAttrToPosixAlloc(allocator: std.mem.Allocator, oa_opt: ?*const ObjectAttributes) ![:0]u8 {
    const oa = oa_opt orelse return error.InvalidParam;
    const us = oa.object_name orelse return error.InvalidParam;
    const ptr = us.buffer orelse return error.InvalidParam;
    const chars = us.length / 2;
    var tmp = try allocator.alloc(u8, chars);
    defer allocator.free(tmp);
    for (0..chars) |i| tmp[i] = if (ptr[i] < 128) @intCast(ptr[i]) else '?';
    return try path_mod.win32ToPosixAlloc(allocator, tmp, null);
}

pub fn thunkNtCreateFile(
    out_handle: ?*usize,
    desired_access: u32,
    obj_attr: ?*const ObjectAttributes,
    io_status: ?*IoStatusBlock,
    _: ?*const i64,
    _: u32,
    _: u32,
    create_disp: u32,
    _: u32,
    _: ?*anyopaque,
    _: u32,
) callconv(win64_cc) i32 {
    const oh = out_handle orelse return STATUS_INVALID_PARAMETER;
    const allocator = std.heap.c_allocator;
    const posix = objectAttrToPosixAlloc(allocator, obj_attr) catch return STATUS_OBJECT_NAME_NOT_FOUND;
    defer allocator.free(posix);

    const want_w = (desired_access & (0x40000000 | 0x00000002 | 0x00000004)) != 0;
    const want_r = (desired_access & (0x80000000 | 0x00000001)) != 0;
    var flags: c_int = if (want_r and want_w) O_RDWR else if (want_w) O_WRONLY else O_RDONLY;
    flags |= O_CLOEXEC;
    // FILE_SUPERSEDE=0, FILE_OPEN=1, FILE_CREATE=2, FILE_OPEN_IF=3, FILE_OVERWRITE=4, FILE_OVERWRITE_IF=5
    switch (create_disp) {
        0, 5 => flags |= O_CREAT | O_TRUNC,
        2 => flags |= O_CREAT | O_EXCL,
        3 => flags |= O_CREAT,
        4 => flags |= O_TRUNC,
        else => {},
    }

    const fd = open(posix.ptr, flags, @as(u32, 0o644));
    if (fd < 0) return STATUS_OBJECT_NAME_NOT_FOUND;
    const h = os_thunks.wrapPosixFd(fd);
    if (h == os_thunks.INVALID_HANDLE_VALUE) return STATUS_NO_MEMORY;
    oh.* = h;
    if (io_status) |ios| ios.* = .{ .status = STATUS_SUCCESS, .information = 1 };
    return STATUS_SUCCESS;
}

pub fn thunkNtOpenFile(
    out_handle: ?*usize,
    desired_access: u32,
    obj_attr: ?*const ObjectAttributes,
    io_status: ?*IoStatusBlock,
    share_access: u32,
    open_options: u32,
) callconv(win64_cc) i32 {
    return thunkNtCreateFile(out_handle, desired_access, obj_attr, io_status, null, 0, share_access, 1, open_options, null, 0);
}

pub fn thunkNtReadFile(
    file_handle: usize,
    _: usize,
    _: ?*anyopaque,
    _: ?*anyopaque,
    io_status: ?*IoStatusBlock,
    buffer: ?[*]u8,
    length: u32,
    byte_offset: ?*const i64,
    _: ?*const u32,
) callconv(win64_cc) i32 {
    const buf = buffer orelse return STATUS_INVALID_PARAMETER;
    const fd = os_thunks.unwrapPosixFd(file_handle) orelse return STATUS_INVALID_HANDLE;
    const n: isize = if (byte_offset) |off| blk: {
        if (off.* >= 0) break :blk pread(fd, buf, length, off.*);
        break :blk read(fd, buf, length);
    } else read(fd, buf, length);
    if (n < 0) return STATUS_INVALID_HANDLE;
    if (n == 0 and length > 0) {
        if (io_status) |ios| ios.* = .{ .status = STATUS_END_OF_FILE, .information = 0 };
        return STATUS_END_OF_FILE;
    }
    if (io_status) |ios| ios.* = .{ .status = STATUS_SUCCESS, .information = @intCast(n) };
    return STATUS_SUCCESS;
}

pub fn thunkNtWriteFile(
    file_handle: usize,
    _: usize,
    _: ?*anyopaque,
    _: ?*anyopaque,
    io_status: ?*IoStatusBlock,
    buffer: ?[*]const u8,
    length: u32,
    byte_offset: ?*const i64,
    _: ?*const u32,
) callconv(win64_cc) i32 {
    const buf = buffer orelse return STATUS_INVALID_PARAMETER;
    const fd = os_thunks.unwrapPosixFd(file_handle) orelse return STATUS_INVALID_HANDLE;
    const n: isize = if (byte_offset) |off| blk: {
        if (off.* >= 0) break :blk pwrite(fd, buf, length, off.*);
        break :blk write(fd, buf, length);
    } else write(fd, buf, length);
    if (n < 0) return STATUS_INVALID_HANDLE;
    if (io_status) |ios| ios.* = .{ .status = STATUS_SUCCESS, .information = @intCast(n) };
    return STATUS_SUCCESS;
}

pub fn thunkNtFlushBuffersFile(file_handle: usize, io_status: ?*IoStatusBlock) callconv(win64_cc) i32 {
    if (os_thunks.unwrapPosixFd(file_handle)) |fd| _ = fsync(fd);
    if (io_status) |ios| ios.* = .{ .status = STATUS_SUCCESS, .information = 0 };
    return STATUS_SUCCESS;
}

pub fn thunkNtClose(handle: usize) callconv(win64_cc) i32 {
    if (handle >= SECTION_HANDLE_BASE and handle < SECTION_HANDLE_BASE + g_sections.len) {
        g_sections[handle - SECTION_HANDLE_BASE].in_use = false;
        return STATUS_SUCCESS;
    }
    _ = os_thunks.thunkCloseHandle(handle);
    return STATUS_SUCCESS;
}

pub fn thunkNtDelayExecution(_: u8, delay_interval: ?*const i64) callconv(win64_cc) i32 {
    const iv = delay_interval orelse return STATUS_SUCCESS;
    return @bitCast(syscall.ntDelayExecution(iv.*));
}

pub fn thunkNtWaitForSingleObject(handle: usize, _: u8, timeout_opt: ?*const i64) callconv(win64_cc) i32 {
    const ms: u32 = if (timeout_opt) |t| blk: {
        if (t.* < 0) {
            const ticks: u64 = @intCast(-t.*);
            break :blk @intCast(@min(ticks / 10_000, @as(u64, 0xFFFFFFFE)));
        }
        break :blk 0;
    } else INFINITE;
    const r = os_thunks.thunkWaitForSingleObject(handle, ms);
    return if (r == WAIT_TIMEOUT) 0x00000102 else STATUS_SUCCESS;
}

pub fn thunkNtTerminateProcess(proc_handle: usize, exit_code: i32) callconv(win64_cc) i32 {
    if (proc_handle == 0 or proc_handle == std.math.maxInt(usize)) {
        os_thunks.runExitCleanup();
        _exit(@intCast(@as(u32, @bitCast(exit_code)) & 0xff));
    }
    _ = proc_thunks.thunkTerminateProcess(proc_handle, @bitCast(exit_code));
    return STATUS_SUCCESS;
}

pub fn thunkNtAllocateVirtualMemory(
    _: usize,
    base_ptr: ?*?[*]u8,
    zero_bits: usize,
    region_size: ?*usize,
    alloc_type: u32,
    protect: u32,
) callconv(win64_cc) i32 {
    const bp = base_ptr orelse return STATUS_INVALID_PARAMETER;
    const rs = region_size orelse return STATUS_INVALID_PARAMETER;
    if (rs.* == 0) return STATUS_INVALID_PARAMETER;
    const aligned_sz = virtual.alignUp(rs.*, virtual.PAGE_SIZE);

    // Honor ZeroBits for 64-bit low-address allocators (e.g. LuaJIT 2GB/4GB GC heap).
    // On Windows NT: ZeroBits in 1..21 means high zero bits of a 32-bit address
    // (limit = 1 << (32 - ZeroBits)); ZeroBits >= 32 is a bitmask of allowed address bits.
    if (zero_bits != 0 and bp.* == null and (builtin.os.tag == .linux or builtin.os.tag == .freebsd)) {
        const limit: usize = if (zero_bits < 32)
            (@as(usize, 1) << @intCast(32 - zero_bits))
        else
            (zero_bits | 0xFFF) +| 1;
        const cap_limit: usize = @min(limit, 0x8000_0000);
        const prot: c_int = if ((protect & 0xF0) != 0) (PROT_READ | PROT_WRITE | PROT_EXEC) else (PROT_READ | PROT_WRITE);
        const map_32: c_int = MAP_PRIVATE | MAP_ANONYMOUS | os_thunks.POSIX_MAP_32BIT;
        const map_priv: c_int = MAP_PRIVATE | MAP_ANONYMOUS;

        // Fast path: MAP_32BIT guarantees < 2 GB (< 0x8000_0000)
        const r32 = mmap(null, aligned_sz, prot, map_32, -1, 0);
        if (r32 != MAP_FAILED and r32 + aligned_sz <= cap_limit) {
            bp.* = @ptrFromInt(r32);
            rs.* = aligned_sz;
            return STATUS_SUCCESS;
        }
        if (r32 != MAP_FAILED) {
            _ = munmap(@ptrFromInt(r32), aligned_sz);
        }

        // Fallback: probe 64 KB-aligned hints descending below cap_limit
        var hint: usize = if (cap_limit > aligned_sz + 0x100_0000) (cap_limit - aligned_sz) & ~@as(usize, 0xFFFF) else 0x1000_0000;
        var tries: usize = 0;
        while (hint >= 0x1000_0000 and tries < 64) : ({
            hint -|= @max(aligned_sz, 0x100_0000);
            tries += 1;
        }) {
            const rh = mmap(@ptrFromInt(hint), aligned_sz, prot, map_priv, -1, 0);
            if (rh != MAP_FAILED) {
                if (rh + aligned_sz <= cap_limit) {
                    bp.* = @ptrFromInt(rh);
                    rs.* = aligned_sz;
                    return STATUS_SUCCESS;
                }
                _ = munmap(@ptrFromInt(rh), aligned_sz);
            }
        }
        return STATUS_NO_MEMORY;
    }

    const res = os_thunks.thunkVirtualAlloc(@ptrCast(bp.*), rs.*, alloc_type, protect) orelse return STATUS_NO_MEMORY;
    bp.* = @ptrCast(res);
    rs.* = aligned_sz;
    return STATUS_SUCCESS;
}

pub fn thunkNtFreeVirtualMemory(_: usize, base_ptr: ?*?[*]u8, region_size: ?*usize, free_type: u32) callconv(win64_cc) i32 {
    const bp = base_ptr orelse return STATUS_INVALID_PARAMETER;
    const sz = if (region_size) |rs| rs.* else 0;
    if (bp.*) |p| {
        const freed = os_thunks.thunkVirtualFree(@ptrCast(p), sz, free_type);
        if (freed == 0 and (builtin.os.tag == .linux or builtin.os.tag == .freebsd) and sz > 0) {
            _ = munmap(p, virtual.alignUp(sz, virtual.PAGE_SIZE));
        }
    }
    return STATUS_SUCCESS;
}

pub fn thunkNtProtectVirtualMemory(
    _: usize,
    base_ptr: ?*?[*]u8,
    region_size: ?*usize,
    new_prot: u32,
    old_prot: ?*u32,
) callconv(win64_cc) i32 {
    const bp = base_ptr orelse return STATUS_INVALID_PARAMETER;
    const rs = region_size orelse return STATUS_INVALID_PARAMETER;
    if (bp.* == null) return STATUS_INVALID_PARAMETER;
    return if (os_thunks.thunkVirtualProtect(@ptrCast(bp.*.?), rs.*, new_prot, old_prot) != 0) STATUS_SUCCESS else STATUS_INVALID_PARAMETER;
}

pub fn thunkNtQueryAttributesFile(obj_attr: ?*const ObjectAttributes, info_out: ?*FileBasicInformation) callconv(win64_cc) i32 {
    const out = info_out orelse return STATUS_INVALID_PARAMETER;
    const allocator = std.heap.c_allocator;
    const posix = objectAttrToPosixAlloc(allocator, obj_attr) catch return STATUS_OBJECT_NAME_NOT_FOUND;
    defer allocator.free(posix);
    var st: Statx = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, posix.ptr, 0, STATX_BASIC_STATS, &st) != 0) return STATUS_OBJECT_NAME_NOT_FOUND;
    out.* = .{
        .creation_time = unixSecToFiletime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec),
        .last_access_time = unixSecToFiletime(st.stx_atime.tv_sec, st.stx_atime.tv_nsec),
        .last_write_time = unixSecToFiletime(st.stx_mtime.tv_sec, st.stx_mtime.tv_nsec),
        .change_time = unixSecToFiletime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec),
        .file_attributes = if ((st.stx_mode & S_IFMT) == S_IFDIR) 0x10 else 0x80,
    };
    return STATUS_SUCCESS;
}

pub fn thunkNtQueryInformationFile(
    file_handle: usize,
    io_status: ?*IoStatusBlock,
    file_info: ?*anyopaque,
    length: u32,
    info_class: u32,
) callconv(win64_cc) i32 {
    const dst = file_info orelse return STATUS_INVALID_PARAMETER;
    const fd = os_thunks.unwrapPosixFd(file_handle) orelse return STATUS_INVALID_HANDLE;
    var st: Statx = std.mem.zeroes(Statx);
    if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) != 0) return STATUS_INVALID_HANDLE;
    switch (info_class) {
        4 => { // FileBasicInformation
            if (length < @sizeOf(FileBasicInformation)) return STATUS_INVALID_PARAMETER;
            const out: *FileBasicInformation = @ptrCast(@alignCast(dst));
            out.* = .{
                .creation_time = unixSecToFiletime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec),
                .last_access_time = unixSecToFiletime(st.stx_atime.tv_sec, st.stx_atime.tv_nsec),
                .last_write_time = unixSecToFiletime(st.stx_mtime.tv_sec, st.stx_mtime.tv_nsec),
                .change_time = unixSecToFiletime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec),
                .file_attributes = if ((st.stx_mode & S_IFMT) == S_IFDIR) 0x10 else 0x80,
            };
            if (io_status) |ios| ios.* = .{ .status = STATUS_SUCCESS, .information = @sizeOf(FileBasicInformation) };
            return STATUS_SUCCESS;
        },
        5 => { // FileStandardInformation
            if (length < @sizeOf(FileStandardInformation)) return STATUS_INVALID_PARAMETER;
            const out: *FileStandardInformation = @ptrCast(@alignCast(dst));
            out.* = .{
                .allocation_size = @intCast(virtual.alignUp(@intCast(st.stx_size), 4096)),
                .end_of_file = @intCast(st.stx_size),
                .number_of_links = st.stx_nlink,
                .delete_pending = 0,
                .directory = if ((st.stx_mode & S_IFMT) == S_IFDIR) 1 else 0,
            };
            if (io_status) |ios| ios.* = .{ .status = STATUS_SUCCESS, .information = @sizeOf(FileStandardInformation) };
            return STATUS_SUCCESS;
        },
        14 => { // FilePositionInformation
            if (length < 8) return STATUS_INVALID_PARAMETER;
            const pos = lseek(fd, 0, 1); // SEEK_CUR
            const out: *i64 = @ptrCast(@alignCast(dst));
            out.* = if (pos < 0) 0 else pos;
            if (io_status) |ios| ios.* = .{ .status = STATUS_SUCCESS, .information = 8 };
            return STATUS_SUCCESS;
        },
        else => return STATUS_NOT_IMPLEMENTED,
    }
}

pub fn thunkNtCreateSection(
    out_handle: ?*usize,
    _: u32,
    _: ?*const ObjectAttributes,
    max_size_opt: ?*const i64,
    protect: u32,
    _: u32,
    file_handle: usize,
) callconv(win64_cc) i32 {
    const oh = out_handle orelse return STATUS_INVALID_PARAMETER;
    const fd: c_int = if (file_handle != 0 and file_handle != os_thunks.INVALID_HANDLE_VALUE)
        (os_thunks.unwrapPosixFd(file_handle) orelse -1)
    else
        -1;
    var sz: usize = if (max_size_opt) |ms| (if (ms.* > 0) @intCast(ms.*) else 0) else 0;
    if (sz == 0 and fd >= 0) {
        var st: Statx = std.mem.zeroes(Statx);
        if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) == 0) sz = @intCast(st.stx_size);
    }
    if (sz == 0) sz = 4096;

    for (&g_sections, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .fd = fd, .size = sz, .protect = protect };
            oh.* = SECTION_HANDLE_BASE + idx;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn thunkNtMapViewOfSection(
    section_handle: usize,
    _: usize,
    base_ptr: ?*?[*]u8,
    _: usize,
    _: usize,
    section_offset: ?*const i64,
    view_size: ?*usize,
    _: u32,
    _: u32,
    protect: u32,
) callconv(win64_cc) i32 {
    const bp = base_ptr orelse return STATUS_INVALID_PARAMETER;
    const vs = view_size orelse return STATUS_INVALID_PARAMETER;
    if (section_handle < SECTION_HANDLE_BASE or section_handle >= SECTION_HANDLE_BASE + g_sections.len) return STATUS_INVALID_HANDLE;
    const sec = &g_sections[section_handle - SECTION_HANDLE_BASE];
    if (!sec.in_use) return STATUS_INVALID_HANDLE;

    const map_len = virtual.alignUp(if (vs.* > 0) vs.* else sec.size, virtual.PAGE_SIZE);
    const off: i64 = if (section_offset) |o| o.* else 0;
    const unix_prot = virtual.winProtectToUnix(if (protect != 0) protect else sec.protect) catch (PROT_READ | PROT_WRITE);
    const flags: c_int = if (sec.fd >= 0) MAP_SHARED else (MAP_PRIVATE | MAP_ANONYMOUS);
    const mapped = mmap(@ptrCast(bp.*), map_len, unix_prot, flags, sec.fd, off);
    if (mapped == MAP_FAILED) return STATUS_NO_MEMORY;
    bp.* = @ptrFromInt(mapped);
    vs.* = map_len;
    return STATUS_SUCCESS;
}

pub fn thunkNtUnmapViewOfSection(_: usize, base_addr: ?*anyopaque) callconv(win64_cc) i32 {
    if (base_addr) |a| _ = munmap(a, 4096);
    return STATUS_SUCCESS;
}

pub fn thunkNtQueryInformationProcess(
    _: usize,
    info_class: u32,
    buf: ?*anyopaque,
    buf_len: u32,
    ret_len: ?*u32,
) callconv(win64_cc) i32 {
    if (info_class == 0) { // ProcessBasicInformation
        if (ret_len) |rl| rl.* = @sizeOf(ProcessBasicInformation);
        if (buf == null or buf_len < @sizeOf(ProcessBasicInformation)) return STATUS_INVALID_PARAMETER;
        const out: *ProcessBasicInformation = @ptrCast(@alignCast(buf.?));
        out.* = .{
            .exit_status = 0,
            .peb_base_address = g_current_peb,
            .affinity_mask = 0xF,
            .base_priority = 8,
            .unique_process_id = @intCast(@max(getpid(), 1)),
            .inherited_from_pid = 1,
        };
        return STATUS_SUCCESS;
    }
    if (info_class == 7) { // ProcessDebugPort
        if (ret_len) |rl| rl.* = @sizeOf(usize);
        if (buf == null or buf_len < @sizeOf(usize)) return STATUS_INVALID_PARAMETER;
        const out: *usize = @ptrCast(@alignCast(buf.?));
        out.* = 0;
        return STATUS_SUCCESS;
    }
    if (info_class == 30) { // ProcessDebugObjectHandle
        if (ret_len) |rl| rl.* = @sizeOf(usize);
        if (buf) |b| {
            if (buf_len >= @sizeOf(usize)) @as(*usize, @ptrCast(@alignCast(b))).* = 0;
        }
        return @bitCast(@as(u32, 0xC0000353)); // STATUS_PORT_NOT_SET
    }
    if (info_class == 31) { // ProcessDebugFlags
        if (ret_len) |rl| rl.* = @sizeOf(u32);
        if (buf == null or buf_len < @sizeOf(u32)) return STATUS_INVALID_PARAMETER;
        const out: *u32 = @ptrCast(@alignCast(buf.?));
        out.* = 1; // NoDebugInherit = 1 (not debugged)
        return STATUS_SUCCESS;
    }
    return STATUS_NOT_IMPLEMENTED;
}

pub fn thunkNtSetInformationThread(
    _: usize,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
) callconv(win64_cc) i32 {
    return STATUS_SUCCESS;
}

pub fn thunkNtQuerySystemInformation(
    info_class: u32,
    buf: ?*anyopaque,
    buf_len: u32,
    ret_len: ?*u32,
) callconv(win64_cc) i32 {
    if (info_class == 0) { // SystemBasicInformation
        if (ret_len) |rl| rl.* = @sizeOf(SystemBasicInformation);
        if (buf == null or buf_len < @sizeOf(SystemBasicInformation)) return STATUS_INVALID_PARAMETER;
        const topo = cpu_topology.getHostTopology();
        const ncpu_u32: u32 = if (topo.logical_count > 0) @min(topo.logical_count, 255) else 4;
        const aff_mask: usize = if (topo.all_online_mask != 0)
            @truncate(topo.all_online_mask)
        else if (ncpu_u32 >= 64)
            std.math.maxInt(usize)
        else
            (@as(usize, 1) << @intCast(ncpu_u32)) - 1;
        const out: *SystemBasicInformation = @ptrCast(@alignCast(buf.?));
        out.* = .{
            .reserved = 0,
            .timer_resolution = 156250,
            .page_size = 4096,
            .number_of_physical_pages = 4 * 1024 * 1024,
            .lowest_physical_page_number = 1,
            .highest_physical_page_number = 4 * 1024 * 1024,
            .allocation_granularity = 65536,
            .minimum_user_mode_address = 0x10000,
            .maximum_user_mode_address = 0x00007FFFFFFEFFFF,
            .active_processors_affinity_mask = aff_mask,
            .number_of_processors = @intCast(ncpu_u32),
        };
        return STATUS_SUCCESS;
    }
    return STATUS_NOT_IMPLEMENTED;
}

pub fn thunkRtlAllocateHeap(heap: usize, flags: u32, bytes: usize) callconv(win64_cc) ?*anyopaque {
    return os_thunks.thunkHeapAlloc(heap, flags, bytes);
}

pub fn thunkRtlFreeHeap(heap: usize, flags: u32, ptr: ?*anyopaque) callconv(win64_cc) u8 {
    return if (os_thunks.thunkHeapFree(heap, flags, ptr) != 0) 1 else 0;
}

pub fn thunkRtlQueryPerformanceCounter(counter: ?*i64) callconv(win64_cc) u8 {
    const c = counter orelse return 0;
    _ = syscall.ntQueryPerformanceCounter(c, null);
    return 1;
}

pub fn thunkRtlQueryPerformanceFrequency(freq: ?*i64) callconv(win64_cc) u8 {
    const f = freq orelse return 0;
    f.* = syscall.TICKS_PER_SEC;
    return 1;
}

pub fn thunkQueryPerformanceCounter(counter: ?*i64) callconv(win64_cc) i32 {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.qpc, os_thunks.profNowNs() -| t0);
    const c = counter orelse return 0;
    _ = syscall.ntQueryPerformanceCounter(c, null);
    return 1;
}

pub fn thunkQueryPerformanceFrequency(freq: ?*i64) callconv(win64_cc) i32 {
    const f = freq orelse return 0;
    f.* = syscall.TICKS_PER_SEC;
    return 1;
}

pub fn thunkRtlSetCurrentDirectoryU(us: ?*const UnicodeString) callconv(win64_cc) i32 {
    const u = us orelse return STATUS_NOT_IMPLEMENTED;
    const ptr = u.buffer orelse return STATUS_NOT_IMPLEMENTED;
    const chars = u.length / 2;
    const allocator = std.heap.c_allocator;
    var tmp = allocator.alloc(u8, chars) catch return STATUS_NOT_IMPLEMENTED;
    defer allocator.free(tmp);
    for (0..chars) |i| tmp[i] = if (ptr[i] < 128) @intCast(ptr[i]) else '?';
    const posix = path_mod.win32ToPosixAlloc(allocator, tmp, null) catch return STATUS_NOT_IMPLEMENTED;
    defer allocator.free(posix);
    return if (chdir(posix.ptr) == 0) STATUS_SUCCESS else STATUS_NOT_IMPLEMENTED;
}

pub fn thunkRtlUpcaseUnicodeChar(ch: u16) callconv(win64_cc) u16 {
    if (ch >= 'a' and ch <= 'z') return ch - 32;
    if ((ch >= 0x00E0 and ch <= 0x00F6) or (ch >= 0x00F8 and ch <= 0x00FE)) return ch - 32;
    return ch;
}

pub fn thunkRtlEqualUnicodeString(
    s1_opt: ?*const UnicodeString,
    s2_opt: ?*const UnicodeString,
    case_insensitive: u8,
) callconv(win64_cc) u8 {
    if (s1_opt == null and s2_opt == null) return 1;
    const s1 = s1_opt orelse return 0;
    const s2 = s2_opt orelse return 0;
    if (s1.length != s2.length) return 0;
    const chars: usize = s1.length / 2;
    if (chars == 0) return 1;
    const b1 = s1.buffer orelse return 0;
    const b2 = s2.buffer orelse return 0;
    if (case_insensitive != 0) {
        for (0..chars) |i| {
            if (thunkRtlUpcaseUnicodeChar(b1[i]) != thunkRtlUpcaseUnicodeChar(b2[i])) return 0;
        }
    } else {
        for (0..chars) |i| {
            if (b1[i] != b2[i]) return 0;
        }
    }
    return 1;
}

pub fn thunkRtlGetFullPathNameU(
    file_name: ?[*:0]const u16,
    buffer_length_bytes: u32,
    buffer: ?[*]u16,
    file_part: ?*?[*]u16,
) callconv(win64_cc) u32 {
    const wchars = win32_base_thunks.thunkGetFullPathNameW(file_name, buffer_length_bytes / 2, buffer, file_part);
    return wchars * 2;
}

pub fn thunkLdrGetProcedureAddress(
    module_handle: usize,
    func_name_opt: ?*const AnsiString,
    ordinal: u32,
    out_addr: ?*usize,
) callconv(win64_cc) i32 {
    const dst = out_addr orelse return STATUS_INVALID_PARAMETER;
    dst.* = 0;
    if (module_handle == 0) return STATUS_INVALID_PARAMETER;
    if (func_name_opt) |fn_str| {
        if (fn_str.buffer) |buf| {
            if (fn_str.length > 0) {
                const resolved = loader.lookupExportByName(module_handle, buf[0..fn_str.length]) orelse return STATUS_PROCEDURE_NOT_FOUND;
                dst.* = resolved;
                return STATUS_SUCCESS;
            }
        }
    }
    if (ordinal != 0) {
        const resolved = loader.lookupExportByOrdinal(module_handle, @truncate(ordinal)) orelse return STATUS_PROCEDURE_NOT_FOUND;
        dst.* = resolved;
        return STATUS_SUCCESS;
    }
    return STATUS_INVALID_PARAMETER;
}

pub fn thunkRtlFindExportedRoutineByName(dll_base: usize, routine_name: ?[*:0]const u8) callconv(win64_cc) usize {
    if (dll_base == 0) return 0;
    const name_ptr = routine_name orelse return 0;
    return loader.lookupExportByName(dll_base, std.mem.span(name_ptr)) orelse 0;
}

pub fn thunkNtStatusOk() callconv(win64_cc) i32 {
    return STATUS_SUCCESS;
}
pub fn thunkNtStatusNotImpl() callconv(win64_cc) i32 {
    return STATUS_NOT_IMPLEMENTED;
}
pub fn thunkNtStatusNoMoreFiles() callconv(win64_cc) i32 {
    return STATUS_NO_MORE_FILES;
}
pub fn thunkRtlVoidNoop() callconv(win64_cc) void {}

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    switch (domain) {
        .crt => {
            const map = .{
                .{ "_initterm", @intFromPtr(&thunkInitTerm) },
                .{ "_initterm_e", @intFromPtr(&thunkInitTermE) },
                .{ "__p___argc", @intFromPtr(&thunkPArc) },
                .{ "__p___argv", @intFromPtr(&thunkPArgv) },
                .{ "__p__environ", @intFromPtr(&thunkPEnviron) },
                .{ "__p__commode", @intFromPtr(&thunkPCommode) },
                .{ "__p__fmode", @intFromPtr(&thunkPFmode) },
                .{ "_configure_narrow_argv", @intFromPtr(&thunkConfigureNarrowArgv) },
                .{ "_initialize_narrow_environment", @intFromPtr(&thunkInitializeNarrowEnvironment) },
                .{ "_set_app_type", @intFromPtr(&thunkSetAppType) },
                .{ "_set_new_mode", @intFromPtr(&thunkSetNewMode) },
                .{ "_configthreadlocale", @intFromPtr(&thunkConfigThreadLocale) },
                .{ "_set_invalid_parameter_handler", @intFromPtr(&thunkSetInvalidParamHandler) },
                .{ "__setusermatherr", @intFromPtr(&thunkSetUserMathErr) },
                .{ "_seh_filter_exe", @intFromPtr(&thunkSehFilterExe) },
                .{ "_crt_atexit", @intFromPtr(&thunkCrtAtExit) },
                .{ "exit", @intFromPtr(&thunkCrtExit) },
                .{ "_exit", @intFromPtr(&thunkCrtQuickExit) },
                .{ "abort", @intFromPtr(&thunkCrtAbort) },
                .{ "getenv", @intFromPtr(&thunkCrtGetenv) },
                .{ "malloc", @intFromPtr(&thunkCrtMalloc) },
                .{ "free", @intFromPtr(&thunkCrtFree) },
                .{ "__acrt_iob_func", @intFromPtr(&thunkAcrtIobFunc) },
            };
            inline for (map) |entry| {
                if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
            }
            return null;
        },
        .user_imm_uia => {
            if (std.mem.eql(u8, func_name, "GetThreadDesktop")) return @intFromPtr(&thunkGetThreadDesktop);
            if (std.mem.eql(u8, func_name, "SetUserObjectInformationA")) return @intFromPtr(&thunkSetUserObjectInformationA);
            return null;
        },
        .kernel_advapi_sys => {
            const map = .{
                .{ "CreateDirectoryW", @intFromPtr(&thunkCreateDirectoryW) },
                .{ "CreateSymbolicLinkA", @intFromPtr(&thunkCreateSymbolicLinkA) },
                .{ "SetEnvironmentVariableW", @intFromPtr(&thunkSetEnvironmentVariableW) },
                .{ "GetModuleFileNameW", @intFromPtr(&thunkGetModuleFileNameW) },
                .{ "GetProcessId", @intFromPtr(&thunkGetProcessId) },
                .{ "CreateEventW", @intFromPtr(&thunkCreateEventW) },
                .{ "OpenEventA", @intFromPtr(&thunkOpenEventA) },
                .{ "OpenEventW", @intFromPtr(&thunkOpenEventW) },
                .{ "CreateSemaphoreW", @intFromPtr(&thunkCreateSemaphoreW) },
                .{ "ReleaseSemaphore", @intFromPtr(&thunkReleaseSemaphore) },
                .{ "WaitForMultipleObjects", @intFromPtr(&thunkWaitForMultipleObjects) },
                .{ "FreeConsole", @intFromPtr(&thunkFreeConsole) },
                .{ "SetConsoleCtrlHandler", @intFromPtr(&thunkSetConsoleCtrlHandler) },
                .{ "SetUnhandledExceptionFilter", @intFromPtr(&thunkSetUnhandledExceptionFilter) },
                .{ "VirtualQuery", @intFromPtr(&thunkVirtualQuery) },
                .{ "VirtualQueryEx", @intFromPtr(&thunkVirtualQueryEx) },
                .{ "RegSetKeyValueW", @intFromPtr(&thunkRegSetKeyValueW) },
                .{ "RegDeleteTreeW", @intFromPtr(&thunkRegDeleteTreeW) },
                .{ "RegDeleteTreeA", @intFromPtr(&thunkRegDeleteTreeA) },
                .{ "MsiConfigureProductExW", @intFromPtr(&thunkMsiConfigureProductExW) },
                .{ "QueryPerformanceCounter", @intFromPtr(&thunkQueryPerformanceCounter) },
                .{ "QueryPerformanceFrequency", @intFromPtr(&thunkQueryPerformanceFrequency) },
                .{ "vodka_get_dos_file_name", @intFromPtr(&thunkVodkaGetDosFileName) },
            };
            inline for (map) |entry| {
                if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
            }
            return null;
        },
        .ntdll => {
            if (std.mem.eql(u8, func_name, "vodka_get_dos_file_name")) return @intFromPtr(&thunkVodkaGetDosFileName);
            if (std.mem.startsWith(u8, func_name, "Rtl") or
                std.mem.startsWith(u8, func_name, "Nt") or
                std.mem.startsWith(u8, func_name, "Ldr"))
            {
                return resolveCrtWin32Thunk(func_name);
            }
            return null;
        },
        else => return null,
    }
}

pub fn resolveCrtWin32Thunk(func_name: []const u8) ?usize {
    const map = .{
        // UCRT / MinGW C runtime
        .{ "_initterm", @intFromPtr(&thunkInitTerm) },
        .{ "_initterm_e", @intFromPtr(&thunkInitTermE) },
        .{ "__p___argc", @intFromPtr(&thunkPArc) },
        .{ "__p___argv", @intFromPtr(&thunkPArgv) },
        .{ "__p__environ", @intFromPtr(&thunkPEnviron) },
        .{ "__p__commode", @intFromPtr(&thunkPCommode) },
        .{ "__p__fmode", @intFromPtr(&thunkPFmode) },
        .{ "_configure_narrow_argv", @intFromPtr(&thunkConfigureNarrowArgv) },
        .{ "_initialize_narrow_environment", @intFromPtr(&thunkInitializeNarrowEnvironment) },
        .{ "_set_app_type", @intFromPtr(&thunkSetAppType) },
        .{ "_set_new_mode", @intFromPtr(&thunkSetNewMode) },
        .{ "_configthreadlocale", @intFromPtr(&thunkConfigThreadLocale) },
        .{ "_set_invalid_parameter_handler", @intFromPtr(&thunkSetInvalidParamHandler) },
        .{ "__setusermatherr", @intFromPtr(&thunkSetUserMathErr) },
        .{ "_seh_filter_exe", @intFromPtr(&thunkSehFilterExe) },
        .{ "_crt_atexit", @intFromPtr(&thunkCrtAtExit) },
        .{ "exit", @intFromPtr(&thunkCrtExit) },
        .{ "_exit", @intFromPtr(&thunkCrtQuickExit) },
        .{ "abort", @intFromPtr(&thunkCrtAbort) },
        .{ "getenv", @intFromPtr(&thunkCrtGetenv) },
        .{ "malloc", @intFromPtr(&thunkCrtMalloc) },
        .{ "free", @intFromPtr(&thunkCrtFree) },
        .{ "__acrt_iob_func", @intFromPtr(&thunkAcrtIobFunc) },
        // Win32 compatibility
        .{ "CreateDirectoryW", @intFromPtr(&thunkCreateDirectoryW) },
        .{ "CreateSymbolicLinkA", @intFromPtr(&thunkCreateSymbolicLinkA) },
        .{ "SetEnvironmentVariableW", @intFromPtr(&thunkSetEnvironmentVariableW) },
        .{ "GetModuleFileNameW", @intFromPtr(&thunkGetModuleFileNameW) },
        .{ "GetProcessId", @intFromPtr(&thunkGetProcessId) },
        .{ "CreateEventW", @intFromPtr(&thunkCreateEventW) },
        .{ "OpenEventA", @intFromPtr(&thunkOpenEventA) },
        .{ "OpenEventW", @intFromPtr(&thunkOpenEventW) },
        .{ "CreateSemaphoreW", @intFromPtr(&thunkCreateSemaphoreW) },
        .{ "ReleaseSemaphore", @intFromPtr(&thunkReleaseSemaphore) },
        .{ "WaitForMultipleObjects", @intFromPtr(&thunkWaitForMultipleObjects) },
        .{ "FreeConsole", @intFromPtr(&thunkFreeConsole) },
        .{ "SetConsoleCtrlHandler", @intFromPtr(&thunkSetConsoleCtrlHandler) },
        .{ "SetUnhandledExceptionFilter", @intFromPtr(&thunkSetUnhandledExceptionFilter) },
        .{ "VirtualQuery", @intFromPtr(&thunkVirtualQuery) },
        .{ "VirtualQueryEx", @intFromPtr(&thunkVirtualQueryEx) },
        .{ "GetThreadDesktop", @intFromPtr(&thunkGetThreadDesktop) },
        .{ "SetUserObjectInformationA", @intFromPtr(&thunkSetUserObjectInformationA) },
        .{ "RegSetKeyValueW", @intFromPtr(&thunkRegSetKeyValueW) },
        .{ "RegDeleteTreeW", @intFromPtr(&thunkRegDeleteTreeW) },
        .{ "RegDeleteTreeA", @intFromPtr(&thunkRegDeleteTreeA) },
        .{ "MsiConfigureProductExW", @intFromPtr(&thunkMsiConfigureProductExW) },
        .{ "vodka_get_dos_file_name", @intFromPtr(&thunkVodkaGetDosFileName) },
        // NT native (ntdll.dll) — OS-backed syscalls
        .{ "RtlExitUserProcess", @intFromPtr(&thunkRtlExitUserProcess) },
        .{ "RtlGetSystemTimePrecise", @intFromPtr(&thunkRtlGetSystemTimePrecise) },
        .{ "RtlGetCurrentDirectory_U", @intFromPtr(&thunkRtlGetCurrentDirectoryU) },
        .{ "RtlSetCurrentDirectory_U", @intFromPtr(&thunkRtlSetCurrentDirectoryU) },
        .{ "RtlUpcaseUnicodeChar", @intFromPtr(&thunkRtlUpcaseUnicodeChar) },
        .{ "RtlEqualUnicodeString", @intFromPtr(&thunkRtlEqualUnicodeString) },
        .{ "RtlGetFullPathName_U", @intFromPtr(&thunkRtlGetFullPathNameU) },
        .{ "RtlFindExportedRoutineByName", @intFromPtr(&thunkRtlFindExportedRoutineByName) },
        .{ "LdrGetProcedureAddress", @intFromPtr(&thunkLdrGetProcedureAddress) },
        .{ "RtlAllocateHeap", @intFromPtr(&thunkRtlAllocateHeap) },
        .{ "RtlFreeHeap", @intFromPtr(&thunkRtlFreeHeap) },
        .{ "RtlQueryPerformanceCounter", @intFromPtr(&thunkRtlQueryPerformanceCounter) },
        .{ "RtlQueryPerformanceFrequency", @intFromPtr(&thunkRtlQueryPerformanceFrequency) },
        .{ "QueryPerformanceCounter", @intFromPtr(&thunkQueryPerformanceCounter) },
        .{ "QueryPerformanceFrequency", @intFromPtr(&thunkQueryPerformanceFrequency) },
        .{ "RtlActivateActivationContextEx", @intFromPtr(&thunkNtStatusOk) },
        .{ "RtlGetActiveActivationContext", @intFromPtr(&thunkNtStatusOk) },
        .{ "RtlReleaseActivationContext", @intFromPtr(&thunkRtlVoidNoop) },
        .{ "RtlReportSilentProcessExit", @intFromPtr(&thunkNtStatusOk) },
        .{ "LdrLoadDll", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "LdrUnloadDll", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtCreateFile", @intFromPtr(&thunkNtCreateFile) },
        .{ "NtOpenFile", @intFromPtr(&thunkNtOpenFile) },
        .{ "NtReadFile", @intFromPtr(&thunkNtReadFile) },
        .{ "NtWriteFile", @intFromPtr(&thunkNtWriteFile) },
        .{ "NtFlushBuffersFile", @intFromPtr(&thunkNtFlushBuffersFile) },
        .{ "NtClose", @intFromPtr(&thunkNtClose) },
        .{ "NtDelayExecution", @intFromPtr(&thunkNtDelayExecution) },
        .{ "NtWaitForSingleObject", @intFromPtr(&thunkNtWaitForSingleObject) },
        .{ "NtTerminateProcess", @intFromPtr(&thunkNtTerminateProcess) },
        .{ "NtAllocateVirtualMemory", @intFromPtr(&thunkNtAllocateVirtualMemory) },
        .{ "NtFreeVirtualMemory", @intFromPtr(&thunkNtFreeVirtualMemory) },
        .{ "NtProtectVirtualMemory", @intFromPtr(&thunkNtProtectVirtualMemory) },
        .{ "NtQueryAttributesFile", @intFromPtr(&thunkNtQueryAttributesFile) },
        .{ "NtQueryInformationFile", @intFromPtr(&thunkNtQueryInformationFile) },
        .{ "NtCreateSection", @intFromPtr(&thunkNtCreateSection) },
        .{ "NtMapViewOfSection", @intFromPtr(&thunkNtMapViewOfSection) },
        .{ "NtUnmapViewOfSection", @intFromPtr(&thunkNtUnmapViewOfSection) },
        .{ "NtQueryInformationProcess", @intFromPtr(&thunkNtQueryInformationProcess) },
        .{ "NtSetInformationThread", @intFromPtr(&thunkNtSetInformationThread) },
        .{ "NtQuerySystemInformation", @intFromPtr(&thunkNtQuerySystemInformation) },
        .{ "NtAlertThread", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtAlertThreadByThreadId", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtWaitForAlertByThreadId", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtCancelIoFileEx", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtCancelSynchronousIoFile", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtCreateNamedPipeFile", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtCreateThreadEx", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtOpenThread", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtResumeThread", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtDeviceIoControlFile", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtFsControlFile", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtLockFile", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtUnlockFile", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtQueryDirectoryFile", @intFromPtr(&thunkNtStatusNoMoreFiles) },
        .{ "NtQueryInformationThread", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtQueryObject", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtQueryVolumeInformationFile", @intFromPtr(&thunkNtStatusNotImpl) },
        .{ "NtSetInformationFile", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtSetInformationObject", @intFromPtr(&thunkNtStatusOk) },
        .{ "NtSetInformationVirtualMemory", @intFromPtr(&thunkNtStatusOk) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "crt_win32_thunks resolves UCRT startup, semaphore, and named event symbols" {
    try std.testing.expect(resolveCrtWin32Thunk("_initterm") != null);
    try std.testing.expect(resolveCrtWin32Thunk("CreateEventW") != null);
    try std.testing.expect(resolveCrtWin32Thunk("WaitForMultipleObjects") != null);
    try std.testing.expect(resolveCrtWin32Thunk("RtlExitUserProcess") != null);

    const sem = thunkCreateSemaphoreW(null, 0, 4, null);
    try std.testing.expect(sem >= SEM_HANDLE_BASE);
    var prev: i32 = -1;
    try std.testing.expectEqual(@as(i32, 1), thunkReleaseSemaphore(sem, 1, &prev));
    try std.testing.expectEqual(@as(i32, 0), prev);
    var hs = [_]usize{sem};
    try std.testing.expectEqual(WAIT_OBJECT_0, thunkWaitForMultipleObjects(1, &hs, 0, 100));
}

fn testSignalSecondEventWorker(param: u64) callconv(win64_cc) usize {
    const h: usize = @intCast(param);
    os_thunks.thunkSleep(5);
    _ = os_thunks.thunkSetEvent(h);
    os_thunks.exitCurrentThread(0);
}

test "WaitForMultipleObjects futex wakeup and NtQuerySystemInformation host CPU topology" {
    const ev0 = os_thunks.thunkCreateEventA(null, 0, 0, null);
    const ev1 = os_thunks.thunkCreateEventA(null, 0, 0, null);
    try std.testing.expect(ev0 != 0 and ev1 != 0);
    defer _ = os_thunks.thunkCloseHandle(ev0);
    defer _ = os_thunks.thunkCloseHandle(ev1);

    // Cross-thread wait_all=0 wakeup on handle index 1
    const th = os_thunks.thunkCreateThread(null, 0, @intFromPtr(&testSignalSecondEventWorker), ev1, 0, null);
    try std.testing.expect(th != 0);
    defer _ = os_thunks.thunkCloseHandle(th);
    var hs = [_]usize{ ev0, ev1 };
    try std.testing.expectEqual(WAIT_OBJECT_0 + 1, thunkWaitForMultipleObjects(2, &hs, 0, 3000));
    try std.testing.expectEqual(WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(th, 3000));

    // wait_all=1 when both handles are signaled
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkSetEvent(ev0));
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkSetEvent(ev1));
    try std.testing.expectEqual(WAIT_OBJECT_0, thunkWaitForMultipleObjects(2, &hs, 1, 1000));

    // NtQuerySystemInformation(SystemBasicInformation) must reflect host logical CPU topology
    var sbi: SystemBasicInformation = std.mem.zeroes(SystemBasicInformation);
    var ret_len: u32 = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, thunkNtQuerySystemInformation(0, &sbi, @sizeOf(SystemBasicInformation), &ret_len));
    const topo = cpu_topology.getHostTopology();
    const expected_cpus: u8 = @intCast(if (topo.logical_count > 0) @min(topo.logical_count, 255) else 4);
    try std.testing.expectEqual(expected_cpus, sbi.number_of_processors);
    try std.testing.expect(sbi.active_processors_affinity_mask != 0);
}
