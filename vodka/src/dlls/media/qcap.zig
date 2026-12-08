// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE qcap.dll (x86_64, i386, aarch64).
// From-scratch DirectShow Capture Graph Builder (ICaptureGraphBuilder2) COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createCaptureGraph(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.dsCreateCaptureGraphBuilder2(ppv);
}

const CapFactory = mc.makeClassFactory(createCaptureGraph);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_CaptureGraphBuilder2,
        .iid = mc.IID_ICaptureGraphBuilder2,
        .instance = &CapFactory.instance,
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

test "Vodka PE qcap ICaptureGraphBuilder2 COM factory" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_CaptureGraphBuilder2, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var cap: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, vtbl.CreateInstance(cf_raw.?, null, &mc.IID_ICaptureGraphBuilder2, &cap));
    defer _ = mc.comRelease(cap.?);

    var graph: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.g_ds_capture_builder_vtbl.GetFiltergraph(cap.?, &graph));
    try std.testing.expect(graph != null);
}
