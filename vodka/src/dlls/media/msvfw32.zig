// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msvfw32.dll (x86_64, i386, aarch64).
// From-scratch Video for Windows Installable Compression Manager (ICM) & DrawDib API.

const std = @import("std");
const builtin = @import("builtin");
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn VideoForWindowsVersion() callconv(win_cc) u32 {
    return 0x00010A08;
}

pub export fn ICOpen(fcc_type: u32, fcc_handler: u32, w_mode: u32) callconv(win_cc) ?*anyopaque {
    return mc.icOpen(fcc_type, fcc_handler, w_mode);
}

pub export fn ICOpenFunction(fcc_type: u32, fcc_handler: u32, w_mode: u32, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return mc.icOpen(fcc_type, fcc_handler, w_mode);
}

pub export fn ICClose(hic: ?*anyopaque) callconv(win_cc) isize {
    return mc.icClose(hic);
}

pub export fn ICInfo(fcc_type: u32, fcc_handler: u32, lpicinfo: ?*mc.IcInfoStruct) callconv(win_cc) i32 {
    if (fcc_type != 0 and fcc_type != mc.FOURCC_VIDC) return 0;
    const info = lpicinfo orelse return 0;
    if (fcc_handler == 0) return if (mc.fillCodecIcInfo(mc.FOURCC_MRLE, info)) 1 else 0;
    if (fcc_handler == 1) return if (mc.fillCodecIcInfo(mc.FOURCC_CVID, info)) 1 else 0;
    if (fcc_handler == 2) return if (mc.fillCodecIcInfo(mc.FOURCC_MSVC, info)) 1 else 0;
    return if (mc.fillCodecIcInfo(fcc_handler, info)) 1 else 0;
}

pub export fn ICGetInfo(hic: ?*anyopaque, lpicinfo: ?*mc.IcInfoStruct, cb: u32) callconv(win_cc) isize {
    const info = lpicinfo orelse return 0;
    return mc.icSendMessage(hic, mc.ICM_GETINFO, @intFromPtr(info), cb);
}

pub export fn ICSendMessage(hic: ?*anyopaque, msg: u32, dw1: usize, dw2: usize) callconv(win_cc) isize {
    return mc.icSendMessage(hic, msg, dw1, dw2);
}

pub export fn ICLocate(fcc_type: u32, fcc_handler: u32, _: ?*const mc.BitmapInfoHeader, _: ?*const mc.BitmapInfoHeader, w_flags: u16) callconv(win_cc) ?*anyopaque {
    return mc.icOpen(fcc_type, fcc_handler, w_flags);
}

pub export fn ICCompress(
    hic: ?*anyopaque,
    _: u32,
    _: ?*const mc.BitmapInfoHeader,
    _: ?*anyopaque,
    _: ?*const mc.BitmapInfoHeader,
    _: ?*const anyopaque,
    _: ?*u32,
    _: ?*u32,
    _: i32,
    _: u32,
    _: u32,
    _: ?*const mc.BitmapInfoHeader,
    _: ?*const anyopaque,
) callconv(win_cc) u32 {
    if (hic == null) return @bitCast(@as(i32, @intCast(mc.ICERR_BADHANDLE)));
    return 0;
}

pub export fn ICDecompress(
    hic: ?*anyopaque,
    dw_flags: u32,
    lpbi_format: ?*const mc.BitmapInfoHeader,
    lp_data: ?[*]const u8,
    lpbi: ?*const mc.BitmapInfoHeader,
    lp_bits: ?[*]u8,
) callconv(win_cc) u32 {
    var params = mc.IcDecompressParams{
        .dwFlags = dw_flags,
        .lpbiInput = lpbi_format,
        .lpInput = lp_data,
        .lpbiOutput = lpbi,
        .lpOutput = lp_bits,
    };
    const res = mc.icSendMessage(hic, mc.ICM_DECOMPRESS, @intFromPtr(&params), @sizeOf(mc.IcDecompressParams));
    return @bitCast(@as(i32, @intCast(res)));
}

pub export fn ICDecompressEx(
    hic: ?*anyopaque,
    dw_flags: u32,
    lpbi_src: ?*const mc.BitmapInfoHeader,
    lp_src: ?[*]const u8,
    _: i32,
    _: i32,
    _: i32,
    _: i32,
    lpbi_dst: ?*const mc.BitmapInfoHeader,
    lp_dst: ?[*]u8,
    _: i32,
    _: i32,
    _: i32,
    _: i32,
) callconv(win_cc) isize {
    var params = mc.IcDecompressParams{
        .dwFlags = dw_flags,
        .lpbiInput = lpbi_src,
        .lpInput = lp_src,
        .lpbiOutput = lpbi_dst,
        .lpOutput = lp_dst,
    };
    return mc.icSendMessage(hic, mc.ICM_DECOMPRESS, @intFromPtr(&params), @sizeOf(mc.IcDecompressParams));
}

