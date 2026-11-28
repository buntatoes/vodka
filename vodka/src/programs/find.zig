// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 6: Vodka native Windows PE64 find.exe (replaces programs/find/).
// Searches a file or stdin for lines containing a pattern string.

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

fn containsSlice(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (hay.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var ok = true;
        for (0..needle.len) |j| {
            if (hay[i + j] != needle[j]) {
                ok = false;
                break;
            }
        }
        if (ok) return true;
    }
    return false;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd = GetCommandLineA();

    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}

    // Extract needle (optionally quoted)
    var pat: [256]u8 = @splat(0);
    var pat_len: usize = 0;
    const quoted = cmd[i] == '"';
    if (quoted) i += 1;
    while (cmd[i] != 0 and pat_len < 255) : (i += 1) {
        if (quoted and cmd[i] == '"') {
            i += 1;
            break;
        }
        if (!quoted and (cmd[i] == ' ' or cmd[i] == '\t')) break;
        pat[pat_len] = cmd[i];
        pat_len += 1;
    }
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}

    var in_h = GetStdHandle(STD_INPUT_HANDLE);
    var opened = false;
    if (cmd[i] != 0) {
        in_h = CreateFileA(@ptrCast(cmd + i), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
        if (in_h == INVALID_HANDLE_VALUE) ExitProcess(2);
        opened = true;
    }

    var buf: [4096]u8 = @splat(0);
    var nread: u32 = 0;
    _ = ReadFile(in_h, &buf, buf.len, &nread, null);
    if (opened) _ = CloseHandle(in_h);

    var matched = false;
    var start: usize = 0;
    var written: u32 = 0;
    const data = buf[0..nread];
    var pos: usize = 0;
    while (pos <= data.len) : (pos += 1) {
        if (pos == data.len or data[pos] == '\n') {
            const line = data[start..pos];
            if (line.len > 0 and containsSlice(line, pat[0..pat_len])) {
                _ = WriteFile(stdout, line.ptr, @intCast(line.len), &written, null);
                const nl = "\n";
                _ = WriteFile(stdout, nl.ptr, 1, &written, null);
                matched = true;
            }
            start = pos + 1;
        }
    }
    ExitProcess(if (matched) 0 else 1);
}
