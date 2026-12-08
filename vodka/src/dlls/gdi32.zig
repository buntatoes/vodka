// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE gdi32.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// Full from-scratch GDI32 device contexts, stock/GDI objects, software DIB rasterizer,
// BitBlt/StretchBlt/PatBlt, primitives, text metrics/rendering, regions, and OpenGL PFD
// wired to win/win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win/win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Device Contexts & Object Selection
// ============================================================================

pub export fn CreateCompatibleDC(hdc: usize) callconv(win_cc) usize {
    return core.createCompatibleDC(hdc);
}

pub export fn CreateDCA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) usize {
    return core.createDC();
}

pub export fn CreateDCW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) usize {
    return core.createDC();
}

pub export fn DeleteDC(hdc: usize) callconv(win_cc) i32 {
    return core.deleteDC(hdc);
}

pub export fn SaveDC(hdc: usize) callconv(win_cc) i32 {
    return core.saveDC(hdc);
}

pub export fn RestoreDC(hdc: usize, saved: i32) callconv(win_cc) i32 {
    return core.restoreDC(hdc, saved);
}

pub export fn SelectObject(hdc: usize, obj: usize) callconv(win_cc) usize {
    return core.selectObject(hdc, obj);
}

pub export fn DeleteObject(obj: usize) callconv(win_cc) i32 {
    return core.deleteObject(obj);
}

pub export fn GetStockObject(idx: i32) callconv(win_cc) usize {
    return core.getStockObject(idx);
}

pub export fn GetObjectA(h: usize, cb: i32, pv: ?*anyopaque) callconv(win_cc) i32 {
    return core.getObjectA(h, cb, pv);
}

pub export fn GetObjectW(h: usize, cb: i32, pv: ?*anyopaque) callconv(win_cc) i32 {
    return core.getObjectW(h, cb, pv);
}

pub export fn GetObjectType(h: usize) callconv(win_cc) u32 {
    return core.getObjectType(h);
}

// ============================================================================
// Brushes, Pens, Fonts, Bitmaps & DIBs
// ============================================================================

pub export fn CreateSolidBrush(color: u32) callconv(win_cc) usize {
    return core.createSolidBrush(color);
}

pub export fn CreatePen(style: i32, width: i32, color: u32) callconv(win_cc) usize {
    return core.createPen(style, width, color);
}

pub export fn CreateFontA(
    height: i32,
    _: i32,
    _: i32,
    _: i32,
    weight: i32,
    italic: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    face: ?[*:0]const u8,
) callconv(win_cc) usize {
    const f = if (face) |p| p[0..utf16.lenA(p)] else "Segoe UI";
    return core.createFontAscii(height, weight, if (italic != 0) 1 else 0, f);
}

pub export fn CreateFontW(
    height: i32,
    _: i32,
    _: i32,
    _: i32,
    weight: i32,
    italic: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    face: ?[*:0]const u16,
) callconv(win_cc) usize {
    var abuf: [32]u8 = @splat(0);
    const f = if (face) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else "Segoe UI";
    return core.createFontAscii(height, weight, if (italic != 0) 1 else 0, f);
}

pub export fn CreateFontIndirectA(lf: ?*const core.LOGFONTA) callconv(win_cc) usize {
    const f = lf orelse return 0;
    const len = utf16.lenA(@ptrCast(&f.lfFaceName));
    const n: usize = @min(len, 32);
    return core.createFontAscii(f.lfHeight, f.lfWeight, f.lfItalic, f.lfFaceName[0..n]);
}

pub export fn CreateFontIndirectW(lf: ?*const core.LOGFONTW) callconv(win_cc) usize {
    const f = lf orelse return 0;
    var abuf: [32]u8 = @splat(0);
    var wlen: usize = 0;
    while (wlen < 32 and f.lfFaceName[wlen] != 0) : (wlen += 1) {}
    const n = utf16.utf16ToAsciiBuf(f.lfFaceName[0..wlen], &abuf);
    return core.createFontAscii(f.lfHeight, f.lfWeight, f.lfItalic, abuf[0..n]);
}

