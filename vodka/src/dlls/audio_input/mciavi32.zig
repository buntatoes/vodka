// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mciavi32.dll (x86_64, i386, aarch64).
// From-scratch MCI AVI Video installable driver.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DriverProc(dwDriverId: usize, _: usize, uMsg: u32, lParam1: isize, lParam2: isize) callconv(win_cc) isize {
    switch (uMsg) {
        core.DRV_LOAD, core.DRV_ENABLE, core.DRV_DISABLE, core.DRV_FREE, core.DRV_CLOSE => return 1,
        core.DRV_OPEN => return 0x4D410001,
        core.MCI_OPEN, core.MCI_CLOSE, core.MCI_PLAY, core.MCI_PAUSE, core.MCI_STOP, core.MCI_STATUS, core.MCI_GETDEVCAPS, core.MCI_SET, core.MCI_SEEK => {
            return @intCast(core.mciSendCommandImpl(@truncate(dwDriverId & 0xF), uMsg, @bitCast(lParam1), @bitCast(lParam2)));
        },
        else => return 0,
    }
}

test "Vodka PE mciavi32 DriverProc lifecycle" {
    try std.testing.expectEqual(@as(isize, 1), DriverProc(0, 0, core.DRV_LOAD, 0, 0));
    const id = DriverProc(0, 0, core.DRV_OPEN, 0, 0);
    try std.testing.expect(id != 0);
    try std.testing.expectEqual(@as(isize, 1), DriverProc(@intCast(id), 0, core.DRV_CLOSE, 0, 0));
}
