// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ctl3d32.dll (x86_64, i386, aarch64).
// From-scratch 3D Controls library (Ctl3dRegister, Ctl3dUnregister, Ctl3dAutoSubclass).

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn Ctl3dGetVer() callconv(win_cc) u16 {
    return 0x0231; // Version 2.31
}

pub export fn Ctl3dRegister(_: usize) callconv(win_cc) DllBool {
    return ec.ctl3dRegister();
}

pub export fn Ctl3dUnregister(_: usize) callconv(win_cc) DllBool {
    return ec.ctl3dUnregister();
}

pub export fn Ctl3dAutoSubclass(_: usize) callconv(win_cc) DllBool {
    return ec.ctl3dAutoSubclass();
}

pub export fn Ctl3dAutoSubclassEx(_: usize, _: u32) callconv(win_cc) DllBool {
    return ec.ctl3dAutoSubclass();
}

pub export fn Ctl3dUnAutoSubclass() callconv(win_cc) DllBool {
    return ec.ctl3dUnAutoSubclass();
}

pub export fn Ctl3dIsAutoSubclass() callconv(win_cc) DllBool {
    return ec.ctl3dIsAutoSubclass();
}

pub export fn Ctl3dEnabled() callconv(win_cc) DllBool {
    return ec.ctl3dEnabled();
}

pub export fn Ctl3dColorChange() callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn Ctl3dWinIniChange() callconv(win_cc) void {}

pub export fn Ctl3dSubclassDlg(_: usize, _: u16) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn Ctl3dSubclassDlgEx(_: usize, _: u32) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn Ctl3dSubclassCtl(_: usize) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn Ctl3dSubclassCtlEx(_: usize, _: i32) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn Ctl3dUnsubclassCtl(_: usize) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn Ctl3dCtlColor(_: usize, _: isize) callconv(win_cc) usize {
    return 0;
}

pub export fn Ctl3dCtlColorEx(_: u32, _: usize, _: isize) callconv(win_cc) usize {
    return 0;
}

pub export fn Ctl3dDlgFramePaint(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

pub export fn Ctl3dDlgProc(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

pub export fn BtnWndProc3d(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}
pub export fn EditWndProc3d(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}
pub export fn ListWndProc3d(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}
pub export fn ComboWndProc3d(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}
pub export fn StaticWndProc3d(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

test "ctl3d32 version, register, auto-subclass lifecycle" {
    try std.testing.expectEqual(@as(u16, 0x0231), Ctl3dGetVer());
    try std.testing.expectEqual(ec.dllTrue(), Ctl3dRegister(1));
    try std.testing.expectEqual(ec.dllTrue(), Ctl3dEnabled());
    try std.testing.expectEqual(ec.dllTrue(), Ctl3dAutoSubclass(1));
    try std.testing.expectEqual(ec.dllTrue(), Ctl3dIsAutoSubclass());
    try std.testing.expectEqual(ec.dllTrue(), Ctl3dUnAutoSubclass());
    try std.testing.expectEqual(ec.dllFalse(), Ctl3dIsAutoSubclass());
    try std.testing.expectEqual(ec.dllTrue(), Ctl3dUnregister(1));
}
