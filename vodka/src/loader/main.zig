// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka runtime loader.
// Exports vodka_r_debug / vodka_main_preload_info for vodka-preloader, locates
// libvodka_ntdll.so across VODKADLLPATH / executable dir / sibling ../lib
// (falling back to ntdll.so), and transfers execution to vodka_main(argc, argv).

const std = @import("std");
const builtin = @import("builtin");

pub const PreloadInfo = extern struct {
    addr: ?*anyopaque,
    size: usize,
};

// Exported global ABI symbols patched in-place by vodka-preloader
// via DT_GNU_HASH / DT_HASH lookup before ld.so transfers control to main.
pub export var vodka_r_debug: ?*anyopaque = null;
pub export var vodka_main_preload_info: ?*const PreloadInfo = null;

const RTLD_NOW: c_int = 2;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn dlerror() ?[*:0]const u8;
extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn pthread_self() usize;
extern "c" fn pthread_detach(thread: usize) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

const VodkaMainFn = *const fn (argc: c_int, argv: [*]const [*:0]const u8) callconv(.c) void;

pub fn removeTail(allocator: std.mem.Allocator, str: []const u8, tail: []const u8) !?[]u8 {
    if (str.len < tail.len) return null;
    if (!std.mem.endsWith(u8, str, tail)) return null;
    return try allocator.dupe(u8, str[0 .. str.len - tail.len]);
}

pub fn buildPathZ(allocator: std.mem.Allocator, dir: []const u8, name: []const u8) ![:0]u8 {
    if (dir.len == 0) {
        return try allocator.dupeSentinel(u8, name, 0);
    }
    const need_slash = dir[dir.len - 1] != '/';
    const total = dir.len + @as(usize, if (need_slash) 1 else 0) + name.len;
    var buf = try allocator.allocSentinel(u8, total, 0);
    @memcpy(buf[0..dir.len], dir);
    var pos: usize = dir.len;
    if (need_slash) {
        buf[pos] = '/';
        pos += 1;
    }
    @memcpy(buf[pos .. pos + name.len], name);
    return buf;
}

pub fn resolveDirFromFullpath(allocator: std.mem.Allocator, fullpath: []const u8) ![]u8 {
    // Handle multi-arch i386-unix/vodka64[-preloader] -> x86_64-unix layout.
    const tails = [_][]const u8{
        "i386-unix/vodka64-preloader",
        "i386-unix/vodka64",
    };
    for (tails) |tail| {
        if (try removeTail(allocator, fullpath, tail)) |prefix| {
            defer allocator.free(prefix);
            const joined = try buildPathZ(allocator, prefix, "x86_64-unix");
            defer allocator.free(joined);
            return try allocator.dupe(u8, joined);
        }
    }

    if (std.mem.lastIndexOfScalar(u8, fullpath, '/')) |idx| {
        const end = if (idx == 0) 1 else idx;
        return try allocator.dupe(u8, fullpath[0..end]);
    }
    return try allocator.dupe(u8, fullpath);
}

/// Compute sibling `../lib/<lib_name>` path from an executable directory
/// (e.g. `zig-out/bin` -> `zig-out/lib/libvodka_ntdll.so`).
pub fn computeSiblingLibPath(allocator: std.mem.Allocator, dir: []const u8, lib_name: []const u8) ![:0]u8 {
    const trimmed = std.mem.trimEnd(u8, dir, "/");
    if (trimmed.len == 0) {
        return try buildPathZ(allocator, "/lib", lib_name);
    }
    if (std.mem.lastIndexOfScalar(u8, trimmed, '/')) |idx| {
        const parent = if (idx == 0) "/" else trimmed[0..idx];
        const lib_dir = try buildPathZ(allocator, parent, "lib");
        defer allocator.free(lib_dir);
        return try buildPathZ(allocator, lib_dir, lib_name);
    }
    return try buildPathZ(allocator, "lib", lib_name);
}

fn realpathDirname(allocator: std.mem.Allocator, name: [*:0]const u8) !?[]u8 {
    const resolved_c = realpath(name, null) orelse return null;
    defer free(@ptrCast(resolved_c));
    const fullpath = std.mem.span(resolved_c);
    return try resolveDirFromFullpath(allocator, fullpath);
}

pub fn computeNtdllPath(allocator: std.mem.Allocator, dir: []const u8) ![:0]u8 {
    if (try removeTail(allocator, dir, "/loader")) |parent| {
        defer allocator.free(parent);
        return try buildPathZ(allocator, parent, "dlls/ntdll/ntdll.so");
    }
    return try buildPathZ(allocator, dir, "ntdll.so");
}

