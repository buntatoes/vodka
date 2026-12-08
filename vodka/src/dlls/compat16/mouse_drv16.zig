// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mouse.drv16 (x86_64, i386, aarch64).
// From-scratch 16-bit Mouse Driver: device inquiry and enable/disable hooks.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const MOUSEINFO16 = extern struct {
    msExist: u8,
    msRelative: u8,
    msNumButtons: u16,
    msRate: u16,
    msXThresh: u16,
    msYThresh: u16,
    msXRes: u16,
    msYRes: u16,
    msMouseCommPort: u16,
};

var g_mouse_enabled = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn Inquire16(info: ?*MOUSEINFO16) callconv(win_cc) u16 {
    if (info) |p| {
        p.* = .{
            .msExist = 1,
            .msRelative = 1,
            .msNumButtons = 3,
            .msRate = 40,
            .msXThresh = 0,
            .msYThresh = 0,
            .msXRes = 0,
            .msYRes = 0,
            .msMouseCommPort = 0,
        };
    }
    return @sizeOf(MOUSEINFO16);
}

pub export fn Enable16(_: u32) callconv(win_cc) u16 {
    g_mouse_enabled.store(1, .monotonic);
    return 1;
}

pub export fn Disable16() callconv(win_cc) u16 {
    g_mouse_enabled.store(0, .monotonic);
    return 0;
}

test "mouse_drv16 inquire and enable" {
    var mi: MOUSEINFO16 = undefined;
    try std.testing.expectEqual(@as(u16, @sizeOf(MOUSEINFO16)), Inquire16(&mi));
    try std.testing.expectEqual(@as(u16, 3), mi.msNumButtons);
    try std.testing.expectEqual(@as(u16, 1), Enable16(0));
    try std.testing.expectEqual(@as(u16, 0), Disable16());
}
