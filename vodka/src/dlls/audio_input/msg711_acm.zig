// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msg711.acm (x86_64, i386, aarch64).
// From-scratch ITU-T G.711 A-law and mu-law ACM codec installable driver.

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

test "Vodka PE msg711.acm DriverProc and G.711 A-law/mu-law codec" {
    try std.testing.expectEqual(@as(isize, 0xAC01), DriverProc(0, 0, core.DRV_OPEN, 0, 0));
    const u = core.pcm16ToMulaw(4096);
    const a = core.pcm16ToAlaw(-4096);
    try std.testing.expect(@abs(@as(i32, core.mulawToPcm16(u)) - 4096) < 200);
    try std.testing.expect(@abs(@as(i32, core.alawToPcm16(a)) + 4096) < 200);
}
