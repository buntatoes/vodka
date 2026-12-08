// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wmphoto.dll (x86_64, i386, aarch64).
// From-scratch Windows Media Photo / JPEG XR ("II\xBC\x01") header parser & COM codec server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createWmpCodec(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.mfCreateAttributes(ppv, 4);
}

const WmpCodecFactory = mc.makeClassFactory(createWmpCodec);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = mc.CLSID_WICWmpDecoder, .iid = mc.IID_IUnknown, .instance = &WmpCodecFactory.instance },
        .{ .clsid = mc.CLSID_WICWmpEncoder, .iid = mc.IID_IUnknown, .instance = &WmpCodecFactory.instance },
    };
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

pub export fn VodkaJpegXrParseHeader(data: ?[*]const u8, len: u32, p_w: ?*u32, p_h: ?*u32) callconv(win_cc) i32 {
    const ptr = data orelse return mc.E_INVALIDARG;
    const hdr = mc.parseJpegXrHeader(ptr[0..len]) orelse return mc.E_FAIL;
    if (p_w) |w| w.* = hdr.width;
    if (p_h) |h| h.* = hdr.height;
    return mc.S_OK;
}

test "Vodka PE wmphoto JPEG XR header parser and COM decoder factory" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_WICWmpDecoder, &mc.IID_IClassFactory, &cf_raw));

    var jxr: [8 + 2 + 24]u8 = @splat(0);
    jxr[0] = 'I';
    jxr[1] = 'I';
    jxr[2] = 0xBC;
    jxr[3] = 0x01;
    jxr[4] = 8;
    jxr[8] = 2;
    jxr[10] = 0x80;
    jxr[11] = 0xBC;
    jxr[12] = 4;
    jxr[18] = 0x00;
    jxr[19] = 0x04; // 1024
    jxr[22] = 0x81;
    jxr[23] = 0xBC;
    jxr[24] = 4;
    jxr[30] = 0x00;
    jxr[31] = 0x03; // 768

    var w: u32 = 0;
    var h: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, VodkaJpegXrParseHeader(&jxr, jxr.len, &w, &h));
    try std.testing.expectEqual(@as(u32, 1024), w);
    try std.testing.expectEqual(@as(u32, 768), h);
}
