// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wbemprox.dll (x86_64, i386, aarch64).
// From-scratch WMI COM server (CLSID_WbemLocator -> IWbemServices -> WQL Win32_* tables).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const cc.Guid, riid: ?*const cc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = cc.CLSID_WbemLocator,
        .iid = cc.IID_IWbemLocator,
        .instance = &cc.g_wmi_factory,
    }};
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return cc.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

test "wbemprox DllGetClassObject returns CLSID_WbemLocator class factory" {
    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(cc.S_OK, DllGetClassObject(&cc.CLSID_WbemLocator, &@import("vodka_dll_common").pe_abi.IID_IClassFactory, &fac_ptr));
    try std.testing.expect(fac_ptr != null);

    const fac: *com_base.ComObject = @ptrCast(@alignCast(fac_ptr.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));
    var loc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(cc.S_OK, vtbl.CreateInstance(fac, null, &cc.IID_IWbemLocator, &loc_ptr));
    try std.testing.expect(loc_ptr != null);
}
