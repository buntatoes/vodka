// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE twain.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit TWAIN Data Source Manager (DSM_Entry16).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const TWRC_SUCCESS: u16 = 0;
pub const TWRC_FAILURE: u16 = 1;
pub const TWRC_ENDOFLIST: u16 = 7;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DSM_Entry16(_: ?*anyopaque, _: ?*anyopaque, _: u32, dat: u16, msg: u16, _: u32) callconv(win_cc) u16 {
    // DG_CONTROL / DAT_PARENT / MSG_OPENDSM (0x0301) or MSG_CLOSEDSM (0x0302)
    if (dat == 0x0004 and (msg == 0x0301 or msg == 0x0302)) return TWRC_SUCCESS;
    // DAT_IDENTITY / MSG_GETFIRST (0x0004) -> no scanner attached
    if (dat == 0x0003 and msg == 0x0004) return TWRC_ENDOFLIST;
    return TWRC_FAILURE;
}

test "twain_dll16 open/close DSM and empty device list" {
    try std.testing.expectEqual(TWRC_SUCCESS, DSM_Entry16(null, null, 1, 0x0004, 0x0301, 0));
    try std.testing.expectEqual(TWRC_ENDOFLIST, DSM_Entry16(null, null, 1, 0x0003, 0x0004, 0));
}
