// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-makedep: Recursive include graph resolver and GNU Makefile dependency rule emitter.
// Resolves transitive dependencies with cycle protection, deduplication, and Make escaping.

const std = @import("std");
const scanner = @import("scanner.zig");

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

const O_RDONLY: c_int = 0;

pub const ResolverConfig = struct {
    include_dirs: []const []const u8 = &.{},
    include_system: bool = false,
    phony_targets: bool = false,
    max_depth: usize = 64,
};

pub const DependencySet = struct {
    target: []u8,
    deps: std.ArrayList([]u8) = .empty,

    pub fn deinit(self: *DependencySet, allocator: std.mem.Allocator) void {
        allocator.free(self.target);
        for (self.deps.items) |d| allocator.free(d);
        self.deps.deinit(allocator);
    }
};

pub fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(z);

    const fd = open(z.ptr, O_RDONLY);
    if (fd < 0) return error.FileNotFound;
    defer _ = close(fd);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
        if (buf.items.len > 16 * 1024 * 1024) return error.FileTooLarge;
    }
    return buf.toOwnedSlice(allocator);
}

pub fn fileExists(allocator: std.mem.Allocator, path: []const u8) bool {
    const z = allocator.dupeSentinel(u8, path, 0) catch return false;
    defer allocator.free(z);
    const fd = open(z.ptr, O_RDONLY);
    if (fd < 0) return false;
    _ = close(fd);
    return true;
}

pub fn dirname(path: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| {
        if (idx == 0) return "/";
        return path[0..idx];
    }
    return ".";
}

pub fn joinNormalized(allocator: std.mem.Allocator, base: []const u8, rel: []const u8) ![]u8 {
    if (rel.len > 0 and rel[0] == '/') return allocator.dupe(u8, rel);
    if (std.mem.eql(u8, base, ".") or base.len == 0) return allocator.dupe(u8, rel);
    if (base[base.len - 1] == '/') {
        return std.fmt.allocPrint(allocator, "{s}{s}", .{ base, rel });
    }
    return std.fmt.allocPrint(allocator, "{s}/{s}", .{ base, rel });
}

pub fn resolveDependencies(
    allocator: std.mem.Allocator,
    source_path: []const u8,
    target_override: ?[]const u8,
    cfg: ResolverConfig,
) !DependencySet {
    const target_name = if (target_override) |t|
        try allocator.dupe(u8, t)
    else
        try defaultObjectName(allocator, source_path);

    var result = DependencySet{ .target = target_name };
    errdefer result.deinit(allocator);

    var visited = std.StringHashMap(void).init(allocator);
    defer {
        var it = visited.keyIterator();
        while (it.next()) |k| allocator.free(k.*);
        visited.deinit();
    }

    try walkFile(allocator, source_path, cfg, 0, &visited, &result);
    return result;
}

fn walkFile(
    allocator: std.mem.Allocator,
    path: []const u8,
    cfg: ResolverConfig,
    depth: usize,
    visited: *std.StringHashMap(void),
    out: *DependencySet,
) !void {
    if (depth > cfg.max_depth) return;
    if (visited.contains(path)) return;

    const owned_key = try allocator.dupe(u8, path);
    errdefer allocator.free(owned_key);
    try visited.put(owned_key, {});

    try out.deps.append(allocator, try allocator.dupe(u8, path));

    const content = readFileAlloc(allocator, path) catch return;
    defer allocator.free(content);

    const includes = try scanner.scanSource(allocator, content);
    defer allocator.free(includes);

    const cur_dir = dirname(path);
    for (includes) |inc| {
        if (inc.kind == .angled and !cfg.include_system and cfg.include_dirs.len == 0) {
            continue;
        }
        if (try locateInclude(allocator, cur_dir, inc, cfg)) |resolved| {
            defer allocator.free(resolved);
            if (inc.kind == .rc_asset) {
                if (!visited.contains(resolved)) {
                    const rk = try allocator.dupe(u8, resolved);
                    try visited.put(rk, {});
                    try out.deps.append(allocator, try allocator.dupe(u8, resolved));
                }
            } else {
                try walkFile(allocator, resolved, cfg, depth + 1, visited, out);
            }
        }
    }
}

