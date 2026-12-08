// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE amstream.dll (x86_64, i386, aarch64).
// From-scratch DirectShow Multimedia Streaming (IAMMultiMediaStream) COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createMultiMediaStream(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.dsCreateMultiMediaStream(ppv);
}

const AmStreamFactory = mc.makeClassFactory(createMultiMediaStream);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_AMMultiMediaStream,
        .iid = mc.IID_IAMMultiMediaStream,
        .instance = &AmStreamFactory.instance,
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

test "Vodka PE amstream IAMMultiMediaStream lifecycle" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_AMMultiMediaStream, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var mm: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IAMMultiMediaStream, &mm));
    defer _ = mc.comRelease(mm.?);

    try std.testing.expectEqual(mc.S_OK, mc.g_ds_amm_stream_vtbl.Initialize(mm.?, 0, 0, null));
    try std.testing.expectEqual(mc.S_OK, mc.g_ds_amm_stream_vtbl.Seek(mm.?, 12_500_000));
    var t: i64 = 0;
    try std.testing.expectEqual(mc.S_OK, mc.g_ds_amm_stream_vtbl.GetTime(mm.?, &t));
    try std.testing.expectEqual(@as(i64, 12_500_000), t);
}
