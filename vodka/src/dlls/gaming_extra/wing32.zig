// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wing32.dll (x86_64, i386, aarch64).
// From-scratch WinG (Windows Games) DIB, DC, palette, and blit library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn WinGCreateDC() callconv(win_cc) usize {
    return core.wingCreateDCImpl();
}

pub export fn WinGRecommendDIBFormat(hdr: ?*core.BitmapInfoHeader) callconv(win_cc) DllBool {
    return core.wingRecommendDIBFormatImpl(hdr);
}

pub export fn WinGCreateBitmap(hdc: usize, hdr: ?*const core.BitmapInfoHeader, out_bits: ?*?*anyopaque) callconv(win_cc) usize {
    return core.wingCreateBitmapImpl(hdc, hdr, out_bits);
}

pub export fn WinGGetDIBPointer(hbm: usize, out_hdr: ?*core.BitmapInfoHeader) callconv(win_cc) ?*anyopaque {
    return core.wingGetDIBPointerImpl(hbm, out_hdr);
}

pub export fn WinGGetDIBColorTable(hdc: usize, start: u32, count: u32, out_colors: ?[*]core.RgbQuad) callconv(win_cc) u32 {
    return core.wingGetDIBColorTableImpl(hdc, start, count, out_colors);
}

pub export fn WinGSetDIBColorTable(hdc: usize, start: u32, count: u32, in_colors: ?[*]const core.RgbQuad) callconv(win_cc) u32 {
    return core.wingSetDIBColorTableImpl(hdc, start, count, in_colors);
}

pub export fn WinGCreateHalftonePalette() callconv(win_cc) usize {
    return core.wingCreateHalftonePaletteImpl();
}

pub export fn WinGCreateHalftoneBrush(_: usize, _: u32, _: i32) callconv(win_cc) usize {
    return core.wingCreateHalftoneBrushImpl();
}

pub export fn WinGBitBlt(
    hdc_dst: usize,
    x_dst: i32,
    y_dst: i32,
    w: i32,
    h: i32,
    hdc_src: usize,
    x_src: i32,
    y_src: i32,
) callconv(win_cc) DllBool {
    return core.wingBitBltImpl(hdc_dst, x_dst, y_dst, w, h, hdc_src, x_src, y_src);
}

pub export fn WinGStretchBlt(
    hdc_dst: usize,
    x_dst: i32,
    y_dst: i32,
    w_dst: i32,
    h_dst: i32,
    hdc_src: usize,
    x_src: i32,
    y_src: i32,
    w_src: i32,
    h_src: i32,
) callconv(win_cc) DllBool {
    return core.wingStretchBltImpl(hdc_dst, x_dst, y_dst, w_dst, h_dst, hdc_src, x_src, y_src, w_src, h_src);
}

test "wing32 DC, DIB bitmap, palette, and blit operations" {
    core.wingResetAllForTest();
    const dc_src = WinGCreateDC();
    const dc_dst = WinGCreateDC();
    try std.testing.expect(dc_src != 0 and dc_dst != 0);

    var hdr: core.BitmapInfoHeader = .{};
    try std.testing.expectEqual(core.dllTrue(), WinGRecommendDIBFormat(&hdr));
    try std.testing.expectEqual(@as(i32, -1), hdr.biHeight);
    hdr.biWidth = 8;
    hdr.biHeight = -8;
    hdr.biBitCount = 8;

    var bits_src: ?*anyopaque = null;
    var bits_dst: ?*anyopaque = null;
    const bm_src = WinGCreateBitmap(dc_src, &hdr, &bits_src);
    const bm_dst = WinGCreateBitmap(dc_dst, &hdr, &bits_dst);
    try std.testing.expect(bm_src != 0 and bm_dst != 0);
    try std.testing.expectEqual(bits_src, WinGGetDIBPointer(bm_src, null));

    const pal_in = [_]core.RgbQuad{.{ .rgbRed = 0xFF, .rgbGreen = 0x80, .rgbBlue = 0x10 }};
    var pal_out: [1]core.RgbQuad = .{.{}};
    try std.testing.expectEqual(@as(u32, 1), WinGSetDIBColorTable(dc_src, 0, 1, &pal_in));
    try std.testing.expectEqual(@as(u32, 1), WinGGetDIBColorTable(dc_src, 0, 1, &pal_out));
    try std.testing.expectEqual(@as(u8, 0xFF), pal_out[0].rgbRed);

    const ps: [*]u8 = @ptrCast(bits_src.?);
    const pd: [*]u8 = @ptrCast(bits_dst.?);
    ps[3] = 0x7E;
    try std.testing.expectEqual(core.dllTrue(), WinGBitBlt(dc_dst, 0, 0, 8, 8, dc_src, 0, 0));
    try std.testing.expectEqual(@as(u8, 0x7E), pd[3]);
    try std.testing.expect(WinGCreateHalftonePalette() != 0);
    try std.testing.expect(WinGCreateHalftoneBrush(dc_src, 0, 0) != 0);
}
