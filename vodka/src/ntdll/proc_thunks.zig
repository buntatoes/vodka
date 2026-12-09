// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Win32 Process, Pipe, FileSize, and Directory Enumeration thunks
// (CreatePipe, CreateProcessA, GetExitCodeProcess, TerminateProcess, GetFileSizeEx,
// FindFirstFileA, FindNextFileA, FindClose).

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const STILL_ACTIVE: u32 = 259;
const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;
const WNOHANG: c_int = 1;
const SIGKILL: c_int = 9;
const SIGTERM: c_int = 15;
const PR_SET_PDEATHSIG: c_int = 1;
const AT_EMPTY_PATH: c_int = 0x1000;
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

const Dirent = if (builtin.os.tag == .freebsd) extern struct {
    d_fileno: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_pad0: u8,
    d_namlen: u16,
    d_pad1: u16,
    d_name: [256]u8,
} else extern struct {
    d_ino: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_name: [256]u8,
};

pub const Win32FindDataA = extern struct {
    dwFileAttributes: u32,
    ftCreationTime: [2]u32,
    ftLastAccessTime: [2]u32,
    ftLastWriteTime: [2]u32,
    nFileSizeHigh: u32,
    nFileSizeLow: u32,
    dwReserved0: u32,
    dwReserved1: u32,
    cFileName: [260]u8,
    cAlternateFileName: [14]u8,
};

pub const ProcessInformation = extern struct {
    hProcess: usize,
    hThread: usize,
    dwProcessId: u32,
    dwThreadId: u32,
};

extern "c" fn pipe(fds: *[2]c_int) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn fork() c_int;
extern "c" fn chdir(path: [*:0]const u8) c_int;
extern "c" fn execvp(file: [*:0]const u8, argv: [*]const ?[*:0]const u8) c_int;
extern "c" fn _exit(status: c_int) noreturn;
extern "c" fn waitpid(pid: c_int, status: ?*c_int, options: c_int) c_int;
extern "c" fn kill(pid: c_int, sig: c_int) c_int;
const linux_proc = struct {
    extern "c" fn prctl(option: c_int, ...) c_int;
};
const bsd_proc = struct {
    extern "c" fn procctl(idtype: c_int, id: i64, cmd: c_int, data: ?*anyopaque) c_int;
};
extern "c" fn opendir(name: [*:0]const u8) ?*anyopaque;
extern "c" fn readdir(dirp: *anyopaque) ?*Dirent;
extern "c" fn closedir(dirp: *anyopaque) c_int;
inline fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: anytype) c_int {
    return os_thunks.posixStatx(dirfd, pathname, flags, mask, @ptrCast(buf));
}
extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };
const WAIT_OBJECT_0: u32 = 0x00000000;
const WAIT_TIMEOUT: u32 = 0x00000102;
const WAIT_FAILED: u32 = 0xFFFFFFFF;
const INFINITE: u32 = 0xFFFFFFFF;

const ProcEntry = struct {
    in_use: bool = false,
    pid: c_int = 0,
    exited: bool = false,
    exit_code: u32 = STILL_ACTIVE,
    is_crash_handler: bool = false,
};

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn isCrashHandlerExe(raw_exe: []const u8) bool {
    return containsIgnoreCase(raw_exe, "crashhandler") or
        containsIgnoreCase(raw_exe, "crashreport");
}

/// Terminates active crash-handler helper child processes spawned by the current process
/// so background helpers cannot hold process-group subreapers open after normal exit.
pub fn terminateCrashHandlersOnExit() void {
    for (&g_procs) |*slot| {
        if (!slot.in_use or slot.exited or !slot.is_crash_handler or slot.pid <= 0) continue;
        _ = kill(slot.pid, SIGTERM);
        _ = kill(slot.pid, SIGKILL);
        slot.exited = true;
    }
}

const FindEntry = struct {
    in_use: bool = false,
    dirp: ?*anyopaque = null,
    pattern: [260]u8 = @splat(0),
    pattern_len: usize = 0,
};

var g_procs: [64]ProcEntry = @splat(.{});
var g_finds: [64]FindEntry = @splat(.{});

