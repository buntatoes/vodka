// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winnls32.dll (x86_64, i386, aarch64).
// From-scratch legacy WinNLS32 IME state control API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WINNLS32EnableIME(_: usize, enable: i32) callconv(win_cc) i32 {
    return sc.winnlsEnableIme(enable);
}

pub export fn WINNLS32GetEnableStatus(_: usize) callconv(win_cc) i32 {
    return sc.winnlsGetEnableStatus();
}

pub export fn WINNLS32GetIMEHotKey(_: usize) callconv(win_cc) u32 {
    return 0;
}

pub export fn IMP32GetIME(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn IMP32QueryIME(_: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn IMP32SetIME(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

test "winnls32 IME enable status toggle" {
    _ = WINNLS32EnableIME(0, 0);
    try std.testing.expectEqual(@as(i32, 0), WINNLS32GetEnableStatus(0));
    try std.testing.expectEqual(@as(i32, 0), WINNLS32EnableIME(0, 1));
    try std.testing.expectEqual(@as(i32, 1), WINNLS32GetEnableStatus(0));
}
