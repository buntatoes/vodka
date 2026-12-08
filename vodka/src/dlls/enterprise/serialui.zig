// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE serialui.dll (x86_64, i386, aarch64).
// From-scratch Serial Port Properties & Default CommConfig provider.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub const DCB = extern struct {
    DCBlength: u32 = @sizeOf(DCB),
    BaudRate: u32 = 9600,
    flags: u32 = 1, // fBinary
    wReserved: u16 = 0,
    XonLim: u16 = 2048,
    XoffLim: u16 = 512,
    ByteSize: u8 = 8,
    Parity: u8 = 0,
    StopBits: u8 = 0,
    XonChar: u8 = 0x11,
    XoffChar: u8 = 0x13,
    ErrorChar: u8 = 0,
    EofChar: u8 = 0,
    EvtChar: u8 = 0,
    wReserved1: u16 = 0,
};

pub const COMMCONFIG = extern struct {
    dwSize: u32 = @sizeOf(COMMCONFIG),
    wVersion: u16 = 1,
    wReserved: u16 = 0,
    dcb: DCB = .{},
    dwProviderSubType: u32 = 1, // PST_RS232
    dwProviderOffset: u32 = 0,
    dwProviderSize: u32 = 0,
    wcProviderData: [1]u16 = .{0},
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn EnumPropPages(_: ?*anyopaque, _: ?*anyopaque, _: isize) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn drvCommConfigDialogA(_: ?[*:0]const u8, _: usize, cc: ?*COMMCONFIG) callconv(win_cc) u32 {
    if (cc == null) return ec.ERROR_INVALID_PARAMETER;
    return ec.ERROR_SUCCESS;
}

pub export fn drvCommConfigDialogW(_: ?[*:0]const u16, _: usize, cc: ?*COMMCONFIG) callconv(win_cc) u32 {
    if (cc == null) return ec.ERROR_INVALID_PARAMETER;
    return ec.ERROR_SUCCESS;
}

pub export fn drvGetDefaultCommConfigA(_: ?[*:0]const u8, cc: ?*COMMCONFIG, psize: ?*u32) callconv(win_cc) u32 {
    const sz = psize orelse return ec.ERROR_INVALID_PARAMETER;
    if (cc == null or sz.* < @sizeOf(COMMCONFIG)) {
        sz.* = @sizeOf(COMMCONFIG);
        return ec.ERROR_INSUFFICIENT_BUFFER;
    }
    cc.?.* = .{};
    sz.* = @sizeOf(COMMCONFIG);
    return ec.ERROR_SUCCESS;
}

pub export fn drvGetDefaultCommConfigW(_: ?[*:0]const u16, cc: ?*COMMCONFIG, psize: ?*u32) callconv(win_cc) u32 {
    return drvGetDefaultCommConfigA(null, cc, psize);
}

pub export fn drvSetDefaultCommConfigA(_: ?[*:0]const u8, cc: ?*const COMMCONFIG, size: u32) callconv(win_cc) u32 {
    if (cc == null or size < @sizeOf(COMMCONFIG)) return ec.ERROR_INVALID_PARAMETER;
    return ec.ERROR_SUCCESS;
}

pub export fn drvSetDefaultCommConfigW(_: ?[*:0]const u16, cc: ?*const COMMCONFIG, size: u32) callconv(win_cc) u32 {
    if (cc == null or size < @sizeOf(COMMCONFIG)) return ec.ERROR_INVALID_PARAMETER;
    return ec.ERROR_SUCCESS;
}

test "serialui default COMMCONFIG" {
    var cc: COMMCONFIG = undefined;
    var sz: u32 = @sizeOf(COMMCONFIG);
    try std.testing.expectEqual(ec.ERROR_SUCCESS, drvGetDefaultCommConfigA("COM1", &cc, &sz));
    try std.testing.expectEqual(@as(u32, 9600), cc.dcb.BaudRate);
    try std.testing.expectEqual(@as(u8, 8), cc.dcb.ByteSize);
}
