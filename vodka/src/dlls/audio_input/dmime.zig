// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dmime.dll (x86_64, i386, aarch64).
// From-scratch DirectMusic Interactive Music Engine exposing
// IDirectMusicPerformance8 and IDirectMusicSegment8.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const CLSID_DirectMusicSegment = core.Guid{
    .data1 = 0xD2AC2882,
    .data2 = 0xB39B,
    .data3 = 0x11D1,
    .data4 = .{ 0x87, 0x04, 0x00, 0x60, 0x08, 0x93, 0xB1, 0xBD },
};

fn dmimePerfCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDirectMusicPerformance8() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

fn dmimeSegCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDirectMusicSegment8() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_dmime_perf_factory = core.makeClassFactory(dmimePerfCreateInstance);
const g_dmime_seg_factory = core.makeClassFactory(dmimeSegCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const is_seg = if (rclsid) |c| c.eql(CLSID_DirectMusicSegment) else false;
    const vtbl: *const anyopaque = if (is_seg) &g_dmime_seg_factory else &g_dmime_perf_factory;
    const fac = core.allocComObject(.class_factory, vtbl) orelse {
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

test "Vodka PE dmime IDirectMusicPerformance8 and IDirectMusicSegment8 playback" {
    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(null, null, &fac));
    defer _ = core.comRelease(fac.?);
    const fvtbl: *const core.IClassFactoryVtbl = @ptrCast(@alignCast(core.headerFromPtr(fac.?).lpVtbl));

    var perf: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, fvtbl.CreateInstance(fac.?, null, null, &perf));
    defer _ = core.comRelease(perf.?);
    const pvtbl: *const core.IDirectMusicPerformance8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(perf.?).lpVtbl));

    var dm: ?*anyopaque = null;
    var ds: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, pvtbl.InitAudio(perf.?, &dm, &ds, 0, 1, 64, 0, null));
    defer if (dm) |d| {
        _ = core.comRelease(d);
    };
    defer if (ds) |s| {
        _ = core.comRelease(s);
    };

    var seg_fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(&CLSID_DirectMusicSegment, null, &seg_fac));
    defer _ = core.comRelease(seg_fac.?);
    const sfvtbl: *const core.IClassFactoryVtbl = @ptrCast(@alignCast(core.headerFromPtr(seg_fac.?).lpVtbl));
    var seg: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, sfvtbl.CreateInstance(seg_fac.?, null, null, &seg));
    defer _ = core.comRelease(seg.?);

    var state: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, pvtbl.PlaySegmentEx(perf.?, seg, null, null, 0, 0, &state, null, null));
    defer if (state) |st| {
        _ = core.comRelease(st);
    };
    try std.testing.expectEqual(core.S_OK, pvtbl.CloseDown(perf.?));
}
