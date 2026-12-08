// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE joy.cpl (x86_64, i386, aarch64).
// From-scratch Game Controllers Control Panel Applet (CPlApplet).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const CPL_INIT: u32 = 1;
pub const CPL_GETCOUNT: u32 = 2;
pub const CPL_INQUIRE: u32 = 3;
pub const CPL_DBLCLK: u32 = 5;
pub const CPL_STOP: u32 = 6;
pub const CPL_EXIT: u32 = 7;
pub const CPL_NEWINQUIRE: u32 = 8;

pub const CplInfo = extern struct {
    idIcon: i32,
    idName: i32,
    idInfo: i32,
    lData: isize,
};

pub const NewCplInfoW = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwHelpContext: u32,
    lData: isize,
    hIcon: usize,
    szName: [32]u16,
    szInfo: [64]u16,
    szHelpFile: [128]u16,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CPlApplet(_: usize, uMsg: u32, _: isize, lParam2: isize) callconv(win_cc) isize {
    switch (uMsg) {
        CPL_INIT => return 1,
        CPL_GETCOUNT => return 1,
        CPL_INQUIRE => {
            if (lParam2 != 0) {
                const info: *CplInfo = @ptrFromInt(@as(usize, @bitCast(lParam2)));
                info.* = .{ .idIcon = 100, .idName = 101, .idInfo = 102, .lData = 0 };
            }
            return 0;
        },
        CPL_NEWINQUIRE => {
            if (lParam2 != 0) {
                const info: *NewCplInfoW = @ptrFromInt(@as(usize, @bitCast(lParam2)));
                info.* = std.mem.zeroes(NewCplInfoW);
                info.dwSize = @sizeOf(NewCplInfoW);
                _ = core.copyUtf16("Game Controllers", &info.szName);
                _ = core.copyUtf16("Configure Vodka DirectInput & XInput game controllers.", &info.szInfo);
            }
            return 0;
        },
        CPL_DBLCLK, CPL_STOP, CPL_EXIT => return 0,
        else => return 0,
    }
}

test "Vodka PE joy.cpl CPlApplet inquiry and lifecycle" {
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(0, CPL_INIT, 0, 0));
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(0, CPL_GETCOUNT, 0, 0));
    var info: NewCplInfoW = undefined;
    try std.testing.expectEqual(@as(isize, 0), CPlApplet(0, CPL_NEWINQUIRE, 0, @bitCast(@intFromPtr(&info))));
    try std.testing.expectEqual(@as(u32, @sizeOf(NewCplInfoW)), info.dwSize);
    try std.testing.expectEqual(@as(isize, 0), CPlApplet(0, CPL_EXIT, 0, 0));
}
