// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE appwiz.cpl (x86_64, i386, aarch64).
// From-scratch Add/Remove Programs Control Panel Applet.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn CPlApplet(_: usize, u_msg: u32, _: isize, lparam2: isize) callconv(win_cc) isize {
    return ec.handleCplApplet(u_msg, lparam2, 100, 101, 102);
}

test "appwiz.cpl CPlApplet lifecycle" {
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(0, ec.CPL_INIT, 0, 0));
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(0, ec.CPL_GETCOUNT, 0, 0));
    var info = ec.CPLINFO{};
    try std.testing.expectEqual(@as(isize, 0), CPlApplet(0, ec.CPL_INQUIRE, 0, @bitCast(@intFromPtr(&info))));
    try std.testing.expectEqual(@as(i32, 100), info.idIcon);
}
