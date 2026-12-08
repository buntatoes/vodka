// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE avicap32.dll (x86_64, i386, aarch64).
// From-scratch Video for Windows Capture API (capCreateCaptureWindowA/W, capGetDriverDescriptionA/W).

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

var g_cap_hwnd_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(0x5643_0001);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn capCreateCaptureWindowA(
    _: ?[*:0]const u8,
    _: u32,
    _: i32,
    _: i32,
    _: i32,
    _: i32,
    _: usize,
    _: i32,
) callconv(win_cc) usize {
    return g_cap_hwnd_counter.fetchAdd(1, .acq_rel);
}

pub export fn capCreateCaptureWindowW(
    _: ?[*:0]const u16,
    _: u32,
    _: i32,
    _: i32,
    _: i32,
    _: i32,
    _: usize,
    _: i32,
) callconv(win_cc) usize {
    return g_cap_hwnd_counter.fetchAdd(1, .acq_rel);
}

pub export fn capGetDriverDescriptionA(
    w_driver_index: u16,
    lpsz_name: ?[*]u8,
    cb_name: i32,
    lpsz_ver: ?[*]u8,
    cb_ver: i32,
) callconv(win_cc) i32 {
    if (w_driver_index != 0) return 0;
    const name = "Vodka Virtual Video Capture";
    const ver = "1.0.0";
    if (lpsz_name) |dst| {
        if (cb_name > 0) {
            const n: usize = @min(name.len, @as(usize, @intCast(cb_name - 1)));
            @memcpy(dst[0..n], name[0..n]);
            dst[n] = 0;
        }
    }
    if (lpsz_ver) |dst| {
        if (cb_ver > 0) {
            const n: usize = @min(ver.len, @as(usize, @intCast(cb_ver - 1)));
            @memcpy(dst[0..n], ver[0..n]);
            dst[n] = 0;
        }
    }
    return 1;
}

pub export fn capGetDriverDescriptionW(
    w_driver_index: u16,
    lpsz_name: ?[*]u16,
    cb_name: i32,
    lpsz_ver: ?[*]u16,
    cb_ver: i32,
) callconv(win_cc) i32 {
    if (w_driver_index != 0) return 0;
    if (lpsz_name) |dst| {
        if (cb_name > 0) {
            _ = utf16.asciiToUtf16Buf("Vodka Virtual Video Capture", dst[0..@intCast(cb_name)]);
        }
    }
    if (lpsz_ver) |dst| {
        if (cb_ver > 0) {
            _ = utf16.asciiToUtf16Buf("1.0.0", dst[0..@intCast(cb_ver)]);
        }
    }
    return 1;
}

test "Vodka PE avicap32 capture window and driver description" {
    const hwnd = capCreateCaptureWindowA("Cap", 0, 0, 0, 640, 480, 0, 1);
    try std.testing.expect(hwnd != 0);

    var name_a: [64]u8 = @splat(0);
    var ver_a: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), capGetDriverDescriptionA(0, &name_a, 64, &ver_a, 16));
    try std.testing.expectEqual(@as(i32, 0), capGetDriverDescriptionA(1, &name_a, 64, &ver_a, 16));

    var name_w: [64]u16 = @splat(0);
    var ver_w: [16]u16 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), capGetDriverDescriptionW(0, &name_w, 64, &ver_w, 16));
}
