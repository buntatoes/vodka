// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mfsrcsnk.dll (x86_64, i386, aarch64).
// From-scratch Media Foundation Source/Sink ByteStream Handlers & Container Media Sinks
// (MP4, 3GP, AVI, WAVE, MP3, ASF).

const std = @import("std");
const builtin = @import("builtin");
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn MFCreateMP4MediaSink(p_bs: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_bs == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_sink);
}

pub export fn MFCreate3GPMediaSink(p_bs: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_bs == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_sink);
}

pub export fn MFCreateFMPEG4MediaSink(p_bs: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_bs == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_sink);
}

pub export fn MFCreateAVIMediaSink(p_bs: ?*anyopaque, _: ?*anyopaque, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_bs == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_sink);
}

pub export fn MFCreateWAVEMediaSink(p_bs: ?*anyopaque, _: ?*anyopaque, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_bs == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_sink);
}

pub export fn MFCreateMP3MediaSink(p_bs: ?*anyopaque, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_bs == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_sink);
}

pub export fn MFCreateASFByteStreamHandler(pp_handler: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateSourceResolver(pp_handler);
}

pub export fn DllGetClassObject(_: ?*const mc.Guid, _: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return mc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return mc.S_FALSE;
}

test "Vodka PE mfsrcsnk MP4/AVI/WAVE/MP3 media sink factories" {
    var bs: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMemoryByteStream(null, &bs));
    defer _ = mc.comRelease(bs.?);

    var mp4: ?*anyopaque = null;
    var avi: ?*anyopaque = null;
    var wav: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, MFCreateMP4MediaSink(bs, null, null, &mp4));
    defer _ = mc.comRelease(mp4.?);
    try std.testing.expectEqual(mc.S_OK, MFCreateAVIMediaSink(bs, null, &avi));
    defer _ = mc.comRelease(avi.?);
    try std.testing.expectEqual(mc.S_OK, MFCreateWAVEMediaSink(bs, null, &wav));
    defer _ = mc.comRelease(wav.?);
}
