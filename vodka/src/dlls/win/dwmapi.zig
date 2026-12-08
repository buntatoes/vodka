// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch dwmapi.dll (Desktop Window Manager API).
// Implements composition state (enabled), frame extension margins,
// per-window DWM attributes (dark mode, corners, colors, backdrop),
// composition timing info, and thumbnail registration backed by win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DwmIsCompositionEnabled(pf_enabled: ?*i32) callconv(win_cc) i32 {
    return core.dwmIsCompositionEnabled(pf_enabled);
}

pub export fn DwmEnableComposition(_: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DwmExtendFrameIntoClientArea(hwnd: usize, margins: ?*const core.MARGINS) callconv(win_cc) i32 {
    return core.dwmExtendFrameIntoClientArea(hwnd, margins);
}

pub export fn DwmGetWindowAttribute(hwnd: usize, attr: u32, pv: ?*anyopaque, cb: u32) callconv(win_cc) i32 {
    return core.dwmGetWindowAttribute(hwnd, attr, pv, cb);
}

pub export fn DwmSetWindowAttribute(hwnd: usize, attr: u32, pv: ?*const anyopaque, cb: u32) callconv(win_cc) i32 {
    return core.dwmSetWindowAttribute(hwnd, attr, pv, cb);
}

pub export fn DwmGetCompositionTimingInfo(_: usize, info: ?*core.DWM_TIMING_INFO) callconv(win_cc) i32 {
    return core.dwmGetCompositionTimingInfo(info);
}

pub export fn DwmGetColorizationColor(color: ?*u32, opaque_blend: ?*i32) callconv(win_cc) i32 {
    if (color) |c| c.* = 0xC40078D7; // Vodka accent blue
    if (opaque_blend) |o| o.* = 0;
    return core.S_OK;
}

pub export fn DwmEnableBlurBehindWindow(_: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DwmFlush() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DwmRegisterThumbnail(_: usize, _: usize, out_thumb: ?*usize) callconv(win_cc) i32 {
    const out = out_thumb orelse return core.E_POINTER;
    out.* = 0x06000001;
    return core.S_OK;
}

pub export fn DwmUnregisterThumbnail(_: usize) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DwmUpdateThumbnailProperties(_: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DwmDefWindowProc(_: usize, _: u32, _: usize, _: isize, result: ?*isize) callconv(win_cc) i32 {
    if (result) |r| r.* = 0;
    return 0;
}

test "dwmapi composition enabled, window attributes, and timing info" {
    var enabled: i32 = 0;
    try std.testing.expectEqual(core.S_OK, DwmIsCompositionEnabled(&enabled));
    try std.testing.expectEqual(@as(i32, 1), enabled);

    _ = core.registerClassAscii("DwmTestWnd", 0, 0, 0, 0, 0, 0, 0, 0, 0);
    const hwnd = core.createWindow(0, .{ .name = "DwmTestWnd" }, &.{}, core.WS_VISIBLE, 0, 0, 320, 240, 0, 0, 0);
    defer _ = core.destroyWindow(hwnd);

    var dark: u32 = 1;
    try std.testing.expectEqual(core.S_OK, DwmSetWindowAttribute(hwnd, 20, &dark, 4));
    var dark_out: u32 = 0;
    try std.testing.expectEqual(core.S_OK, DwmGetWindowAttribute(hwnd, 20, &dark_out, 4));
    try std.testing.expectEqual(@as(u32, 1), dark_out);

    const m = core.MARGINS{ .cxLeftWidth = -1, .cxRightWidth = -1, .cyTopHeight = -1, .cyBottomHeight = -1 };
    try std.testing.expectEqual(core.S_OK, DwmExtendFrameIntoClientArea(hwnd, &m));

    var timing = core.DWM_TIMING_INFO{};
    try std.testing.expectEqual(core.S_OK, DwmGetCompositionTimingInfo(hwnd, &timing));
    try std.testing.expect(timing.cFrame >= 1);
}
