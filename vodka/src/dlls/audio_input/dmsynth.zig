// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dmsynth.dll (x86_64, i386, aarch64).
// From-scratch DirectMusic Software Synthesizer COM server exposing IDirectMusicSynth8.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

fn dmsynthCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDirectMusicSynth8() orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_dmsynth_factory_vtbl = core.makeClassFactory(dmsynthCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_dmsynth_factory_vtbl) orelse {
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

test "Vodka PE dmsynth IDirectMusicSynth8 open, render, and close" {
    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(null, null, &fac));
    defer _ = core.comRelease(fac.?);
    const fvtbl: *const core.IClassFactoryVtbl = @ptrCast(@alignCast(core.headerFromPtr(fac.?).lpVtbl));

    var synth: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, fvtbl.CreateInstance(fac.?, null, null, &synth));
    defer _ = core.comRelease(synth.?);
    const svtbl: *const core.IDirectMusicSynth8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(synth.?).lpVtbl));

    try std.testing.expectEqual(core.S_OK, svtbl.Open(synth.?, null));
    try std.testing.expectEqual(core.S_OK, svtbl.Activate(synth.?, 1));
    var pcm: [32]i16 = @splat(123);
    try std.testing.expectEqual(core.S_OK, svtbl.Render(synth.?, &pcm, pcm.len, 0));
    try std.testing.expectEqual(@as(i16, 0), pcm[0]);
    try std.testing.expectEqual(core.S_OK, svtbl.Close(synth.?));
}
