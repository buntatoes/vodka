// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mfmediaengine.dll (x86_64, i386, aarch64).
// From-scratch Media Foundation IMFMediaEngine & IMFMediaEngineClassFactory COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createEngineFactory(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.mfCreateMediaEngineClassFactory(ppv);
}

const EngineFactoryServer = mc.makeClassFactory(createEngineFactory);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn MFCreateMediaEngineClassFactory(pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateMediaEngineClassFactory(pp_factory);
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_MFMediaEngineClassFactory,
        .iid = mc.IID_IMFMediaEngineClassFactory,
        .instance = &EngineFactoryServer.instance,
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

test "Vodka PE mfmediaengine class factory and playback state machine" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_MFMediaEngineClassFactory, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IMFMediaEngineClassFactory, &fac));
    defer _ = mc.comRelease(fac.?);

    var eng: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_media_engine_factory_vtbl.CreateInstance(fac.?, 0, null, &eng));
    defer _ = mc.comRelease(eng.?);

    try std.testing.expectEqual(@as(i32, 1), mc.g_mf_media_engine_vtbl.IsPaused(eng.?));
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_media_engine_vtbl.Play(eng.?));
    try std.testing.expectEqual(@as(i32, 0), mc.g_mf_media_engine_vtbl.IsPaused(eng.?));
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_media_engine_vtbl.SetVolume(eng.?, 0.75));
    try std.testing.expectApproxEqAbs(@as(f64, 0.75), mc.g_mf_media_engine_vtbl.GetVolume(eng.?), 0.001);
}
