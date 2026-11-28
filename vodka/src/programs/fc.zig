// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 7: Vodka native Windows PE64 fc.exe (replaces programs/fc/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const OPEN_EXISTING: u32 = 3;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn readEntire(path: [*:0]const u8, buf: []u8) ?usize {
    const h = CreateFileA(path, GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (h == INVALID_HANDLE_VALUE) return null;
    defer _ = CloseHandle(h);
    var n: u32 = 0;
    if (ReadFile(h, buf.ptr, @intCast(buf.len), &n, null) == 0) return null;
    return n;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd = GetCommandLineA();
    var p1: [260]u8 = @splat(0);
    var p2: [260]u8 = @splat(0);

    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    var k1: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t' and k1 < 255) : ({
        i += 1;
        k1 += 1;
    }) p1[k1] = cmd[i];
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    var k2: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t' and k2 < 255) : ({
        i += 1;
        k2 += 1;
    }) p2[k2] = cmd[i];

    if (k1 == 0 or k2 == 0) ExitProcess(2);

    var b1: [4096]u8 = undefined;
    var b2: [4096]u8 = undefined;
    const n1 = readEntire(@ptrCast(&p1), &b1) orelse ExitProcess(2);
    const n2 = readEntire(@ptrCast(&p2), &b2) orelse ExitProcess(2);

    var equal = (n1 == n2);
    if (equal) {
        for (0..n1) |idx| {
            if (b1[idx] != b2[idx]) {
                equal = false;
                break;
            }
        }
    }

    var w: u32 = 0;
    if (equal) {
        const ok = "FC: no differences encountered\r\n";
        _ = WriteFile(stdout, ok.ptr, ok.len, &w, null);
        ExitProcess(0);
    } else {
        const diff = "FC: files differ\r\n";
        _ = WriteFile(stdout, diff.ptr, diff.len, &w, null);
        ExitProcess(1);
    }
}
