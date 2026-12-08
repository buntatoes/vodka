// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE gdi.exe16 (x86_64, i386, aarch64).
// From-scratch 16-bit GDI subsystem: DC state, stock & user objects (pens,
// brushes, fonts, bitmaps, regions), device caps, and drawing primitives.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CreateDC16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) u16 {
    return core.createDC16();
}

pub export fn CreateCompatibleDC16(_: u16) callconv(win_cc) u16 {
    return core.createDC16();
}

pub export fn DeleteDC16(hdc: u16) callconv(win_cc) u16 {
    return core.deleteDC16(hdc);
}

pub export fn SaveDC16(hdc: u16) callconv(win_cc) i16 {
    const dc = core.findDC16(hdc) orelse return 0;
    dc.save_depth += 1;
    return dc.save_depth;
}

pub export fn RestoreDC16(hdc: u16, saved: i16) callconv(win_cc) u16 {
    const dc = core.findDC16(hdc) orelse return 0;
    if (saved < 0) {
        dc.save_depth = @max(dc.save_depth + saved, @as(i16, 0));
    } else if (saved > 0 and saved <= dc.save_depth) {
        dc.save_depth = saved - 1;
    }
    return 1;
}

pub export fn GetStockObject16(idx: i16) callconv(win_cc) u16 {
    if (idx < 0 or idx > 16) return 0;
    return 0x8000 + @as(u16, @intCast(idx));
}

pub export fn CreatePen16(_: i16, width: i16, color: u32) callconv(win_cc) u16 {
    return core.createGdiObject16(.pen, color, width, 0, 0);
}

pub export fn CreateSolidBrush16(color: u32) callconv(win_cc) u16 {
    return core.createGdiObject16(.brush, color, 0, 0, 0);
}

pub export fn CreateHatchBrush16(_: u16, color: u32) callconv(win_cc) u16 {
    return core.createGdiObject16(.brush, color, 0, 0, 0);
}

pub export fn CreateBitmap16(w: u16, h: u16, _: u16, bpp: u16, _: ?*const anyopaque) callconv(win_cc) u16 {
    return core.createGdiObject16(.bitmap, 0, @intCast(@min(w, 32767)), @intCast(@min(h, 32767)), bpp);
}

pub export fn CreateCompatibleBitmap16(_: u16, w: u16, h: u16) callconv(win_cc) u16 {
    return core.createGdiObject16(.bitmap, 0, @intCast(@min(w, 32767)), @intCast(@min(h, 32767)), 32);
}

pub export fn CreateFont16(
    h: i16,
    w: i16,
    _: i16,
    _: i16,
    _: i16,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: ?[*:0]const u8,
) callconv(win_cc) u16 {
    return core.createGdiObject16(.font, 0, w, h, 0);
}

pub export fn CreateRectRgn16(l: i16, t: i16, r: i16, b: i16) callconv(win_cc) u16 {
    return core.createGdiObject16(.region, 0, r -| l, b -| t, 0);
}

pub export fn SelectObject16(hdc: u16, hobj: u16) callconv(win_cc) u16 {
    return core.selectObject16(hdc, hobj);
}

pub export fn DeleteObject16(hobj: u16) callconv(win_cc) u16 {
    return core.deleteGdiObject16(hobj);
}

pub export fn GetDeviceCaps16(hdc: u16, cap: i16) callconv(win_cc) i16 {
    return core.getDeviceCaps16(hdc, cap);
}

pub export fn SetBkColor16(hdc: u16, color: u32) callconv(win_cc) u32 {
    const dc = core.findDC16(hdc) orelse return 0xFFFFFFFF;
    const prev = dc.bk_color;
    dc.bk_color = color;
    return prev;
}

pub export fn GetBkColor16(hdc: u16) callconv(win_cc) u32 {
    const dc = core.findDC16(hdc) orelse return 0;
    return dc.bk_color;
}

