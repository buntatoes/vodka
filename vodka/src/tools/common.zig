// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared pure-Zig host-tool utility module for Vodka build and developer utilities.

const std = @import("std");
const builtin = @import("builtin");

pub const O_RDONLY: c_int = 0;
pub const O_WRONLY: c_int = 1;
pub const O_CREAT: c_int = 0o100;
pub const O_TRUNC: c_int = 0o1000;
pub const O_EXCL: c_int = 0o200;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn rename(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;
extern "c" fn getpid() c_int;

var atomic_tmp_counter: std.atomic.Value(u64) = std.atomic.Value(u64).init(0);

/// Write the entire slice to a POSIX file descriptor, handling partial writes.
pub fn writeFd(fd: c_int, slice: []const u8) void {
    var written: usize = 0;
    while (written < slice.len) {
        const res = write(fd, slice.ptr + written, slice.len - written);
        if (res <= 0) break;
        written += @intCast(res);
    }
}

/// Write the entire slice to a POSIX file descriptor, returning an error on failure.
pub fn writeAllFd(fd: c_int, slice: []const u8) !void {
    var written: usize = 0;
    while (written < slice.len) {
        const res = write(fd, slice.ptr + written, slice.len - written);
        if (res < 0) return error.WriteFailed;
        if (res == 0) return error.ShortWrite;
        written += @intCast(res);
    }
}

/// Read all bytes from an already-open POSIX file descriptor until EOF.
pub fn readFdAlloc(allocator: std.mem.Allocator, fd: c_int) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        try out.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try out.toOwnedSlice(allocator);
}

/// Read an entire file from disk into an allocator-owned buffer.
pub fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);

    const fd = open(path_z.ptr, O_RDONLY);
    if (fd < 0) return error.FileOpenFailed;
    defer _ = close(fd);

    return try readFdAlloc(allocator, fd);
}

/// Atomically write data to `path` by writing a sibling temp file and renaming it into place.
pub fn writeFileAtomic(allocator: std.mem.Allocator, path: []const u8, data: []const u8) !void {
    const seq = atomic_tmp_counter.fetchAdd(1, .monotonic);
    const pid = getpid();
    const tmp_path = try std.fmt.allocPrint(allocator, "{s}.tmp.{d}.{d}", .{ path, pid, seq });
    defer allocator.free(tmp_path);

    const tmp_z = try allocator.dupeSentinel(u8, tmp_path, 0);
    defer allocator.free(tmp_z);

    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);

    const fd = open(tmp_z.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
    if (fd < 0) return error.FileCreateFailed;

    var closed = false;
    errdefer {
        if (!closed) _ = close(fd);
        _ = unlink(tmp_z.ptr);
    }

    try writeAllFd(fd, data);
    if (close(fd) != 0) {
        closed = true;
        return error.FileCloseFailed;
    }
    closed = true;

    if (rename(tmp_z.ptr, path_z.ptr) != 0) {
        return error.FileRenameFailed;
    }
}

/// Check whether `path` refers to an existing directory.
pub fn isDirectory(allocator: std.mem.Allocator, path: []const u8) bool {
    const path_z = allocator.dupeSentinel(u8, path, 0) catch return false;
    defer allocator.free(path_z);

    if (builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        if (std.c.statx(std.c.AT.FDCWD, path_z.ptr, 0, .{ .TYPE = true }, &stx) != 0) return false;
        return std.c.S.ISDIR(stx.mode);
    } else {
        var st: std.c.Stat = undefined;
        if (std.c.stat(path_z.ptr, &st) != 0) return false;
        return std.c.S.ISDIR(st.mode);
    }
}

/// Query file size in bytes, returning null if inaccessible.
pub fn fileSize(allocator: std.mem.Allocator, path: []const u8) ?u64 {
    const path_z = allocator.dupeSentinel(u8, path, 0) catch return null;
    defer allocator.free(path_z);

    if (builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        if (std.c.statx(std.c.AT.FDCWD, path_z.ptr, 0, .{ .SIZE = true }, &stx) != 0) return null;
        return stx.size;
    } else {
        var st: std.c.Stat = undefined;
        if (std.c.stat(path_z.ptr, &st) != 0) return null;
        if (st.size < 0) return 0;
        return @intCast(st.size);
    }
}

