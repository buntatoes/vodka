// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE sapi.dll (x86_64, i386, aarch64).
// From-scratch Microsoft Speech API (SAPI 5) COM server (CLSID_SpVoice -> ISpVoice).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = core.CLSID_SpVoice, .iid = core.IID_ISpVoice, .instance = &core.SpVoiceFactory.instance },
        .{ .clsid = core.CLSID_SpObjectTokenCategory, .iid = core.IID_IUnknown, .instance = &com_base.g_empty_factory },
        .{ .clsid = core.CLSID_SpObjectToken, .iid = core.IID_IUnknown, .instance = &com_base.g_empty_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

test "sapi CLSID_SpVoice creates ISpVoice with volume, rate, and Speak" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetClassObject(&core.CLSID_SpVoice, &core.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var voice_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &core.IID_ISpVoice, &voice_raw));
    defer _ = core.comRelease(voice_raw.?);

    const vobj: *const com_base.ComObject = @ptrCast(@alignCast(voice_raw.?));
    const vtbl: *const core.ISpVoiceVtbl = @ptrCast(@alignCast(vobj.lpVtbl));
    try std.testing.expectEqual(core.S_OK, vtbl.SetVolume(voice_raw.?, 80));
    var vol: u16 = 0;
    try std.testing.expectEqual(core.S_OK, vtbl.GetVolume(voice_raw.?, &vol));
    try std.testing.expectEqual(@as(u16, 80), vol);

    var stream_num: u32 = 0;
    var text = [_]u16{ 'H', 'i', 0 };
    try std.testing.expectEqual(core.S_OK, vtbl.Speak(voice_raw.?, @ptrCast(&text), 0, &stream_num));
    try std.testing.expectEqual(@as(u32, 1), stream_num);
}
