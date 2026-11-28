// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 9: Vodka native Windows PE64 findstr.exe (replaces programs/findstr/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn toLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn contains(hay: []const u8, needle: []const u8, ignore_case: bool) bool {
    if (needle.len == 0) return true;
    if (hay.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var ok = true;
        for (0..needle.len) |j| {
            const a = if (ignore_case) toLower(hay[i + j]) else hay[i + j];
            const b = if (ignore_case) toLower(needle[j]) else needle[j];
            if (a != b) {
                ok = false;
                break;
            }
        }
        if (ok) return true;
    }
    return false;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(0xFFFFFFF5);
    const cmd = GetCommandLineA();

    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}

    var ignore_case = false;
    if (cmd[i] == '/' and (cmd[i + 1] == 'i' or cmd[i + 1] == 'I')) {
        ignore_case = true;
        i += 2;
        while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    }

    var pat: [256]u8 = @splat(0);
    var plen: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t' and plen < 255) : ({
        i += 1;
        plen += 1;
    }) pat[plen] = cmd[i];
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}

    if (plen == 0 or cmd[i] == 0) ExitProcess(1);

    const fh = CreateFileA(@ptrCast(cmd + i), 0x80000000, 1, null, 3, 0, 0);
    if (fh == INVALID_HANDLE_VALUE) ExitProcess(2);
    var buf: [4096]u8 = @splat(0);
    var nr: u32 = 0;
    _ = ReadFile(fh, &buf, buf.len, &nr, null);
    _ = CloseHandle(fh);

    var matched = false;
    var start: usize = 0;
    var w: u32 = 0;
    const data = buf[0..nr];
    var pos: usize = 0;
    while (pos <= data.len) : (pos += 1) {
        if (pos == data.len or data[pos] == '\n') {
            const line = data[start..pos];
            if (line.len > 0 and contains(line, pat[0..plen], ignore_case)) {
                _ = WriteFile(stdout, line.ptr, @intCast(line.len), &w, null);
                const nl = "\n";
                _ = WriteFile(stdout, nl.ptr, 1, &w, null);
                matched = true;
            }
            start = pos + 1;
        }
    }
    ExitProcess(if (matched) 0 else 1);
}
