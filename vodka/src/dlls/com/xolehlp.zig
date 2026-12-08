// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE xolehlp.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch MS DTC Transaction Manager helper library backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const XACT_E_TMNOTAVAILABLE: i32 = @bitCast(@as(u32, 0x8004D01B));

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DtcGetTransactionManager(
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*const core.Guid,
    _: u32,
    _: u16,
    _: ?*anyopaque,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return XACT_E_TMNOTAVAILABLE;
}

pub export fn DtcGetTransactionManagerExA(
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*const core.Guid,
    _: u32,
    _: ?*anyopaque,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return XACT_E_TMNOTAVAILABLE;
}

pub export fn DtcGetTransactionManagerExW(
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*const core.Guid,
    _: u32,
    _: ?*anyopaque,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return XACT_E_TMNOTAVAILABLE;
}

pub export fn DtcGetTransactionManagerC(
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*const core.Guid,
    _: u32,
    _: u16,
    _: ?*anyopaque,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return XACT_E_TMNOTAVAILABLE;
}

pub export fn GetDtcLocaleResourceHandle() callconv(win_cc) usize {
    return 0;
}

test "Vodka PE xolehlp DTC lookup returns TMNOTAVAILABLE cleanly" {
    var tm: ?*anyopaque = null;
    try std.testing.expectEqual(XACT_E_TMNOTAVAILABLE, DtcGetTransactionManagerExW(null, null, &core.IID_IUnknown, 0, null, &tm));
    try std.testing.expect(tm == null);
}