/// Join directory and child path component with a single '/'.
pub fn joinPathAlloc(allocator: std.mem.Allocator, dir: []const u8, name: []const u8) ![]u8 {
    if (dir.len == 0) return try allocator.dupe(u8, name);
    if (name.len == 0) return try allocator.dupe(u8, dir);

    var trimmed_dir = dir;
    while (trimmed_dir.len > 1 and (trimmed_dir[trimmed_dir.len - 1] == '/' or trimmed_dir[trimmed_dir.len - 1] == '\\')) {
        trimmed_dir = trimmed_dir[0 .. trimmed_dir.len - 1];
    }

    var trimmed_name = name;
    while (trimmed_name.len > 0 and (trimmed_name[0] == '/' or trimmed_name[0] == '\\')) {
        trimmed_name = trimmed_name[1..];
    }

    if (trimmed_name.len == 0) return try allocator.dupe(u8, trimmed_dir);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator, trimmed_dir);
    if (!(trimmed_dir.len == 1 and (trimmed_dir[0] == '/' or trimmed_dir[0] == '\\'))) {
        try out.append(allocator, '/');
    }
    try out.appendSlice(allocator, trimmed_name);
    return try out.toOwnedSlice(allocator);
}

/// Convert all backslashes to forward slashes and collapse consecutive slashes.
pub fn normalizeSlashes(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var prev_slash = false;
    for (path) |ch| {
        const norm: u8 = if (ch == '\\') '/' else ch;
        if (norm == '/') {
            if (!prev_slash) {
                try out.append(allocator, '/');
                prev_slash = true;
            }
        } else {
            try out.append(allocator, norm);
            prev_slash = false;
        }
    }

    while (out.items.len > 1 and out.items[out.items.len - 1] == '/') {
        _ = out.pop();
    }
    return try out.toOwnedSlice(allocator);
}

fn isSlash(c: u8) bool {
    return c == '/' or c == '\\';
}

/// Return the directory component of a path without allocating.
pub fn dirnameOf(path: []const u8) []const u8 {
    if (path.len == 0) return ".";

    var end = path.len;
    while (end > 1 and isSlash(path[end - 1])) : (end -= 1) {}

    if (end == 1 and isSlash(path[0])) return path[0..1];

    var idx = end;
    while (idx > 0) : (idx -= 1) {
        if (isSlash(path[idx - 1])) {
            var dir_end = idx - 1;
            while (dir_end > 1 and isSlash(path[dir_end - 1])) : (dir_end -= 1) {}
            if (dir_end == 0) return path[0..1];
            return path[0..dir_end];
        }
    }
    return ".";
}

/// Return the final path component (file or directory name) without allocating.
pub fn basenameOf(path: []const u8) []const u8 {
    if (path.len == 0) return "";

    var end = path.len;
    while (end > 1 and isSlash(path[end - 1])) : (end -= 1) {}

    if (end == 1 and isSlash(path[0])) return path[0..1];

    var idx = end;
    while (idx > 0) : (idx -= 1) {
        if (isSlash(path[idx - 1])) {
            return path[idx..end];
        }
    }
    return path[0..end];
}

/// Return the file extension including the leading '.' (or empty slice if none).
pub fn extensionOf(path: []const u8) []const u8 {
    const base = basenameOf(path);
    if (base.len <= 1) return "";

    var idx = base.len;
    while (idx > 0) : (idx -= 1) {
        if (base[idx - 1] == '.') {
            if (idx - 1 == 0) return "";
            return base[idx - 1 ..];
        }
    }
    return "";
}

/// Case-insensitive ASCII equality comparison.
pub fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

/// Case-insensitive ASCII prefix test.
pub fn asciiStartsWithIgnoreCase(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return asciiEqlIgnoreCase(haystack[0..prefix.len], prefix);
}

