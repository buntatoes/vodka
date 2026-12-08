// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msmpeg2vdec.dll (x86_64, i386, aarch64).
// From-scratch MPEG-2 Video Decoder MFT backed by 0x000001B3 sequence header parser.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createMpeg2DecMft(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.mfCreateTransform(.mpeg2_video_decoder, ppv);
}

const Mpeg2Factory = mc.makeClassFactory(createMpeg2DecMft);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_CMPEG2VidDecoderDS,
        .iid = mc.IID_IMFTransform,
        .instance = &Mpeg2Factory.instance,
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

pub export fn VodkaMpeg2ParseSequenceHeader(data: ?[*]const u8, len: u32, p_w: ?*u16, p_h: ?*u16, p_fps_num: ?*u32) callconv(win_cc) i32 {
    const ptr = data orelse return mc.E_INVALIDARG;
    const hdr = mc.parseMpeg2SequenceHeader(ptr[0..len]) orelse return mc.E_FAIL;
    if (p_w) |w| w.* = hdr.width;
    if (p_h) |h| h.* = hdr.height;
    if (p_fps_num) |f| f.* = hdr.frame_rate_num;
    return mc.S_OK;
}

test "Vodka PE msmpeg2vdec MPEG-2 sequence header parser and MFT" {
    // 720x480, aspect=2 (4:3), fr_code=4 (29.97 -> 30000/1001)
    // 720 = 0x2D0, 480 = 0x1E0 -> 0x2D, 0x01, 0xE0, 0x24
    const seq = [_]u8{ 0x00, 0x00, 0x01, 0xB3, 0x2D, 0x01, 0xE0, 0x24, 0x08, 0x00, 0x20, 0x00 };
    var w: u16 = 0;
    var h: u16 = 0;
    var fps: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, VodkaMpeg2ParseSequenceHeader(&seq, seq.len, &w, &h, &fps));
    try std.testing.expectEqual(@as(u16, 720), w);
    try std.testing.expectEqual(@as(u16, 480), h);
    try std.testing.expectEqual(@as(u32, 30000), fps);
}
