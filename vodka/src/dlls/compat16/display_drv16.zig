// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE display.drv16 (x86_64, i386, aarch64).
// From-scratch 16-bit Display Driver: cursor positioning, driver inquiry,
// resource ID resolution, and repaint control.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const CURSORINFO16 = extern struct {
    dpXRate: u16,
    dpYRate: u16,
};

var g_repaint_disabled = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn Inquire16(info: ?*CURSORINFO16) callconv(win_cc) u16 {
    if (info) |p| {
        p.* = .{ .dpXRate = 1, .dpYRate = 2 };
    }
    return @sizeOf(CURSORINFO16);
}

pub export fn DISPLAY_SetCursor(_: ?*const anyopaque) callconv(win_cc) u16 {
    return 1;
}

pub export fn MoveCursor16(x: u16, y: u16) callconv(win_cc) u16 {
    core.setCursorPos16(@bitCast(x), @bitCast(y));
    return 1;
}

pub export fn CheckCursor16() callconv(win_cc) u16 {
    return 0;
}

pub export fn GetDriverResourceID16(res_id: u16, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return @as(u32, res_id);
}

pub export fn UserRepaintDisable16(disable: u16) callconv(win_cc) u16 {
    g_repaint_disabled.store(disable, .monotonic);
    return 0;
}

test "display_drv16 inquire and cursor move" {
    var ci: CURSORINFO16 = undefined;
    try std.testing.expectEqual(@as(u16, @sizeOf(CURSORINFO16)), Inquire16(&ci));
    try std.testing.expectEqual(@as(u16, 1), MoveCursor16(100, 200));
    try std.testing.expectEqual(@as(u32, 42), GetDriverResourceID16(42, null));
}
