// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 2: Vodka Win32 <-> POSIX drive and path translator.
// Maps C:\ -> $VODKAPREFIX/drive_c/ and Z:\ -> /, strips \\?\ and \??\ prefixes,
// normalizes slashes, and decodes UTF-16LE Win32 paths.

const std = @import("std");

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

pub fn utf16ZToUtf8Alloc(allocator: std.mem.Allocator, wstr: [*:0]const u16) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    var i: usize = 0;
    while (wstr[i] != 0) {
        var cp: u21 = wstr[i];
        i += 1;
        if (cp >= 0xD800 and cp <= 0xDBFF and wstr[i] >= 0xDC00 and wstr[i] <= 0xDFFF) {
            cp = 0x10000 + (((cp - 0xD800) << 10) | (wstr[i] - 0xDC00));
            i += 1;
        }
        var buf: [4]u8 = undefined;
        const len = std.unicode.utf8Encode(cp, &buf) catch 1;
        try out.appendSlice(allocator, buf[0..len]);
    }
    return try out.toOwnedSlice(allocator);
}

pub fn getPrefixDir() []const u8 {
    if (getenv("VODKAPREFIX")) |p| return std.mem.span(p);
    return "/tmp/vodka-prefix";
}

/// Convert a Win32 path (e.g. `C:\Windows\foo.txt` or `Z:\tmp\bar.txt`) to a NUL-terminated POSIX path.
pub fn win32ToPosixAlloc(allocator: std.mem.Allocator, win_path: []const u8, prefix_override: ?[]const u8) ![:0]u8 {
    var s = win_path;
    if (std.mem.startsWith(u8, s, "\\\\?\\") or std.mem.startsWith(u8, s, "\\??\\")) {
        s = s[4..];
    }

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    if (s.len >= 2 and s[1] == ':') {
        const drive = std.ascii.toLower(s[0]);
        var rest = s[2..];
        while (rest.len > 0 and (rest[0] == '\\' or rest[0] == '/')) rest = rest[1..];

        if (drive == 'z') {
            try out.append(allocator, '/');
        } else {
            const pfx = prefix_override orelse getPrefixDir();
            try out.appendSlice(allocator, pfx);
            try out.appendSlice(allocator, "/drive_");
            try out.append(allocator, drive);
            try out.append(allocator, '/');
        }
        for (rest) |ch| {
            try out.append(allocator, if (ch == '\\') '/' else ch);
        }
    } else {
        for (s) |ch| {
            try out.append(allocator, if (ch == '\\') '/' else ch);
        }
    }

    return try allocator.dupeSentinel(u8, out.items, 0);
}

/// Convert a POSIX path to a NUL-terminated Win32 path (`C:\...` if inside prefix's drive_c, else `Z:\...`).
pub fn posixToWin32Alloc(allocator: std.mem.Allocator, unix_path: []const u8, prefix_override: ?[]const u8) ![:0]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    const pfx = prefix_override orelse getPrefixDir();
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

test "win32ToPosixAlloc translates C:, Z:, NT prefixes, and relative paths" {
    const allocator = std.testing.allocator;

    {
        const p = try win32ToPosixAlloc(allocator, "Z:\\tmp\\vodka-test.txt", "/opt/pfx");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/tmp/vodka-test.txt", p);
    }
    {
        const p = try win32ToPosixAlloc(allocator, "C:\\Windows\\System32\\ntdll.dll", "/opt/pfx");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/opt/pfx/drive_c/Windows/System32/ntdll.dll", p);
    }
    {
        const p = try win32ToPosixAlloc(allocator, "\\\\?\\z:\\var\\log", "/opt/pfx");
        defer allocator.free(p);
        try std.testing.expectEqualStrings("/var/log", p);
    }
    {
        const w = [_:0]u16{ 'Z', ':', '\\', 't', 'm', 'p' };
        const u = try utf16ZToUtf8Alloc(allocator, &w);
        defer allocator.free(u);
        try std.testing.expectEqualStrings("Z:\\tmp", u);
    }
}