pub export fn ICGetDisplayFormat(hic: ?*anyopaque, lpbi_in: ?*const mc.BitmapInfoHeader, lpbi_out: ?*mc.BitmapInfoHeader, _: i32, dx: i32, dy: i32) callconv(win_cc) ?*anyopaque {
    if (lpbi_in) |in_h| {
        if (lpbi_out) |out_h| {
            out_h.* = in_h.*;
            out_h.biCompression = 0;
            if (dx > 0) out_h.biWidth = dx;
            if (dy > 0) out_h.biHeight = dy;
        }
    }
    return hic;
}

pub export fn DrawDibOpen() callconv(win_cc) ?*anyopaque {
    return mc.drawDibOpen();
}

pub export fn DrawDibClose(hdd: ?*anyopaque) callconv(win_cc) i32 {
    return mc.drawDibClose(hdd);
}

pub export fn DrawDibBegin(hdd: ?*anyopaque, _: usize, dx_dst: i32, dy_dst: i32, _: ?*const mc.BitmapInfoHeader, _: i32, _: i32, _: u32) callconv(win_cc) i32 {
    const raw = hdd orelse return 0;
    const h: *mc.DrawDibHandle = @ptrCast(@alignCast(raw));
    h.begun = true;
    h.width = dx_dst;
    h.height = dy_dst;
    return 1;
}

pub export fn DrawDibDraw(
    hdd: ?*anyopaque,
    _: usize,
    _: i32,
    _: i32,
    dx_dst: i32,
    dy_dst: i32,
    _: ?*const mc.BitmapInfoHeader,
    _: ?*const anyopaque,
    _: i32,
    _: i32,
    _: i32,
    _: i32,
    _: u32,
) callconv(win_cc) i32 {
    const raw = hdd orelse return 0;
    const h: *mc.DrawDibHandle = @ptrCast(@alignCast(raw));
    h.width = dx_dst;
    h.height = dy_dst;
    h.draw_count += 1;
    return 1;
}

pub export fn DrawDibEnd(hdd: ?*anyopaque) callconv(win_cc) i32 {
    const raw = hdd orelse return 0;
    const h: *mc.DrawDibHandle = @ptrCast(@alignCast(raw));
    h.begun = false;
    return 1;
}

pub export fn DrawDibStart(_: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn DrawDibStop(_: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn DrawDibProfileDisplay(_: ?*const mc.BitmapInfoHeader) callconv(win_cc) u32 {
    return 0x0000000F;
}

test "Vodka PE msvfw32 ICOpen, ICDecompress (RLE8), DrawDib, and version" {
    try std.testing.expectEqual(@as(u32, 0x00010A08), VideoForWindowsVersion());

    var info: mc.IcInfoStruct = .{};
    try std.testing.expectEqual(@as(i32, 1), ICInfo(mc.FOURCC_VIDC, mc.FOURCC_MRLE, &info));
    try std.testing.expectEqual(mc.FOURCC_MRLE, info.fccHandler);

    const hic = ICOpen(mc.FOURCC_VIDC, mc.FOURCC_MRLE, 2);
    try std.testing.expect(hic != null);
    defer _ = ICClose(hic);

    const rle = [_]u8{ 4, 0x77, 0, 1 };
    var out_pix: [4]u8 = @splat(0);
    const bi_in = mc.BitmapInfoHeader{ .biWidth = 4, .biHeight = 1, .biBitCount = 8, .biCompression = 1, .biSizeImage = rle.len };
    const bi_out = mc.BitmapInfoHeader{ .biWidth = 4, .biHeight = 1, .biBitCount = 8, .biCompression = 0, .biSizeImage = out_pix.len };
    try std.testing.expectEqual(@as(u32, 0), ICDecompress(hic, 0, &bi_in, &rle, &bi_out, &out_pix));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x77, 0x77, 0x77, 0x77 }, &out_pix);

    const hdd = DrawDibOpen();
    try std.testing.expect(hdd != null);
    try std.testing.expectEqual(@as(i32, 1), DrawDibDraw(hdd, 0, 0, 0, 320, 240, &bi_out, &out_pix, 0, 0, 4, 1, 0));
    try std.testing.expectEqual(@as(i32, 1), DrawDibClose(hdd));
}