pub fn wildcardMatch(pattern: []const u8, text: []const u8) bool {
    var pi: usize = 0;
    var ti: usize = 0;
    var star_pi: ?usize = null;
    var star_ti: usize = 0;

    while (ti < text.len) {
        if (pi < pattern.len and (pattern[pi] == '?' or std.ascii.toLower(pattern[pi]) == std.ascii.toLower(text[ti]))) {
            pi += 1;
            ti += 1;
        } else if (pi < pattern.len and pattern[pi] == '*') {
            star_pi = pi;
            star_ti = ti;
            pi += 1;
        } else if (star_pi) |sp| {
            pi = sp + 1;
            star_ti += 1;
            ti = star_ti;
        } else {
            return false;
        }
    }
    while (pi < pattern.len and pattern[pi] == '*') : (pi += 1) {}
    return pi == pattern.len;
}

pub fn thunkCreatePipe(read_h: ?*usize, write_h: ?*usize, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    const rh = read_h orelse return 0;
    const wh = write_h orelse return 0;
    var fds: [2]c_int = .{ -1, -1 };
    if (pipe(&fds) != 0) return 0;
    const hr = os_thunks.wrapPosixFd(fds[0]);
    const hw = os_thunks.wrapPosixFd(fds[1]);
    if (hr == INVALID_HANDLE_VALUE or hw == INVALID_HANDLE_VALUE) {
        _ = close(fds[0]);
        _ = close(fds[1]);
        return 0;
    }
    rh.* = hr;
    wh.* = hw;
    return 1;
}

pub fn thunkGetFileSizeEx(h: usize, out_size: ?*i64) callconv(win64_cc) i32 {
    const osz = out_size orelse return 0;
    const fd = os_thunks.unwrapPosixFd(h) orelse return 0;
    var st: Statx = std.mem.zeroes(Statx);
    if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) != 0) return 0;
    osz.* = @intCast(st.stx_size);
    return 1;
}

fn fillNextMatch(entry: *FindEntry, out: *Win32FindDataA) bool {
    const dirp = entry.dirp orelse return false;
    const pat = entry.pattern[0..entry.pattern_len];
    while (readdir(dirp)) |ent| {
        const name = std.mem.sliceTo(&ent.d_name, 0);
        if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) continue;
        if (!wildcardMatch(pat, name)) continue;

        out.* = std.mem.zeroes(Win32FindDataA);
        out.dwFileAttributes = if (ent.d_type == 4) FILE_ATTRIBUTE_DIRECTORY else FILE_ATTRIBUTE_NORMAL;
        const copy_len = @min(name.len, out.cFileName.len - 1);
        @memcpy(out.cFileName[0..copy_len], name[0..copy_len]);
        out.cFileName[copy_len] = 0;
        return true;
    }
    return false;
}

pub fn thunkFindFirstFileA(pattern_c: ?[*:0]const u8, out_data: ?*Win32FindDataA) callconv(win64_cc) usize {
    const pat_raw = std.mem.span(pattern_c orelse return INVALID_HANDLE_VALUE);
    const out = out_data orelse return INVALID_HANDLE_VALUE;

    const allocator = std.heap.c_allocator;
    const posix_full = path_mod.win32ToPosixAlloc(allocator, pat_raw, null) catch return INVALID_HANDLE_VALUE;
    defer allocator.free(posix_full);

    var dir_slice: []const u8 = ".";
    var mask_slice: []const u8 = posix_full;
    if (std.mem.lastIndexOfScalar(u8, posix_full, '/')) |idx| {
        dir_slice = if (idx == 0) "/" else posix_full[0..idx];
        mask_slice = posix_full[idx + 1 ..];
    }
    if (mask_slice.len == 0) mask_slice = "*";

    const dir_z = allocator.dupeSentinel(u8, dir_slice, 0) catch return INVALID_HANDLE_VALUE;
    defer allocator.free(dir_z);
    const dirp = opendir(dir_z.ptr) orelse return INVALID_HANDLE_VALUE;

    for (&g_finds, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.dirp = dirp;
            const mlen = @min(mask_slice.len, slot.pattern.len - 1);
            @memcpy(slot.pattern[0..mlen], mask_slice[0..mlen]);
            slot.pattern[mlen] = 0;
            slot.pattern_len = mlen;
            if (!fillNextMatch(slot, out)) {
                _ = closedir(dirp);
                slot.in_use = false;
                slot.dirp = null;
                return INVALID_HANDLE_VALUE;
            }
            return 0x3000 + idx;
        }
    }
    _ = closedir(dirp);
    return INVALID_HANDLE_VALUE;
}

