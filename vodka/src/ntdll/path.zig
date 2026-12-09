// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka Win32 <-> POSIX drive and path translator.
// Maps C:\ -> <prefix>/drive_c/ (resolving VODKAPREFIX -> $STEAM_COMPAT_DATA_PATH/pfx)
// and Z:\ -> /, strips \\?\ and \??\ prefixes, normalizes slashes, resolves existing prefix path
// components case-insensitively on Linux filesystems, and decodes UTF-16LE Win32 paths.

const std = @import("std");
const builtin = @import("builtin");
const path_h = @import("path_core_h");

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn opendir(name: [*:0]const u8) ?*anyopaque;
extern "c" fn readdir(dirp: *anyopaque) ?*Dirent;
extern "c" fn closedir(dirp: *anyopaque) c_int;
extern "c" fn mkdir(path: [*:0]const u8, mode: u32) c_int;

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

var g_compat_pfx_buf: [2048]u8 = @splat(0);

pub fn utf16ZToUtf8Alloc(allocator: std.mem.Allocator, wstr: [*:0]const u16) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    var i: usize = 0;
    while (wstr[i] != 0) {
        const step = path_h.path_core_h__path_decode_utf16_step(@constCast(wstr), i);
        i += step.units_consumed;
        const cp: u21 = @intCast(@min(step.codepoint, 0x10FFFF));
        var buf: [4]u8 = undefined;
        const len = std.unicode.utf8Encode(cp, &buf) catch 1;
        try out.appendSlice(allocator, buf[0..len]);
    }
    return try out.toOwnedSlice(allocator);
}

pub fn getPrefixDir() []const u8 {
    if (getenv("VODKAPREFIX")) |p| {
        const s = std.mem.trimEnd(u8, std.mem.span(p), "/");
        if (s.len > 0) return s;
    }
    if (getenv("STEAM_COMPAT_DATA_PATH")) |compat_c| {
        const compat = std.mem.trimEnd(u8, std.mem.span(compat_c), "/");
        if (compat.len > 0 and compat.len + 5 < g_compat_pfx_buf.len) {
            const formatted = std.fmt.bufPrint(&g_compat_pfx_buf, "{s}/pfx", .{compat}) catch return "/tmp/vodka-prefix";
            return formatted;
        }
    }
    return "/tmp/vodka-prefix";
}

pub fn ensurePosixDirTree(posix_dir: []const u8) void {
    if (posix_dir.len == 0 or posix_dir.len >= 2047) return;
    var buf: [2048]u8 = undefined;
    @memcpy(buf[0..posix_dir.len], posix_dir);
    buf[posix_dir.len] = 0;

    var i: usize = 1;
    while (i < posix_dir.len) : (i += 1) {
        if (buf[i] == '/') {
            buf[i] = 0;
            _ = mkdir(@ptrCast(&buf), 0o755);
            buf[i] = '/';
        }
    }
    _ = mkdir(@ptrCast(&buf), 0o755);
}

