// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native path translator CLI (vodkapath).
// Standalone pure-Zig utility translating between POSIX paths and Windows drive paths
// using $VODKAPREFIX.

const std = @import("std");

extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn realpath(path: [*:0]const u8, resolved: [*]u8) ?[*:0]u8;

const FormatFlags = packed struct(u8) {
    long: bool = false,
    short: bool = false,
    unix: bool = false,
    windows: bool = false,
    print0: bool = false,
    _pad: u3 = 0,
};

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

var g_compat_pfx_buf: [2048]u8 = @splat(0);

fn getPrefix() []const u8 {
    if (getenv("VODKAPREFIX")) |p| {
        const s = std.mem.trimEnd(u8, std.mem.span(p), "/");
        if (s.len > 0) return s;
    }
    if (getenv("STEAM_COMPAT_DATA_PATH")) |compat_c| {
        const compat = std.mem.trimEnd(u8, std.mem.span(compat_c), "/");
        if (compat.len > 0 and compat.len + 5 < g_compat_pfx_buf.len) {
            if (std.fmt.bufPrint(&g_compat_pfx_buf, "{s}/pfx", .{compat})) |formatted| return formatted else |_| {}
        }
    }
    if (getenv("HOME")) |h| return std.mem.span(h);
    return "/tmp/vodka-prefix";
}

fn expandLeadingWinVarAlloc(allocator: std.mem.Allocator, raw: []const u8) !?[]u8 {
    if (raw.len < 3 or raw[0] != '%') return null;
    const end_pct = std.mem.indexOfScalarPos(u8, raw, 1, '%') orelse return null;
    const var_name = raw[1..end_pct];
    const tail = raw[end_pct + 1 ..];
    const repl: []const u8 = if (std.ascii.eqlIgnoreCase(var_name, "USERPROFILE"))
        "C:\\users\\steamuser"
    else if (std.ascii.eqlIgnoreCase(var_name, "APPDATA"))
        "C:\\users\\steamuser\\AppData\\Roaming"
    else if (std.ascii.eqlIgnoreCase(var_name, "LOCALAPPDATA"))
        "C:\\users\\steamuser\\AppData\\Local"
    else if (std.ascii.eqlIgnoreCase(var_name, "PROGRAMDATA") or std.ascii.eqlIgnoreCase(var_name, "ALLUSERSPROFILE"))
        "C:\\ProgramData"
    else if (std.ascii.eqlIgnoreCase(var_name, "WINDIR") or std.ascii.eqlIgnoreCase(var_name, "SYSTEMROOT"))
        "C:\\windows"
    else
        return null;
    return try std.fmt.allocPrint(allocator, "{s}{s}", .{ repl, tail });
}

pub fn winToUnixAlloc(allocator: std.mem.Allocator, win_path: []const u8, prefix: []const u8) ![]u8 {
    const expanded_opt = try expandLeadingWinVarAlloc(allocator, win_path);
    defer if (expanded_opt) |e| allocator.free(e);
    var s: []const u8 = expanded_opt orelse win_path;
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
            const pfx = std.mem.trimEnd(u8, prefix, "/");
            try out.appendSlice(allocator, pfx);
            try out.appendSlice(allocator, "/drive_");
            try out.append(allocator, drive);
            try out.append(allocator, '/');
        }
        for (rest) |c| try out.append(allocator, if (c == '\\') '/' else c);
    } else {
        for (s) |c| try out.append(allocator, if (c == '\\') '/' else c);
    }
    return try out.toOwnedSlice(allocator);
}

pub fn unixToWinAlloc(allocator: std.mem.Allocator, unix_path: []const u8, prefix: []const u8) ![]u8 {
    var resolved_buf: [4096]u8 = @splat(0);
    const path_z = try allocator.dupeSentinel(u8, unix_path, 0);
    defer allocator.free(path_z);

    const drive_c = try std.fmt.allocPrint(allocator, "{s}/drive_c", .{prefix});
    defer allocator.free(drive_c);

    // Preserve lexical path if already rooted inside the prefix's drive_c (avoids escaping prefix through DLL symlinks).
    const inside_prefix = std.mem.eql(u8, unix_path, drive_c) or
        (std.mem.startsWith(u8, unix_path, drive_c) and unix_path.len > drive_c.len and unix_path[drive_c.len] == '/');

    const effective: []const u8 = if (inside_prefix)
        unix_path
    else if (realpath(path_z.ptr, &resolved_buf)) |rp|
        std.mem.span(rp)
    else
        unix_path;

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    if (std.mem.eql(u8, effective, drive_c)) {
        try out.appendSlice(allocator, "C:\\");
    } else if (std.mem.startsWith(u8, effective, drive_c) and effective.len > drive_c.len and effective[drive_c.len] == '/') {
        try out.appendSlice(allocator, "C:");
        for (effective[drive_c.len..]) |c| try out.append(allocator, if (c == '/') '\\' else c);
    } else if (effective.len > 0 and effective[0] == '/') {
        try out.appendSlice(allocator, "Z:");
        for (effective) |c| try out.append(allocator, if (c == '/') '\\' else c);
    } else {
        for (effective) |c| try out.append(allocator, if (c == '/') '\\' else c);
    }
    return try out.toOwnedSlice(allocator);
}

