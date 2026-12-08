// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dmusic.dll (x86_64, i386, aarch64).
// From-scratch DirectMusic 8 COM server exposing IDirectMusic8, ports, and clocks.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

fn dmusicCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDirectMusic8() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_dmusic_factory_vtbl = core.makeClassFactory(dmusicCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_dmusic_factory_vtbl) orelse {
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

test "Vodka PE dmusic IDirectMusic8 port creation and activation" {
    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(null, null, &fac));
    defer _ = core.comRelease(fac.?);
    const fvtbl: *const core.IClassFactoryVtbl = @ptrCast(@alignCast(core.headerFromPtr(fac.?).lpVtbl));

    var dm: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, fvtbl.CreateInstance(fac.?, null, null, &dm));
    defer _ = core.comRelease(dm.?);
    const dmvtbl: *const core.IDirectMusic8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(dm.?).lpVtbl));

    try std.testing.expectEqual(core.S_OK, dmvtbl.EnumPort(dm.?, 0, null));
    try std.testing.expectEqual(core.S_FALSE, dmvtbl.EnumPort(dm.?, 1, null));
    try std.testing.expectEqual(core.S_OK, dmvtbl.Activate(dm.?, 1));
    var port: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, dmvtbl.CreatePort(dm.?, null, null, &port, null));
    defer _ = core.comRelease(port.?);
}
