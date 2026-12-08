// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mfreadwrite.dll (x86_64, i386, aarch64).
// From-scratch Media Foundation IMFSourceReader and IMFSinkWriter factories.

const std = @import("std");
const builtin = @import("builtin");
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn MFCreateSourceReaderFromURL(url: ?[*:0]const u16, _: ?*anyopaque, pp_reader: ?*?*anyopaque) callconv(win_cc) i32 {
    if (url == null) return mc.E_INVALIDARG;
    return mc.mfCreateSourceReader(null, pp_reader);
}

pub export fn MFCreateSourceReaderFromByteStream(p_bs: ?*anyopaque, _: ?*anyopaque, pp_reader: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_bs == null) return mc.E_INVALIDARG;
    return mc.mfCreateSourceReader(p_bs, pp_reader);
}

pub export fn MFCreateSourceReaderFromMediaSource(p_src: ?*anyopaque, _: ?*anyopaque, pp_reader: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_src == null) return mc.E_INVALIDARG;
    return mc.mfCreateSourceReader(null, pp_reader);
}

pub export fn MFCreateSinkWriterFromURL(url: ?[*:0]const u16, _: ?*anyopaque, _: ?*anyopaque, pp_writer: ?*?*anyopaque) callconv(win_cc) i32 {
    if (url == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_writer);
}

pub export fn MFCreateSinkWriterFromMediaSink(p_sink: ?*anyopaque, _: ?*anyopaque, pp_writer: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_sink == null) return mc.E_INVALIDARG;
    return mc.mfCreateSinkWriter(pp_writer);
}

pub export fn DllGetClassObject(_: ?*const mc.Guid, _: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return mc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return mc.S_FALSE;
}

test "Vodka PE mfreadwrite SourceReader and SinkWriter end-to-end sample flow" {
    var bs: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.mfCreateMemoryByteStream("TESTMEDIA", &bs));
    defer _ = mc.comRelease(bs.?);

    var reader: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, MFCreateSourceReaderFromByteStream(bs, null, &reader));
    defer _ = mc.comRelease(reader.?);

    var actual: u32 = 0;
    var flags: u32 = 0;
    var ts: i64 = 0;
    var sample: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_source_reader_vtbl.ReadSample(reader.?, 0, 0, &actual, &flags, &ts, &sample));
    try std.testing.expect(sample != null);
    defer _ = mc.comRelease(sample.?);

    var w_url: [16]u16 = undefined;
    _ = @import("vodka_dll_common").utf16.asciiToUtf16Buf("out.mp4", &w_url);
    var writer: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, MFCreateSinkWriterFromURL(@ptrCast(&w_url), null, null, &writer));
    defer _ = mc.comRelease(writer.?);

    var stream_idx: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_sink_writer_vtbl.AddStream(writer.?, null, &stream_idx));
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_sink_writer_vtbl.BeginWriting(writer.?));
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_sink_writer_vtbl.WriteSample(writer.?, stream_idx, sample));
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_sink_writer_vtbl.Finalize(writer.?));
}
