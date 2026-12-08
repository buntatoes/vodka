// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winnls.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Far East IME Enable/Status Library (WinNLS16).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_ime_enabled = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn WINNLSEnableIME16(_: u16, enable: u16) callconv(win_cc) u16 {
    const prev = g_ime_enabled.swap(if (enable != 0) 1 else 0, .acq_rel);
    return @truncate(prev);
}

pub export fn WINNLSGetEnableStatus16(_: u16) callconv(win_cc) u16 {
    return @truncate(g_ime_enabled.load(.monotonic));
}

test "winnls_dll16 IME toggle state" {
    try std.testing.expectEqual(@as(u16, 1), WINNLSEnableIME16(0, 0));
    try std.testing.expectEqual(@as(u16, 0), WINNLSGetEnableStatus16(0));
    try std.testing.expectEqual(@as(u16, 0), WINNLSEnableIME16(0, 1));
    try std.testing.expectEqual(@as(u16, 1), WINNLSGetEnableStatus16(0));
}
