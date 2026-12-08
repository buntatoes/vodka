// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE system.drv16 (x86_64, i386, aarch64).
// From-scratch 16-bit System Driver: system timers, millisecond counter,
// drive inquiry, x87 save state, and A20 gate control.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_timers_enabled = std.atomic.Value(u32).init(1);
var g_next_timer_id = std.atomic.Value(u32).init(1);
var g_a20_count = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn InquireSystem16(what: u16, drive: u16) callconv(win_cc) u32 {
    return switch (what) {
        0 => 55, // Timer resolution in ms
        1 => if (drive >= 2) 3 else 2, // DRIVE_FIXED for C:+, DRIVE_REMOVABLE for A:/B:
        2 => 1, // Single drive enabled
        else => 0,
    };
}

pub export fn CreateSystemTimer16(rate: u16, _: u32) callconv(win_cc) u16 {
    if (rate == 0) return 0;
    return @truncate(g_next_timer_id.fetchAdd(1, .monotonic));
}

pub export fn SYSTEM_KillSystemTimer(id: u16) callconv(win_cc) u16 {
    return if (id != 0) 0 else 1;
}

pub export fn EnableSystemTimers16() callconv(win_cc) u16 {
    g_timers_enabled.store(1, .monotonic);
    return 1;
}

pub export fn DisableSystemTimers16() callconv(win_cc) u16 {
    g_timers_enabled.store(0, .monotonic);
    return 1;
}

pub export fn GetSystemMSecCount16() callconv(win_cc) u32 {
    return core.nextTickMs();
}

pub export fn Get80x87SaveSize16() callconv(win_cc) u16 {
    return 94;
}

pub export fn Save80x87State16(buf: ?[*]u8) callconv(win_cc) u16 {
    if (buf) |p| @memset(p[0..94], 0);
    return 0;
}

pub export fn Restore80x87State16(_: ?[*]const u8) callconv(win_cc) u16 {
    return 0;
}

pub export fn A20_Proc16(enable: u16) callconv(win_cc) u16 {
    if (enable != 0) {
        _ = g_a20_count.fetchAdd(1, .monotonic);
    } else {
        const cur = g_a20_count.load(.monotonic);
        if (cur > 0) _ = g_a20_count.fetchSub(1, .monotonic);
    }
    return 1;
}

test "system_drv16 timer and system inquiry" {
    try std.testing.expectEqual(@as(u32, 55), InquireSystem16(0, 0));
    const tid = CreateSystemTimer16(50, 0);
    try std.testing.expect(tid != 0);
    try std.testing.expectEqual(@as(u16, 0), SYSTEM_KillSystemTimer(tid));
    try std.testing.expectEqual(@as(u16, 94), Get80x87SaveSize16());
    try std.testing.expect(GetSystemMSecCount16() >= 1000);
}
