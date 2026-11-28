// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 6: Vodka native Windows PE64 sort.exe (replaces programs/sort/).
// Reads lines from a file or stdin, sorts lexicographically, and writes to stdout.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_INPUT_HANDLE: u32 = 0xFFFFFFF6;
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

fn lessThan(a: []const u8, b: []const u8) bool {
    const n = if (a.len < b.len) a.len else b.len;
    for (0..n) |i| {
        if (a[i] != b[i]) return a[i] < b[i];
    }
    return a.len < b.len;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd = GetCommandLineA();
    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}

    var in_h = GetStdHandle(STD_INPUT_HANDLE);
    var opened = false;
    if (cmd[i] != 0) {
        in_h = CreateFileA(@ptrCast(cmd + i), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
        if (in_h == INVALID_HANDLE_VALUE) ExitProcess(1);
        opened = true;
    }

    var buf: [4096]u8 = @splat(0);
    var nread: u32 = 0;
    _ = ReadFile(in_h, &buf, buf.len, &nread, null);
    if (opened) _ = CloseHandle(in_h);

    var lines: [128][]const u8 = undefined;
    var count: usize = 0;
    var start: usize = 0;
    const data = buf[0..nread];
    var pos: usize = 0;
    while (pos <= data.len and count < lines.len) : (pos += 1) {
        if (pos == data.len or data[pos] == '\n') {
            var end = pos;
            if (end > start and data[end - 1] == '\r') end -= 1;
            if (end > start) {
                lines[count] = data[start..end];
                count += 1;
            }
            start = pos + 1;
        }
    }

    // Insertion sort
    var a: usize = 1;
    while (a < count) : (a += 1) {
        const key = lines[a];
        var b: usize = a;
        while (b > 0 and lessThan(key, lines[b - 1])) : (b -= 1) {
            lines[b] = lines[b - 1];
        }
        lines[b] = key;
    }

    var written: u32 = 0;
    for (0..count) |idx| {
        _ = WriteFile(stdout, lines[idx].ptr, @intCast(lines[idx].len), &written, null);
        const nl = "\n";
        _ = WriteFile(stdout, nl.ptr, 1, &written, null);
    }
    ExitProcess(0);
}
