// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE magnification.dll (x86_64, i386, aarch64).
// From-scratch Windows Accessibility Magnification API (MagInitialize, transforms,
// color effects, source rects, filter lists, fullscreen & input transforms).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn MagInitialize() callconv(win_cc) DllBool {
    return core.magInitializeImpl();
}

pub export fn MagUninitialize() callconv(win_cc) DllBool {
    return core.magUninitializeImpl();
}

pub export fn MagSetWindowTransform(hwnd: usize, matrix: ?*const core.MagTransform) callconv(win_cc) DllBool {
    return core.magSetWindowTransformImpl(hwnd, matrix);
}

pub export fn MagGetWindowTransform(hwnd: usize, matrix: ?*core.MagTransform) callconv(win_cc) DllBool {
    return core.magGetWindowTransformImpl(hwnd, matrix);
}

pub export fn MagSetColorEffect(hwnd: usize, effect: ?*const core.MagColorEffect) callconv(win_cc) DllBool {
    return core.magSetColorEffectImpl(hwnd, effect);
}

pub export fn MagGetColorEffect(hwnd: usize, effect: ?*core.MagColorEffect) callconv(win_cc) DllBool {
    return core.magGetColorEffectImpl(hwnd, effect);
}

pub export fn MagSetWindowSource(hwnd: usize, rect: core.MagRect) callconv(win_cc) DllBool {
    return core.magSetWindowSourceImpl(hwnd, rect);
}

pub export fn MagGetWindowSource(hwnd: usize, out_rect: ?*core.MagRect) callconv(win_cc) DllBool {
    return core.magGetWindowSourceImpl(hwnd, out_rect);
}

pub export fn MagSetWindowFilterList(hwnd: usize, mode: u32, count: i32, list: ?[*]const usize) callconv(win_cc) DllBool {
    return core.magSetWindowFilterListImpl(hwnd, mode, count, list);
}

pub export fn MagGetWindowFilterList(hwnd: usize, mode: ?*u32, count: i32, list: ?[*]usize) callconv(win_cc) i32 {
    return core.magGetWindowFilterListImpl(hwnd, mode, count, list);
}

pub export fn MagSetFullscreenTransform(level: f32, x_off: i32, y_off: i32) callconv(win_cc) DllBool {
    return core.magSetFullscreenTransformImpl(level, x_off, y_off);
}

pub export fn MagGetFullscreenTransform(out_level: ?*f32, out_x: ?*i32, out_y: ?*i32) callconv(win_cc) DllBool {
    return core.magGetFullscreenTransformImpl(out_level, out_x, out_y);
}

pub export fn MagSetFullscreenColorEffect(effect: ?*const core.MagColorEffect) callconv(win_cc) DllBool {
    return core.magSetFullscreenColorEffectImpl(effect);
}

pub export fn MagGetFullscreenColorEffect(effect: ?*core.MagColorEffect) callconv(win_cc) DllBool {
    return core.magGetFullscreenColorEffectImpl(effect);
}

pub export fn MagSetImageScalingCallback(hwnd: usize, cb: ?*anyopaque) callconv(win_cc) DllBool {
    return core.magSetImageScalingCallbackImpl(hwnd, cb);
}

pub export fn MagGetImageScalingCallback(hwnd: usize) callconv(win_cc) ?*anyopaque {
    return core.magGetImageScalingCallbackImpl(hwnd);
}

pub export fn MagSetInputTransform(enabled: i32, src: ?*const core.MagRect, dst: ?*const core.MagRect) callconv(win_cc) DllBool {
    return core.magSetInputTransformImpl(enabled, src, dst);
}

pub export fn MagGetInputTransform(enabled: ?*i32, src: ?*core.MagRect, dst: ?*core.MagRect) callconv(win_cc) DllBool {
    return core.magGetInputTransformImpl(enabled, src, dst);
}

pub export fn MagShowSystemCursor(show: i32) callconv(win_cc) DllBool {
    return core.magShowSystemCursorImpl(show);
}

pub export fn MagSetFullscreenUseBitmapSmoothing(enable: i32) callconv(win_cc) DllBool {
    return core.magSetFullscreenSmoothingImpl(enable);
}

pub export fn MagSetLensUseBitmapSmoothing(hwnd: usize, enable: i32) callconv(win_cc) DllBool {
    return core.magSetLensSmoothingImpl(hwnd, enable);
}

test "magnification init, window transform, color effect, and fullscreen transform" {
    try std.testing.expectEqual(core.dllTrue(), MagInitialize());
    defer _ = MagUninitialize();

    var mat = core.MagTransform{};
    mat.v[0][0] = 3.0;
    mat.v[1][1] = 3.0;
    try std.testing.expectEqual(core.dllTrue(), MagSetWindowTransform(0x42, &mat));

    var out_mat = core.MagTransform{};
    try std.testing.expectEqual(core.dllTrue(), MagGetWindowTransform(0x42, &out_mat));
    try std.testing.expectEqual(@as(f32, 3.0), out_mat.v[0][0]);

    var fx = core.MagColorEffect{};
    fx.transform[0][0] = -1.0;
    try std.testing.expectEqual(core.dllTrue(), MagSetColorEffect(0x42, &fx));
    var out_fx = core.MagColorEffect{};
    try std.testing.expectEqual(core.dllTrue(), MagGetColorEffect(0x42, &out_fx));
    try std.testing.expectEqual(@as(f32, -1.0), out_fx.transform[0][0]);

    try std.testing.expectEqual(core.dllTrue(), MagSetFullscreenTransform(2.5, 100, 50));
    var lvl: f32 = 0;
    var x: i32 = 0;
    var y: i32 = 0;
    try std.testing.expectEqual(core.dllTrue(), MagGetFullscreenTransform(&lvl, &x, &y));
    try std.testing.expectEqual(@as(f32, 2.5), lvl);
    try std.testing.expectEqual(@as(i32, 100), x);
}