pub export fn CreateCompatibleBitmap(_: usize, cx: i32, cy: i32) callconv(win_cc) usize {
    return core.createBitmapSurface(cx, cy, true, null);
}

pub export fn CreateDIBSection(
    _: usize,
    pbmi: ?*const core.BITMAPINFO,
    _: u32,
    ppv_bits: ?*?*anyopaque,
    _: usize,
    _: u32,
) callconv(win_cc) usize {
    return core.createDIBSection(pbmi, ppv_bits);
}

pub export fn CreateBitmap(w: i32, h: i32, _: u32, _: u32, bits: ?*const anyopaque) callconv(win_cc) usize {
    const hbmp = core.createBitmapSurface(w, h, true, null);
    if (hbmp != 0 and bits != null and h > 0) {
        _ = core.setDIBits(hbmp, 0, @intCast(h), bits);
    }
    return hbmp;
}

pub export fn GetDIBits(_: usize, hbmp: usize, start: u32, lines: u32, lpv_bits: ?*anyopaque, lpbmi: ?*core.BITMAPINFO, _: u32) callconv(win_cc) i32 {
    return core.getDIBits(hbmp, start, lines, lpv_bits, lpbmi);
}

pub export fn SetDIBits(_: usize, hbmp: usize, start: u32, lines: u32, lpv_bits: ?*const anyopaque, _: ?*const core.BITMAPINFO, _: u32) callconv(win_cc) i32 {
    return core.setDIBits(hbmp, start, lines, lpv_bits);
}

// ============================================================================
// Blitting & 2D Drawing Primitives
// ============================================================================

pub export fn BitBlt(dst: usize, dx: i32, dy: i32, w: i32, h: i32, src: usize, sx: i32, sy: i32, rop: u32) callconv(win_cc) i32 {
    return core.bitBlt(dst, dx, dy, w, h, src, sx, sy, rop);
}

pub export fn StretchBlt(dst: usize, dx: i32, dy: i32, dw: i32, dh: i32, src: usize, sx: i32, sy: i32, sw: i32, sh: i32, rop: u32) callconv(win_cc) i32 {
    return core.stretchBlt(dst, dx, dy, dw, dh, src, sx, sy, sw, sh, rop);
}

pub export fn PatBlt(hdc: usize, x: i32, y: i32, w: i32, h: i32, rop: u32) callconv(win_cc) i32 {
    return core.patBlt(hdc, x, y, w, h, rop);
}

pub export fn SetPixel(hdc: usize, x: i32, y: i32, color: u32) callconv(win_cc) u32 {
    return core.setPixel(hdc, x, y, color);
}

pub export fn GetPixel(hdc: usize, x: i32, y: i32) callconv(win_cc) u32 {
    return core.getPixel(hdc, x, y);
}

pub export fn MoveToEx(hdc: usize, x: i32, y: i32, prev_pt: ?*core.POINT) callconv(win_cc) i32 {
    return core.moveToEx(hdc, x, y, prev_pt);
}

pub export fn LineTo(hdc: usize, x: i32, y: i32) callconv(win_cc) i32 {
    return core.lineTo(hdc, x, y);
}

pub export fn Rectangle(hdc: usize, left: i32, top: i32, right: i32, bottom: i32) callconv(win_cc) i32 {
    return core.rectangle(hdc, left, top, right, bottom);
}

pub export fn Ellipse(hdc: usize, left: i32, top: i32, right: i32, bottom: i32) callconv(win_cc) i32 {
    return core.ellipse(hdc, left, top, right, bottom);
}

pub export fn Polygon(hdc: usize, pts: ?[*]const core.POINT, count: i32) callconv(win_cc) i32 {
    return core.polygon(hdc, pts, count);
}

