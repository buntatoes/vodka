// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka top-level CLI launcher.
// Locates ntdll.so relative to the executable, configured libdir, or VODKADLLPATH,
// and calls vodka_main(argc, argv).
// Set sail for Laugh Tale — even the Going Merry started with a clean main().

const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");

const RTLD_NOW: c_int = 2;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn dlerror() ?[*:0]const u8;
extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

const VodkaMainFn = *const fn (argc: c_int, argv: [*]const [*:0]const u8) callconv(.c) void;

pub fn hostArchDir() []const u8 {
    return switch (builtin.cpu.arch) {
        .x86_64 => "/x86_64-unix",
        .x86 => "/i386-unix",
        .aarch64 => "/aarch64-unix",
        .arm => "/arm-unix",
        else => "",
    };
}

pub fn dirnameOf(path: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| {
        return if (idx == 0) "/" else path[0..idx];
    }
    return ".";
}

/// Compute installed `libdir` relative to runtime `bindir`.
pub fn buildRelativeLibdir(
    allocator: std.mem.Allocator,
    runtime_bindir: []const u8,
    config_bindir: []const u8,
    config_libdir: []const u8,
) ![]u8 {
    var bin_it = std.mem.tokenizeScalar(u8, config_bindir, '/');
    var lib_it = std.mem.tokenizeScalar(u8, config_libdir, '/');

    var bin_parts: std.ArrayList([]const u8) = .empty;
    defer bin_parts.deinit(allocator);
    var lib_parts: std.ArrayList([]const u8) = .empty;
    defer lib_parts.deinit(allocator);

    while (bin_it.next()) |p| try bin_parts.append(allocator, p);
    while (lib_it.next()) |p| try lib_parts.append(allocator, p);

    var common: usize = 0;
    while (common < bin_parts.items.len and common < lib_parts.items.len and
        std.mem.eql(u8, bin_parts.items[common], lib_parts.items[common]))
    {
        common += 1;
    }

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    try out.appendSlice(allocator, runtime_bindir);

    var ups = bin_parts.items.len - common;
    while (ups > 0) : (ups -= 1) {
        try out.appendSlice(allocator, "/..");
    }
    for (lib_parts.items[common..]) |part| {
        try out.append(allocator, '/');
        try out.appendSlice(allocator, part);
    }
    return try out.toOwnedSlice(allocator);
}

fn tryOpenCandidate(allocator: std.mem.Allocator, fmt_parts: []const []const u8) ?*anyopaque {
    var total: usize = 0;
    for (fmt_parts) |p| total += p.len;
    const buf = allocator.allocSentinel(u8, total, 0) catch return null;
    defer allocator.free(buf);
    var pos: usize = 0;
    for (fmt_parts) |p| {
        @memcpy(buf[pos .. pos + p.len], p);
        pos += p.len;
    }
    return dlopen(buf.ptr, RTLD_NOW);
}

fn getBindir(allocator: std.mem.Allocator, argv0: ?[*:0]const u8) !?[]u8 {
    if (builtin.os.tag == .linux) {
        if (realpath("/proc/self/exe", null)) |p| {
            defer free(@ptrCast(p));
            return try allocator.dupe(u8, dirnameOf(std.mem.span(p)));
        }
    }
    if (argv0) |a0| {
        if (realpath(a0, null)) |p| {
            defer free(@ptrCast(p));
            return try allocator.dupe(u8, dirnameOf(std.mem.span(p)));
        }
    }
    return null;
}

