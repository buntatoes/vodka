// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE midimap.dll (x86_64, i386, aarch64).
// From-scratch Windows MIDI Mapper installable driver (DriverProc, modMessage).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DriverProc(_: usize, _: usize, uMsg: u32, _: isize, _: isize) callconv(win_cc) isize {
    return switch (uMsg) {
        core.DRV_LOAD, core.DRV_ENABLE, core.DRV_DISABLE, core.DRV_FREE, core.DRV_CLOSE => 1,
        core.DRV_OPEN => 0x4D4D0001,
        else => 0,
    };
}

pub export fn modMessage(_: u32, uMsg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    if (uMsg == 1) return 1; // MODM_GETNUMDEVS
    return core.MMSYSERR_NOERROR;
}

test "Vodka PE midimap DriverProc and modMessage" {
    try std.testing.expectEqual(@as(isize, 1), DriverProc(0, 0, core.DRV_LOAD, 0, 0));
    try std.testing.expectEqual(@as(u32, 1), modMessage(0, 1, 0, 0, 0));
}