pub export fn Polyline(hdc: usize, pts: ?[*]const core.POINT, count: i32) callconv(win_cc) i32 {
    return core.polyline(hdc, pts, count);
}

// ============================================================================
// Text & Color State
// ============================================================================

pub export fn SetTextColor(hdc: usize, color: u32) callconv(win_cc) u32 {
    return core.setTextColor(hdc, color);
}

pub export fn GetTextColor(hdc: usize) callconv(win_cc) u32 {
    return core.getTextColor(hdc);
}

pub export fn SetBkColor(hdc: usize, color: u32) callconv(win_cc) u32 {
    return core.setBkColor(hdc, color);
}

pub export fn GetBkColor(hdc: usize) callconv(win_cc) u32 {
    return core.getBkColor(hdc);
}

pub export fn SetBkMode(hdc: usize, mode: i32) callconv(win_cc) i32 {
    return core.setBkMode(hdc, mode);
}

pub export fn TextOutA(hdc: usize, x: i32, y: i32, text: ?[*]const u8, count: i32) callconv(win_cc) i32 {
    const p = text orelse return 0;
    if (count <= 0) return 1;
    return core.textOutAscii(hdc, x, y, p[0..@intCast(count)]);
}

pub export fn TextOutW(hdc: usize, x: i32, y: i32, text: ?[*]const u16, count: i32) callconv(win_cc) i32 {
    const p = text orelse return 0;
    if (count <= 0) return 1;
    var abuf: [128]u8 = @splat(0);
    const n: usize = @min(@as(usize, @intCast(count)), abuf.len - 1);
    const converted = utf16.utf16ToAsciiBuf(p[0..n], &abuf);
    return core.textOutAscii(hdc, x, y, abuf[0..converted]);
}

pub export fn ExtTextOutA(hdc: usize, x: i32, y: i32, _: u32, _: ?*const core.RECT, text: ?[*]const u8, count: u32, _: ?[*]const i32) callconv(win_cc) i32 {
    return TextOutA(hdc, x, y, text, @intCast(count));
}

pub export fn ExtTextOutW(hdc: usize, x: i32, y: i32, _: u32, _: ?*const core.RECT, text: ?[*]const u16, count: u32, _: ?[*]const i32) callconv(win_cc) i32 {
    return TextOutW(hdc, x, y, text, @intCast(count));
}

pub export fn GetTextMetricsA(hdc: usize, tm: ?*core.TEXTMETRICA) callconv(win_cc) i32 {
    return core.getTextMetricsA(hdc, tm);
}

pub export fn GetTextMetricsW(hdc: usize, tm: ?*core.TEXTMETRICW) callconv(win_cc) i32 {
    return core.getTextMetricsW(hdc, tm);
}

pub export fn GetTextExtentPoint32A(hdc: usize, _: ?[*]const u8, count: i32, sz: ?*core.SIZE) callconv(win_cc) i32 {
    return core.getTextExtent(hdc, count, sz);
}

pub export fn GetTextExtentPoint32W(hdc: usize, _: ?[*]const u16, count: i32, sz: ?*core.SIZE) callconv(win_cc) i32 {
    return core.getTextExtent(hdc, count, sz);
}

// ============================================================================
// Regions, Device Caps, Flush, OpenGL Pixel Formats
// ============================================================================

pub export fn CreateRectRgn(left: i32, top: i32, right: i32, bottom: i32) callconv(win_cc) usize {
    return core.createRectRgn(left, top, right, bottom);
}

pub export fn CombineRgn(dst: usize, src1: usize, src2: usize, mode: i32) callconv(win_cc) i32 {
    return core.combineRgn(dst, src1, src2, mode);
}

pub export fn PtInRegion(hrgn: usize, x: i32, y: i32) callconv(win_cc) i32 {
    return core.ptInRegion(hrgn, x, y);
}

