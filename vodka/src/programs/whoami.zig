// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 5: Vodka native Windows PE whoami.exe (replaces programs/whoami/).
// Prints <computer>\<user> using Win32 GetComputerNameA + advapi32 GetUserNameA.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;
extern "advapi32" fn GetUserNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var host: [256]u8 = @splat(0);
    var host_len: u32 = host.len;
    var user: [256]u8 = @splat(0);
    var user_len: u32 = user.len;
    var written: u32 = 0;

    if (GetComputerNameA(&host, &host_len) == 0) {
        host[0] = 'v';
        host[1] = 'o';
        host[2] = 'd';
        host[3] = 'k';
        host[4] = 'a';
        host_len = 5;
    }
    if (GetUserNameA(&user, &user_len) == 0 or user_len == 0) {
        const fallback = "vodka";
        for (fallback, 0..) |c, i| user[i] = c;
        user_len = fallback.len + 1;
    }

    var line: [520]u8 = @splat(0);
    var pos: usize = 0;
    for (0..host_len) |i| {
        line[pos] = host[i];
        pos += 1;
    }
    line[pos] = '\\';
    pos += 1;
    const ulen: usize = if (user_len > 0) user_len - 1 else 0;
    for (0..ulen) |i| {
        line[pos] = user[i];
        pos += 1;
    }
    line[pos] = '\r';
    pos += 1;
    line[pos] = '\n';
    pos += 1;

    _ = WriteFile(stdout, &line, @intCast(pos), &written, null);
    ExitProcess(0);
}
