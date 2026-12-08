// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE sti.dll (x86_64, i386, aarch64).
// From-scratch Still Image (STI) COM server exposing StiCreateInstanceW/A and IStillImageW.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

fn stiFactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createStillImageW() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_sti_factory_vtbl = core.makeClassFactory(stiFactoryCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_sti_factory_vtbl) orelse {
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

pub export fn StiCreateInstanceW(_: usize, _: u32, ppSti: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = ppSti orelse return core.E_POINTER;
    const sti = core.createStillImageW() orelse {
        out.* = null;
        return core.E_OUTOFMEMORY;
    };
    out.* = sti;
    return core.S_OK;
}

pub export fn StiCreateInstanceA(hinst: usize, dwVer: u32, ppSti: ?*?*anyopaque, punkOuter: ?*anyopaque) callconv(win_cc) i32 {
    return StiCreateInstanceW(hinst, dwVer, ppSti, punkOuter);
}

test "Vodka PE sti StiCreateInstanceW and IStillImageW device list" {
    var sti: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, StiCreateInstanceW(0, 2, &sti, null));
    defer _ = core.comRelease(sti.?);
    const svtbl: *const core.IStillImageWVtbl = @ptrCast(@alignCast(core.headerFromPtr(sti.?).lpVtbl));

    var items: u32 = 99;
    var buf: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, svtbl.GetDeviceList(sti.?, 0, 0, &items, &buf));
    try std.testing.expectEqual(@as(u32, 0), items);
    try std.testing.expectEqual(core.S_OK, svtbl.EnableHwNotifications(sti.?, null, 1));
    var hw: i32 = 0;
    try std.testing.expectEqual(core.S_OK, svtbl.GetHwNotificationState(sti.?, null, &hw));
    try std.testing.expectEqual(@as(i32, 1), hw);
}
