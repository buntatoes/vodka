// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mfplat.dll (x86_64, i386, aarch64).
// From-scratch Media Foundation Platform: lifecycle, work queues, attributes, media types,
// slab-backed media buffers, samples, async results, event queues, and MFT registry.

const std = @import("std");
const builtin = @import("builtin");
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn MFStartup(version: u32, flags: u32) callconv(win_cc) i32 {
    return mc.mfStartup(version, flags);
}

pub export fn MFShutdown() callconv(win_cc) i32 {
    return mc.mfShutdown();
}

pub export fn MFLockPlatform() callconv(win_cc) i32 {
    return mc.mfLockPlatform();
}

pub export fn MFUnlockPlatform() callconv(win_cc) i32 {
    return mc.mfUnlockPlatform();
}

pub export fn MFAllocateWorkQueue(p_id: ?*u32) callconv(win_cc) i32 {
    return mc.mfAllocateWorkQueue(p_id);
}

pub export fn MFAllocateWorkQueueEx(_: u32, p_id: ?*u32) callconv(win_cc) i32 {
    return mc.mfAllocateWorkQueue(p_id);
}

pub export fn MFLockWorkQueue(_: u32) callconv(win_cc) i32 {
    return mc.S_OK;
}

pub export fn MFUnlockWorkQueue(wq_id: u32) callconv(win_cc) i32 {
    return mc.mfUnlockWorkQueue(wq_id);
}

pub export fn MFPutWorkItem(wq_id: u32, p_cb: ?*anyopaque, p_state: ?*anyopaque) callconv(win_cc) i32 {
    return mc.mfPutWorkItem(wq_id, p_cb, p_state);
}

pub export fn MFPutWorkItemEx(wq_id: u32, p_res: ?*anyopaque) callconv(win_cc) i32 {
    return mc.mfPutWorkItem(wq_id, null, p_res);
}

pub export fn MFScheduleWorkItem(p_cb: ?*anyopaque, p_state: ?*anyopaque, _: i64, p_key: ?*u64) callconv(win_cc) i32 {
    if (p_key) |k| k.* = 1;
    return mc.mfPutWorkItem(0, p_cb, p_state);
}

pub export fn MFCancelWorkItem(_: u64) callconv(win_cc) i32 {
    return mc.S_OK;
}

pub export fn MFCreateAttributes(pp_attr: ?*?*anyopaque, init_size: u32) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_attr, init_size);
}

pub export fn MFCreateMediaType(pp_mt: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateMediaType(pp_mt);
}

pub export fn MFCreateMemoryBuffer(cb_max: u32, pp_buf: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateMemoryBuffer(cb_max, pp_buf);
}

pub export fn MFCreateAlignedMemoryBuffer(cb_max: u32, alignment: u32, pp_buf: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAlignedMemoryBuffer(cb_max, alignment, pp_buf);
}

pub export fn MFCreateSample(pp_sample: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateSample(pp_sample);
}

pub export fn MFCreateAsyncResult(obj: ?*anyopaque, cb: ?*anyopaque, state: ?*anyopaque, pp_res: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAsyncResult(obj, cb, state, pp_res);
}

pub export fn MFCreateEventQueue(pp_eq: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateEventQueue(pp_eq);
}

pub export fn MFCreateSourceResolver(pp_resolver: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateSourceResolver(pp_resolver);
}

pub export fn MFTEnum(category: mc.Guid, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque, pp_clsids: ?*?[*]mc.Guid, p_count: ?*u32) callconv(win_cc) i32 {
    return mc.mftEnum(category, pp_clsids, p_count);
}

pub export fn MFTEnumEx(category: mc.Guid, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, pp_activates: ?*?[*]?*anyopaque, p_count: ?*u32) callconv(win_cc) i32 {
    return mc.mftEnumEx(category, pp_activates, p_count);
}

pub export fn MFTRegister(clsid: mc.Guid, category: mc.Guid, name: ?[*:0]const u16, flags: u32, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return mc.mftRegister(clsid, category, name, flags);
}

