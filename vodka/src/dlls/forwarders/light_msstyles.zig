// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka Light Visual Style Theme DLL (light.msstyles) for Vodka.
// Provides modern light-theme Win32 COLORREF (0x00BBGGRR) palette colors across
// control parts/states and DPI-scalable system UI metrics.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

/// Construct a Win32 COLORREF (0x00BBGGRR) from 8-bit R, G, B channels.
pub fn rgb(r: u8, g: u8, b: u8) u32 {
    return @as(u32, r) | (@as(u32, g) << 8) | (@as(u32, b) << 16);
}

// Theme Parts
pub const PART_WINDOW: i32 = 1;
pub const PART_BUTTON: i32 = 2;
pub const PART_EDIT: i32 = 3;
pub const PART_SCROLLBAR: i32 = 4;
pub const PART_MENU: i32 = 5;
pub const PART_PROGRESS: i32 = 6;
pub const PART_TAB: i32 = 7;
pub const PART_HEADER: i32 = 8;

// Control States
pub const STATE_NORMAL: i32 = 1;
pub const STATE_HOT: i32 = 2;
pub const STATE_PRESSED: i32 = 3;
pub const STATE_DISABLED: i32 = 4;
pub const STATE_DEFAULTED: i32 = 5;

// UxTheme Color Properties (TMT_*)
pub const TMT_BORDERCOLOR: i32 = 3801;
pub const TMT_FILLCOLOR: i32 = 3802;
pub const TMT_TEXTCOLOR: i32 = 3803;
pub const TMT_EDGELIGHTCOLOR: i32 = 3804;
pub const TMT_EDGESHADOWCOLOR: i32 = 3807;
pub const TMT_ACCENTCOLORHINT: i32 = 3823;
pub const TMT_WINDOW: i32 = 1606;
pub const TMT_WINDOWTEXT: i32 = 1609;
pub const TMT_HIGHLIGHT: i32 = 1614;
pub const TMT_HIGHLIGHTTEXT: i32 = 1615;
pub const TMT_BTNFACE: i32 = 1616;

// UxTheme Metric IDs (TMT_*)
pub const TMT_MINCOLORDEPTH: i32 = 1301;
pub const TMT_SIZINGBORDERWIDTH: i32 = 2401;
pub const TMT_SCROLLBARWIDTH: i32 = 2402;
pub const TMT_SCROLLBARHEIGHT: i32 = 2403;
pub const TMT_CAPTIONBARWIDTH: i32 = 2404;
pub const TMT_CAPTIONBARHEIGHT: i32 = 2405;
pub const TMT_SMCAPTIONBARWIDTH: i32 = 2406;
pub const TMT_SMCAPTIONBARHEIGHT: i32 = 2407;
pub const TMT_MENUBARWIDTH: i32 = 2408;
pub const TMT_MENUBARHEIGHT: i32 = 2409;
pub const TMT_PADDEDBORDERWIDTH: i32 = 2410;

// Clean Vodka Light Palette
const COL_SURFACE_BG = rgb(0xF8, 0xF9, 0xFA);
const COL_WINDOW_BG = rgb(0xFF, 0xFF, 0xFF);
const COL_CAPTION_ACTIVE = rgb(0xF3, 0xF5, 0xF8);
const COL_CAPTION_INACTIVE = rgb(0xEC, 0xEF, 0xF3);
const COL_TEXT_PRIMARY = rgb(0x1C, 0x1F, 0x24);
const COL_TEXT_DISABLED = rgb(0x8C, 0x95, 0x9F);
const COL_TEXT_ON_ACCENT = rgb(0xFF, 0xFF, 0xFF);
const COL_BORDER_SUBTLE = rgb(0xD0, 0xD7, 0xDE);
const COL_BORDER_STRONG = rgb(0x8C, 0x95, 0x9F);
const COL_EDGE_LIGHT = rgb(0xFF, 0xFF, 0xFF);
const COL_EDGE_SHADOW = rgb(0xC6, 0xCD, 0xD5);
const COL_ACCENT = rgb(0x00, 0x67, 0xC0);
const COL_ACCENT_HOT = rgb(0x19, 0x75, 0xC5);
const COL_ACCENT_PRESSED = rgb(0x00, 0x54, 0x9E);
const COL_BTN_NORMAL = rgb(0xF3, 0xF4, 0xF6);
const COL_BTN_HOT = rgb(0xE8, 0xEC, 0xF2);
const COL_BTN_PRESSED = rgb(0xDC, 0xE2, 0xEA);
const COL_BTN_DISABLED = rgb(0xF6, 0xF8, 0xFA);
const COL_SCROLL_TRACK = rgb(0xF0, 0xF2, 0xF5);
const COL_SCROLL_THUMB = rgb(0xC2, 0xC8, 0xD0);
const COL_SCROLL_THUMB_HOT = rgb(0x9A, 0xA3, 0xAE);
const COL_PROGRESS_FILL = rgb(0x10, 0x89, 0x3E);

const g_theme_name: [*:0]const u8 = "Vodka Light";

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn VodkaThemeName() callconv(abi.win_cc) [*:0]const u8 {
    return g_theme_name;
}

