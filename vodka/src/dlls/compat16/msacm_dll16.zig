// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msacm.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Audio Compression Manager (ACM16).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_next_acm_stream = std.atomic.Value(u32).init(0x5100);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllEntryPoint16(_: u32, _: u16, _: u16, _: u16, _: u32, _: u16) callconv(win_cc) u32 {
    return 1;
}

pub export fn acmGetVersion16() callconv(win_cc) u32 {
    return 0x04000000; // ACM 4.00
}

pub export fn acmMetrics16(_: u16, metric: u16, out_val: ?*u32) callconv(win_cc) u16 {
    if (out_val) |v| {
        v.* = switch (metric) {
            1, 2 => 1, // ACM_METRIC_COUNT_DRIVERS / CODECS
            50 => 18, // ACM_METRIC_MAX_SIZE_FORMAT (sizeof WAVEFORMATEX)
            51 => 40, // ACM_METRIC_MAX_SIZE_FILTER
            else => 0,
        };
    }
    return 0;
}

pub export fn acmDriverEnum16(_: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn acmDriverOpen16(out_h: ?*u16, _: u16, _: u32) callconv(win_cc) u16 {
    if (out_h) |h| h.* = 0x5001;
    return 0;
}

pub export fn acmDriverClose16(_: u16, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn acmDriverDetails16(_: u16, _: ?*anyopaque, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn acmFormatSuggest16(_: u16, _: ?*const anyopaque, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn acmStreamOpen16(out_h: ?*u16, _: u16, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: u32, _: u32, _: u32) callconv(win_cc) u16 {
    if (out_h) |h| h.* = @truncate(g_next_acm_stream.fetchAdd(1, .monotonic));
    return 0;
}

pub export fn acmStreamClose16(_: u16, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn acmStreamSize16(_: u16, src_bytes: u32, out_dst_bytes: ?*u32, _: u32) callconv(win_cc) u16 {
    if (out_dst_bytes) |d| d.* = src_bytes;
    return 0;
}

pub export fn acmStreamPrepareHeader16(_: u16, _: ?*anyopaque, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn acmStreamUnprepareHeader16(_: u16, _: ?*anyopaque, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn acmStreamConvert16(_: u16, _: ?*anyopaque, _: u32) callconv(win_cc) u16 {
    return 0;
}

test "msacm_dll16 version, metrics, and stream open" {
    try std.testing.expectEqual(@as(u32, 0x04000000), acmGetVersion16());
    var sz: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0), acmMetrics16(0, 50, &sz));
    try std.testing.expectEqual(@as(u32, 18), sz);
    var hs: u16 = 0;
    try std.testing.expectEqual(@as(u16, 0), acmStreamOpen16(&hs, 0, null, null, null, 0, 0, 0));
    try std.testing.expect(hs != 0);
}
