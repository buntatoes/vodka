// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ctl3d.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit 3D Controls library (v1/v2 API).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_registered = std.atomic.Value(u32).init(0);
var g_auto_subclass = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn Ctl3dGetVer16() callconv(win_cc) u16 {
    return 0x0231; // Version 2.31
}

pub export fn Ctl3dEnabled16() callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dRegister16(_: u16) callconv(win_cc) u16 {
    _ = g_registered.fetchAdd(1, .monotonic);
    return 1;
}

pub export fn Ctl3dUnregister16(_: u16) callconv(win_cc) u16 {
    const cur = g_registered.load(.monotonic);
    if (cur > 0) _ = g_registered.fetchSub(1, .monotonic);
    return 1;
}

pub export fn Ctl3dAutoSubclass16(_: u16) callconv(win_cc) u16 {
    g_auto_subclass.store(1, .monotonic);
    return 1;
}

pub export fn Ctl3dAutoSubclassEx16(_: u16, _: u32) callconv(win_cc) u16 {
    g_auto_subclass.store(1, .monotonic);
    return 1;
}

pub export fn Ctl3dIsAutoSubclass16() callconv(win_cc) u16 {
    return @truncate(g_auto_subclass.load(.monotonic));
}

pub export fn Ctl3dUnAutoSubclass16() callconv(win_cc) u16 {
    g_auto_subclass.store(0, .monotonic);
    return 1;
}

pub export fn Ctl3dSubclassDlg16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dSubclassDlgEx16(_: u16, _: u32) callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dSubclassCtl16(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dSubclassCtlEx16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dUnsubclassCtl16(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dColorChange16() callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dWinIniChange16() callconv(win_cc) u16 {
    return 1;
}

pub export fn Ctl3dCtlColor16(_: u16, _: i32) callconv(win_cc) u16 {
    return 0;
}

pub export fn Ctl3dCtlColorEx16(_: u16, _: u16, _: i32) callconv(win_cc) u16 {
    return 0;
}

pub export fn Ctl3dDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn Ctl3dDlgFramePaint16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn BtnWndProc3d16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn EditWndProc3d16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn ListWndProc3d16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn ComboWndProc3d16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn StaticWndProc3d16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

test "ctl3d_dll16 register and auto-subclass state" {
    try std.testing.expectEqual(@as(u16, 0x0231), Ctl3dGetVer16());
    try std.testing.expectEqual(@as(u16, 1), Ctl3dRegister16(0x0107));
    try std.testing.expectEqual(@as(u16, 1), Ctl3dAutoSubclass16(0x0107));
    try std.testing.expectEqual(@as(u16, 1), Ctl3dIsAutoSubclass16());
    try std.testing.expectEqual(@as(u16, 1), Ctl3dUnAutoSubclass16());
    try std.testing.expectEqual(@as(u16, 1), Ctl3dUnregister16(0x0107));
}
