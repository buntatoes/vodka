// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE sfc_os.dll (x86_64, i386, aarch64).
// From-scratch Windows File Protection & System Restore API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub const STATEMGRSTATUS = extern struct {
    nStatus: u32 = 0,
    llSequenceNumber: i64 = 1,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn SfcIsFileProtected(_: ?*anyopaque, path: ?[*:0]const u16) callconv(win_cc) DllBool {
    return if (sc.sfcIsFileProtected(path)) sc.dllTrue() else sc.dllFalse();
}

pub export fn SfcIsKeyProtected(_: ?*anyopaque, _: ?[*:0]const u16, _: u32) callconv(win_cc) DllBool {
    return sc.dllFalse();
}

pub export fn SfcGetNextProtectedFile(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllFalse();
}

pub export fn SfcConnectToServer(_: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x53464301);
}

pub export fn SfcClose(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn SfpVerifyFile(_: ?[*:0]const u8, _: ?[*]u8, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn SRSetRestorePointA(_: ?*const anyopaque, out_status: ?*STATEMGRSTATUS) callconv(win_cc) DllBool {
    if (out_status) |st| st.* = .{ .nStatus = sc.ERROR_SUCCESS, .llSequenceNumber = 1 };
    return sc.dllTrue();
}

pub export fn SRSetRestorePointW(_: ?*const anyopaque, out_status: ?*STATEMGRSTATUS) callconv(win_cc) DllBool {
    if (out_status) |st| st.* = .{ .nStatus = sc.ERROR_SUCCESS, .llSequenceNumber = 1 };
    return sc.dllTrue();
}

test "sfc_os SfcIsFileProtected" {
    var k32: [64]u16 = undefined;
    _ = sc.copyAsciiToUtf16Z(&k32, "C:\\Windows\\System32\\kernel32.dll");
    try std.testing.expectEqual(sc.dllTrue(), SfcIsFileProtected(null, @ptrCast(&k32)));

    var user_file: [64]u16 = undefined;
    _ = sc.copyAsciiToUtf16Z(&user_file, "C:\\Users\\Vodka\\notes.txt");
    try std.testing.expectEqual(sc.dllFalse(), SfcIsFileProtected(null, @ptrCast(&user_file)));
}
