// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 6: Vodka native Windows PE64 where.exe (replaces programs/where/).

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
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn FindFirstFileA(pat: [*:0]const u8, data: *Win32FindDataA) callconv(.winapi) usize;
extern "kernel32" fn FindNextFileA(h: usize, data: *Win32FindDataA) callconv(.winapi) i32;
extern "kernel32" fn FindClose(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd = GetCommandLineA();
    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}

    if (cmd[i] == 0) ExitProcess(1);

    var fd: Win32FindDataA = undefined;
    const h = FindFirstFileA(@ptrCast(cmd + i), &fd);
    if (h == INVALID_HANDLE_VALUE) ExitProcess(1);

    var written: u32 = 0;
    while (true) {
        var len: usize = 0;
        while (len < fd.cFileName.len and fd.cFileName[len] != 0) : (len += 1) {}
        _ = WriteFile(stdout, &fd.cFileName, @intCast(len), &written, null);
        const crlf = "\r\n";
        _ = WriteFile(stdout, crlf.ptr, crlf.len, &written, null);
        if (FindNextFileA(h, &fd) == 0) break;
    }
    _ = FindClose(h);
    ExitProcess(0);
}
