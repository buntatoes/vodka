// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8: Vodka native Windows PE64 xcopy.exe (replaces programs/xcopy/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const GENERIC_WRITE: u32 = 0x40000000;
const OPEN_EXISTING: u32 = 3;
const CREATE_ALWAYS: u32 = 2;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd = GetCommandLineA();
    var src: [260]u8 = @splat(0);
    var dst: [260]u8 = @splat(0);

    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    var ks: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t' and ks < 255) : ({
        i += 1;
        ks += 1;
    }) src[ks] = cmd[i];
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    var kd: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t' and kd < 255) : ({
        i += 1;
        kd += 1;
    }) dst[kd] = cmd[i];

    if (ks == 0 or kd == 0) ExitProcess(4);

    const rh = CreateFileA(@ptrCast(&src), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (rh == INVALID_HANDLE_VALUE) ExitProcess(1);
    const wh = CreateFileA(@ptrCast(&dst), GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
    if (wh == INVALID_HANDLE_VALUE) {
        _ = CloseHandle(rh);
        ExitProcess(1);
    }

    var buf: [4096]u8 = undefined;
    while (true) {
        var nr: u32 = 0;
        if (ReadFile(rh, &buf, buf.len, &nr, null) == 0 or nr == 0) break;
        var nw: u32 = 0;
        _ = WriteFile(wh, &buf, nr, &nw, null);
    }
    _ = CloseHandle(rh);
    _ = CloseHandle(wh);

    var w: u32 = 0;
    const msg = "1 File(s) copied\r\n";
    _ = WriteFile(stdout, msg.ptr, msg.len, &w, null);
    ExitProcess(0);
}