pub export fn SetTextColor16(hdc: u16, color: u32) callconv(win_cc) u32 {
    const dc = core.findDC16(hdc) orelse return 0xFFFFFFFF;
    const prev = dc.text_color;
    dc.text_color = color;
    return prev;
}

pub export fn GetTextColor16(hdc: u16) callconv(win_cc) u32 {
    const dc = core.findDC16(hdc) orelse return 0;
    return dc.text_color;
}

pub export fn SetBkMode16(hdc: u16, mode: u16) callconv(win_cc) u16 {
    const dc = core.findDC16(hdc) orelse return 0;
    const prev = dc.bk_mode;
    dc.bk_mode = mode;
    return prev;
}

pub export fn SetMapMode16(hdc: u16, mode: u16) callconv(win_cc) u16 {
    const dc = core.findDC16(hdc) orelse return 0;
    const prev = dc.map_mode;
    dc.map_mode = mode;
    return prev;
}

pub export fn SetROP216(hdc: u16, rop: u16) callconv(win_cc) u16 {
    const dc = core.findDC16(hdc) orelse return 0;
    const prev = dc.rop2;
    dc.rop2 = rop;
    return prev;
}

pub export fn MoveTo16(hdc: u16, x: i16, y: i16) callconv(win_cc) u32 {
    const dc = core.findDC16(hdc) orelse return 0;
    const prev = (@as(u32, @as(u16, @bitCast(dc.cur_y))) << 16) | @as(u16, @bitCast(dc.cur_x));
    dc.cur_x = x;
    dc.cur_y = y;
    return prev;
}

pub export fn LineTo16(hdc: u16, x: i16, y: i16) callconv(win_cc) u16 {
    const dc = core.findDC16(hdc) orelse return 0;
    dc.cur_x = x;
    dc.cur_y = y;
    return 1;
}

pub export fn Rectangle16(hdc: u16, _: i16, _: i16, _: i16, _: i16) callconv(win_cc) u16 {
    return if (core.findDC16(hdc) != null) 1 else 0;
}

pub export fn BitBlt16(hdc: u16, _: i16, _: i16, _: i16, _: i16, _: u16, _: i16, _: i16, _: u32) callconv(win_cc) u16 {
    return if (core.findDC16(hdc) != null) 1 else 0;
}

pub export fn StretchBlt16(hdc: u16, _: i16, _: i16, _: i16, _: i16, _: u16, _: i16, _: i16, _: i16, _: i16, _: u32) callconv(win_cc) u16 {
    return if (core.findDC16(hdc) != null) 1 else 0;
}

pub export fn TextOut16(hdc: u16, _: i16, _: i16, _: ?[*:0]const u8, _: u16) callconv(win_cc) u16 {
    return if (core.findDC16(hdc) != null) 1 else 0;
}

test "gdi_exe16 DC state, stock/user objects, and device caps" {
    const hdc = CreateCompatibleDC16(0);
    try std.testing.expect(hdc != 0);
    try std.testing.expectEqual(@as(i16, 1024), GetDeviceCaps16(hdc, 8));
    try std.testing.expectEqual(@as(i16, 96), GetDeviceCaps16(hdc, 88));

    const brush = CreateSolidBrush16(0x00112233);
    try std.testing.expect(brush != 0);
    const old_brush = SelectObject16(hdc, brush);
    try std.testing.expect(old_brush != 0);
    try std.testing.expectEqual(brush, SelectObject16(hdc, old_brush));
    try std.testing.expectEqual(@as(u16, 1), DeleteObject16(brush));

    _ = SetBkColor16(hdc, 0x00ABCDEF);
    try std.testing.expectEqual(@as(u32, 0x00ABCDEF), GetBkColor16(hdc));
    _ = MoveTo16(hdc, 12, 34);
    try std.testing.expectEqual(@as(u16, 1), LineTo16(hdc, 56, 78));
    try std.testing.expectEqual(@as(u16, 1), DeleteDC16(hdc));
}