fn resolveCaseInsensitiveUnderRootAlloc(
    allocator: std.mem.Allocator,
    root_dir: []const u8,
    rel_path: []const u8,
) ![:0]u8 {
    var full: std.ArrayList(u8) = .empty;
    defer full.deinit(allocator);
    try full.appendSlice(allocator, root_dir);

    if (rel_path.len == 0) {
        try full.append(allocator, '/');
        return try allocator.dupeSentinel(u8, full.items, 0);
    }

    // Fast path 1: check if exact-case path already exists on disk.
    const exact = try std.fmt.allocPrintSentinel(allocator, "{s}/{s}", .{ root_dir, rel_path }, 0);
    if (access(exact.ptr, 0) == 0) return exact;
    defer allocator.free(exact);

    // Fast path 2: if exact parent directory already exists, scan only that single directory for the leaf name.
    const trimmed_rel = std.mem.trimEnd(u8, rel_path, "/");
    if (trimmed_rel.len > 0) {
        if (std.mem.lastIndexOfScalar(u8, trimmed_rel, '/')) |slash| {
            const parent_rel = trimmed_rel[0..slash];
            const leaf = trimmed_rel[slash + 1 ..];
            const parent_full = try std.fmt.allocPrintSentinel(allocator, "{s}/{s}", .{ root_dir, parent_rel }, 0);
            defer allocator.free(parent_full);
            if (access(parent_full.ptr, 0) == 0) {
                if (opendir(parent_full.ptr)) |dp| {
                    defer _ = closedir(dp);
                    while (readdir(dp)) |ent| {
                        const ename = std.mem.sliceTo(&ent.d_name, 0);
                        if (std.ascii.eqlIgnoreCase(ename, leaf)) {
                            const suffix: []const u8 = if (rel_path[rel_path.len - 1] == '/') "/" else "";
                            return try std.fmt.allocPrintSentinel(allocator, "{s}/{s}{s}", .{ parent_full, ename, suffix }, 0);
                        }
                    }
                }
                return try allocator.dupeSentinel(u8, exact, 0);
            }
        }
    }

    var parent_exists = if (root_dir.len == 0) true else blk: {
        const rz = try allocator.dupeSentinel(u8, root_dir, 0);
        defer allocator.free(rz);
        break :blk (access(rz.ptr, 0) == 0);
    };

    var it = std.mem.splitScalar(u8, rel_path, '/');
    while (it.next()) |seg| {
        if (seg.len == 0) continue;
        if (!parent_exists) {
            try full.append(allocator, '/');
            try full.appendSlice(allocator, seg);
            continue;
        }

        const cand = try std.fmt.allocPrintSentinel(allocator, "{s}/{s}", .{ full.items, seg }, 0);
        defer allocator.free(cand);
        if (access(cand.ptr, 0) == 0) {
            try full.append(allocator, '/');
            try full.appendSlice(allocator, seg);
            continue;
        }

        // Scan parent directory for an ASCII case-insensitive match (e.g. Users -> users, data0.bdt -> Data0.bdt).
        var matched_name: ?[]u8 = null;
        defer if (matched_name) |m| allocator.free(m);
        const dir_z = try allocator.dupeSentinel(u8, if (full.items.len == 0) "/" else full.items, 0);
        defer allocator.free(dir_z);
        if (opendir(dir_z.ptr)) |dp| {
            defer _ = closedir(dp);
            while (readdir(dp)) |ent| {
                const ename = std.mem.sliceTo(&ent.d_name, 0);
                if (std.ascii.eqlIgnoreCase(ename, seg)) {
                    matched_name = try allocator.dupe(u8, ename);
                    break;
                }
            }
        }

        try full.append(allocator, '/');
        if (matched_name) |m| {
            try full.appendSlice(allocator, m);
        } else {
            try full.appendSlice(allocator, seg);
            parent_exists = false;
        }
    }

    if (rel_path[rel_path.len - 1] == '/' and (full.items.len == 0 or full.items[full.items.len - 1] != '/')) {
        try full.append(allocator, '/');
    }
    return try allocator.dupeSentinel(u8, full.items, 0);
}

/// Convert a Win32 path (e.g. `C:\Windows\foo.txt` or `Z:\tmp\bar.txt`) to a NUL-terminated POSIX path.
pub fn win32ToPosixAlloc(allocator: std.mem.Allocator, win_path: []const u8, prefix_override: ?[]const u8) ![:0]u8 {
    const wp: [*c]u8 = if (win_path.len == 0) null else @constCast(win_path.ptr);
    const parsed = path_h.path_core_h__path_parse_win32_prefix(wp, win_path.len);
    const rest = win_path[parsed.rest_offset..];

    if (parsed.has_drive) {
        const norm_rest = try allocator.alloc(u8, rest.len);
        defer allocator.free(norm_rest);
        if (rest.len > 0) path_h.path_core_h__path_normalize_to_posix(norm_rest.ptr, @constCast(rest.ptr), rest.len);

        if (parsed.drive_lower == 'z') {
            return try resolveCaseInsensitiveUnderRootAlloc(allocator, "", norm_rest);
        }

        const raw_pfx = prefix_override orelse getPrefixDir();
        const pfx = std.mem.trimEnd(u8, raw_pfx, "/");
        const drive_root = try std.fmt.allocPrint(allocator, "{s}/drive_{c}", .{ pfx, parsed.drive_lower });
        defer allocator.free(drive_root);
        return try resolveCaseInsensitiveUnderRootAlloc(allocator, drive_root, norm_rest);
    }

    const norm = try allocator.alloc(u8, rest.len);
    defer allocator.free(norm);
    if (rest.len > 0) path_h.path_core_h__path_normalize_to_posix(norm.ptr, @constCast(rest.ptr), rest.len);
    if (norm.len > 0 and norm[0] == '/') {
        return try resolveCaseInsensitiveUnderRootAlloc(allocator, "", norm[1..]);
    }
    const rel_resolved = try resolveCaseInsensitiveUnderRootAlloc(allocator, ".", norm);
    if (std.mem.startsWith(u8, rel_resolved, "./")) {
        defer allocator.free(rel_resolved);
        return try allocator.dupeSentinel(u8, rel_resolved[2..], 0);
    }
    return rel_resolved;
}