fn locateInclude(
    allocator: std.mem.Allocator,
    cur_dir: []const u8,
    inc: scanner.IncludeDirective,
    cfg: ResolverConfig,
) !?[]u8 {
    // Quoted includes, IDL imports, and RC assets check relative to the current file first
    if (inc.kind != .angled) {
        const local_cand = try joinNormalized(allocator, cur_dir, inc.path);
        if (fileExists(allocator, local_cand)) return local_cand;
        allocator.free(local_cand);
    }

    // Search -I include directories in order
    for (cfg.include_dirs) |dir| {
        const cand = try joinNormalized(allocator, dir, inc.path);
        if (fileExists(allocator, cand)) return cand;
        allocator.free(cand);
    }

    return null;
}

pub fn defaultObjectName(allocator: std.mem.Allocator, source_path: []const u8) ![]u8 {
    if (std.mem.lastIndexOfScalar(u8, source_path, '.')) |dot| {
        const ext = source_path[dot..];
        if (std.ascii.eqlIgnoreCase(ext, ".rc")) {
            return std.fmt.allocPrint(allocator, "{s}.res", .{source_path[0..dot]});
        }
        if (std.ascii.eqlIgnoreCase(ext, ".idl")) {
            return std.fmt.allocPrint(allocator, "{s}.h", .{source_path[0..dot]});
        }
        return std.fmt.allocPrint(allocator, "{s}.o", .{source_path[0..dot]});
    }
    return std.fmt.allocPrint(allocator, "{s}.o", .{source_path});
}

pub fn formatMakeRule(
    allocator: std.mem.Allocator,
    set: *const DependencySet,
    phony_targets: bool,
) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    try appendMakeEscaped(&buf, allocator, set.target);
    try buf.append(allocator, ':');

    var col: usize = set.target.len + 1;
    for (set.deps.items) |dep| {
        if (col + dep.len + 2 > 78) {
            try buf.appendSlice(allocator, " \\\n ");
            col = 1;
        }
        try buf.append(allocator, ' ');
        try appendMakeEscaped(&buf, allocator, dep);
        col += dep.len + 1;
    }
    try buf.append(allocator, '\n');

    if (phony_targets and set.deps.items.len > 1) {
        for (set.deps.items[1..]) |dep| {
            try appendMakeEscaped(&buf, allocator, dep);
            try buf.appendSlice(allocator, ":\n");
        }
    }

    return buf.toOwnedSlice(allocator);
}

fn appendMakeEscaped(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, path: []const u8) !void {
    for (path) |c| {
        if (c == ' ' or c == '#') {
            try buf.append(allocator, '\\');
            try buf.append(allocator, c);
        } else if (c == '$') {
            try buf.appendSlice(allocator, "$$");
        } else {
            try buf.append(allocator, c);
        }
    }
}

test "formatMakeRule emits wrapped GNU Make dependencies with phony headers" {
    const alloc = std.testing.allocator;
    var set = DependencySet{ .target = try alloc.dupe(u8, "src/main.o") };
    defer set.deinit(alloc);

    try set.deps.append(alloc, try alloc.dupe(u8, "src/main.c"));
    try set.deps.append(alloc, try alloc.dupe(u8, "include/config.h"));
    try set.deps.append(alloc, try alloc.dupe(u8, "include/my header.h"));

    const rule = try formatMakeRule(alloc, &set, true);
    defer alloc.free(rule);

    try std.testing.expect(std.mem.indexOf(u8, rule, "src/main.o: src/main.c include/config.h include/my\\ header.h\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, rule, "include/config.h:\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, rule, "include/my\\ header.h:\n") != null);
}

test "defaultObjectName maps .c, .rc, and .idl extensions" {
    const alloc = std.testing.allocator;
    const o1 = try defaultObjectName(alloc, "foo/bar.c");
    defer alloc.free(o1);
    try std.testing.expectEqualStrings("foo/bar.o", o1);

    const o2 = try defaultObjectName(alloc, "res/app.rc");
    defer alloc.free(o2);
    try std.testing.expectEqualStrings("res/app.res", o2);

    const o3 = try defaultObjectName(alloc, "idl/iface.idl");
    defer alloc.free(o3);
    try std.testing.expectEqualStrings("idl/iface.h", o3);
}
