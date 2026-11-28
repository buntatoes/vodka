// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 rundll32.exe.
// Parses `<dll>,<entrypoint> [cmdline]` (handling quotes and spaces), loads DLL via
// LoadLibraryA, resolves `<entrypoint>`, `<entrypoint>W`, or `<entrypoint>A` via
// GetProcAddress, and invokes `void EntryPoint(HWND, HINSTANCE, LPSTR/LPWSTR, int)`.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const SW_SHOWNORMAL: i32 = 1;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn FreeLibrary(mod: usize) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

const EntryFnA = *const fn (usize, usize, [*:0]const u8, i32) callconv(.winapi) void;
const EntryFnW = *const fn (usize, usize, [*:0]const u16, i32) callconv(.winapi) void;

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
}

fn skipSpaces(s: []const u8, pos: *usize) void {
    while (pos.* < s.len and (s[pos.*] == ' ' or s[pos.*] == '\t')) : (pos.* += 1) {}
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    // Skip argv[0] (may be quoted)
    skipSpaces(cmd, &pos);
    if (pos < cmd.len and cmd[pos] == '"') {
        pos += 1;
        while (pos < cmd.len and cmd[pos] != '"') : (pos += 1) {}
        if (pos < cmd.len) pos += 1;
    } else {
        while (pos < cmd.len and cmd[pos] != ' ' and cmd[pos] != '\t') : (pos += 1) {}
    }
    skipSpaces(cmd, &pos);

    if (pos >= cmd.len) {
        writeStr(stdout, "Usage: rundll32 <dllname>,<entrypoint> [arguments]\r\n");
        ExitProcess(0);
    }

    // Parse DLL path (quoted or up to comma/space)
    var dll_buf: [260]u8 = @splat(0);
    var dll_len: usize = 0;
    if (cmd[pos] == '"') {
        pos += 1;
        const start = pos;
        while (pos < cmd.len and cmd[pos] != '"') : (pos += 1) {}
        dll_len = @min(pos - start, 259);
        @memcpy(dll_buf[0..dll_len], cmd[start .. start + dll_len]);
        if (pos < cmd.len and cmd[pos] == '"') pos += 1;
        skipSpaces(cmd, &pos);
        if (pos < cmd.len and cmd[pos] == ',') pos += 1;
    } else {
        const start = pos;
        while (pos < cmd.len and cmd[pos] != ',' and cmd[pos] != ' ' and cmd[pos] != '\t') : (pos += 1) {}
        dll_len = @min(pos - start, 259);
        @memcpy(dll_buf[0..dll_len], cmd[start .. start + dll_len]);
        if (pos < cmd.len and cmd[pos] == ',') {
            pos += 1;
        }
    }
    skipSpaces(cmd, &pos);

    // Parse entrypoint name
    var ep_buf: [128]u8 = @splat(0);
    var ep_len: usize = 0;
    const ep_start = pos;
    while (pos < cmd.len and cmd[pos] != ' ' and cmd[pos] != '\t') : (pos += 1) {}
    ep_len = @min(pos - ep_start, 125);
    @memcpy(ep_buf[0..ep_len], cmd[ep_start .. ep_start + ep_len]);
    ep_buf[ep_len] = 0;

    skipSpaces(cmd, &pos);
    const rest = cmd[pos..];

    if (dll_len == 0 or ep_len == 0) {
        writeStr(stdout, "rundll32: invalid command line syntax.\r\n");
        ExitProcess(1);
    }

    const hmod = LoadLibraryA(@ptrCast(&dll_buf));
    if (hmod == 0) {
        writeStr(stdout, "rundll32: error loading ");
        writeStr(stdout, dll_buf[0..dll_len]);
        writeStr(stdout, "\r\n");
        ExitProcess(1);
    }
    defer _ = FreeLibrary(hmod);

    var ep_w_buf: [128]u8 = @splat(0);
    @memcpy(ep_w_buf[0..ep_len], ep_buf[0..ep_len]);
    ep_w_buf[ep_len] = 'W';
    ep_w_buf[ep_len + 1] = 0;

    var ep_a_buf: [128]u8 = @splat(0);
    @memcpy(ep_a_buf[0..ep_len], ep_buf[0..ep_len]);
    ep_a_buf[ep_len] = 'A';
    ep_a_buf[ep_len + 1] = 0;

    var arg_a: [1024]u8 = @splat(0);
    const alen = @min(rest.len, 1023);
    @memcpy(arg_a[0..alen], rest[0..alen]);
    arg_a[alen] = 0;

    if (GetProcAddress(hmod, @ptrCast(&ep_w_buf))) |pw| {
        var arg_w: [1024]u16 = @splat(0);
        for (0..alen) |i| arg_w[i] = arg_a[i];
        arg_w[alen] = 0;
        const func: EntryFnW = @ptrCast(@alignCast(pw));
        func(0, hmod, @ptrCast(&arg_w), SW_SHOWNORMAL);
        ExitProcess(0);
    }

    const pa = GetProcAddress(hmod, @ptrCast(&ep_buf)) orelse GetProcAddress(hmod, @ptrCast(&ep_a_buf)) orelse {
        writeStr(stdout, "rundll32: missing entry: ");
        writeStr(stdout, ep_buf[0..ep_len]);
        writeStr(stdout, "\r\n");
        ExitProcess(1);
    };

    const func_a: EntryFnA = @ptrCast(@alignCast(pa));
    func_a(0, hmod, @ptrCast(&arg_a), SW_SHOWNORMAL);
    ExitProcess(0);
}
