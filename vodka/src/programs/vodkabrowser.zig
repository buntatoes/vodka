// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkabrowser.exe — From-scratch URL & File Browser Opener.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka URL & File Browser Opener");
    rt.println("Usage: vodkabrowser.exe [-nohome] <url | file_path>");
    rt.println("Supported schemes: http://, https://, mailto:, file://, or local path");
}

const DispatchKind = enum {
    http,
    https,
    mailto,
    file_uri,
    local_path,
    unsupported,
};

fn classifyTarget(raw: []const u8) DispatchKind {
    if (rt.startsWithIgnoreCase(raw, "https://")) return .https;
    if (rt.startsWithIgnoreCase(raw, "http://")) return .http;
    if (rt.startsWithIgnoreCase(raw, "mailto:")) return .mailto;
    if (rt.startsWithIgnoreCase(raw, "file://")) return .file_uri;
    // Check if an unknown URI scheme is present (letters followed by "://")
    if (std.mem.indexOf(u8, raw, "://")) |sep| {
        if (sep > 0 and sep <= 16) return .unsupported;
    }
    return .local_path;
}

fn validateHttpAuthority(rest: []const u8) bool {
    if (rest.len == 0) return false;
    var host_end: usize = rest.len;
    for (rest, 0..) |c, idx| {
        if (c == '/' or c == '?' or c == '#') {
            host_end = idx;
            break;
        }
    }
    const host = rest[0..host_end];
    if (host.len == 0) return false;
    for (host) |c| {
        if (c <= ' ' or c == '<' or c == '>' or c == '"') return false;
    }
    return true;
}

fn stripFileUri(raw: []const u8) []const u8 {
    var path = raw[7..];
    if (path.len >= 3 and path[0] == '/' and path[2] == ':') {
        path = path[1..];
    }
    return path;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var target: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-nohome")) {
            continue;
        } else if (target == null) {
            target = arg;
        }
    }

    const raw = target orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    var handler_buf: [256]u8 = @splat(0);
    const custom_handler = rt.regQueryString(rt.HKEY_CURRENT_USER, "Software\\Vodka\\Browser", "Command", &handler_buf);

    const kind = classifyTarget(raw);
    switch (kind) {
        .http => {
            if (!validateHttpAuthority(raw[7..])) {
                rt.eprint("vodkabrowser: malformed http URL: ");
                rt.eprintln(raw);
                rt.ExitProcess(1);
            }
            rt.println("Scheme: http");
            rt.print("Target: ");
            rt.println(raw);
            rt.print("Dispatch: web-browser (handler=");
            rt.print(custom_handler orelse "default");
            rt.println(")");
        },
        .https => {
            if (!validateHttpAuthority(raw[8..])) {
                rt.eprint("vodkabrowser: malformed https URL: ");
                rt.eprintln(raw);
                rt.ExitProcess(1);
            }
            rt.println("Scheme: https");
            rt.print("Target: ");
            rt.println(raw);
            rt.print("Dispatch: web-browser (handler=");
            rt.print(custom_handler orelse "default");
            rt.println(")");
        },
        .mailto => {
            const addr = raw[7..];
            if (addr.len < 3 or std.mem.indexOfScalar(u8, addr, '@') == null) {
                rt.eprint("vodkabrowser: invalid mailto address: ");
                rt.eprintln(raw);
                rt.ExitProcess(1);
            }
            rt.println("Scheme: mailto");
            rt.print("Recipient: ");
            rt.println(addr);
            rt.println("Dispatch: mail-client");
        },
        .file_uri => {
            const local = stripFileUri(raw);
            const exists = rt.fileExists(local);
            rt.println("Scheme: file");
            rt.print("Local Path: ");
            rt.println(local);
            rt.print("Exists: ");
            rt.println(if (exists) "yes" else "no");
            rt.println("Dispatch: local-file-handler");
        },
        .local_path => {
            const exists = rt.fileExists(raw);
            rt.println("Scheme: local");
            rt.print("Local Path: ");
            rt.println(raw);
            rt.print("Exists: ");
            rt.println(if (exists) "yes" else "no");
            rt.println("Dispatch: local-file-handler");
        },
        .unsupported => {
            rt.eprint("vodkabrowser: unsupported URL scheme: ");
            rt.eprintln(raw);
            rt.ExitProcess(1);
        },
    }

    rt.ExitProcess(0);
}
