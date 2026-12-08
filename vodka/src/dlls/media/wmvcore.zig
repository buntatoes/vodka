// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wmvcore.dll (x86_64, i386, aarch64).
// From-scratch Windows Media Format SDK: ASF container header parser
// (75B22630-668E-11CF-A6D9-00AA0062CE6C), WMCreateSyncReader, WMCreateReader,
// WMCreateWriter, WMCreateProfileManager, and URL/DRM checks.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn WMCreateSyncReader(_: ?*anyopaque, _: u32, pp_reader: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateSourceReader(null, pp_reader);
}

pub export fn WMCreateReader(_: ?*anyopaque, _: u32, pp_reader: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateSourceReader(null, pp_reader);
}

pub export fn WMCreateWriter(_: ?*anyopaque, pp_writer: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateSinkWriter(pp_writer);
}

pub export fn WMCreateProfileManager(pp_mgr: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_mgr, 8);
}

pub export fn WMCreateEditor(pp_editor: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_editor, 8);
}

pub export fn WMCreateIndexer(pp_indexer: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_indexer, 4);
}

pub export fn WMCreateBackupRestorer(_: ?*anyopaque, pp_br: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_br, 4);
}

pub export fn WMCheckURLExtension(url: ?[*:0]const u16) callconv(win_cc) i32 {
    const w = url orelse return mc.E_INVALIDARG;
    const len = utf16.lenW(w);
    if (len < 4) return mc.S_FALSE;
    const tail = w[len - 4 .. len];
    if (utf16.eqlUtf16IgnoreCaseAscii(tail, ".wmv") or
        utf16.eqlUtf16IgnoreCaseAscii(tail, ".wma") or
        utf16.eqlUtf16IgnoreCaseAscii(tail, ".asf"))
    {
        return mc.S_OK;
    }
    return mc.S_FALSE;
}

pub export fn WMCheckURLScheme(url: ?[*:0]const u16) callconv(win_cc) i32 {
    const w = url orelse return mc.E_INVALIDARG;
    const len = utf16.lenW(w);
    if (len >= 6 and utf16.eqlUtf16IgnoreCaseAscii(w[0..6], "mms://")) return mc.S_OK;
    if (len >= 7 and utf16.eqlUtf16IgnoreCaseAscii(w[0..7], "http://")) return mc.S_OK;
    if (len >= 8 and utf16.eqlUtf16IgnoreCaseAscii(w[0..8], "https://")) return mc.S_OK;
    return mc.S_FALSE;
}

pub export fn WMIsContentProtected(file: ?[*:0]const u16, pf_protected: ?*i32) callconv(win_cc) i32 {
    if (file == null) return mc.E_INVALIDARG;
    if (pf_protected) |p| p.* = 0;
    return mc.S_OK;
}

pub export fn VodkaAsfParseHeader(
    data: ?[*]const u8,
    len: u32,
    p_streams: ?*u32,
    p_duration_100ns: ?*u64,
    p_max_bitrate: ?*u32,
) callconv(win_cc) i32 {
    const ptr = data orelse return mc.E_INVALIDARG;
    const info = mc.parseAsfHeader(ptr[0..len]) orelse return mc.E_FAIL;
    if (p_streams) |s| s.* = info.stream_count;
    if (p_duration_100ns) |d| d.* = info.play_duration_100ns;
    if (p_max_bitrate) |b| b.* = info.max_bitrate;
    return mc.S_OK;
}

test "Vodka PE wmvcore ASF parser, SyncReader/Writer/ProfileManager, and URL checks" {
    var sr: ?*anyopaque = null;
    var rd: ?*anyopaque = null;
    var wr: ?*anyopaque = null;
    var pm: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, WMCreateSyncReader(null, 0, &sr));
    defer _ = mc.comRelease(sr.?);
    try std.testing.expectEqual(mc.S_OK, WMCreateReader(null, 0, &rd));
    defer _ = mc.comRelease(rd.?);
    try std.testing.expectEqual(mc.S_OK, WMCreateWriter(null, &wr));
    defer _ = mc.comRelease(wr.?);
    try std.testing.expectEqual(mc.S_OK, WMCreateProfileManager(&pm));
    defer _ = mc.comRelease(pm.?);

    var w_url: [32]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("mms://server/movie.wmv", &w_url);
    try std.testing.expectEqual(mc.S_OK, WMCheckURLExtension(@ptrCast(&w_url)));
    try std.testing.expectEqual(mc.S_OK, WMCheckURLScheme(@ptrCast(&w_url)));

    // Build ASF Header Object containing File Properties (104B) + 1 Video Stream Properties (78B)
    var asf: [30 + 104 + 78]u8 = @splat(0);
    @memcpy(asf[0..16], std.mem.asBytes(&mc.ASF_HEADER_OBJECT_GUID));
    asf[16] = @intCast(asf.len);
    asf[24] = 2; // 2 child objects
    // Child 0: File Properties (104 bytes at offset 30)
    @memcpy(asf[30..46], std.mem.asBytes(&mc.ASF_FILE_PROPERTIES_GUID));
    asf[30 + 16] = 104;
    // play_duration_100ns = 50_000_000 (0x02FAF080) at +64, max_bitrate = 512000 (0x0007D000) at +100
    const dur: u64 = 50_000_000;
    @memcpy(asf[30 + 64 .. 30 + 72], std.mem.asBytes(&dur));
    const br: u32 = 512_000;
    @memcpy(asf[30 + 100 .. 30 + 104], std.mem.asBytes(&br));
    // Child 1: Stream Properties (78 bytes at offset 134)
    @memcpy(asf[134..150], std.mem.asBytes(&mc.ASF_STREAM_PROPERTIES_GUID));
    asf[134 + 16] = 78;
    @memcpy(asf[134 + 24 .. 134 + 40], std.mem.asBytes(&mc.ASF_VIDEO_MEDIA_GUID));

    var streams: u32 = 0;
    var parsed_dur: u64 = 0;
    var parsed_br: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, VodkaAsfParseHeader(&asf, asf.len, &streams, &parsed_dur, &parsed_br));
    try std.testing.expectEqual(@as(u32, 1), streams);
    try std.testing.expectEqual(@as(u64, 50_000_000), parsed_dur);
    try std.testing.expectEqual(@as(u32, 512_000), parsed_br);
}
