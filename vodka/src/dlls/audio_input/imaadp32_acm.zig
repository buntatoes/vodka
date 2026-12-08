// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE imaadp32.acm (x86_64, i386, aarch64).
// From-scratch IMA-ADPCM 4-bit ACM codec installable driver.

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
    return core.genericAcmDriverProc(1, dwDriverId, hdrvr, uMsg, lParam1, lParam2);
}

test "Vodka PE imaadp32.acm DriverProc and IMA-ADPCM encode/decode" {
    try std.testing.expectEqual(@as(isize, 0xAC02), DriverProc(0, 0, core.DRV_OPEN, 0, 0));
    const pcm = [_]i16{ 0, 500, 1000, 1500, 2000 };
    var blk: [6]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 6), core.imaEncodeBlockMono(&pcm, &blk));
    var out: [5]i16 = undefined;
    try std.testing.expectEqual(@as(usize, 5), core.imaDecodeBlockMono(&blk, &out));
    try std.testing.expectEqual(@as(i16, 0), out[0]);
}