fn printHelp() void {
    writeFd(1,
        \\Usage: vodka-path [OPTION] [PATH]...
        \\Convert PATH(s) to Unix or Windows long or short paths.
        \\
        \\  -u, --unix    converts a Windows path to a Unix path
        \\  -w, --windows converts a Unix path to a long Windows path
        \\  -l, --long    converts the short Windows path to long format
        \\  -s, --short   converts the long Windows path to short format
        \\  -0            separate output with NUL character instead of newline
        \\  -h, --help    output this help message and exit
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var flags = FormatFlags{};
    var paths: std.ArrayList([]const u8) = .empty;
    defer paths.deinit(allocator);

    var end_opts = false;
    var i: usize = 1;
    while (i < raw_args.len) : (i += 1) {
        const arg = std.mem.span(raw_args[i]);
        if (!end_opts and arg.len >= 2 and arg[0] == '-') {
            if (std.mem.eql(u8, arg, "--")) {
                end_opts = true;
                continue;
            }
            if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
                printHelp();
                return 0;
            }
            if (std.mem.eql(u8, arg, "--unix")) {
                flags.unix = true;
                continue;
            }
            if (std.mem.eql(u8, arg, "--windows")) {
                flags.windows = true;
                continue;
            }
            if (std.mem.eql(u8, arg, "--long")) {
                flags.long = true;
                continue;
            }
            if (std.mem.eql(u8, arg, "--short")) {
                flags.short = true;
                continue;
            }
            if (arg[1] != '-') {
                for (arg[1..]) |ch| {
                    switch (ch) {
                        'u' => flags.unix = true,
                        'w' => flags.windows = true,
                        'l' => flags.long = true,
                        's' => flags.short = true,
                        '0' => flags.print0 = true,
                        'h' => {
                            printHelp();
                            return 0;
                        },
                        else => {
                            writeFd(2, "vodka-path: invalid option\n");
                            return 2;
                        },
                    }
                }
                continue;
            }
            writeFd(2, "vodka-path: invalid option\n");
            return 2;
        }
        try paths.append(allocator, arg);
    }

    if (!flags.unix and !flags.windows and !flags.long and !flags.short) {
        flags.unix = true;
    }

    const sep: []const u8 = if (flags.print0) "\x00" else "\n";
    const prefix = getPrefix();

    for (paths.items) |p| {
        if (flags.long or flags.short) {
            const w = try unixToWinAlloc(allocator, p, prefix);
            defer allocator.free(w);
            writeFd(1, w);
            writeFd(1, sep);
        }
        if (flags.unix) {
            const u = try winToUnixAlloc(allocator, p, prefix);
            defer allocator.free(u);
            writeFd(1, u);
            writeFd(1, sep);
        }
        if (flags.windows) {
            const w = try unixToWinAlloc(allocator, p, prefix);
            defer allocator.free(w);
            writeFd(1, w);
            writeFd(1, sep);
        }
    }
    return 0;
}

test "vodka-path translates C:, Z:, and POSIX paths round-trip" {
    const allocator = std.testing.allocator;
    const unix1 = try winToUnixAlloc(allocator, "C:\\Windows\\System32\\ntdll.dll", "/opt/vodka");
    defer allocator.free(unix1);
    try std.testing.expectEqualStrings("/opt/vodka/drive_c/Windows/System32/ntdll.dll", unix1);

    const w1 = try unixToWinAlloc(allocator, "/opt/vodka/drive_c/Windows/notepad.exe", "/opt/vodka");
    defer allocator.free(w1);
    try std.testing.expectEqualStrings("C:\\Windows\\notepad.exe", w1);

    const w2 = try unixToWinAlloc(allocator, "/var/tmp/nonexistent-vodka-file", "/opt/vodka");
    defer allocator.free(w2);
    try std.testing.expectEqualStrings("Z:\\var\\tmp\\nonexistent-vodka-file", w2);
}
