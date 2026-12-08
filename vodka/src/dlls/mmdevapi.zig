// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mmdevapi.dll (x86_64, i386, aarch64).
// From-scratch WASAPI / Multimedia Device Enumerator COM server exposing
// IMMDeviceEnumerator, IMMDeviceCollection, IMMDevice ("Vodka PipeWire Audio Output"),
// IAudioClient, IAudioRenderClient, IAudioCaptureClient, ISimpleAudioVolume,
// and ActivateAudioInterfaceAsync.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input/audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

fn mmFactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createMMDeviceEnumerator() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_mm_factory_vtbl = core.makeClassFactory(mmFactoryCreateInstance);

pub const IActivateAudioInterfaceAsyncOperationVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetActivateResult: *const fn (*anyopaque, *i32, *?*anyopaque) callconv(win_cc) i32,
};

fn asyncGetActivateResult(self: *anyopaque, pHr: *i32, ppUnk: *?*anyopaque) callconv(win_cc) i32 {
    pHr.* = core.S_OK;
    ppUnk.* = core.headerFromPtr(self).extra_ptr;
    if (ppUnk.*) |u| _ = core.comAddRef(u);
    return core.S_OK;
}

const g_async_op_vtbl = IActivateAudioInterfaceAsyncOperationVtbl{
    .QueryInterface = core.comQueryInterface,
    .AddRef = core.comAddRef,
    .Release = core.comRelease,
    .GetActivateResult = asyncGetActivateResult,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE; // 1
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_mm_factory_vtbl) orelse {
        out.* = null;
        return core.E_OUTOFMEMORY;
    };
    out.* = fac;
    return core.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn ActivateAudioInterfaceAsync(
    _: ?[*:0]const u16,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    out_op: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = out_op orelse return core.E_INVALIDARG;
    const op = core.allocComObject(.async_op, &g_async_op_vtbl) orelse {
        out.* = null;
        return core.E_OUTOFMEMORY;
    };
    const dev = core.allocComObject(.mm_device, &core.g_mm_device_vtbl);
    if (dev) |d| {
        var client: ?*anyopaque = null;
        _ = core.g_mm_device_vtbl.Activate(d, &core.IID_IAudioClient, 0, null, &client);
        op.extra_ptr = client;
        _ = core.comRelease(d);
    }
    out.* = op;
    return core.S_OK;
}

test "Vodka PE mmdevapi exports" {
    try std.testing.expectEqual(@as(i32, 1), DllCanUnloadNow());
}

test "Vodka PE mmdevapi COM enumerator, WASAPI client, volume, and async activate" {
    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(&core.CLSID_MMDeviceEnumerator, null, &fac_ptr));
    defer _ = core.comRelease(fac_ptr.?);
    const fvtbl: *const core.IClassFactoryVtbl = @ptrCast(@alignCast(core.headerFromPtr(fac_ptr.?).lpVtbl));

    var enum_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, fvtbl.CreateInstance(fac_ptr.?, null, null, &enum_ptr));
    defer _ = core.comRelease(enum_ptr.?);
    const evtbl: *const core.IMMDeviceEnumeratorVtbl = @ptrCast(@alignCast(core.headerFromPtr(enum_ptr.?).lpVtbl));

    var col_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, evtbl.EnumAudioEndpoints(enum_ptr.?, 0, 1, &col_ptr));
    defer _ = core.comRelease(col_ptr.?);
    const col_vtbl: *const core.IMMDeviceCollectionVtbl = @ptrCast(@alignCast(core.headerFromPtr(col_ptr.?).lpVtbl));
    var count: u32 = 0;
    try std.testing.expectEqual(core.S_OK, col_vtbl.GetCount(col_ptr.?, &count));
    try std.testing.expectEqual(@as(u32, 1), count);

    var dev_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, col_vtbl.Item(col_ptr.?, 0, &dev_ptr));
    defer _ = core.comRelease(dev_ptr.?);
    const dvtbl: *const core.IMMDeviceVtbl = @ptrCast(@alignCast(core.headerFromPtr(dev_ptr.?).lpVtbl));

    var client_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, dvtbl.Activate(dev_ptr.?, &core.IID_IAudioClient, 0, null, &client_ptr));
    defer _ = core.comRelease(client_ptr.?);
    const cvtbl: *const core.IAudioClientVtbl = @ptrCast(@alignCast(core.headerFromPtr(client_ptr.?).lpVtbl));
    try std.testing.expectEqual(core.S_OK, cvtbl.Initialize(client_ptr.?, 0, 0, 100_000, 0, null, null));

    var vol_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, cvtbl.GetService(client_ptr.?, &core.IID_ISimpleAudioVolume, &vol_ptr));
    defer _ = core.comRelease(vol_ptr.?);
    const vvtbl: *const core.ISimpleAudioVolumeVtbl = @ptrCast(@alignCast(core.headerFromPtr(vol_ptr.?).lpVtbl));
    try std.testing.expectEqual(core.S_OK, vvtbl.SetMasterVolume(vol_ptr.?, 0.75, null));
    var level: f32 = 0;
    try std.testing.expectEqual(core.S_OK, vvtbl.GetMasterVolume(vol_ptr.?, &level));
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), level, 0.001);

    var async_op: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, ActivateAudioInterfaceAsync(null, null, null, null, &async_op));
    try std.testing.expect(async_op != null);
    defer _ = core.comRelease(async_op.?);
}
