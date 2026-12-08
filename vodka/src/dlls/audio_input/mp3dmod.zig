// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mp3dmod.dll (x86_64, i386, aarch64).
// From-scratch MP3 Decoder DirectX Media Object COM server with MPEG-1/2 Layer III framing.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

fn mp3dmoCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDmoObject(0x55) orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_mp3dmo_factory_vtbl = core.makeClassFactory(mp3dmoCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_mp3dmo_factory_vtbl) orelse {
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

test "Vodka PE mp3dmod COM factory and MP3 header sync" {
    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(null, null, &fac));
    defer _ = core.comRelease(fac.?);
    const fvtbl: *const core.IClassFactoryVtbl = @ptrCast(@alignCast(core.headerFromPtr(fac.?).lpVtbl));
    var obj: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, fvtbl.CreateInstance(fac.?, null, null, &obj));
    defer _ = core.comRelease(obj.?);

    const frame = [_]u8{ 0xFF, 0xFB, 0xB0, 0x64 }; // MPEG1 L3 192kbps 44.1kHz
    const info = core.mp3ParseFrameHeader(&frame);
    try std.testing.expect(info.valid);
    try std.testing.expectEqual(@as(u32, 192), info.bitrate_kbps);
}
