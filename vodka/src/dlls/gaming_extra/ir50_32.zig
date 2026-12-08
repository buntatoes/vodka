// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ir50_32.dll (x86_64, i386, aarch64).
// From-scratch Indeo 5 (IV50) Video for Windows installable codec driver.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DriverProc(_: usize, _: usize, msg: u32, lparam1: isize, lparam2: isize) callconv(win_cc) isize {
    return core.vfwDriverProcImpl(core.fourcc('I', 'V', '5', '0'), "IV50", "Vodka Indeo 5 Video Codec", msg, lparam1, lparam2);
}

test "ir50_32 DriverProc handles DRV_LOAD and ICM_GETINFO" {
    try std.testing.expectEqual(@as(isize, 1), DriverProc(0, 0, core.DRV_LOAD, 0, 0));
    var info: core.ICInfo = .{};
    const sz = DriverProc(0, 0, core.ICM_GETINFO, @bitCast(@intFromPtr(&info)), @sizeOf(core.ICInfo));
    try std.testing.expectEqual(@as(isize, @sizeOf(core.ICInfo)), sz);
    try std.testing.expectEqual(core.fourcc('I', 'V', '5', '0'), info.fccHandler);
}
