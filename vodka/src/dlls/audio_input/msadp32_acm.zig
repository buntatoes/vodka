// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msadp32.acm (x86_64, i386, aarch64).
// From-scratch Microsoft ADPCM ACM codec installable driver.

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
    return core.genericAcmDriverProc(2, dwDriverId, hdrvr, uMsg, lParam1, lParam2);
}

test "Vodka PE msadp32.acm DriverProc and MS-ADPCM block decoder" {
    try std.testing.expectEqual(@as(isize, 0xAC03), DriverProc(0, 0, core.DRV_OPEN, 0, 0));
    const blk = [_]u8{ 0, 0x10, 0x00, 0x64, 0x00, 0x32, 0x00, 0x10 };
    var out: [4]i16 = undefined;
    try std.testing.expectEqual(@as(usize, 4), core.msAdpcmDecodeBlockMono(&blk, &out));
    try std.testing.expectEqual(@as(i16, 50), out[0]);
    try std.testing.expectEqual(@as(i16, 100), out[1]);
}