/// Trim leading and trailing ASCII whitespace (' ', '\t', '\r', '\n').
pub fn trimWhitespace(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

/// Deduplicating interned string pool with stable u32 string IDs.
pub const StringPool = struct {
    map: std.StringHashMapUnmanaged(u32) = .{},
    strings: std.ArrayList([]u8) = .empty,

    pub fn init() StringPool {
        return .{};
    }

    pub fn deinit(self: *StringPool, allocator: std.mem.Allocator) void {
        for (self.strings.items) |owned| {
            allocator.free(owned);
        }
        self.strings.deinit(allocator);
        self.map.deinit(allocator);
    }

    pub fn intern(self: *StringPool, allocator: std.mem.Allocator, s: []const u8) !u32 {
        if (self.map.get(s)) |existing| {
            return existing;
        }
        const copy = try allocator.dupe(u8, s);
        errdefer allocator.free(copy);

        const id: u32 = @intCast(self.strings.items.len);
        try self.strings.append(allocator, copy);
        errdefer _ = self.strings.pop();

        try self.map.put(allocator, copy, id);
        return id;
    }

    pub fn get(self: *const StringPool, id: u32) ?[]const u8 {
        if (id >= self.strings.items.len) return null;
        return self.strings.items[id];
    }

    pub fn contains(self: *const StringPool, s: []const u8) bool {
        return self.map.contains(s);
    }

    pub fn count(self: *const StringPool) usize {
        return self.strings.items.len;
    }
};

/// Bounds-checked little-endian writers into byte slices.
pub fn putU16Le(buf: []u8, offset: usize, val: u16) !void {
    if (offset > buf.len or buf.len - offset < 2) return error.BufferTooSmall;
    std.mem.writeInt(u16, buf[offset..][0..2], val, .little);
}

pub fn putU32Le(buf: []u8, offset: usize, val: u32) !void {
    if (offset > buf.len or buf.len - offset < 4) return error.BufferTooSmall;
    std.mem.writeInt(u32, buf[offset..][0..4], val, .little);
}

pub fn putU64Le(buf: []u8, offset: usize, val: u64) !void {
    if (offset > buf.len or buf.len - offset < 8) return error.BufferTooSmall;
    std.mem.writeInt(u64, buf[offset..][0..8], val, .little);
}

/// Bounds-checked little-endian readers from byte slices.
pub fn getU16Le(buf: []const u8, offset: usize) !u16 {
    if (offset > buf.len or buf.len - offset < 2) return error.BufferTooSmall;
    return std.mem.readInt(u16, buf[offset..][0..2], .little);
}

pub fn getU32Le(buf: []const u8, offset: usize) !u32 {
    if (offset > buf.len or buf.len - offset < 4) return error.BufferTooSmall;
    return std.mem.readInt(u32, buf[offset..][0..4], .little);
}

pub fn getU64Le(buf: []const u8, offset: usize) !u64 {
    if (offset > buf.len or buf.len - offset < 8) return error.BufferTooSmall;
    return std.mem.readInt(u64, buf[offset..][0..8], .little);
}

/// Append little-endian integers to a byte ArrayList.
pub fn appendU16Le(list: *std.ArrayList(u8), allocator: std.mem.Allocator, val: u16) !void {
    var tmp: [2]u8 = undefined;
    std.mem.writeInt(u16, &tmp, val, .little);
    try list.appendSlice(allocator, &tmp);
}

pub fn appendU32Le(list: *std.ArrayList(u8), allocator: std.mem.Allocator, val: u32) !void {
    var tmp: [4]u8 = undefined;
    std.mem.writeInt(u32, &tmp, val, .little);
    try list.appendSlice(allocator, &tmp);
}

pub fn appendU64Le(list: *std.ArrayList(u8), allocator: std.mem.Allocator, val: u64) !void {
    var tmp: [8]u8 = undefined;
    std.mem.writeInt(u64, &tmp, val, .little);
    try list.appendSlice(allocator, &tmp);
}

test "path helpers join, normalize, dirname, basename, extension" {
    const allocator = std.testing.allocator;

    const p1 = try joinPathAlloc(allocator, "/opt/vodka/", "bin/tool");
    defer allocator.free(p1);
    try std.testing.expectEqualStrings("/opt/vodka/bin/tool", p1);

    const p2 = try joinPathAlloc(allocator, "/", "/etc");
    defer allocator.free(p2);
    try std.testing.expectEqualStrings("/etc", p2);

    const p3 = try joinPathAlloc(allocator, "", "relative.zig");
    defer allocator.free(p3);
    try std.testing.expectEqualStrings("relative.zig", p3);

    const norm = try normalizeSlashes(allocator, "src\\\\tools///common.zig/");
    defer allocator.free(norm);
    try std.testing.expectEqualStrings("src/tools/common.zig", norm);

    const norm_root = try normalizeSlashes(allocator, "///");
    defer allocator.free(norm_root);
    try std.testing.expectEqualStrings("/", norm_root);

    try std.testing.expectEqualStrings("/opt/vodka/src", dirnameOf("/opt/vodka/src/common.zig"));
    try std.testing.expectEqualStrings("/", dirnameOf("/etc"));
    try std.testing.expectEqualStrings(".", dirnameOf("common.zig"));
    try std.testing.expectEqualStrings(".", dirnameOf(""));

    try std.testing.expectEqualStrings("common.zig", basenameOf("/opt/vodka/src/common.zig"));
    try std.testing.expectEqualStrings("tools", basenameOf("/opt/vodka/src/tools///"));
    try std.testing.expectEqualStrings("/", basenameOf("/"));
    try std.testing.expectEqualStrings("", basenameOf(""));

    try std.testing.expectEqualStrings(".zig", extensionOf("src/tools/common.zig"));
    try std.testing.expectEqualStrings(".gz", extensionOf("archive.tar.gz"));
    try std.testing.expectEqualStrings("", extensionOf("dir.v1/Makefile"));
    try std.testing.expectEqualStrings("", extensionOf(".gitignore"));
}

test "ascii case-insensitive helpers and trimWhitespace" {
    try std.testing.expect(asciiEqlIgnoreCase("Kernel32.DLL", "kernel32.dll"));
    try std.testing.expect(!asciiEqlIgnoreCase("ntdll", "ntdll32"));
    try std.testing.expect(asciiStartsWithIgnoreCase("StdCall -ret64", "stdcall"));
    try std.testing.expect(!asciiStartsWithIgnoreCase("cd", "cdecl"));
    try std.testing.expectEqualStrings("hello world", trimWhitespace("  \t hello world \r\n "));
}

test "StringPool deduplicates and releases cleanly" {
    const allocator = std.testing.allocator;
    var pool = StringPool.init();
    defer pool.deinit(allocator);

    const id_a = try pool.intern(allocator, "CreateFileW");
    const id_b = try pool.intern(allocator, "CloseHandle");
    const id_a2 = try pool.intern(allocator, "CreateFileW");

    try std.testing.expectEqual(id_a, id_a2);
    try std.testing.expect(id_a != id_b);
    try std.testing.expectEqual(@as(usize, 2), pool.count());
    try std.testing.expect(pool.contains("CloseHandle"));
    try std.testing.expect(!pool.contains("ReadFile"));
    try std.testing.expectEqualStrings("CreateFileW", pool.get(id_a).?);
    try std.testing.expectEqualStrings("CloseHandle", pool.get(id_b).?);
    try std.testing.expect(pool.get(99) == null);
}

test "little-endian binary helpers round-trip and enforce bounds" {
    var buf: [16]u8 = @splat(0);
    try putU16Le(&buf, 0, 0x1234);
    try putU32Le(&buf, 2, 0x89ABCDEF);
    try putU64Le(&buf, 6, 0x0102030405060708);

    try std.testing.expectEqual(@as(u16, 0x1234), try getU16Le(&buf, 0));
    try std.testing.expectEqual(@as(u32, 0x89ABCDEF), try getU32Le(&buf, 2));
    try std.testing.expectEqual(@as(u64, 0x0102030405060708), try getU64Le(&buf, 6));

    try std.testing.expectError(error.BufferTooSmall, putU16Le(&buf, 15, 1));
    try std.testing.expectError(error.BufferTooSmall, putU32Le(&buf, 13, 1));
    try std.testing.expectError(error.BufferTooSmall, putU64Le(&buf, 9, 1));
    try std.testing.expectError(error.BufferTooSmall, getU32Le(&buf, 14));
}

test "writeFileAtomic and readFileAlloc round-trip cleanly" {
    const allocator = std.testing.allocator;
    const pid = getpid();
    const path = try std.fmt.allocPrint(allocator, "/tmp/vodka-common-test-{d}.txt", .{pid});
    defer allocator.free(path);

    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    defer _ = unlink(path_z.ptr);

    const payload = "Vodka atomic file write verification\nline 2\n";
    try writeFileAtomic(allocator, path, payload);

    const read_back = try readFileAlloc(allocator, path);
    defer allocator.free(read_back);
    try std.testing.expectEqualStrings(payload, read_back);

    const updated = "Updated atomic payload";
    try writeFileAtomic(allocator, path, updated);
    const read_back2 = try readFileAlloc(allocator, path);
    defer allocator.free(read_back2);
    try std.testing.expectEqualStrings(updated, read_back2);
}
