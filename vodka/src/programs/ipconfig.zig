// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8: Vodka native Windows PE64 ipconfig.exe (replaces programs/ipconfig/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;
extern "iphlpapi" fn GetBestInterface(dest: u32, idx: *u32) callconv(.winapi) u32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var w: u32 = 0;
    var host: [256]u8 = @splat(0);
    var hlen: u32 = 255;
    _ = GetComputerNameA(&host, &hlen);
    var if_idx: u32 = 0;
    _ = GetBestInterface(0x0100007F, &if_idx);

    const p1 = "Vodka IP Configuration\r\n\r\n   Host Name . . . . : ";
    _ = WriteFile(stdout, p1.ptr, p1.len, &w, null);
    _ = WriteFile(stdout, &host, hlen, &w, null);
    const p2 = "\r\n   Loopback IPv4 . . : 127.0.0.1\r\n";
    _ = WriteFile(stdout, p2.ptr, p2.len, &w, null);
    ExitProcess(0);
}
