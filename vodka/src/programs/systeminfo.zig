// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8: Vodka native Windows PE64 systeminfo.exe (replaces programs/systeminfo/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var w: u32 = 0;
    var host: [256]u8 = @splat(0);
    var hlen: u32 = 255;
    _ = GetComputerNameA(&host, &hlen);

    const l1 = "Host Name:                 ";
    _ = WriteFile(stdout, l1.ptr, l1.len, &w, null);
    _ = WriteFile(stdout, &host, hlen, &w, null);
    const l2 = "\r\nOS Name:                   Vodka Compatibility Runtime\r\nOS Version:                10.0.19045\r\nSystem Type:               x64-based PC\r\n";
    _ = WriteFile(stdout, l2.ptr, l2.len, &w, null);
    ExitProcess(0);
}
