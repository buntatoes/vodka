// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msvidc32.dll (x86_64, i386, aarch64).
// From-scratch Microsoft Video 1 (MSVC / CRAM) Installable Video Codec DriverProc & block decoder.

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
    return mc.icDispatchMessage(mc.FOURCC_MSVC, msg, lparam1, lparam2);
}

pub export fn VodkaMsvc1Decode8(src: ?[*]const u8, src_len: u32, width: u32, height: u32, dst: ?[*]u8, dst_len: u32) callconv(win_cc) i32 {
    const s = src orelse return mc.E_INVALIDARG;
    const d = dst orelse return mc.E_POINTER;
    return if (mc.decodeMsvc1Frame8(s[0..src_len], width, height, d[0..dst_len]) != null) mc.S_OK else mc.E_FAIL;
}

test "Vodka PE msvidc32 DriverProc and MSVC1 2-color + solid block decode" {
    // 8x4 image = 2 blocks: block 0 solid 0x12, block 1 2-color mask 0x00FF (top 2 rows c1=0xAA, bottom 2 rows c0=0x55)
    const stream = [_]u8{ 0x12, 0x80, 0xFF, 0x00, 0xAA, 0x55 };
    var out: [32]u8 = @splat(0);
    try std.testing.expectEqual(mc.S_OK, VodkaMsvc1Decode8(&stream, stream.len, 8, 4, &out, out.len));
    try std.testing.expectEqual(@as(u8, 0x12), out[0]);
    try std.testing.expectEqual(@as(u8, 0xAA), out[4]);
    try std.testing.expectEqual(@as(u8, 0x55), out[2 * 8 + 4]);
}
