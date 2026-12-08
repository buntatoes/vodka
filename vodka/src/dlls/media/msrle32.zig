// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msrle32.dll (x86_64, i386, aarch64).
// From-scratch Microsoft RLE8 / RLE4 Installable Video Codec DriverProc & decompressor.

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
    return mc.icDispatchMessage(mc.FOURCC_MRLE, msg, lparam1, lparam2);
}

pub export fn VodkaRle8Decompress(src: ?[*]const u8, src_len: u32, width: u32, height: u32, dst: ?[*]u8, dst_len: u32) callconv(win_cc) i32 {
    const s = src orelse return mc.E_INVALIDARG;
    const d = dst orelse return mc.E_POINTER;
    return if (mc.decompressRle8(s[0..src_len], width, height, d[0..dst_len])) mc.S_OK else mc.E_FAIL;
}

pub export fn VodkaRle4Decompress(src: ?[*]const u8, src_len: u32, width: u32, height: u32, dst: ?[*]u8, dst_len: u32) callconv(win_cc) i32 {
    const s = src orelse return mc.E_INVALIDARG;
    const d = dst orelse return mc.E_POINTER;
    return if (mc.decompressRle4(s[0..src_len], width, height, d[0..dst_len])) mc.S_OK else mc.E_FAIL;
}

test "Vodka PE msrle32 DriverProc and RLE8/RLE4 decompression" {
    const rle8 = [_]u8{ 2, 0x33, 2, 0x44, 0, 1 };
    var out8: [4]u8 = @splat(0);
    try std.testing.expectEqual(mc.S_OK, VodkaRle8Decompress(&rle8, rle8.len, 4, 1, &out8, out8.len));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x33, 0x33, 0x44, 0x44 }, &out8);

    const rle4 = [_]u8{ 4, 0x5E, 0, 1 };
    var out4: [4]u8 = @splat(0);
    try std.testing.expectEqual(mc.S_OK, VodkaRle4Decompress(&rle4, rle4.len, 4, 1, &out4, out4.len));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 5, 14, 5, 14 }, &out4);

    var info: mc.IcInfoStruct = .{};
    try std.testing.expectEqual(@as(isize, @sizeOf(mc.IcInfoStruct)), DriverProc(0, 0, mc.ICM_GETINFO, @intFromPtr(&info), @sizeOf(mc.IcInfoStruct)));
}
