// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dxdiagn.dll (x86_64, i386, aarch64).
// From-scratch DirectX Diagnostic COM provider (CLSID_DxDiagProvider).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = core.CLSID_DxDiagProvider,
        .iid = core.IID_IDxDiagProvider,
        .instance = &core.DxDiagFactory.instance,
    }};
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

test "dxdiagn DllGetClassObject exposes CLSID_DxDiagProvider" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(&core.CLSID_DxDiagProvider, &core.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));
    var prov: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, vtbl.CreateInstance(cf_raw.?, null, &core.IID_IDxDiagProvider, &prov));
    try std.testing.expect(prov != null);
}
