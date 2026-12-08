// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE twaindsm.dll (x86_64, i386, aarch64).
// From-scratch TWAIN 2.x Data Source Manager (DSM_Entry).

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DSM_Entry(
    p_origin: ?*anyopaque,
    p_dest: ?*anyopaque,
    dg: u32,
    dat: u16,
    msg: u16,
    p_data: ?*anyopaque,
) callconv(win_cc) u16 {
    return ec.twainDsmEntry(p_origin, p_dest, dg, dat, msg, p_data);
}

test "twaindsm DSM_Entry open/enumerate/status/close" {
    try std.testing.expectEqual(ec.TWRC_SUCCESS, DSM_Entry(null, null, ec.DG_CONTROL, ec.DAT_PARENT, ec.MSG_OPENDSM, null));
    try std.testing.expectEqual(ec.TWRC_ENDOFLIST, DSM_Entry(null, null, ec.DG_CONTROL, ec.DAT_IDENTITY, ec.MSG_GETFIRST, null));
    try std.testing.expectEqual(ec.TWRC_FAILURE, DSM_Entry(null, null, ec.DG_CONTROL, ec.DAT_IDENTITY, ec.MSG_GETDEFAULT, null));
    var status = ec.TW_STATUS{ .ConditionCode = 0, .Reserved = 0 };
    try std.testing.expectEqual(ec.TWRC_SUCCESS, DSM_Entry(null, null, ec.DG_CONTROL, ec.DAT_STATUS, ec.MSG_GET, &status));
    try std.testing.expectEqual(ec.TWCC_NODS, status.ConditionCode);
    try std.testing.expectEqual(ec.TWRC_SUCCESS, DSM_Entry(null, null, ec.DG_CONTROL, ec.DAT_PARENT, ec.MSG_CLOSEDSM, null));
}