fn loadNtdll(allocator: std.mem.Allocator, bindir: ?[]const u8) ?*anyopaque {
    const arch_dir = hostArchDir();

    if (bindir) |bd| {
        if (tryOpenCandidate(allocator, &.{ bd, "/../lib/vodka", arch_dir, "/ntdll.so" })) |h| return h;
        if (tryOpenCandidate(allocator, &.{ bd, "/../lib/libvodka_ntdll.so" })) |h| return h;
        if (buildRelativeLibdir(allocator, bd, build_options.bindir, build_options.libdir)) |rel_lib| {
            defer allocator.free(rel_lib);
            if (tryOpenCandidate(allocator, &.{ rel_lib, "/vodka", arch_dir, "/ntdll.so" })) |h| return h;
            if (tryOpenCandidate(allocator, &.{ rel_lib, "/libvodka_ntdll.so" })) |h| return h;
        } else |_| {}
    }

    if (tryOpenCandidate(allocator, &.{ build_options.libdir, "/vodka", arch_dir, "/ntdll.so" })) |h| return h;

    if (getenv("VODKADLLPATH")) |env_c| {
        var it = std.mem.tokenizeScalar(u8, std.mem.span(env_c), ':');
        while (it.next()) |dir| {
            if (tryOpenCandidate(allocator, &.{ dir, arch_dir, "/ntdll.so" })) |h| return h;
            if (tryOpenCandidate(allocator, &.{ dir, "/ntdll.so" })) |h| return h;
        }
    }

    return null;
}

fn writeStdout(msg: []const u8) void {
    _ = write(1, msg.ptr, msg.len);
}

fn writeStderr(msg: []const u8) void {
    _ = write(2, msg.ptr, msg.len);
}

pub fn isNeatVerb(arg: []const u8) bool {
    return std.mem.eql(u8, arg, "on-the-rocks") or
        std.mem.eql(u8, arg, "--proof") or
        std.mem.eql(u8, arg, "neat");
}

pub const vodka_rocks_card =
    \\
    \\       .---------------.
    \\       |               |
    \\       |  .___.        |
    \\       |  |   | .___.  |
    \\       |  '---' |   |  |
    \\       |~~~~~~~~'---'~~|
    \\       |               |
    \\       '==============='
    \\
    \\  Vodka 0.1 — 100 proof: pure Zig, inline assembly, distilled from scratch, served neat on Wayland.
    \\  Pairs effortlessly with Bitters & Tonic in a chilled Pisco glass.
    \\
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const argv_vec = init.minimal.args.vector;
    if (argv_vec.len == 2 and isNeatVerb(std.mem.span(argv_vec[1]))) {
        writeStdout(vodka_rocks_card);
        return 0;
    }

    const argc: c_int = @intCast(argv_vec.len);
    const argv0: ?[*:0]const u8 = if (argv_vec.len > 0) argv_vec[0] else null;

    const bindir = (getBindir(allocator, argv0) catch null);
    defer if (bindir) |b| allocator.free(b);

    const handle = loadNtdll(allocator, bindir) orelse {
        writeStderr("vodka: could not load ntdll.so: ");
        if (dlerror()) |err_c| {
            writeStderr(std.mem.span(err_c));
        } else {
            writeStderr("unknown error");
        }
        writeStderr("\n");
        return 1;
    };

    if (dlsym(handle, "vodka_main")) |sym| {
        const init_func: VodkaMainFn = @ptrCast(@alignCast(sym));
        init_func(argc, argv_vec.ptr);
    }

    writeStderr("vodka: vodka_main function not found in ntdll.so\n");
    return 1;
}

test "buildRelativeLibdir resolves standard FHS and custom prefixes" {
    const allocator = std.testing.allocator;

    {
        const p = try buildRelativeLibdir(allocator, "/opt/pisco/files/bin", "/usr/local/bin", "/usr/local/lib");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/opt/pisco/files/bin/../lib", p);
    }
    {
        const p = try buildRelativeLibdir(allocator, "/custom/bin", "/usr/bin", "/usr/lib64");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/custom/bin/../lib64", p);
    }
}

test "dirnameOf extracts directory properly" {
    try std.testing.expectEqualStrings("/usr/bin", dirnameOf("/usr/bin/vodka"));
    try std.testing.expectEqualStrings("/", dirnameOf("/vodka"));
    try std.testing.expectEqualStrings(".", dirnameOf("vodka"));
}

test "auxiliary CLI flag dispatch" {
    try std.testing.expect(isNeatVerb("on-the-rocks"));
    try std.testing.expect(isNeatVerb("--proof"));
    try std.testing.expect(isNeatVerb("neat"));
    try std.testing.expect(!isNeatVerb("notepad.exe"));
    try std.testing.expect(!isNeatVerb("--version"));
    try std.testing.expect(std.mem.indexOf(u8, vodka_rocks_card, "100 proof") != null);
}
