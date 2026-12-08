// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE iccvid.dll (x86_64, i386, aarch64).
// From-scratch Cinepak (CVID) Installable Video Codec DriverProc & frame header parser.

const std = @import("std");
const builtin = @import("builtin");
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DriverProc(_: usize, _: usize, msg: u32, lparam1: usize, lparam2: usize) callconv(win_cc) isize {
    return mc.icDispatchMessage(mc.FOURCC_CVID, msg, lparam1, lparam2);
}

pub export fn VodkaCinepakParseHeader(data: ?[*]const u8, len: u32, p_width: ?*u16, p_height: ?*u16, p_strips: ?*u16) callconv(win_cc) i32 {
    const ptr = data orelse return mc.E_INVALIDARG;
    const hdr = mc.parseCinepakFrameHeader(ptr[0..len]) orelse return mc.E_FAIL;
    if (p_width) |w| w.* = hdr.width;
    if (p_height) |h| h.* = hdr.height;
    if (p_strips) |s| s.* = hdr.strip_count;
    return mc.S_OK;
}

test "Vodka PE iccvid DriverProc ICM_GETINFO and Cinepak header parsing" {
    var info: mc.IcInfoStruct = .{};
    const r = DriverProc(0, 0, mc.ICM_GETINFO, @intFromPtr(&info), @sizeOf(mc.IcInfoStruct));
    try std.testing.expectEqual(@as(isize, @sizeOf(mc.IcInfoStruct)), r);
    try std.testing.expectEqual(mc.FOURCC_CVID, info.fccHandler);

    const frame = [_]u8{ 0x00, 0x00, 0x00, 0x30, 0x02, 0x80, 0x01, 0xE0, 0x00, 0x02 };
    var w: u16 = 0;
    var h: u16 = 0;
    var strips: u16 = 0;
    try std.testing.expectEqual(mc.S_OK, VodkaCinepakParseHeader(&frame, frame.len, &w, &h, &strips));
    try std.testing.expectEqual(@as(u16, 640), w);
    try std.testing.expectEqual(@as(u16, 480), h);
    try std.testing.expectEqual(@as(u16, 2), strips);
}