/// Convert a POSIX path to a NUL-terminated Win32 path (`C:\...` if inside prefix's drive_c, else `Z:\...`).
pub fn posixToWin32Alloc(allocator: std.mem.Allocator, unix_path: []const u8, prefix_override: ?[]const u8) ![:0]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    const raw_pfx = prefix_override orelse getPrefixDir();
    const pfx = std.mem.trimEnd(u8, raw_pfx, "/");
    const drive_c = try std.fmt.allocPrint(allocator, "{s}/drive_c", .{pfx});
    defer allocator.free(drive_c);

    if (std.mem.eql(u8, unix_path, drive_c)) {
        try out.appendSlice(allocator, "C:\\");
    } else if (std.mem.startsWith(u8, unix_path, drive_c) and unix_path.len > drive_c.len and unix_path[drive_c.len] == '/') {
        try out.appendSlice(allocator, "C:");
        for (unix_path[drive_c.len..]) |ch| {
            try out.append(allocator, if (ch == '/') '\\' else ch);
        }
    } else if (unix_path.len > 0 and unix_path[0] == '/') {
        try out.appendSlice(allocator, "Z:");
        for (unix_path) |ch| {
            try out.append(allocator, if (ch == '/') '\\' else ch);
        }
    } else {
        for (unix_path) |ch| {
            try out.append(allocator, if (ch == '/') '\\' else ch);
        }
    }
    return try allocator.dupeSentinel(u8, out.items, 0);
}

test "win32ToPosixAlloc translates C:, Z:, NT prefixes, trailing slashes, and case-insensitive dirs" {
    const allocator = std.testing.allocator;

    {
        const p = try win32ToPosixAlloc(allocator, "Z:\\tmp\\vodka-test.txt", "/opt/pfx/");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/tmp/vodka-test.txt", p);
    }
    {
        const p = try win32ToPosixAlloc(allocator, "C:\\Windows\\System32\\ntdll.dll", "/opt/pfx/");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/opt/pfx/drive_c/Windows/System32/ntdll.dll", p);
    }
    {
        const p = try win32ToPosixAlloc(allocator, "\\\\?\\z:\\var\\log", "/opt/pfx");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/var/log", p);
    }
    {
        const tmp_pfx = "/tmp/vodka_ci_path_test";
        ensurePosixDirTree(tmp_pfx ++ "/drive_c/users/steamuser/AppData/Roaming/Balatro");
        defer {
            _ = std.c.rmdir(tmp_pfx ++ "/drive_c/users/steamuser/AppData/Roaming/Balatro");
            _ = std.c.rmdir(tmp_pfx ++ "/drive_c/users/steamuser/AppData/Roaming");
            _ = std.c.rmdir(tmp_pfx ++ "/drive_c/users/steamuser/AppData");
            _ = std.c.rmdir(tmp_pfx ++ "/drive_c/users/steamuser");
            _ = std.c.rmdir(tmp_pfx ++ "/drive_c/users");
            _ = std.c.rmdir(tmp_pfx ++ "/drive_c");
            _ = std.c.rmdir(tmp_pfx);
        }
        const resolved = try win32ToPosixAlloc(allocator, "C:\\Users\\STEAMUSER\\appdata\\ROAMING\\Balatro\\profile.jkr", tmp_pfx);
        defer allocator.free(resolved);
        try std.testing.expectEqualStrings(
            tmp_pfx ++ "/drive_c/users/steamuser/AppData/Roaming/Balatro/profile.jkr",
            resolved,
        );
    }
}
