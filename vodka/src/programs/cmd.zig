// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 6: Vodka native Windows PE64 command shell (cmd.exe).
// Supports /C <command> with built-ins: echo, ver, dir, cd, set, mkdir, del, exit.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

const Win32FindDataA = extern struct {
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

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn GetCurrentDirectoryA(cap: u32, buf: [*]u8) callconv(.winapi) u32;
extern "kernel32" fn GetEnvironmentVariableA(name: [*:0]const u8, buf: [*]u8, size: u32) callconv(.winapi) u32;
extern "kernel32" fn CreateDirectoryA(path: [*:0]const u8, sa: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn DeleteFileA(path: [*:0]const u8) callconv(.winapi) i32;
extern "kernel32" fn FindFirstFileA(pattern: [*:0]const u8, data: *Win32FindDataA) callconv(.winapi) usize;
extern "kernel32" fn FindNextFileA(h: usize, data: *Win32FindDataA) callconv(.winapi) i32;
extern "kernel32" fn FindClose(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn printOut(stdout: usize, s: []const u8) void {
    var written: u32 = 0;
    _ = WriteFile(stdout, s.ptr, @intCast(s.len), &written, null);
}

fn cstrSlice(p: [*:0]const u8) []const u8 {
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn trimLeftSpaces(s: []const u8) []const u8 {
    var i: usize = 0;
    while (i < s.len and (s[i] == ' ' or s[i] == '\t')) : (i += 1) {}
    return s[i..];
}

fn startsWithIgnoreCase(hay: []const u8, needle: []const u8) bool {
    if (hay.len < needle.len) return false;
    for (0..needle.len) |i| {
        const a = if (hay[i] >= 'A' and hay[i] <= 'Z') hay[i] + 32 else hay[i];
        const b = if (needle[i] >= 'A' and needle[i] <= 'Z') needle[i] + 32 else needle[i];
        if (a != b) return false;
    }
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const raw = cstrSlice(GetCommandLineA());

    // Skip argv[0]
    var rest = trimLeftSpaces(raw);
    var sp: usize = 0;
    while (sp < rest.len and rest[sp] != ' ' and rest[sp] != '\t') : (sp += 1) {}
    rest = trimLeftSpaces(rest[sp..]);

    if (startsWithIgnoreCase(rest, "/c ")) {
        rest = trimLeftSpaces(rest[3..]);
    } else if (startsWithIgnoreCase(rest, "/k ")) {
        rest = trimLeftSpaces(rest[3..]);
    }

    if (rest.len == 0 or startsWithIgnoreCase(rest, "ver")) {
        printOut(stdout, "Vodka Command Processor [Version 10.0.19045]\r\n");
        ExitProcess(0);
    }

    if (startsWithIgnoreCase(rest, "echo ")) {
        printOut(stdout, rest[5..]);
        printOut(stdout, "\r\n");
        ExitProcess(0);
    }

    if (startsWithIgnoreCase(rest, "cd") or startsWithIgnoreCase(rest, "pwd")) {
        var cwd: [512]u8 = @splat(0);
        const n = GetCurrentDirectoryA(cwd.len, &cwd);
        if (n > 0) {
            printOut(stdout, cwd[0..n]);
            printOut(stdout, "\r\n");
        }
        ExitProcess(0);
    }

    if (startsWithIgnoreCase(rest, "dir")) {
        var pat_buf: [260]u8 = @splat(0);
        const arg = trimLeftSpaces(rest[3..]);
        if (arg.len == 0) {
            pat_buf[0] = '*';
            pat_buf[1] = 0;
        } else {
            const n = @min(arg.len, 255);
            for (0..n) |i| pat_buf[i] = arg[i];
            pat_buf[n] = 0;
        }
        var fd: Win32FindDataA = undefined;
        const h = FindFirstFileA(@ptrCast(&pat_buf), &fd);
        if (h != INVALID_HANDLE_VALUE) {
            while (true) {
                var flen: usize = 0;
                while (flen < fd.cFileName.len and fd.cFileName[flen] != 0) : (flen += 1) {}
                printOut(stdout, fd.cFileName[0..flen]);
                printOut(stdout, "\r\n");
                if (FindNextFileA(h, &fd) == 0) break;
            }
            _ = FindClose(h);
        }
        ExitProcess(0);
    }

    if (startsWithIgnoreCase(rest, "mkdir ")) {
        var pbuf: [260]u8 = @splat(0);
        const arg = trimLeftSpaces(rest[6..]);
        const n = @min(arg.len, 255);
        for (0..n) |i| pbuf[i] = arg[i];
        _ = CreateDirectoryA(@ptrCast(&pbuf), null);
        ExitProcess(0);
    }

    if (startsWithIgnoreCase(rest, "del ")) {
        var pbuf: [260]u8 = @splat(0);
        const arg = trimLeftSpaces(rest[4..]);
        const n = @min(arg.len, 255);
        for (0..n) |i| pbuf[i] = arg[i];
        _ = DeleteFileA(@ptrCast(&pbuf));
        ExitProcess(0);
    }

    if (startsWithIgnoreCase(rest, "set ")) {
        var name_buf: [128]u8 = @splat(0);
        const arg = trimLeftSpaces(rest[4..]);
        const n = @min(arg.len, 127);
        for (0..n) |i| name_buf[i] = arg[i];
        var val_buf: [256]u8 = @splat(0);
        const vn = GetEnvironmentVariableA(@ptrCast(&name_buf), &val_buf, val_buf.len);
        if (vn > 0) {
            printOut(stdout, name_buf[0..n]);
            printOut(stdout, "=");
            printOut(stdout, val_buf[0..vn]);
            printOut(stdout, "\r\n");
        }
        ExitProcess(0);
    }

    printOut(stdout, "Vodka cmd.exe: unrecognized command\r\n");
    ExitProcess(1);
}
