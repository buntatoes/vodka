// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msauddecmft.dll (x86_64, i386, aarch64).
// From-scratch Audio Decoder MFT (AAC / MP3 -> PCM) COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createAudioDecMft(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.mfCreateTransform(.audio_decoder, ppv);
}

const AudioDecFactory = mc.makeClassFactory(createAudioDecMft);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_CMSAACDecMFT,
        .iid = mc.IID_IMFTransform,
        .instance = &AudioDecFactory.instance,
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

test "Vodka PE msauddecmft audio decoder MFT COM activation and ADTS header parse" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_CMSAACDecMFT, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var mft: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IMFTransform, &mft));
    defer _ = mc.comRelease(mft.?);

    var out_mt: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_transform_vtbl.GetOutputAvailableType(mft.?, 0, 0, &out_mt));
    defer _ = mc.comRelease(out_mt.?);

    // ADTS AAC LC 48000 Hz stereo frame length 128
    const adts = [_]u8{ 0xFF, 0xF1, 0x4C, 0x80, 0x10, 0x00, 0xFC };
    const hdr = mc.parseAacAdtsHeader(&adts).?;
    try std.testing.expectEqual(@as(u32, 48000), hdr.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 2), hdr.channels);
}
