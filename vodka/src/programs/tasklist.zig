// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8: Vodka native Windows PE64 tasklist.exe (replaces programs/tasklist/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn writeDec(buf: []u8, val: u32) usize {
    var tmp: [16]u8 = undefined;
    var n: usize = 0;
    var v = val;
    if (v == 0) {
        buf[0] = '0';
        return 1;
    }
    while (v > 0) : (v /= 10) {
        tmp[n] = @intCast('0' + (v % 10));
        n += 1;
    }
    for (0..n) |i| buf[i] = tmp[n - 1 - i];
    return n;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const pid = GetCurrentProcessId();
    var w: u32 = 0;

    const hdr = "Image Name                     PID Session Name\r\n========================= ======== ================\r\ntasklist.exe                  ";
    _ = WriteFile(stdout, hdr.ptr, hdr.len, &w, null);
    var num: [16]u8 = @splat(0);
    const n = writeDec(&num, pid);
    _ = WriteFile(stdout, &num, @intCast(n), &w, null);
    const tail = " Console\r\n";
    _ = WriteFile(stdout, tail.ptr, tail.len, &w, null);
    ExitProcess(0);
}
