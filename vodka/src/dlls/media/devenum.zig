// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE devenum.dll (x86_64, i386, aarch64).
// From-scratch DirectShow System Device Enumerator (ICreateDevEnum / IEnumMoniker) COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createDevEnum(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.dsCreateDevEnum(ppv);
}

const DevEnumFactory = mc.makeClassFactory(createDevEnum);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_SystemDeviceEnum,
        .iid = mc.IID_ICreateDevEnum,
        .instance = &DevEnumFactory.instance,
    }};
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return mc.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return mc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return mc.S_OK;
}

test "Vodka PE devenum ICreateDevEnum and IEnumMoniker enumeration" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_SystemDeviceEnum, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var de: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, vtbl.CreateInstance(cf_raw.?, null, &mc.IID_ICreateDevEnum, &de));
    defer _ = mc.comRelease(de.?);

    var em: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.g_ds_dev_enum_vtbl.CreateClassEnumerator(de.?, &mc.CLSID_FilterGraph, &em, 0));
    defer _ = mc.comRelease(em.?);

    var items: [2]?*anyopaque = .{ null, null };
    var fetched: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, mc.g_ds_enum_moniker_vtbl.Next(em.?, 2, &items, &fetched));
    try std.testing.expectEqual(@as(u32, 2), fetched);
    for (items) |it| {
        if (it) |p| _ = mc.comRelease(p);
    }
}
