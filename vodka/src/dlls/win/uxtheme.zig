// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch uxtheme.dll (Windows Visual Styles / "Vodka Light" Theme Engine).
// Provides HTHEME handle management, theme color/metric/part-size queries,
// background rendering into GDI DCs, and active theme name reporting.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn OpenThemeData(hwnd: usize, class_list: ?[*:0]const u16) callconv(win_cc) usize {
    return core.openThemeData(hwnd, class_list, 96);
}

pub export fn OpenThemeDataEx(hwnd: usize, class_list: ?[*:0]const u16, _: u32) callconv(win_cc) usize {
    return core.openThemeData(hwnd, class_list, 96);
}

pub export fn OpenThemeDataForDpi(hwnd: usize, class_list: ?[*:0]const u16, dpi: u32) callconv(win_cc) usize {
    return core.openThemeData(hwnd, class_list, dpi);
}

pub export fn CloseThemeData(htheme: usize) callconv(win_cc) i32 {
    return core.closeThemeData(htheme);
}

pub export fn IsThemeActive() callconv(win_cc) i32 {
    return core.isThemeActive();
}

pub export fn IsAppThemed() callconv(win_cc) i32 {
    return core.isThemeActive();
}

pub export fn IsCompositionActive() callconv(win_cc) i32 {
    return 1;
}

pub export fn GetThemeAppProperties() callconv(win_cc) u32 {
    return core.getThemeAppProperties();
}

pub export fn SetThemeAppProperties(flags: u32) callconv(win_cc) void {
    core.setThemeAppProperties(flags);
}