pub fn thunkFindNextFileA(h: usize, out_data: ?*Win32FindDataA) callconv(win64_cc) i32 {
    const out = out_data orelse return 0;
    if (h < 0x3000) return 0;
    const idx = h - 0x3000;
    if (idx >= g_finds.len or !g_finds[idx].in_use) return 0;
    return if (fillNextMatch(&g_finds[idx], out)) 1 else 0;
}

pub fn thunkFindClose(h: usize) callconv(win64_cc) i32 {
    if (h < 0x3000) return 0;
    const idx = h - 0x3000;
    if (idx >= g_finds.len or !g_finds[idx].in_use) return 0;
    if (g_finds[idx].dirp) |d| _ = closedir(d);
    g_finds[idx].dirp = null;
    g_finds[idx].in_use = false;
    return 1;
}

pub fn isProcessHandle(h: usize) bool {
    return h >= 0x4000 and h < 0x4000 + g_procs.len;
}

pub fn getProcessPid(h: usize) ?u32 {
    if (!isProcessHandle(h)) return null;
    const idx = h - 0x4000;
    if (!g_procs[idx].in_use) return null;
    return @intCast(g_procs[idx].pid);
}

pub fn waitProcessHandle(h: usize, timeout_ms: u32) u32 {
    if (!isProcessHandle(h)) return WAIT_FAILED;
    const idx = h - 0x4000;
    if (!g_procs[idx].in_use) return WAIT_FAILED;

    var waited_ms: u32 = 0;
    while (true) {
        if (g_procs[idx].exited) return WAIT_OBJECT_0;
        var st: c_int = 0;
        const r = waitpid(g_procs[idx].pid, &st, WNOHANG);
        if (r == g_procs[idx].pid or r < 0) {
            g_procs[idx].exited = true;
            g_procs[idx].exit_code = if (r > 0) @intCast((st >> 8) & 0xff) else 0;
            return WAIT_OBJECT_0;
        }
        if (timeout_ms != INFINITE and waited_ms >= timeout_ms) return WAIT_TIMEOUT;
        const step = Timespec{ .tv_sec = 0, .tv_nsec = 1_000_000 };
        _ = nanosleep(&step, null);
        if (timeout_ms != INFINITE) waited_ms +|= 1;
    }
}

fn splitWinCmdLineAlloc(allocator: std.mem.Allocator, cmdline: []const u8) !std.ArrayList([]u8) {
    var tokens: std.ArrayList([]u8) = .empty;
    var i: usize = 0;
    while (i < cmdline.len) {
        while (i < cmdline.len and (cmdline[i] == ' ' or cmdline[i] == '\t')) : (i += 1) {}
        if (i >= cmdline.len) break;
        var tok: std.ArrayList(u8) = .empty;
        var in_quotes = false;
        while (i < cmdline.len) : (i += 1) {
            const c = cmdline[i];
            if (c == '"') {
                in_quotes = !in_quotes;
                continue;
            }
            if (!in_quotes and (c == ' ' or c == '\t')) break;
            try tok.append(allocator, c);
        }
        if (tok.items.len > 0) {
            try tokens.append(allocator, try tok.toOwnedSlice(allocator));
        } else {
            tok.deinit(allocator);
        }
    }
    return tokens;
}