pub fn collectDllPathCandidates(
    allocator: std.mem.Allocator,
    dll_path_env: []const u8,
    lib_name: []const u8,
) !std.ArrayList([:0]u8) {
    var out: std.ArrayList([:0]u8) = .empty;
    errdefer {
        for (out.items) |item| allocator.free(item);
        out.deinit(allocator);
    }
    var it = std.mem.splitScalar(u8, dll_path_env, ':');
    while (it.next()) |dir| {
        if (dir.len == 0) continue;
        const candidate = try buildPathZ(allocator, dir, lib_name);
        try out.append(allocator, candidate);
    }
    return out;
}

fn tryDlopenFromVodkaDllPath(allocator: std.mem.Allocator, lib_name: []const u8) ?*anyopaque {
    const env_c = getenv("VODKADLLPATH") orelse return null;
    var candidates = collectDllPathCandidates(allocator, std.mem.span(env_c), lib_name) catch return null;
    defer {
        for (candidates.items) |item| allocator.free(item);
        candidates.deinit(allocator);
    }
    for (candidates.items) |candidate| {
        if (dlopen(candidate.ptr, RTLD_NOW)) |h| return h;
    }
    return null;
}

fn tryDlopenNamed(allocator: std.mem.Allocator, path_z: ?[*:0]const u8, lib_name: []const u8) ?*anyopaque {
    const p = path_z orelse return null;
    const dir = (realpathDirname(allocator, p) catch return null) orelse return null;
    defer allocator.free(dir);

    const full_path = buildPathZ(allocator, dir, lib_name) catch return null;
    defer allocator.free(full_path);

    return dlopen(full_path.ptr, RTLD_NOW);
}

fn tryDlopenSiblingLib(allocator: std.mem.Allocator, path_z: ?[*:0]const u8, lib_name: []const u8) ?*anyopaque {
    const p = path_z orelse return null;
    const dir = (realpathDirname(allocator, p) catch return null) orelse return null;
    defer allocator.free(dir);

    const sib_path = computeSiblingLibPath(allocator, dir, lib_name) catch return null;
    defer allocator.free(sib_path);

    return dlopen(sib_path.ptr, RTLD_NOW);
}

fn tryDlopen(allocator: std.mem.Allocator, path_z: ?[*:0]const u8) ?*anyopaque {
    const p = path_z orelse return null;
    const dir = (realpathDirname(allocator, p) catch return null) orelse return null;
    defer allocator.free(dir);

    const ntdll_path = computeNtdllPath(allocator, dir) catch return null;
    defer allocator.free(ntdll_path);

    return dlopen(ntdll_path.ptr, RTLD_NOW);
}

fn getSelfExe() ?[*:0]const u8 {
    return switch (builtin.os.tag) {
        .linux, .netbsd => "/proc/self/exe",
        else => null,
    };
}

pub fn countPreloadRanges(info_ptr: ?*const PreloadInfo) usize {
    const base = info_ptr orelse return 0;
    const items: [*]const PreloadInfo = @ptrCast(base);
    var count: usize = 0;
    while (items[count].size != 0) : (count += 1) {}
    return count;
}

fn writeStdout(msg: []const u8) void {
    _ = write(1, msg.ptr, msg.len);
}

fn writeStderr(msg: []const u8) void {
    _ = write(2, msg.ptr, msg.len);
}

