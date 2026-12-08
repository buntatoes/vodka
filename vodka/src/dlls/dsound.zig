// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dsound.dll (x86_64, i386, aarch64).
// From-scratch DirectSound8 & DirectSoundCapture8 with full circular buffer
// Lock/Unlock, Play/Stop, Volume/Pan/Frequency, enumeration, and COM class factory.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input/audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const DsEnumCbA = *const fn (?*const core.Guid, [*:0]const u8, [*:0]const u8, ?*anyopaque) callconv(win_cc) i32;
pub const DsEnumCbW = *const fn (?*const core.Guid, [*:0]const u16, [*:0]const u16, ?*anyopaque) callconv(win_cc) i32;

const g_ds_dev_guid = core.Guid{
    .data1 = 0x564F444B,
    .data2 = 0x4144,
    .data3 = 0x5338,
    .data4 = .{ 0x50, 0x49, 0x50, 0x45, 0x57, 0x49, 0x52, 0x45 },
};

const g_ds_desc_w = std.unicode.utf8ToUtf16LeStringLiteral("Vodka PipeWire Primary Sound Driver");
const g_ds_mod_w = std.unicode.utf8ToUtf16LeStringLiteral("dsound.dll");
const g_dsc_desc_w = std.unicode.utf8ToUtf16LeStringLiteral("Vodka PipeWire Primary Capture Driver");

fn dsFactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDirectSound8() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_ds_factory_vtbl = core.makeClassFactory(dsFactoryCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_ds_factory_vtbl) orelse {
        out.* = null;
        return core.E_OUTOFMEMORY;
    };
    out.* = fac;
    return core.S_OK;
}

pub export fn DirectSoundCreate(_: ?*const anyopaque, pp_ds: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = pp_ds orelse return core.DSERR_INVALIDPARAM;
    const ds = core.createDirectSound8() orelse return core.E_OUTOFMEMORY;
    out.* = ds;
    return core.DS_OK;
}

pub export fn DirectSoundCreate8(guid: ?*const anyopaque, pp_ds: ?*?*anyopaque, unk: ?*anyopaque) callconv(win_cc) i32 {
    return DirectSoundCreate(guid, pp_ds, unk);
}

pub export fn DirectSoundEnumerateA(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win_cc) i32 {
    if (lpDSEnumCallback) |raw| {
        const cb: DsEnumCbA = @ptrCast(@alignCast(raw));
        if (cb(null, "Primary Sound Driver", "", lpContext) != 0) {
            _ = cb(&g_ds_dev_guid, "Vodka PipeWire Primary Sound Driver", "dsound.dll", lpContext);
        }
    }
    return core.DS_OK;
}

pub export fn DirectSoundEnumerateW(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win_cc) i32 {
    if (lpDSEnumCallback) |raw| {
        const cb: DsEnumCbW = @ptrCast(@alignCast(raw));
        if (cb(null, g_ds_desc_w, g_ds_mod_w, lpContext) != 0) {
            _ = cb(&g_ds_dev_guid, g_ds_desc_w, g_ds_mod_w, lpContext);
        }
    }
    return core.DS_OK;
}

pub export fn DirectSoundCaptureCreate(_: ?*const anyopaque, pp_dsc: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = pp_dsc orelse return core.DSERR_INVALIDPARAM;
    const dsc = core.createDirectSoundCapture8() orelse return core.E_OUTOFMEMORY;
    out.* = dsc;
    return core.DS_OK;
}

pub export fn DirectSoundCaptureCreate8(guid: ?*const anyopaque, pp_dsc: ?*?*anyopaque, unk: ?*anyopaque) callconv(win_cc) i32 {
    return DirectSoundCaptureCreate(guid, pp_dsc, unk);
}

pub export fn DirectSoundCaptureEnumerateA(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win_cc) i32 {
    if (lpDSEnumCallback) |raw| {
        const cb: DsEnumCbA = @ptrCast(@alignCast(raw));
        _ = cb(null, "Vodka PipeWire Primary Capture Driver", "dsound.dll", lpContext);
    }
    return core.DS_OK;
}

pub export fn DirectSoundCaptureEnumerateW(lpDSEnumCallback: ?*const anyopaque, lpContext: ?*anyopaque) callconv(win_cc) i32 {
    if (lpDSEnumCallback) |raw| {
        const cb: DsEnumCbW = @ptrCast(@alignCast(raw));
        _ = cb(null, g_dsc_desc_w, g_ds_mod_w, lpContext);
    }
    return core.DS_OK;
}

pub export fn GetDeviceID(pGuidSrc: ?*const core.Guid, pGuidDest: ?*core.Guid) callconv(win_cc) i32 {
    const dst = pGuidDest orelse return core.DSERR_INVALIDPARAM;
    if (pGuidSrc) |src| {
        dst.* = src.*;
    } else {
        dst.* = g_ds_dev_guid;
    }
    return core.DS_OK;
}

pub export fn DirectSoundFullDuplexCreate(
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    pcDSCBufferDesc: ?*const core.DSBufferDesc,
    pcDSBufferDesc: ?*const core.DSBufferDesc,
    _: usize,
    _: u32,
    ppDSFD: ?*?*anyopaque,
    ppDSCBuffer8: ?*?*anyopaque,
    ppDSBuffer8: ?*?*anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    const ds = core.createDirectSound8() orelse return core.E_OUTOFMEMORY;
    const dsvtbl: *const core.IDirectSound8Vtbl = @ptrCast(@alignCast(ds.lpVtbl));
    if (ppDSFD) |fd| fd.* = ds;
    if (ppDSBuffer8) |b8| {
        _ = dsvtbl.CreateSoundBuffer(ds, pcDSBufferDesc, b8, null);
    }
    if (ppDSCBuffer8) |cb8| {
        _ = dsvtbl.CreateSoundBuffer(ds, pcDSCBufferDesc, cb8, null);
    }
    return core.DS_OK;
}

test "Vodka PE dsound DirectSoundCreate8" {
    var ds: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), DirectSoundCreate8(null, &ds, null));
    try std.testing.expect(ds != null);
    defer _ = core.comRelease(ds.?);

    const dsvtbl: *const core.IDirectSound8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(ds.?).lpVtbl));
    var desc = std.mem.zeroes(core.DSBufferDesc);
    desc.dwSize = @sizeOf(core.DSBufferDesc);
    desc.dwBufferBytes = 2048;
    var buf: ?*anyopaque = null;
    try std.testing.expectEqual(core.DS_OK, dsvtbl.CreateSoundBuffer(ds.?, &desc, &buf, null));
    defer _ = core.comRelease(buf.?);

    const bvtbl: *const core.IDirectSoundBuffer8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(buf.?).lpVtbl));
    try std.testing.expectEqual(core.DS_OK, bvtbl.SetVolume(buf.?, -600));
    var vol: i32 = 0;
    try std.testing.expectEqual(core.DS_OK, bvtbl.GetVolume(buf.?, &vol));
    try std.testing.expectEqual(@as(i32, -600), vol);
    try std.testing.expectEqual(core.DS_OK, bvtbl.Play(buf.?, 0, 0, 1));
    var status: u32 = 0;
    try std.testing.expectEqual(core.DS_OK, bvtbl.GetStatus(buf.?, &status));
    try std.testing.expectEqual(@as(u32, 5), status);
    try std.testing.expectEqual(core.DS_OK, bvtbl.Stop(buf.?));

    var dev_id: core.Guid = undefined;
    try std.testing.expectEqual(core.DS_OK, GetDeviceID(null, &dev_id));
    try std.testing.expect(dev_id.eql(g_ds_dev_guid));
}
