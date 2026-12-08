// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE slc.dll (x86_64, i386, aarch64).
// From-scratch Software Licensing Client API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn SLOpen(ph_slc: ?*?*anyopaque) callconv(win_cc) i32 {
    return sc.slOpen(ph_slc);
}

pub export fn SLClose(h_slc: ?*anyopaque) callconv(win_cc) i32 {
    return sc.slClose(h_slc);
}

pub export fn SLGetLicensingStatusInformation(
    h_slc: ?*anyopaque,
    _: ?*const sc.Guid,
    _: ?*const sc.Guid,
    _: ?[*:0]const u16,
    out_count: ?*u32,
    out_status: ?*?*sc.SL_LICENSING_STATUS,
) callconv(win_cc) i32 {
    return sc.slGetLicensingStatus(h_slc, out_count, out_status);
}

pub export fn SLGetWindowsInformation(
    name: ?[*:0]const u16,
    out_type: ?*u32,
    out_cb: ?*u32,
    out_val: ?*?[*]u8,
) callconv(win_cc) i32 {
    return sc.slGetWindowsInformation(name, out_type, out_cb, out_val);
}

pub export fn SLGetWindowsInformationDWORD(name: ?[*:0]const u16, out_val: ?*u32) callconv(win_cc) i32 {
    return sc.slGetWindowsInformationDWORD(name, out_val);
}

pub export fn SLGetPolicyInformation(
    _: ?*anyopaque,
    name: ?[*:0]const u16,
    out_type: ?*u32,
    out_cb: ?*u32,
    out_val: ?*?[*]u8,
) callconv(win_cc) i32 {
    return sc.slGetWindowsInformation(name, out_type, out_cb, out_val);
}

pub export fn SLGetPolicyInformationDWORD(_: ?*anyopaque, name: ?[*:0]const u16, out_val: ?*u32) callconv(win_cc) i32 {
    return sc.slGetWindowsInformationDWORD(name, out_val);
}

pub export fn SLConsumeWindowsRight(_: u32) callconv(win_cc) i32 {
    return sc.S_OK;
}

test "slc SLGetWindowsInformationDWORD and SLGetLicensingStatusInformation" {
    var h: ?*anyopaque = null;
    try std.testing.expectEqual(sc.S_OK, SLOpen(&h));
    var count: u32 = 0;
    var status: ?*sc.SL_LICENSING_STATUS = null;
    try std.testing.expectEqual(sc.S_OK, SLGetLicensingStatusInformation(h, null, null, null, &count, &status));
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(@as(u32, 1), status.?.eStatus);

    var name_w: [32]u16 = undefined;
    _ = sc.copyAsciiToUtf16Z(&name_w, "Kernel-ProductInfo");
    var val: u32 = 0;
    try std.testing.expectEqual(sc.S_OK, SLGetWindowsInformationDWORD(@ptrCast(&name_w), &val));
    try std.testing.expectEqual(@as(u32, 48), val);

    var dtype: u32 = 0;
    var cb: u32 = 0;
    var ptr: ?[*]u8 = null;
    try std.testing.expectEqual(sc.S_OK, SLGetWindowsInformation(@ptrCast(&name_w), &dtype, &cb, &ptr));
    try std.testing.expectEqual(@as(u32, 4), cb);
    try std.testing.expectEqual(sc.S_OK, SLClose(h));
}