pub export fn MFTUnregister(clsid: mc.Guid) callconv(win_cc) i32 {
    return mc.mftUnregister(clsid);
}

pub export fn MFGetSystemTime() callconv(win_cc) i64 {
    return mc.mfGetSystemTime();
}

pub export fn MFCreateFile(_: u32, _: u32, _: u32, _: ?[*:0]const u16, pp_bs: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateMemoryByteStream(null, pp_bs);
}

pub export fn MFCreateTempFile(_: u32, _: u32, _: u32, pp_bs: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateMemoryByteStream(null, pp_bs);
}

pub export fn MFCreateMFByteStreamOnStream(_: ?*anyopaque, pp_bs: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateMemoryByteStream(null, pp_bs);
}

pub export fn MFCreateCollection(pp_col: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_col, 4);
}

pub export fn MFCreateDXGIDeviceManager(p_token: ?*u32, pp_mgr: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_token) |t| t.* = 1;
    return mc.mfCreateAttributes(pp_mgr, 4);
}

pub export fn MFFrameRateToAverageTimePerFrame(num: u32, den: u32, p_avg: ?*u64) callconv(win_cc) i32 {
    const out = p_avg orelse return mc.E_POINTER;
    if (num == 0 or den == 0) return mc.E_INVALIDARG;
    out.* = (@as(u64, den) * 10_000_000) / @as(u64, num);
    return mc.S_OK;
}

pub export fn MFAverageTimePerFrameToFrameRate(avg: u64, p_num: ?*u32, p_den: ?*u32) callconv(win_cc) i32 {
    const num = p_num orelse return mc.E_POINTER;
    const den = p_den orelse return mc.E_POINTER;
    if (avg == 0) return mc.E_INVALIDARG;
    num.* = @intCast(@max(@as(u64, 1), 10_000_000 / avg));
    den.* = 1;
    return mc.S_OK;
}

pub export fn MFCalculateBitmapImageSize(p_bmi: ?*const mc.BitmapInfoHeader, cb_bmi: u32, p_size: ?*u32, p_known: ?*i32) callconv(win_cc) i32 {
    const bmi = p_bmi orelse return mc.E_INVALIDARG;
    const out = p_size orelse return mc.E_POINTER;
    if (cb_bmi < @sizeOf(mc.BitmapInfoHeader)) return mc.E_INVALIDARG;
    const w: u32 = @intCast(if (bmi.biWidth < 0) -bmi.biWidth else bmi.biWidth);
    const h: u32 = @intCast(if (bmi.biHeight < 0) -bmi.biHeight else bmi.biHeight);
    const bpp: u32 = if (bmi.biBitCount == 0) 32 else bmi.biBitCount;
    const stride = ((w * bpp + 31) / 32) * 4;
    out.* = stride * h;
    if (p_known) |k| k.* = 1;
    return mc.S_OK;
}

test "Vodka PE mfplat startup, work queues, MFT enum, and frame-rate math" {
    try std.testing.expectEqual(mc.S_OK, MFStartup(0x00020070, 0));
    defer _ = MFShutdown();

    var wq: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, MFAllocateWorkQueue(&wq));
    try std.testing.expectEqual(mc.S_OK, MFUnlockWorkQueue(wq));

    var clsids: ?[*]mc.Guid = null;
    var count: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, MFTEnum(mc.MFT_CATEGORY_VIDEO_PROCESSOR, 0, null, null, null, &clsids, &count));
    try std.testing.expect(count >= 2);

    var avg: u64 = 0;
    try std.testing.expectEqual(mc.S_OK, MFFrameRateToAverageTimePerFrame(25, 1, &avg));
    try std.testing.expectEqual(@as(u64, 400_000), avg);

    const t1 = MFGetSystemTime();
    const t2 = MFGetSystemTime();
    try std.testing.expect(t2 > t1);
}
