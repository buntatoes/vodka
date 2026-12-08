// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vodkadmo.dll (x86_64, i386, aarch64).
// From-scratch media demuxer bridge with native vodkadmo_* exports.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn vodkadmo_demuxer_check(mime: ?[*:0]const u8) callconv(.c) i32 {
    return core.vodkaDmoCheckMime(mime);
}

pub export fn vodkadmo_demuxer_create(
    _: ?[*:0]const u16,
    _: ?*const anyopaque,
    _: i64,
    out_handle: ?*i64,
    out_stream_count: ?*u32,
    out_duration: ?*i64,
    _: ?*anyopaque,
) callconv(.c) i32 {
    return core.vodkaDmoCreateDemuxer(out_handle, out_stream_count, out_duration);
}

pub export fn vodkadmo_demuxer_destroy(handle_ptr: ?*i64) callconv(.c) i32 {
    return core.vodkaDmoDestroyDemuxer(handle_ptr);
}

pub export fn vodkadmo_demuxer_read(_: i64, out_stream: ?*u32, _: ?*anyopaque, out_eos: ?*i32) callconv(.c) i32 {
    if (out_stream) |s| s.* = 0;
    if (out_eos) |e| e.* = 1;
    return core.S_FALSE;
}

pub export fn vodkadmo_demuxer_seek(handle: i64, pos_hns: i64) callconv(.c) i32 {
    return core.vodkaDmoSeekDemuxer(handle, pos_hns);
}

pub export fn vodkadmo_demuxer_stream_lang(handle: i64, stream_idx: u32, buf: ?[*]u8, len: u32) callconv(.c) i32 {
    return core.vodkaDmoStreamLang(handle, stream_idx, buf, len);
}

pub export fn vodkadmo_demuxer_stream_name(handle: i64, stream_idx: u32, buf: ?[*]u8, len: u32) callconv(.c) i32 {
    return core.vodkaDmoStreamName(handle, stream_idx, buf, len);
}

pub export fn vodkadmo_demuxer_stream_type(_: i64, _: u32, out_major: ?*core.Guid, _: ?*anyopaque) callconv(.c) i32 {
    if (out_major) |g| g.* = core.IID_IUnknown;
    return core.S_OK;
}

test "vodkadmo mime check and demuxer lifecycle" {
    try std.testing.expectEqual(core.S_OK, vodkadmo_demuxer_check("video/mp4"));
    try std.testing.expectEqual(core.S_FALSE, vodkadmo_demuxer_check("application/unknown"));

    var handle: i64 = 0;
    var streams: u32 = 0;
    var dur: i64 = -1;
    try std.testing.expectEqual(core.S_OK, vodkadmo_demuxer_create(null, null, 0, &handle, &streams, &dur, null));
    try std.testing.expect(handle != 0);
    try std.testing.expectEqual(@as(u32, 1), streams);
    try std.testing.expectEqual(core.S_OK, vodkadmo_demuxer_seek(handle, 1000));

    var lang: [16]u8 = @splat(0);
    try std.testing.expectEqual(core.S_OK, vodkadmo_demuxer_stream_lang(handle, 0, &lang, 16));
    try std.testing.expectEqualStrings("eng", std.mem.sliceTo(&lang, 0));
    try std.testing.expectEqual(core.S_OK, vodkadmo_demuxer_destroy(&handle));
    try std.testing.expectEqual(@as(i64, 0), handle);
}