pub export fn VodkaThemeGetColor(part: i32, state: i32, prop: i32) callconv(abi.win_cc) u32 {
    // Global system color properties
    switch (prop) {
        TMT_WINDOW => return COL_WINDOW_BG,
        TMT_WINDOWTEXT => return COL_TEXT_PRIMARY,
        TMT_BTNFACE => return COL_BTN_NORMAL,
        TMT_HIGHLIGHT => return COL_ACCENT,
        TMT_HIGHLIGHTTEXT => return COL_TEXT_ON_ACCENT,
        TMT_ACCENTCOLORHINT => return COL_ACCENT,
        TMT_EDGELIGHTCOLOR => return COL_EDGE_LIGHT,
        TMT_EDGESHADOWCOLOR => return COL_EDGE_SHADOW,
        else => {},
    }

    if (prop == TMT_TEXTCOLOR) {
        if (state == STATE_DISABLED) return COL_TEXT_DISABLED;
        if (part == PART_MENU and state == STATE_HOT) return COL_TEXT_ON_ACCENT;
        if (part == PART_BUTTON and state == STATE_DEFAULTED) return COL_TEXT_ON_ACCENT;
        return COL_TEXT_PRIMARY;
    }

    if (prop == TMT_BORDERCOLOR) {
        if (state == STATE_HOT or state == STATE_DEFAULTED) return COL_ACCENT;
        if (state == STATE_PRESSED) return COL_ACCENT_PRESSED;
        if (part == PART_EDIT) return COL_BORDER_STRONG;
        return COL_BORDER_SUBTLE;
    }

    // Default / TMT_FILLCOLOR by part & state
    return switch (part) {
        PART_WINDOW => if (state == STATE_DISABLED) COL_CAPTION_INACTIVE else COL_CAPTION_ACTIVE,
        PART_BUTTON => switch (state) {
            STATE_HOT => COL_BTN_HOT,
            STATE_PRESSED => COL_BTN_PRESSED,
            STATE_DISABLED => COL_BTN_DISABLED,
            STATE_DEFAULTED => COL_ACCENT,
            else => COL_BTN_NORMAL,
        },
        PART_EDIT => if (state == STATE_DISABLED) COL_SURFACE_BG else COL_WINDOW_BG,
        PART_SCROLLBAR => switch (state) {
            STATE_HOT => COL_SCROLL_THUMB_HOT,
            STATE_PRESSED => COL_ACCENT_HOT,
            STATE_NORMAL => COL_SCROLL_THUMB,
            else => COL_SCROLL_TRACK,
        },
        PART_MENU => if (state == STATE_HOT) COL_ACCENT else COL_WINDOW_BG,
        PART_PROGRESS => if (state == STATE_NORMAL) COL_PROGRESS_FILL else COL_SCROLL_TRACK,
        PART_TAB => if (state == STATE_PRESSED) COL_WINDOW_BG else COL_SURFACE_BG,
        PART_HEADER => if (state == STATE_HOT) COL_BTN_HOT else COL_SURFACE_BG,
        else => COL_SURFACE_BG,
    };
}

pub export fn VodkaThemeGetMetric(metric_id: i32) callconv(abi.win_cc) i32 {
    return switch (metric_id) {
        TMT_MINCOLORDEPTH => 32,
        TMT_SIZINGBORDERWIDTH => 1,
        TMT_PADDEDBORDERWIDTH => 4,
        TMT_SCROLLBARWIDTH => 17,
        TMT_SCROLLBARHEIGHT => 17,
        TMT_CAPTIONBARWIDTH => 36,
        TMT_CAPTIONBARHEIGHT => 30,
        TMT_SMCAPTIONBARWIDTH => 22,
        TMT_SMCAPTIONBARHEIGHT => 22,
        TMT_MENUBARWIDTH => 19,
        TMT_MENUBARHEIGHT => 22,
        else => 0,
    };
}

pub export fn VodkaThemeGetMetricDpi(metric_id: i32, dpi: u32) callconv(abi.win_cc) i32 {
    const base = VodkaThemeGetMetric(metric_id);
    if (metric_id == TMT_MINCOLORDEPTH) return base;
    const eff_dpi: i32 = @intCast(if (dpi == 0) 96 else dpi);
    return @divTrunc(base * eff_dpi + 48, 96);
}

test "light_msstyles theme name, state palette, and DPI-scaled metrics" {
    try std.testing.expectEqualStrings("Vodka Light", std.mem.span(VodkaThemeName()));

    const btn_normal = VodkaThemeGetColor(PART_BUTTON, STATE_NORMAL, TMT_FILLCOLOR);
    const btn_hot = VodkaThemeGetColor(PART_BUTTON, STATE_HOT, TMT_FILLCOLOR);
    const btn_pressed = VodkaThemeGetColor(PART_BUTTON, STATE_PRESSED, TMT_FILLCOLOR);
    const btn_default = VodkaThemeGetColor(PART_BUTTON, STATE_DEFAULTED, TMT_FILLCOLOR);
    try std.testing.expect(btn_normal != btn_hot);
    try std.testing.expect(btn_hot != btn_pressed);
    try std.testing.expectEqual(COL_ACCENT, btn_default);
    try std.testing.expectEqual(COL_TEXT_ON_ACCENT, VodkaThemeGetColor(PART_BUTTON, STATE_DEFAULTED, TMT_TEXTCOLOR));
    try std.testing.expectEqual(COL_TEXT_DISABLED, VodkaThemeGetColor(PART_BUTTON, STATE_DISABLED, TMT_TEXTCOLOR));

    try std.testing.expectEqual(@as(i32, 30), VodkaThemeGetMetric(TMT_CAPTIONBARHEIGHT));
    try std.testing.expectEqual(@as(i32, 17), VodkaThemeGetMetric(TMT_SCROLLBARWIDTH));
    try std.testing.expectEqual(@as(i32, 60), VodkaThemeGetMetricDpi(TMT_CAPTIONBARHEIGHT, 192));
    try std.testing.expectEqual(@as(i32, 32), VodkaThemeGetMetricDpi(TMT_MINCOLORDEPTH, 192));
}
