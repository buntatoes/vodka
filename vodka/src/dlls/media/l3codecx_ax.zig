// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE l3codecx.ax (x86_64, i386, aarch64).
// From-scratch MPEG Layer-3 (MP3) DirectShow Audio Decoder filter COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createL3Filter(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.dsCreateBaseFilter(ppv);
}

const L3Factory = mc.makeClassFactory(createL3Filter);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_L3CodecX,
        .iid = mc.IID_IBaseFilter,
        .instance = &L3Factory.instance,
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

pub export fn VodkaMp3ParseFrameHeader(data: ?[*]const u8, len: u32, p_bitrate: ?*u32, p_rate: ?*u32, p_size: ?*u32) callconv(win_cc) i32 {
    const ptr = data orelse return mc.E_INVALIDARG;
    const hdr = mc.parseMp3FrameHeader(ptr[0..len]) orelse return mc.E_FAIL;
    if (p_bitrate) |b| b.* = hdr.bitrate_kbps;
    if (p_rate) |r| r.* = hdr.sample_rate_hz;
    if (p_size) |s| s.* = hdr.frame_size_bytes;
    return mc.S_OK;
}

test "Vodka PE l3codecx_ax COM filter and MP3 frame parser" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_L3CodecX, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var flt: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IBaseFilter, &flt));
    defer _ = mc.comRelease(flt.?);

    // MPEG-1 Layer III, 192 kbps (idx=11 -> 0xB0), 48000 Hz (idx=1 -> 0x04), stereo
    const mp3 = [_]u8{ 0xFF, 0xFB, 0xB4, 0x00 };
    var br: u32 = 0;
    var sr: u32 = 0;
    var sz: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, VodkaMp3ParseFrameHeader(&mp3, mp3.len, &br, &sr, &sz));
    try std.testing.expectEqual(@as(u32, 192), br);
    try std.testing.expectEqual(@as(u32, 48000), sr);
    try std.testing.expectEqual(@as(u32, 576), sz);
}