pub export fn SetWindowTheme(_: usize, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn EnableThemeDialogTexture(_: usize, _: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn GetCurrentThemeName(
    theme_file: ?[*]u16,
    max_file: i32,
    color_buf: ?[*]u16,
    max_color: i32,
    size_buf: ?[*]u16,
    max_size: i32,
) callconv(win_cc) i32 {
    if (theme_file) |p| {
        if (max_file > 0) _ = utf16.asciiToUtf16Buf("Vodka Light", p[0..@intCast(max_file)]);
    }
    if (color_buf) |p| {
        if (max_color > 0) _ = utf16.asciiToUtf16Buf("NormalColor", p[0..@intCast(max_color)]);
    }
    if (size_buf) |p| {
        if (max_size > 0) _ = utf16.asciiToUtf16Buf("NormalSize", p[0..@intCast(max_size)]);
    }
    return core.S_OK;
}

pub export fn GetThemeSysColor(_: usize, color_id: i32) callconv(win_cc) u32 {
    return core.getThemeSysColor(color_id);
}

pub export fn GetThemeSysColorBrush(_: usize, color_id: i32) callconv(win_cc) usize {
    return core.createSolidBrush(core.getThemeSysColor(color_id));
}

pub export fn GetThemeColor(htheme: usize, part_id: i32, state_id: i32, prop_id: i32, out_color: ?*u32) callconv(win_cc) i32 {
    return core.getThemeColor(htheme, part_id, state_id, prop_id, out_color);
}

pub export fn GetThemeMetric(htheme: usize, _: usize, part_id: i32, state_id: i32, prop_id: i32, out_val: ?*i32) callconv(win_cc) i32 {
    return core.getThemeMetric(htheme, part_id, state_id, prop_id, out_val);
}

pub export fn GetThemeInt(htheme: usize, part_id: i32, state_id: i32, prop_id: i32, out_val: ?*i32) callconv(win_cc) i32 {
    return core.getThemeMetric(htheme, part_id, state_id, prop_id, out_val);
}

pub export fn GetThemeBool(htheme: usize, _: i32, _: i32, _: i32, out_val: ?*i32) callconv(win_cc) i32 {
    if (htheme == 0) return core.E_HANDLE;
    const out = out_val orelse return core.E_POINTER;
    out.* = 1;
    return core.S_OK;
}

pub export fn GetThemePartSize(htheme: usize, _: usize, _: i32, _: i32, _: ?*const core.RECT, _: i32, psz: ?*core.SIZE) callconv(win_cc) i32 {
    if (htheme == 0) return core.E_HANDLE;
    const out = psz orelse return core.E_POINTER;
    out.* = .{ .cx = 16, .cy = 16 };
    return core.S_OK;
}

pub export fn GetThemeBackgroundContentRect(htheme: usize, _: usize, _: i32, _: i32, bound: ?*const core.RECT, content: ?*core.RECT) callconv(win_cc) i32 {
    if (htheme == 0) return core.E_HANDLE;
    const b = bound orelse return core.E_POINTER;
    const c = content orelse return core.E_POINTER;
    c.* = .{
        .left = b.left + 2,
        .top = b.top + 2,
        .right = @max(b.left + 2, b.right - 2),
        .bottom = @max(b.top + 2, b.bottom - 2),
    };
    return core.S_OK;
}

pub export fn IsThemePartDefined(htheme: usize, part_id: i32, _: i32) callconv(win_cc) i32 {
    return if (htheme != 0 and part_id >= 0) 1 else 0;
}

pub export fn DrawThemeBackground(htheme: usize, hdc: usize, part_id: i32, state_id: i32, rect: ?*const core.RECT, _: ?*const core.RECT) callconv(win_cc) i32 {
    return core.drawThemeBackground(htheme, hdc, part_id, state_id, rect);
}

pub export fn DrawThemeText(htheme: usize, hdc: usize, _: i32, _: i32, text: ?[*]const u16, count: i32, _: u32, _: u32, rect: ?*const core.RECT) callconv(win_cc) i32 {
    if (htheme == 0) return core.E_HANDLE;
    const r = rect orelse return core.E_POINTER;
    const p = text orelse return core.S_OK;
    var abuf: [128]u8 = @splat(0);
    const n: usize = if (count < 0) utf16.lenW(@ptrCast(p)) else @as(usize, @intCast(count));
    const converted = utf16.utf16ToAsciiBuf(p[0..@min(n, abuf.len - 1)], &abuf);
    _ = core.textOutAscii(hdc, r.left + 2, r.top + 2, abuf[0..converted]);
    return core.S_OK;
}

pub export fn BufferedPaintInit() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn BufferedPaintUnInit() callconv(win_cc) i32 {
    return core.S_OK;
}

test "uxtheme Vodka Light visual style open, color/metric query, and DrawThemeBackground" {
    try std.testing.expectEqual(@as(i32, 1), IsThemeActive());
    var name_w: [32]u16 = @splat(0);
    try std.testing.expectEqual(core.S_OK, GetCurrentThemeName(&name_w, 32, null, 0, null, 0));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(name_w[0..11], "Vodka Light"));

    const cls_w = [_:0]u16{ 'B', 'U', 'T', 'T', 'O', 'N' };
    const th = OpenThemeData(0, &cls_w);
    defer _ = CloseThemeData(th);
    try std.testing.expect(th != 0);

    var fill: u32 = 0;
    try std.testing.expectEqual(core.S_OK, GetThemeColor(th, 1, 2, 3802, &fill));
    try std.testing.expectEqual(@as(u32, 0x00FCE6D0), fill);

    const dc = core.createCompatibleDC(0);
    const bmp = core.createBitmapSurface(20, 20, true, null);
    defer _ = core.deleteDC(dc);
    defer _ = core.deleteObject(bmp);
    _ = core.selectObject(dc, bmp);

    const r = core.RECT{ .left = 0, .top = 0, .right = 20, .bottom = 20 };
    try std.testing.expectEqual(core.S_OK, DrawThemeBackground(th, dc, 1, 2, &r, null));
    try std.testing.expectEqual(@as(u32, 0x00FCE6D0), core.getPixel(dc, 10, 10));
}
