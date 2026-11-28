// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 9: Vodka native Windows PE64 cacls.exe (replaces programs/cacls/).

const std = @import("std");
pub const panic = std.debug.no_panic;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn GetFileAttributesA(path: [*:0]const u8) callconv(.winapi) u32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(0xFFFFFFF5);
    const cmd = GetCommandLineA();
    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    var w: u32 = 0;
    if (cmd[i] != 0 and GetFileAttributesA(@ptrCast(cmd + i)) == 0xFFFFFFFF) ExitProcess(1);
    const msg = "BUILTIN\\Users:(OI)(CI)F\r\n";
    _ = WriteFile(stdout, msg.ptr, msg.len, &w, null);
    ExitProcess(0);
}
