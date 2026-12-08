// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE newdev.dll (Plug and Play Device Driver Installation).
// From-scratch UpdateDriverForPlugAndPlayDevices, DiInstallDriver, and wizard entry points.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn UpdateDriverForPlugAndPlayDevicesA(_: usize, hw_id: ?[*:0]const u8, inf_path: ?[*:0]const u8, _: u32, pb_reboot: ?*i32) callconv(win_cc) i32 {
    if (hw_id == null or inf_path == null) return 0;
    if (pb_reboot) |r| r.* = 0;
    return 1;
}

pub export fn UpdateDriverForPlugAndPlayDevicesW(_: usize, hw_id: ?[*:0]const u16, inf_path: ?[*:0]const u16, _: u32, pb_reboot: ?*i32) callconv(win_cc) i32 {
    if (hw_id == null or inf_path == null) return 0;
    if (pb_reboot) |r| r.* = 0;
    return 1;
}

pub export fn DiInstallDriverA(_: usize, inf_path: ?[*:0]const u8, _: u32, pb_reboot: ?*i32) callconv(win_cc) i32 {
    if (inf_path == null) return 0;
    if (pb_reboot) |r| r.* = 0;
    return 1;
}

pub export fn DiInstallDriverW(_: usize, inf_path: ?[*:0]const u16, _: u32, pb_reboot: ?*i32) callconv(win_cc) i32 {
    if (inf_path == null) return 0;
    if (pb_reboot) |r| r.* = 0;
    return 1;
}

pub export fn InstallNewDevice(_: usize, _: ?*const abi.Guid, p_reboot: ?*u32) callconv(win_cc) i32 {
    if (p_reboot) |r| r.* = 0;
    return 1;
}

pub export fn InstallSelectedDriver(_: usize, _: usize, _: ?[*:0]const u16, _: i32, p_reboot: ?*u32) callconv(win_cc) i32 {
    if (p_reboot) |r| r.* = 0;
    return 1;
}

test "Vodka PE newdev UpdateDriverForPlugAndPlayDevices" {
    var reboot: i32 = 1;
    try std.testing.expectEqual(@as(i32, 1), UpdateDriverForPlugAndPlayDevicesA(0, "PCI\\VEN_10DE", "vodka.inf", 0, &reboot));
    try std.testing.expectEqual(@as(i32, 0), reboot);
}
