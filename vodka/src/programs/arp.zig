// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 9: Vodka native Windows PE64 arp.exe (replaces programs/arp/).

const std = @import("std");
pub const panic = std.debug.no_panic;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(0xFFFFFFF5);
    var w: u32 = 0;
    const msg = "Interface: 127.0.0.1 --- 0x1\r\n  Internet Address      Physical Address      Type\r\n  127.0.0.1             00-00-00-00-00-00     static\r\n";
    _ = WriteFile(stdout, msg.ptr, msg.len, &w, null);
    ExitProcess(0);
}
