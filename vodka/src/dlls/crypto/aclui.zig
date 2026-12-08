// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE aclui.dll (x86_64, i386, aarch64).
// From-scratch Access Control List UI (CreateSecurityPage, EditSecurity, IID_ISecurityInformation).

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export const IID_ISecurityInformation: cc.Guid = .{
    .data1 = 0x965FC360,
    .data2 = 0x16FF,
    .data3 = 0x11D0,
    .data4 = .{ 0x91, 0xCB, 0x00, 0xAA, 0x00, 0xBB, 0xB7, 0x23 },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CreateSecurityPage(psi: ?*anyopaque) callconv(win_cc) usize {
    return if (psi != null) 0xAC10_0001 else 0;
}

pub export fn EditSecurity(_: usize, psi: ?*anyopaque) callconv(win_cc) i32 {
    return if (psi != null) 1 else 0;
}