fn spawnWinProcessEx(app_opt: ?[]const u8, cmd_opt: ?[]const u8, work_dir_opt: ?[]const u8, cmd_is_params_only: bool, pi: *ProcessInformation) i32 {
    const allocator = std.heap.c_allocator;
    var tokens = if (cmd_opt) |c|
        (splitWinCmdLineAlloc(allocator, c) catch return 0)
    else
        std.ArrayList([]u8).empty;
    defer {
        for (tokens.items) |t| allocator.free(t);
        tokens.deinit(allocator);
    }

    const raw_exe: []const u8 = if (app_opt) |a|
        a
    else if (tokens.items.len > 0)
        tokens.items[0]
    else
        return 0;

    const rest_args: []const []u8 = if (cmd_is_params_only)
        tokens.items
    else if (app_opt != null)
        (if (tokens.items.len > 1) tokens.items[1..] else &.{})
    else if (tokens.items.len > 1)
        tokens.items[1..]
    else
        &.{};

    const is_exe = std.ascii.endsWithIgnoreCase(raw_exe, ".exe") or
        std.mem.indexOfScalar(u8, raw_exe, '\\') != null or
        (raw_exe.len >= 2 and raw_exe[1] == ':');

    var self_exe_arr: [4096]u8 = undefined;
    var self_exe_buf: ?[]u8 = null;
    defer if (self_exe_buf) |s| allocator.free(s);
    if (os_thunks.selfExePathZ(&self_exe_arr)) |se| {
        self_exe_buf = allocator.dupe(u8, se) catch null;
    } else if (realpath("/proc/self/exe", null)) |rp| {
        defer free(@ptrCast(rp));
        self_exe_buf = allocator.dupe(u8, std.mem.span(rp)) catch null;
    }

    var argv_z: std.ArrayList(?[*:0]const u8) = .empty;
    defer argv_z.deinit(allocator);

    var exec_bin_z: [:0]u8 = undefined;
    if (is_exe) {
        const vodka_bin = self_exe_buf orelse "vodka";
        exec_bin_z = allocator.dupeSentinel(u8, vodka_bin, 0) catch return 0;
        argv_z.append(allocator, exec_bin_z.ptr) catch return 0;
        if (std.mem.endsWith(u8, vodka_bin, "vodka-pe")) {
            argv_z.append(allocator, "--run") catch return 0;
        }
        const posix_exe = path_mod.win32ToPosixAlloc(allocator, raw_exe, null) catch raw_exe;
        const exe_z = allocator.dupeSentinel(u8, posix_exe, 0) catch return 0;
        argv_z.append(allocator, exe_z.ptr) catch return 0;
    } else {
        const posix = path_mod.win32ToPosixAlloc(allocator, raw_exe, null) catch return 0;
        exec_bin_z = allocator.dupeSentinel(u8, posix, 0) catch return 0;
        argv_z.append(allocator, exec_bin_z.ptr) catch return 0;
    }

    for (rest_args) |a| {
        const az = allocator.dupeSentinel(u8, a, 0) catch continue;
        argv_z.append(allocator, az.ptr) catch {};
    }
    argv_z.append(allocator, null) catch return 0;

    var posix_wd_z: ?[:0]u8 = null;
    defer if (posix_wd_z) |wd| allocator.free(wd);
    if (work_dir_opt) |wd_raw| {
        if (wd_raw.len > 0) {
            if (path_mod.win32ToPosixAlloc(allocator, wd_raw, null)) |pwd| {
                defer allocator.free(pwd);
                posix_wd_z = allocator.dupeSentinel(u8, pwd, 0) catch null;
            } else |_| {}
        }
    }

    const crash_handler = isCrashHandlerExe(raw_exe);
    if (crash_handler) {
        os_thunks.setExitCleanupCallback(&terminateCrashHandlersOnExit);
    }

    const pid = fork();
    if (pid < 0) return 0;
    if (pid == 0) {
        if (crash_handler) {
            if (builtin.os.tag == .linux) {
                _ = linux_proc.prctl(PR_SET_PDEATHSIG, SIGKILL);
            } else if (builtin.os.tag == .freebsd) {
                var sig: c_int = SIGKILL;
                _ = bsd_proc.procctl(0, 0, 11, &sig); // P_PID, current, PROC_PDEATHSIG_CTL
            }
        }
        if (posix_wd_z) |wd| _ = chdir(wd.ptr);
        _ = execvp(exec_bin_z.ptr, argv_z.items.ptr);
        _exit(127);
    }

    for (&g_procs, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .pid = pid,
                .exited = false,
                .exit_code = STILL_ACTIVE,
                .is_crash_handler = crash_handler,
            };
            pi.* = .{
                .hProcess = 0x4000 + idx,
                .hThread = 0x4100 + idx,
                .dwProcessId = @intCast(pid),
                .dwThreadId = @intCast(pid),
            };
            return 1;
        }
    }
    return 0;
}

pub fn spawnShellProcess(file_path: []const u8, params_opt: ?[]const u8, work_dir_opt: ?[]const u8, pi: *ProcessInformation) i32 {
    return spawnWinProcessEx(file_path, params_opt, work_dir_opt, true, pi);
}

pub fn thunkCreateProcessA(
    app_name_c: ?[*:0]const u8,
    cmd_line_c: ?[*:0]const u8,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: i32,
    _: u32,
    _: ?*anyopaque,
    cur_dir_c: ?[*:0]const u8,
    _: ?*anyopaque,
    proc_info: ?*ProcessInformation,
) callconv(win64_cc) i32 {
    const pi = proc_info orelse return 0;
    const app_s: ?[]const u8 = if (app_name_c) |a| std.mem.span(a) else null;
    const cmd_s: ?[]const u8 = if (cmd_line_c) |c| std.mem.span(c) else null;
    const dir_s: ?[]const u8 = if (cur_dir_c) |d| std.mem.span(d) else null;
    return spawnWinProcessEx(app_s, cmd_s, dir_s, false, pi);
}

