// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE shell.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Windows Shell: registry key store, drag-drop, ShellExecute,
// icon extraction, environment expansion, and DriveType.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const MAX_REG_KEYS = 32;
const RegKey16 = struct {
    in_use: bool = false,
    handle: u32 = 0,
    parent: u32 = 0,
    name_len: u8 = 0,
    name: [64]u8 = @splat(0),
    val_len: u8 = 0,
    val: [128]u8 = @splat(0),
};

var g_reg_keys: [MAX_REG_KEYS]RegKey16 = @splat(.{});
var g_next_hkey = std.atomic.Value(u32).init(0x1600);

fn findRegKey(hkey: u32) ?*RegKey16 {
    for (&g_reg_keys) |*k| {
        if (k.in_use and k.handle == hkey) return k;
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn SHELL_DllEntryPoint(_: u32, _: u16, _: u16, _: u16, _: u32, _: u16) callconv(win_cc) u32 {
    return 1;
}

pub export fn RegCreateKey16(hkey: u32, subkey: ?[*:0]const u8, out_hkey: ?*u32) callconv(win_cc) u32 {
    const out = out_hkey orelse return core.ERROR_INVALID_PARAMETER;
    const name = core.cStrSlice(subkey);
    for (&g_reg_keys) |*k| {
        if (k.in_use and k.parent == hkey and core.eqlAsciiIgnoreCase(k.name[0..k.name_len], name)) {
            out.* = k.handle;
            return core.ERROR_SUCCESS;
        }
    }
    for (&g_reg_keys) |*k| {
        if (!k.in_use) {
            k.in_use = true;
            k.handle = g_next_hkey.fetchAdd(1, .monotonic);
            k.parent = hkey;
            k.name_len = @intCast(core.copyCString(&k.name, name));
            k.val_len = 0;
            k.val[0] = 0;
            out.* = k.handle;
            return core.ERROR_SUCCESS;
        }
    }
    return core.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn RegOpenKey16(hkey: u32, subkey: ?[*:0]const u8, out_hkey: ?*u32) callconv(win_cc) u32 {
    const out = out_hkey orelse return core.ERROR_INVALID_PARAMETER;
    const name = core.cStrSlice(subkey);
    if (name.len == 0) {
        out.* = hkey;
        return core.ERROR_SUCCESS;
    }
    for (g_reg_keys) |k| {
        if (k.in_use and k.parent == hkey and core.eqlAsciiIgnoreCase(k.name[0..k.name_len], name)) {
            out.* = k.handle;
            return core.ERROR_SUCCESS;
        }
    }
    return core.ERROR_FILE_NOT_FOUND;
}

pub export fn RegCloseKey16(_: u32) callconv(win_cc) u32 {
    return core.ERROR_SUCCESS;
}

pub export fn RegDeleteKey16(hkey: u32, subkey: ?[*:0]const u8) callconv(win_cc) u32 {
    const name = core.cStrSlice(subkey);
    for (&g_reg_keys) |*k| {
        if (k.in_use and k.parent == hkey and core.eqlAsciiIgnoreCase(k.name[0..k.name_len], name)) {
            k.in_use = false;
            return core.ERROR_SUCCESS;
        }
    }
    return core.ERROR_FILE_NOT_FOUND;
}

pub export fn RegSetValue16(hkey: u32, subkey: ?[*:0]const u8, _: u32, val: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    var target = hkey;
    const name = core.cStrSlice(subkey);
    if (name.len > 0) {
        if (RegCreateKey16(hkey, subkey, &target) != core.ERROR_SUCCESS) return core.ERROR_NOT_ENOUGH_MEMORY;
    }
    const k = findRegKey(target) orelse return core.ERROR_INVALID_HANDLE;
    k.val_len = @intCast(core.copyCString(&k.val, core.cStrSlice(val)));
    return core.ERROR_SUCCESS;
}

pub export fn RegQueryValue16(hkey: u32, subkey: ?[*:0]const u8, out_buf: ?[*]u8, out_len: ?*i32) callconv(win_cc) u32 {
    var target = hkey;
    const name = core.cStrSlice(subkey);
    if (name.len > 0) {
        if (RegOpenKey16(hkey, subkey, &target) != core.ERROR_SUCCESS) return core.ERROR_FILE_NOT_FOUND;
    }
    const k = findRegKey(target) orelse return core.ERROR_FILE_NOT_FOUND;
    const needed: i32 = @as(i32, k.val_len) + 1;
    if (out_buf) |dst| {
        const cap: usize = if (out_len) |l| @intCast(@max(l.*, 0)) else 128;
        if (cap > 0) _ = core.copyCString(dst[0..cap], k.val[0..k.val_len]);
    }
    if (out_len) |l| l.* = needed;
    return core.ERROR_SUCCESS;
}

pub export fn RegEnumKey16(hkey: u32, index: u32, out_buf: ?[*]u8, cb: u32) callconv(win_cc) u32 {
    var seen: u32 = 0;
    for (g_reg_keys) |k| {
        if (k.in_use and k.parent == hkey) {
            if (seen == index) {
                if (out_buf) |dst| {
                    if (cb > 0) _ = core.copyCString(dst[0..cb], k.name[0..k.name_len]);
                }
                return core.ERROR_SUCCESS;
            }
            seen += 1;
        }
    }
    return core.ERROR_NO_MORE_ITEMS;
}

pub export fn DragAcceptFiles16(_: u16, _: u16) callconv(win_cc) void {}
pub export fn DragQueryFile16(_: u16, _: i16, _: ?[*]u8, _: i16) callconv(win_cc) u16 {
    return 0;
}
pub export fn DragFinish16(_: u16) callconv(win_cc) void {}
pub export fn DragQueryPoint16(_: u16, pt: ?*core.POINT16) callconv(win_cc) u16 {
    if (pt) |p| p.* = .{ .x = 0, .y = 0 };
    return 0;
}

pub export fn ShellExecute16(_: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: i16) callconv(win_cc) u16 {
    return 33; // > 32 = success HINSTANCE
}

pub export fn FindExecutable16(file: ?[*:0]const u8, _: ?[*:0]const u8, out: ?[*]u8) callconv(win_cc) u16 {
    if (out) |dst| _ = core.copyCString(dst[0..128], core.cStrSlice(file));
    return 33;
}

pub export fn ShellAbout16(_: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u16) callconv(win_cc) i16 {
    return 1;
}

pub export fn ExtractIcon16(_: u16, _: ?[*:0]const u8, idx: i16) callconv(win_cc) u16 {
    return if (idx == -1) 1 else 0x0501;
}

pub export fn DoEnvironmentSubst16(str: ?[*]u8, size: u16) callconv(win_cc) u32 {
    const s = if (str) |p| std.mem.sliceTo(p[0..size], 0).len else 0;
    return (@as(u32, 1) << 16) | @as(u16, @intCast(s));
}

pub export fn RegisterShellHook16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn DriveType16(drive: i32) callconv(win_cc) u16 {
    return if (drive >= 2) 3 else 2; // DRIVE_FIXED / DRIVE_REMOVABLE
}

test "shell_dll16 registry round-trip and drive type" {
    var hk: u32 = 0;
    try std.testing.expectEqual(core.ERROR_SUCCESS, RegCreateKey16(1, "VodkaApp", &hk));
    try std.testing.expectEqual(core.ERROR_SUCCESS, RegSetValue16(hk, null, 1, "C:\\APP.EXE", 10));
    var buf: [64]u8 = undefined;
    var len: i32 = 64;
    try std.testing.expectEqual(core.ERROR_SUCCESS, RegQueryValue16(hk, null, &buf, &len));
    try std.testing.expectEqualStrings("C:\\APP.EXE", buf[0..@intCast(len - 1)]);
    try std.testing.expectEqual(@as(u16, 3), DriveType16(2));
}
