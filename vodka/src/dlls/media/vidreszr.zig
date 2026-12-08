// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vidreszr.dll (x86_64, i386, aarch64).
// From-scratch Video Resizer MFT/DMO backed by real bilinear RGBA32 scaling.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createResizerMft(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.mfCreateTransform(.video_resizer, ppv);
}

const ResizerFactory = mc.makeClassFactory(createResizerMft);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_CResizerDMO,
        .iid = mc.IID_IMFTransform,
        .instance = &ResizerFactory.instance,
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

pub export fn VodkaResizeRGBA32Bilinear(
    src: ?[*]const u8,
    src_w: u32,
    src_h: u32,
    src_stride: u32,
    dst: ?[*]u8,
    dst_w: u32,
    dst_h: u32,
    dst_stride: u32,
) callconv(win_cc) i32 {
    const s = src orelse return mc.E_INVALIDARG;
    const d = dst orelse return mc.E_POINTER;
    const sh: usize = src_h;
    const dh: usize = dst_h;
    const ok = mc.resizeRgba32Bilinear(s[0 .. sh * src_stride], src_w, src_h, src_stride, d[0 .. dh * dst_stride], dst_w, dst_h, dst_stride);
    return if (ok) mc.S_OK else mc.E_FAIL;
}

test "Vodka PE vidreszr IMFTransform bilinear resize 2x2 -> 4x4" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_CResizerDMO, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var mft: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IMFTransform, &mft));
    defer _ = mc.comRelease(mft.?);

    var in_mt: ?*anyopaque = null;
    var out_mt: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMediaType(&in_mt));
    defer _ = mc.comRelease(in_mt.?);
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMediaType(&out_mt));
    defer _ = mc.comRelease(out_mt.?);

    _ = mc.g_mf_attributes_vtbl.SetUINT64(in_mt.?, &mc.MF_MT_FRAME_SIZE, (@as(u64, 2) << 32) | 2);
    _ = mc.g_mf_attributes_vtbl.SetUINT64(out_mt.?, &mc.MF_MT_FRAME_SIZE, (@as(u64, 4) << 32) | 4);
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_transform_vtbl.SetInputType(mft.?, 0, in_mt, 0));
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_transform_vtbl.SetOutputType(mft.?, 0, out_mt, 0));

    var in_s: ?*anyopaque = null;
    var in_b: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateSample(&in_s));
    defer _ = mc.comRelease(in_s.?);
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMemoryBuffer(16, &in_b));
    defer _ = mc.comRelease(in_b.?);
    var p_in: ?[*]u8 = null;
    _ = mc.g_mf_buffer_vtbl.Lock(in_b.?, &p_in, null, null);
    @memset(p_in.?[0..16], 100);
    _ = mc.g_mf_buffer_vtbl.Unlock(in_b.?);
    _ = mc.g_mf_buffer_vtbl.SetCurrentLength(in_b.?, 16);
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