pub export fn SelectClipRgn(hdc: usize, hrgn: usize) callconv(win_cc) i32 {
    return core.selectClipRgn(hdc, hrgn);
}

pub export fn GetDeviceCaps(hdc: usize, index: i32) callconv(win_cc) i32 {
    return core.getDeviceCaps(hdc, index);
}

pub export fn GdiFlush() callconv(win_cc) i32 {
    return 1;
}

pub export fn ChoosePixelFormat(hdc: usize, ppfd: ?*const core.PIXELFORMATDESCRIPTOR) callconv(win_cc) i32 {
    return core.choosePixelFormat(hdc, ppfd);
}

pub export fn DescribePixelFormat(hdc: usize, format: i32, nbytes: u32, ppfd: ?*core.PIXELFORMATDESCRIPTOR) callconv(win_cc) i32 {
    return core.describePixelFormat(hdc, format, nbytes, ppfd);
}

pub export fn SetPixelFormat(hdc: usize, format: i32, ppfd: ?*const core.PIXELFORMATDESCRIPTOR) callconv(win_cc) i32 {
    return core.setPixelFormat(hdc, format, ppfd);
}

pub export fn GetPixelFormat(hdc: usize) callconv(win_cc) i32 {
    return core.getPixelFormat(hdc);
}

pub export fn SwapBuffers(hdc: usize) callconv(win_cc) i32 {
    return core.swapBuffers(hdc);
}

// ============================================================================
// Tests (Preserving existing test + full GDI32 rasterizer/region/PFD tests)
// ============================================================================

test "Vodka PE gdi32 stock object handles" {
    try std.testing.expectEqual(@as(usize, 0x80000004), GetStockObject(4));
}

test "Vodka PE gdi32 DIB rasterization, primitives, SaveDC/RestoreDC, and PFD" {
    const dc = CreateCompatibleDC(0);
    defer _ = DeleteDC(dc);
    var bmi = core.BITMAPINFO{};
    bmi.bmiHeader.biWidth = 32;
    bmi.bmiHeader.biHeight = -32;
    var bits: ?*anyopaque = null;
    const bmp = CreateDIBSection(dc, &bmi, 0, &bits, 0, 0);
    defer _ = DeleteObject(bmp);
    try std.testing.expect(bmp != 0 and bits != null);
    _ = SelectObject(dc, bmp);

    const saved = SaveDC(dc);
    try std.testing.expect(saved > 0);
    _ = SetTextColor(dc, 0x00112233);
    try std.testing.expectEqual(@as(u32, 0x00112233), GetTextColor(dc));
    try std.testing.expectEqual(@as(i32, 1), RestoreDC(dc, -1));
    try std.testing.expectEqual(@as(u32, 0x00000000), GetTextColor(dc));

    const pen = CreatePen(0, 1, 0x0000FF00);
    defer _ = DeleteObject(pen);
    _ = SelectObject(dc, pen);
    _ = MoveToEx(dc, 0, 0, null);
    _ = LineTo(dc, 10, 0);
    try std.testing.expectEqual(@as(u32, 0x0000FF00), GetPixel(dc, 5, 0));

    var sz = core.SIZE{};
    try std.testing.expectEqual(@as(i32, 1), GetTextExtentPoint32A(dc, "Vodka", 5, &sz));
    try std.testing.expect(sz.cx > 0 and sz.cy > 0);

    var pfd = core.PIXELFORMATDESCRIPTOR{};
    const fmt = ChoosePixelFormat(dc, &pfd);
    try std.testing.expectEqual(@as(i32, 1), fmt);
    try std.testing.expectEqual(@as(i32, 1), SetPixelFormat(dc, fmt, &pfd));
    try std.testing.expectEqual(@as(i32, 1), GetPixelFormat(dc));
    try std.testing.expectEqual(@as(i32, 1), SwapBuffers(dc));
}
