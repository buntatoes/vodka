// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Android SurfaceFlinger / ANativeWindow Display & Touch Driver
// (vodkaandroid.drv). Manages native surface attachment, mobile DPI/orientation
// metrics, frame presentation, and multi-touch pointer injection.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const AndroidSurfaceMetrics = extern struct {
    width: u32 = 1920,
    height: u32 = 1080,
    dpi: u32 = 420,
    orientation: u32 = 1, // 0=portrait, 1=landscape
    frame_count: u32 = 0,
    attached: u8 = 0,
};

pub const AndroidTouchEvent = extern struct {
    pointer_id: u32 = 0,
    action: u32 = 0, // 0=DOWN, 1=UP, 2=MOVE
    x: i32 = 0,
    y: i32 = 0,
};

var g_and_lock: core.SpinLock = .{};
var g_surface_handle: usize = 0;
var g_metrics: AndroidSurfaceMetrics = .{};
var g_last_touch: AndroidTouchEvent = .{};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn VodkaAndroidGetDriverVersion() callconv(win_cc) u32 {
    return 0x00010500;
}

pub export fn VodkaAndroidAttachSurface(native_window: usize, width: u32, height: u32, dpi: u32) callconv(win_cc) i32 {
    if (native_window == 0 or width == 0 or height == 0) return 0;
    g_and_lock.lock();
    defer g_and_lock.unlock();
    g_surface_handle = native_window;
    g_metrics.width = width;
    g_metrics.height = height;
    g_metrics.dpi = if (dpi != 0) dpi else 420;
    g_metrics.orientation = if (width >= height) 1 else 0;
    g_metrics.attached = 1;
    return 1;
}

pub export fn VodkaAndroidDetachSurface() callconv(win_cc) i32 {
    g_and_lock.lock();
    defer g_and_lock.unlock();
    g_surface_handle = 0;
    g_metrics.attached = 0;
    return 1;
}

pub export fn VodkaAndroidGetSurfaceMetrics(out: ?*AndroidSurfaceMetrics) callconv(win_cc) i32 {
    const dst = out orelse return 0;
    g_and_lock.lock();
    defer g_and_lock.unlock();
    dst.* = g_metrics;
    return 1;
}

pub export fn VodkaAndroidPresentFrame() callconv(win_cc) u32 {
    g_and_lock.lock();
    defer g_and_lock.unlock();
    if (g_metrics.attached == 0) return 0;
    g_metrics.frame_count +%= 1;
    return g_metrics.frame_count;
}

pub export fn VodkaAndroidInjectTouchEvent(pointer_id: u32, action: u32, x: i32, y: i32) callconv(win_cc) i32 {
    g_and_lock.lock();
    defer g_and_lock.unlock();
    g_last_touch = .{ .pointer_id = pointer_id, .action = action, .x = x, .y = y };
    _ = core.setCursorPos(x, y);
    return 1;
}

pub export fn VodkaAndroidGetLastTouch(out: ?*AndroidTouchEvent) callconv(win_cc) i32 {
    const dst = out orelse return 0;
    g_and_lock.lock();
    defer g_and_lock.unlock();
    dst.* = g_last_touch;
    return 1;
}

test "vodkaandroid.drv surface attach, present, and touch injection" {
    try std.testing.expectEqual(@as(i32, 1), VodkaAndroidAttachSurface(0xAA01, 2400, 1080, 440));
    var m = AndroidSurfaceMetrics{};
    try std.testing.expectEqual(@as(i32, 1), VodkaAndroidGetSurfaceMetrics(&m));
    try std.testing.expectEqual(@as(u32, 2400), m.width);
    try std.testing.expectEqual(@as(u32, 1), VodkaAndroidPresentFrame());

    try std.testing.expectEqual(@as(i32, 1), VodkaAndroidInjectTouchEvent(0, 0, 500, 300));
    var te = AndroidTouchEvent{};
    try std.testing.expectEqual(@as(i32, 1), VodkaAndroidGetLastTouch(&te));
    try std.testing.expectEqual(@as(i32, 500), te.x);
    try std.testing.expectEqual(@as(i32, 1), VodkaAndroidDetachSurface());
}