pub fn thunkCreateProcessW(
    app_name_w: ?[*:0]const u16,
    cmd_line_w: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: i32,
    _: u32,
    _: ?*anyopaque,
    cur_dir_w: ?[*:0]const u16,
    _: ?*anyopaque,
    proc_info: ?*ProcessInformation,
) callconv(win64_cc) i32 {
    const pi = proc_info orelse return 0;
    const allocator = std.heap.c_allocator;
    const app_u: ?[]u8 = if (app_name_w) |aw| (path_mod.utf16ZToUtf8Alloc(allocator, aw) catch null) else null;
    defer if (app_u) |a| allocator.free(a);
    const cmd_u: ?[]u8 = if (cmd_line_w) |cw| (path_mod.utf16ZToUtf8Alloc(allocator, cw) catch null) else null;
    defer if (cmd_u) |c| allocator.free(c);
    const dir_u: ?[]u8 = if (cur_dir_w) |dw| (path_mod.utf16ZToUtf8Alloc(allocator, dw) catch null) else null;
    defer if (dir_u) |d| allocator.free(d);
    const rc = spawnWinProcessEx(app_u, cmd_u, dir_u, false, pi);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: CreateProcessW(app=\"{s}\", cmd=\"{s}\") -> {d}\n", .{ app_u orelse "", cmd_u orelse "", rc });
    }
    return rc;
}

pub fn thunkGetExitCodeProcess(h: usize, out_code: ?*u32) callconv(win64_cc) i32 {
    const oc = out_code orelse return 0;
    if (h == std.math.maxInt(usize) or h == 0x4F00) {
        oc.* = STILL_ACTIVE;
        return 1;
    }
    if (h < 0x4000) return 0;
    const idx = h - 0x4000;
    if (idx >= g_procs.len or !g_procs[idx].in_use) return 0;
    if (!g_procs[idx].exited) {
        var st: c_int = 0;
        const r = waitpid(g_procs[idx].pid, &st, WNOHANG);
        if (r == g_procs[idx].pid) {
            g_procs[idx].exited = true;
            g_procs[idx].exit_code = @intCast((st >> 8) & 0xff);
        } else {
            oc.* = STILL_ACTIVE;
            return 1;
        }
    }
    oc.* = g_procs[idx].exit_code;
    return 1;
}

pub fn thunkTerminateProcess(h: usize, exit_code: u32) callconv(win64_cc) i32 {
    if (h == std.math.maxInt(usize) or h == 0 or h == 0x4F00) {
        os_thunks.markShuttingDown();
        os_thunks.runExitCleanup();
        _exit(@intCast(exit_code & 0xff));
    }
    if (h < 0x4000) return 0;
    const idx = h - 0x4000;
    if (idx >= g_procs.len or !g_procs[idx].in_use) return 0;
    _ = kill(g_procs[idx].pid, SIGKILL);
    g_procs[idx].exited = true;
    g_procs[idx].exit_code = exit_code;
    return 1;
}

pub fn resolveProcThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "CreatePipe", @intFromPtr(&thunkCreatePipe) },
        .{ "GetFileSizeEx", @intFromPtr(&thunkGetFileSizeEx) },
        .{ "FindFirstFileA", @intFromPtr(&thunkFindFirstFileA) },
        .{ "FindNextFileA", @intFromPtr(&thunkFindNextFileA) },
        .{ "CreateProcessA", @intFromPtr(&thunkCreateProcessA) },
        .{ "CreateProcessW", @intFromPtr(&thunkCreateProcessW) },
        .{ "GetExitCodeProcess", @intFromPtr(&thunkGetExitCodeProcess) },
        .{ "TerminateProcess", @intFromPtr(&thunkTerminateProcess) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "proc_thunks wildcard matching and pipe round-trip" {
    try std.testing.expect(wildcardMatch("*.dll", "kernel32.DLL"));
    try std.testing.expect(wildcardMatch("vodka_?.exe", "vodka_1.exe"));
    try std.testing.expect(!wildcardMatch("*.exe", "ntdll.dll"));

    var rh: usize = 0;
    var wh: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), thunkCreatePipe(&rh, &wh, null, 0));
    try std.testing.expect(rh != 0 and wh != 0);
    _ = os_thunks.thunkCloseHandle(rh);
    _ = os_thunks.thunkCloseHandle(wh);
}