fn printLoaderInfo() void {
    const vodka_ranges = countPreloadRanges(vodka_main_preload_info);
    var buf: [384]u8 = undefined;
    const line = std.fmt.bufPrint(
        &buf,
        "vodka-loader: arch={s} bits={d} vodka_preload={}({d}) vodka_r_debug={}\n",
        .{
            @tagName(builtin.cpu.arch),
            @sizeOf(usize) * 8,
            vodka_main_preload_info != null,
            vodka_ranges,
            vodka_r_debug != null,
        },
    ) catch "vodka-loader: info formatting error\n";
    writeStdout(line);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const argv_vec = init.minimal.args.vector;
    const argc: c_int = @intCast(argv_vec.len);
    const argv0: ?[*:0]const u8 = if (argv_vec.len > 0) argv_vec[0] else null;

    // Keep exported ABI globals live so the linker cannot dead-strip them.
    std.mem.doNotOptimizeAway(&vodka_r_debug);
    std.mem.doNotOptimizeAway(&vodka_main_preload_info);

    if (argv_vec.len >= 2 and std.mem.eql(u8, std.mem.span(argv_vec[1]), "--loader-info")) {
        printLoaderInfo();
        return 0;
    }

    const self_exe = getSelfExe();

    // 1. Prefer Vodka's native libvodka_ntdll.so + vodka_main:
    //    VODKADLLPATH -> executable dir -> sibling ../lib/libvodka_ntdll.so.
    const vodka_handle = tryDlopenFromVodkaDllPath(allocator, "libvodka_ntdll.so") orelse
        tryDlopenNamed(allocator, self_exe, "libvodka_ntdll.so") orelse
        tryDlopenNamed(allocator, argv0, "libvodka_ntdll.so") orelse
        tryDlopenSiblingLib(allocator, self_exe, "libvodka_ntdll.so") orelse
        tryDlopenSiblingLib(allocator, argv0, "libvodka_ntdll.so");
    if (vodka_handle) |vh| {
        if (dlsym(vh, "vodka_main")) |sym| {
            const init_func: VodkaMainFn = @ptrCast(@alignCast(sym));
            init_func(argc, argv_vec.ptr);
            return 0;
        }
        writeStderr("vodka: vodka_main entry function not found in libvodka_ntdll.so\n");
        return 1;
    }

    // 2. Fallback to ntdll.so (`vodka_main`).
    const handle = tryDlopen(allocator, self_exe) orelse tryDlopen(allocator, argv0);
    if (handle) |h| {
        if (dlsym(h, "vodka_main")) |sym| {
            const init_func: VodkaMainFn = @ptrCast(@alignCast(sym));
            init_func(argc, argv_vec.ptr);
            return 0;
        }
        writeStderr("vodka: entry function not found in ntdll library\n");
        return 1;
    }

    writeStderr("vodka: could not load libvodka_ntdll.so / ntdll.so: ");
    if (dlerror()) |err_c| {
        writeStderr(std.mem.span(err_c));
    } else {
        writeStderr("unknown error");
    }
    writeStderr("\n");

    // Force importing libpthread for OpenGL / Vulkan graphics drivers.
    _ = pthread_detach(pthread_self());
    return 1;
}

test "resolveDirFromFullpath handles standard and multi-arch i386-unix/vodka64 paths" {
    const allocator = std.testing.allocator;

    {
        const dir = try resolveDirFromFullpath(allocator, "/opt/vodka/lib/vodka/x86_64-unix/vodka");
        defer allocator.free(dir);
        try std.testing.expectEqualStrings("/opt/vodka/lib/vodka/x86_64-unix", dir);
    }
    {
        const dir = try resolveDirFromFullpath(allocator, "/opt/vodka/lib/vodka/i386-unix/vodka64-preloader");
        defer allocator.free(dir);
        try std.testing.expectEqualStrings("/opt/vodka/lib/vodka/x86_64-unix", dir);
    }
    {
        const dir = try resolveDirFromFullpath(allocator, "/opt/vodka/lib/vodka/i386-unix/vodka64");
        defer allocator.free(dir);
        try std.testing.expectEqualStrings("/opt/vodka/lib/vodka/x86_64-unix", dir);
    }
    {
        const dir = try resolveDirFromFullpath(allocator, "/vodka");
        defer allocator.free(dir);
        try std.testing.expectEqualStrings("/", dir);
    }
}

test "computeNtdllPath handles in-tree loader and installed unix dirs" {
    const allocator = std.testing.allocator;

    {
        const p = try computeNtdllPath(allocator, "/build/vodka/loader");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/build/vodka/dlls/ntdll/ntdll.so", p);
    }
    {
        const p = try computeNtdllPath(allocator, "/opt/vodka/lib/vodka/x86_64-unix");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/opt/vodka/lib/vodka/x86_64-unix/ntdll.so", p);
    }
}

test "computeSiblingLibPath resolves ../lib/libvodka_ntdll.so from bin directories" {
    const allocator = std.testing.allocator;

    {
        const p = try computeSiblingLibPath(allocator, "/opt/vodka/zig-out/bin", "libvodka_ntdll.so");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/opt/vodka/zig-out/lib/libvodka_ntdll.so", p);
    }
    {
        const p = try computeSiblingLibPath(allocator, "bin", "libvodka_ntdll.so");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("lib/libvodka_ntdll.so", p);
    }
    {
        const p = try computeSiblingLibPath(allocator, "/bin", "libvodka_ntdll.so");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/lib/libvodka_ntdll.so", p);
    }
}

test "collectDllPathCandidates parses VODKADLLPATH and ABI globals are exported" {
    const allocator = std.testing.allocator;
    var candidates = try collectDllPathCandidates(allocator, "/tmp/a:/tmp/b/", "libvodka_ntdll.so");
    defer {
        for (candidates.items) |item| allocator.free(item);
        candidates.deinit(allocator);
    }
    try std.testing.expectEqual(@as(usize, 2), candidates.items.len);
    try std.testing.expectEqualStrings("/tmp/a/libvodka_ntdll.so", candidates.items[0]);
    try std.testing.expectEqualStrings("/tmp/b/libvodka_ntdll.so", candidates.items[1]);

    try std.testing.expect(vodka_r_debug == null);
    try std.testing.expect(vodka_main_preload_info == null);
}
