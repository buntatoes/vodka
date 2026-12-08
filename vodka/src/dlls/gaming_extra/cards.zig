// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cards.dll (x86_64, i386, aarch64).
// From-scratch classic Solitaire / Hearts card rendering API (cdtInit/cdtDraw/cdtTerm).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn cdtInit(dx: ?*i32, dy: ?*i32) callconv(win_cc) DllBool {
    return core.cardsInitImpl(dx, dy);
}

pub export fn cdtDraw(hdc: usize, x: i32, y: i32, card: i32, mode: i32, color: u32) callconv(win_cc) DllBool {
    return core.cardsDrawImpl(hdc, x, y, card, mode, color);
}

pub export fn cdtDrawExt(hdc: usize, x: i32, y: i32, dx: i32, dy: i32, card: i32, mode: i32, color: u32) callconv(win_cc) DllBool {
    return core.cardsDrawExtImpl(hdc, x, y, dx, dy, card, mode, color);
}

pub export fn cdtAnimate(hdc: usize, cardback: i32, x: i32, y: i32, frame: i32) callconv(win_cc) DllBool {
    return core.cardsAnimateImpl(hdc, cardback, x, y, frame);
}

pub export fn cdtTerm() callconv(win_cc) void {
    core.cardsTermImpl();
}

test "cards cdtInit, cdtDraw, cdtDrawExt, cdtAnimate, and cdtTerm" {
    var dx: i32 = 0;
    var dy: i32 = 0;
    try std.testing.expectEqual(core.dllTrue(), cdtInit(&dx, &dy));
    try std.testing.expectEqual(core.CARDS_DEFAULT_WIDTH, dx);
    try std.testing.expectEqual(core.CARDS_DEFAULT_HEIGHT, dy);
    try std.testing.expectEqual(core.dllTrue(), cdtDraw(1, 10, 20, 0, 0, 0));
    try std.testing.expectEqual(core.dllTrue(), cdtDrawExt(1, 10, 20, 142, 192, 51, 0, 0));
    try std.testing.expectEqual(core.dllTrue(), cdtAnimate(1, 58, 10, 20, 2));
    cdtTerm();
    try std.testing.expectEqual(core.dllFalse(), cdtDraw(1, 10, 20, 0, 0, 0));
}
