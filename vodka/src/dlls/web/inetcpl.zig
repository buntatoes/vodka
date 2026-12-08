// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE inetcpl.cpl (x86_64, i386, aarch64).
// From-scratch Internet Properties Control Panel Applet.

const std = @import("std");
const builtin = @import("builtin");
const wc = @import("web_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = wc.win_cc;
const DllBool = wc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn CPlApplet(hwndCPl: usize, uMsg: u32, lParam1: isize, lParam2: isize) callconv(win_cc) isize {
    return wc.handleInetCplApplet(hwndCPl, uMsg, lParam1, lParam2);
}

pub export fn DllInstall(_: DllBool, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn LaunchConnectionDialog(_: usize) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn LaunchInternetControlPanel(_: usize) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn LaunchPrivacyDialog(_: usize) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn LaunchSiteCertDialog(_: usize) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn ClearMyTracksByProcessW(_: usize, _: usize, _: ?[*:0]const u16, _: i32) callconv(win_cc) void {}

pub export fn ResetIEtoDefaults(_: usize) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

test "inetcpl CPlApplet lifecycle" {
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(0, wc.CPL_INIT, 0, 0));
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(0, wc.CPL_GETCOUNT, 0, 0));
    var info: wc.CPLINFO = .{};
    try std.testing.expectEqual(@as(isize, 0), CPlApplet(0, wc.CPL_INQUIRE, 0, @bitCast(@intFromPtr(&info))));
    try std.testing.expectEqual(@as(i32, 1), info.idIcon);
    try std.testing.expectEqual(wc.dllTrue(), LaunchInternetControlPanel(0));
}
