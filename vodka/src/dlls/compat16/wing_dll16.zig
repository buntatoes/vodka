// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wing.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit WinG High-Speed DIB Graphics Library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const BITMAPINFOHEADER16 = extern struct {
    biSize: u32,
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16,
    biBitCount: u16,
    biCompression: u32,
    biSizeImage: u32,
    biXPelsPerMeter: i32,
    biYPelsPerMeter: i32,
    biClrUsed: u32,
    biClrImportant: u32,
};

var g_wing_palette: [256]u32 = @splat(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn WinGCreateDC16() callconv(win_cc) u16 {
    return core.createDC16();
}

pub export fn WinGRecommendDIBFormat16(bmi: ?*BITMAPINFOHEADER16) callconv(win_cc) u16 {
    const hdr = bmi orelse return 0;
    hdr.* = .{
        .biSize = @sizeOf(BITMAPINFOHEADER16),
        .biWidth = 320,
        .biHeight = -240, // Top-down DIB
        .biPlanes = 1,
        .biBitCount = 8,
        .biCompression = 0,
        .biSizeImage = 0,
        .biXPelsPerMeter = 0,
        .biYPelsPerMeter = 0,
        .biClrUsed = 256,
        .biClrImportant = 0,
    };
    return 1;
}

pub export fn WinGCreateBitmap16(_: u16, bmi: ?*const BITMAPINFOHEADER16, out_bits: ?*u32) callconv(win_cc) u16 {
    const w: i16 = if (bmi) |b| @intCast(@min(@abs(b.biWidth), 1024)) else 64;
    const h: i16 = if (bmi) |b| @intCast(@min(@abs(b.biHeight), 1024)) else 64;
    const bpp: u16 = if (bmi) |b| b.biBitCount else 8;
    const hbm = core.createGdiObject16(.bitmap, 0, w, h, bpp);
    if (out_bits) |p| {
        const mem = core.globalAlloc16(core.GMEM_FIXED | core.GMEM_ZEROINIT, 1024);
        p.* = if (mem != 0) core.globalLock16(mem) else 0;
    }
    return hbm;
}

pub export fn WinGGetDIBPointer16(_: u16, _: ?*BITMAPINFOHEADER16) callconv(win_cc) u32 {
    return 0;
}

pub export fn WinGGetDIBColorTable16(_: u16, start: u16, count: u16, out_colors: ?[*]u32) callconv(win_cc) u16 {
    const dst = out_colors orelse return 0;
    if (start >= 256) return 0;
    const n: usize = @min(@as(usize, count), 256 - @as(usize, start));
    @memcpy(dst[0..n], g_wing_palette[start .. start + n]);
    return @intCast(n);
}

pub export fn WinGSetDIBColorTable16(_: u16, start: u16, count: u16, colors: ?[*]const u32) callconv(win_cc) u16 {
    const src = colors orelse return 0;
    if (start >= 256) return 0;
    const n: usize = @min(@as(usize, count), 256 - @as(usize, start));
    @memcpy(g_wing_palette[start .. start + n], src[0..n]);
    return @intCast(n);
}

pub export fn WinGCreateHalfTonePalette16() callconv(win_cc) u16 {
    return core.createGdiObject16(.palette, 0, 256, 0, 8);
}

pub export fn WinGCreateHalfToneBrush16(_: u16, color: u32, _: u16) callconv(win_cc) u16 {
    return core.createGdiObject16(.brush, color, 0, 0, 0);
}

pub export fn WinGBitBlt16(hdc_dst: u16, _: i16, _: i16, _: i16, _: i16, _: u16, _: i16, _: i16) callconv(win_cc) u16 {
    return if (hdc_dst != 0) 1 else 0;
}

pub export fn WinGStretchBlt16(hdc_dst: u16, _: i16, _: i16, _: i16, _: i16, _: u16, _: i16, _: i16, _: i16, _: i16) callconv(win_cc) u16 {
    return if (hdc_dst != 0) 1 else 0;
}

test "wing_dll16 DC, recommended DIB format, and color table" {
    const hdc = WinGCreateDC16();
    try std.testing.expect(hdc != 0);
    var bmi: BITMAPINFOHEADER16 = undefined;
    try std.testing.expectEqual(@as(u16, 1), WinGRecommendDIBFormat16(&bmi));
    try std.testing.expectEqual(@as(u16, 8), bmi.biBitCount);

    const pal = [_]u32{ 0x00102030, 0x00405060 };
    try std.testing.expectEqual(@as(u16, 2), WinGSetDIBColorTable16(hdc, 0, 2, &pal));
    var pal_out: [2]u32 = undefined;
    try std.testing.expectEqual(@as(u16, 2), WinGGetDIBColorTable16(hdc, 0, 2, &pal_out));
    try std.testing.expectEqual(@as(u32, 0x00405060), pal_out[1]);
}
