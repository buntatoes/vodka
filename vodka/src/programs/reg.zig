// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 7: Vodka native Windows PE64 reg.exe (replaces programs/reg/).
// Supports `reg add <KEY> /v <VAL> /d <DATA>`, `reg query <KEY> /v <VAL>`, and
// `reg delete <KEY> /v <VAL>` talking live to vodkaserver through advapi32.dll.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const HKEY_CLASSES_ROOT: usize = 0x80000000;
const HKEY_CURRENT_USER: usize = 0x80000001;
const HKEY_LOCAL_MACHINE: usize = 0x80000002;
const HKEY_USERS: usize = 0x80000003;
const KEY_ALL_ACCESS: u32 = 0xF003F;
const REG_SZ: u32 = 1;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "advapi32" fn RegCreateKeyExA(hkey: usize, sub: [*:0]const u8, r: u32, c: ?[*:0]const u8, o: u32, sam: u32, sa: ?*anyopaque, res: *usize, disp: ?*u32) callconv(.winapi) i32;
extern "advapi32" fn RegOpenKeyExA(hkey: usize, sub: [*:0]const u8, o: u32, sam: u32, res: *usize) callconv(.winapi) i32;
extern "advapi32" fn RegSetValueExA(hkey: usize, name: ?[*:0]const u8, r: u32, typ: u32, data: [*]const u8, cb: u32) callconv(.winapi) i32;
extern "advapi32" fn RegQueryValueExA(hkey: usize, name: ?[*:0]const u8, r: ?*u32, typ: ?*u32, data: ?[*]u8, cb: ?*u32) callconv(.winapi) i32;
extern "advapi32" fn RegDeleteValueA(hkey: usize, name: [*:0]const u8) callconv(.winapi) i32;
extern "advapi32" fn RegCloseKey(hkey: usize) callconv(.winapi) i32;

fn printOut(stdout: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(stdout, s.ptr, @intCast(s.len), &w, null);
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

fn parseRoot(key_str: []const u8, sub_out: *[256]u8) ?usize {
    var slash: usize = 0;
    while (slash < key_str.len and key_str[slash] != '\\') : (slash += 1) {}
    const root_str = key_str[0..slash];
    const rest = if (slash < key_str.len) key_str[slash + 1 ..] else "";
    const n = @min(rest.len, 255);
    for (0..n) |i| sub_out[i] = rest[i];
    sub_out[n] = 0;

    if (eqlIgnoreCase(root_str, "HKLM") or eqlIgnoreCase(root_str, "HKEY_LOCAL_MACHINE")) return HKEY_LOCAL_MACHINE;
    if (eqlIgnoreCase(root_str, "HKCU") or eqlIgnoreCase(root_str, "HKEY_CURRENT_USER")) return HKEY_CURRENT_USER;
    if (eqlIgnoreCase(root_str, "HKU") or eqlIgnoreCase(root_str, "HKEY_USERS")) return HKEY_USERS;
    if (eqlIgnoreCase(root_str, "HKCR") or eqlIgnoreCase(root_str, "HKEY_CLASSES_ROOT")) return HKEY_CLASSES_ROOT;
    return null;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var tokens: [16][]const u8 = undefined;
    var ntok: usize = 0;
    var i: usize = 0;
    while (i < cmd.len and ntok < tokens.len) {
        while (i < cmd.len and (cmd[i] == ' ' or cmd[i] == '\t')) : (i += 1) {}
        if (i >= cmd.len) break;
        const start = i;
        while (i < cmd.len and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
        tokens[ntok] = cmd[start..i];
        ntok += 1;
    }

    if (ntok < 3) {
        printOut(stdout, "Usage: reg <add|query|delete> <KEY> /v <NAME> [/d <DATA>]\r\n");
        ExitProcess(1);
    }

    const op = tokens[1];
    var sub_buf: [256]u8 = @splat(0);
    const root = parseRoot(tokens[2], &sub_buf) orelse ExitProcess(1);

    var val_name_buf: [128]u8 = @splat(0);
    var val_data_buf: [256]u8 = @splat(0);
    var val_data_len: usize = 0;

    var t: usize = 3;
    while (t + 1 < ntok) : (t += 1) {
        if (eqlIgnoreCase(tokens[t], "/v")) {
            const s = tokens[t + 1];
            const n = @min(s.len, 127);
            for (0..n) |k| val_name_buf[k] = s[k];
            val_name_buf[n] = 0;
            t += 1;
        } else if (eqlIgnoreCase(tokens[t], "/d")) {
            const s = tokens[t + 1];
            const n = @min(s.len, 255);
            for (0..n) |k| val_data_buf[k] = s[k];
            val_data_buf[n] = 0;
            val_data_len = n;
            t += 1;
        }
    }

    var hkey: usize = 0;
    if (eqlIgnoreCase(op, "add")) {
        if (RegCreateKeyExA(root, @ptrCast(&sub_buf), 0, null, 0, KEY_ALL_ACCESS, null, &hkey, null) != 0) ExitProcess(1);
        const rc = RegSetValueExA(hkey, @ptrCast(&val_name_buf), 0, REG_SZ, &val_data_buf, @intCast(val_data_len + 1));
        _ = RegCloseKey(hkey);
        if (rc != 0) ExitProcess(1);
        printOut(stdout, "The operation completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(op, "query")) {
        if (RegOpenKeyExA(root, @ptrCast(&sub_buf), 0, KEY_ALL_ACCESS, &hkey) != 0) ExitProcess(1);
        var out_buf: [256]u8 = @splat(0);
        var out_len: u32 = out_buf.len;
        const rc = RegQueryValueExA(hkey, @ptrCast(&val_name_buf), null, null, &out_buf, &out_len);
        _ = RegCloseKey(hkey);
        if (rc != 0) ExitProcess(1);
        var slen: usize = 0;
        while (slen < out_len and out_buf[slen] != 0) : (slen += 1) {}
        printOut(stdout, out_buf[0..slen]);
        printOut(stdout, "\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(op, "delete")) {
        if (RegOpenKeyExA(root, @ptrCast(&sub_buf), 0, KEY_ALL_ACCESS, &hkey) != 0) ExitProcess(1);
        const rc = RegDeleteValueA(hkey, @ptrCast(&val_name_buf));
        _ = RegCloseKey(hkey);
        if (rc != 0) ExitProcess(1);
        printOut(stdout, "The operation completed successfully.\r\n");
        ExitProcess(0);
    }
    ExitProcess(1);
}
