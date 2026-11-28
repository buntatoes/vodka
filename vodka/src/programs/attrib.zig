// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 7: Vodka native Windows PE64 attrib.exe (replaces programs/attrib/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const INVALID_FILE_ATTRIBUTES: u32 = 0xFFFFFFFF;
const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn GetFileAttributesA(path: [*:0]const u8) callconv(.winapi) u32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd = GetCommandLineA();
    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}

    if (cmd[i] == 0) ExitProcess(1);
    const target: [*:0]const u8 = @ptrCast(cmd + i);
    const attrs = GetFileAttributesA(target);
    if (attrs == INVALID_FILE_ATTRIBUTES) ExitProcess(1);

    var line: [300]u8 = @splat(' ');
    line[0] = if ((attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) 'D' else 'A';
    var pos: usize = 4;
    var k: usize = 0;
    while (target[k] != 0 and pos + 2 < line.len) : (k += 1) {
        line[pos] = target[k];
        pos += 1;
    }
    line[pos] = '\r';
    pos += 1;
    line[pos] = '\n';
    pos += 1;

    var w: u32 = 0;
    _ = WriteFile(stdout, &line, @intCast(pos), &w, null);
    ExitProcess(0);
}
