// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE colorcnv.dll (x86_64, i386, aarch64).
// From-scratch Color Converter MFT/DMO backed by real BT.601 / BT.709 YUV420 / NV12 / YUY2 <-> BGRA32 DSP.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createColorCnvMft(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.mfCreateTransform(.color_converter, ppv);
}

const ColorCnvFactory = mc.makeClassFactory(createColorCnvMft);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_ColorConvertDMO,
        .iid = mc.IID_IMFTransform,
        .instance = &ColorCnvFactory.instance,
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

pub export fn VodkaColorConvertNV12ToBGRA32(
    y: ?[*]const u8,
    uv: ?[*]const u8,
    y_stride: u32,
    uv_stride: u32,
    width: u32,
    height: u32,
    dst: ?[*]u8,
    dst_stride: u32,
    bt709: i32,
) callconv(win_cc) i32 {
    const yp = y orelse return mc.E_INVALIDARG;
    const uvp = uv orelse return mc.E_INVALIDARG;
    const dp = dst orelse return mc.E_POINTER;
    const h: usize = height;
    const uv_h: usize = (h + 1) / 2;
    const ok = mc.nv12ToBgra32(
        yp[0 .. h * y_stride],
        uvp[0 .. uv_h * uv_stride],
        y_stride,
        uv_stride,
        width,
        height,
        dp[0 .. h * dst_stride],
        dst_stride,
        if (bt709 != 0) .bt709 else .bt601,
    );
    return if (ok) mc.S_OK else mc.E_FAIL;
}

test "Vodka PE colorcnv IMFTransform NV12->BGRA32 ProcessInput/ProcessOutput" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_ColorConvertDMO, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var mft: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IMFTransform, &mft));
    defer _ = mc.comRelease(mft.?);

    // Configure 4x4 NV12 -> RGB32
    var in_mt: ?*anyopaque = null;
    var out_mt: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMediaType(&in_mt));
    defer _ = mc.comRelease(in_mt.?);
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMediaType(&out_mt));
    defer _ = mc.comRelease(out_mt.?);

    const frame_4x4: u64 = (@as(u64, 4) << 32) | 4;
    _ = mc.g_mf_attributes_vtbl.SetGUID(in_mt.?, &mc.MF_MT_SUBTYPE, &mc.MFVideoFormat_NV12);
    _ = mc.g_mf_attributes_vtbl.SetUINT64(in_mt.?, &mc.MF_MT_FRAME_SIZE, frame_4x4);
    _ = mc.g_mf_attributes_vtbl.SetGUID(out_mt.?, &mc.MF_MT_SUBTYPE, &mc.MFVideoFormat_RGB32);
    _ = mc.g_mf_attributes_vtbl.SetUINT64(out_mt.?, &mc.MF_MT_FRAME_SIZE, frame_4x4);

    try std.testing.expectEqual(mc.S_OK, mc.g_mf_transform_vtbl.SetInputType(mft.?, 0, in_mt, 0));
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_transform_vtbl.SetOutputType(mft.?, 0, out_mt, 0));

    // Create NV12 neutral gray sample (Y=128, U=128, V=128)
    var in_s: ?*anyopaque = null;
    var in_b: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateSample(&in_s));
    defer _ = mc.comRelease(in_s.?);
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMemoryBuffer(24, &in_b));
    defer _ = mc.comRelease(in_b.?);
    var raw_in: ?[*]u8 = null;
    _ = mc.g_mf_buffer_vtbl.Lock(in_b.?, &raw_in, null, null);
    @memset(raw_in.?[0..24], 128);
    _ = mc.g_mf_buffer_vtbl.Unlock(in_b.?);
    _ = mc.g_mf_buffer_vtbl.SetCurrentLength(in_b.?, 24);
    _ = mc.g_mf_sample_vtbl.AddBuffer(in_s.?, in_b);

    var out_s: ?*anyopaque = null;
    var out_b: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateSample(&out_s));
    defer _ = mc.comRelease(out_s.?);
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMemoryBuffer(64, &out_b));
    defer _ = mc.comRelease(out_b.?);
    _ = mc.g_mf_sample_vtbl.AddBuffer(out_s.?, out_b);

    try std.testing.expectEqual(mc.S_OK, mc.g_mf_transform_vtbl.ProcessInput(mft.?, 0, in_s, 0));
    var out_bufs = [_]mc.MftOutputDataBuffer{.{ .pSample = out_s }};
    var status: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_transform_vtbl.ProcessOutput(mft.?, 0, 1, &out_bufs, &status));

    var out_len: u32 = 0;
    _ = mc.g_mf_buffer_vtbl.GetCurrentLength(out_b.?, &out_len);
    try std.testing.expectEqual(@as(u32, 64), out_len);
}
