// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dmloader.dll (x86_64, i386, aarch64).
// From-scratch DirectMusic Loader COM server exposing IDirectMusicLoader8.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

fn dmloaderCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDirectMusicLoader8() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_dmloader_factory_vtbl = core.makeClassFactory(dmloaderCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_dmloader_factory_vtbl) orelse {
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

test "Vodka PE dmloader IDirectMusicLoader8 object loading" {
    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(null, null, &fac));
    defer _ = core.comRelease(fac.?);
    const fvtbl: *const core.IClassFactoryVtbl = @ptrCast(@alignCast(core.headerFromPtr(fac.?).lpVtbl));

    var loader: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, fvtbl.CreateInstance(fac.?, null, null, &loader));
    defer _ = core.comRelease(loader.?);
    const lvtbl: *const core.IDirectMusicLoader8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(loader.?).lpVtbl));

    var seg: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, lvtbl.LoadObjectFromFile(loader.?, null, null, null, &seg));
    defer _ = core.comRelease(seg.?);
}
