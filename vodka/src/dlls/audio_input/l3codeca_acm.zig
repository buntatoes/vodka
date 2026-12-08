// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE l3codeca.acm (x86_64, i386, aarch64).
// From-scratch MPEG-1/2 Layer III (MP3) ACM codec installable driver.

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
    return core.genericAcmDriverProc(4, dwDriverId, hdrvr, uMsg, lParam1, lParam2);
}

test "Vodka PE l3codeca.acm DriverProc and MP3 frame sync" {
    try std.testing.expectEqual(@as(isize, 0xAC05), DriverProc(0, 0, core.DRV_OPEN, 0, 0));
    const hdr = [_]u8{ 0xFF, 0xF3, 0x84, 0xC0 }; // MPEG2 L3 64kbps 24kHz mono
    const info = core.mp3ParseFrameHeader(&hdr);
    try std.testing.expect(info.valid);
    try std.testing.expectEqual(@as(u8, 2), info.mpeg_version);
    try std.testing.expectEqual(@as(u32, 64), info.bitrate_kbps);
    try std.testing.expectEqual(@as(u32, 24000), info.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 1), info.channels);
}
