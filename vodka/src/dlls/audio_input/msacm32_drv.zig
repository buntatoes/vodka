// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msacm32.drv (x86_64, i386, aarch64).
// From-scratch ACM Wave Mapper installable driver (DriverProc, widMessage, wodMessage).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DriverProc(dwDriverId: usize, hdrvr: usize, uMsg: u32, lParam1: isize, lParam2: isize) callconv(win_cc) isize {
    return core.genericAcmDriverProc(0, dwDriverId, hdrvr, uMsg, lParam1, lParam2);
}

pub export fn wodMessage(_: u32, uMsg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    if (uMsg == 3) return 1; // WODM_GETNUMDEVS
    return core.MMSYSERR_NOERROR;
}

pub export fn widMessage(_: u32, uMsg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    if (uMsg == 50) return 1; // WIDM_GETNUMDEVS
    return core.MMSYSERR_NOERROR;
}

test "Vodka PE msacm32.drv DriverProc and wodMessage" {
    try std.testing.expectEqual(@as(isize, 1), DriverProc(0, 0, core.DRV_LOAD, 0, 0));
    try std.testing.expectEqual(@as(u32, 1), wodMessage(0, 3, 0, 0, 0));
    try std.testing.expectEqual(@as(u32, 1), widMessage(0, 50, 0, 0, 0));
}
