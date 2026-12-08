// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msgsm32.acm (x86_64, i386, aarch64).
// From-scratch GSM 06.10 ACM codec installable driver.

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
    return core.genericAcmDriverProc(3, dwDriverId, hdrvr, uMsg, lParam1, lParam2);
}

test "Vodka PE msgsm32.acm DriverProc and GSM 06.10 frame validation" {
    try std.testing.expectEqual(@as(isize, 0xAC04), DriverProc(0, 0, core.DRV_OPEN, 0, 0));
    var std_gsm: [33]u8 = @splat(0);
    std_gsm[0] = 0xD4; // GSM 06.10 magic 0xD nibble
    const hdr = core.gsm610InspectFrame(&std_gsm);
    try std.testing.expect(hdr.valid and !hdr.is_microsoft_dual);
    try std.testing.expectEqual(@as(usize, 160), hdr.pcm_samples);
}
