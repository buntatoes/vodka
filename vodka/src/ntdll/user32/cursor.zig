// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Win32 USER32 cursor shape classification, X11 cursorfont / Wayland wp_cursor_shape_v1 mapping,
// and Windows .cur / CreateCursor AND+XOR bitmask decoding with blank-cursor detection.

const std = @import("std");

pub const CursorShape = enum(u8) {
    arrow = 0,
    ibeam = 1,
    wait = 2,
    cross = 3,
    uparrow = 4,
    sizenwse = 5,
    sizenesw = 6,
    sizewe = 7,
    sizens = 8,
    sizeall = 9,
    no = 10,
    hand = 11,
    appstarting = 12,
    help = 13,
    blank = 14,
    custom_rgba = 15,
};

// Keep IDC_ARROW = 0x3001 so existing callers and tests remain stable.
pub const HCURSOR_ARROW: usize = 0x3001;
pub const HCURSOR_STD_BASE: usize = 0x3010;
pub const HCURSOR_CUSTOM_BASE: usize = 0x3400;

pub const CustomCursorImage = struct {
    width: u32,
    height: u32,
    xhot: u32,
    yhot: u32,
    is_blank: bool,
    /// Premultiplied ARGB8888 pixels (0xAARRGGBB), length = width * height. Empty if is_blank.
    pixels: []u32,

    pub fn deinit(self: *CustomCursorImage, allocator: std.mem.Allocator) void {
        if (self.pixels.len > 0) allocator.free(self.pixels);
        self.pixels = &.{};
    }
};

// Mapping cursed Win32 IDC_* cursor magic integers to sane shapes so nobody has to stare at a ghost arrow stuck up their crosshair.
pub fn cursorHandleForShape(shape: CursorShape) usize {
    return switch (shape) {
        .arrow => HCURSOR_ARROW,
        .ibeam => HCURSOR_STD_BASE + 1,
        .wait => HCURSOR_STD_BASE + 2,
        .cross => HCURSOR_STD_BASE + 3,
        .uparrow => HCURSOR_STD_BASE + 4,
        .sizenwse => HCURSOR_STD_BASE + 5,
        .sizenesw => HCURSOR_STD_BASE + 6,
        .sizewe => HCURSOR_STD_BASE + 7,
        .sizens => HCURSOR_STD_BASE + 8,
        .sizeall => HCURSOR_STD_BASE + 9,
        .no => HCURSOR_STD_BASE + 10,
        .hand => HCURSOR_STD_BASE + 11,
        .appstarting => HCURSOR_STD_BASE + 12,
        .help => HCURSOR_STD_BASE + 13,
        .blank => HCURSOR_STD_BASE + 14,
        .custom_rgba => HCURSOR_ARROW,
    };
}

/// Maps Win32 MAKEINTRESOURCE(IDC_*) cursor IDs (32512..32651) to deterministic HCURSOR handles.
pub fn cursorHandleFromResourceId(res_id: usize) usize {
    const shape: CursorShape = switch (res_id) {
        32512 => .arrow, // IDC_ARROW
        32513 => .ibeam, // IDC_IBEAM
        32514 => .wait, // IDC_WAIT
        32515 => .cross, // IDC_CROSS
        32516 => .uparrow, // IDC_UPARROW
        32642 => .sizenwse, // IDC_SIZENWSE
        32643 => .sizenesw, // IDC_SIZENESW
        32644 => .sizewe, // IDC_SIZEWE
        32645 => .sizens, // IDC_SIZENS
        32646 => .sizeall, // IDC_SIZEALL
        32648 => .no, // IDC_NO
        32649 => .hand, // IDC_HAND
        32650 => .appstarting, // IDC_APPSTARTING
        32651 => .help, // IDC_HELP
        else => .arrow,
    };
    return cursorHandleForShape(shape);
}

pub fn standardShapeFromHandle(h: usize) ?CursorShape {
    if (h == HCURSOR_ARROW) return .arrow;
    if (h >= HCURSOR_STD_BASE + 1 and h <= HCURSOR_STD_BASE + 14) {
        return switch (h - HCURSOR_STD_BASE) {
            1 => .ibeam,
            2 => .wait,
            3 => .cross,
            4 => .uparrow,
            5 => .sizenwse,
            6 => .sizenesw,
            7 => .sizewe,
            8 => .sizens,
            9 => .sizeall,
            10 => .no,
            11 => .hand,
            12 => .appstarting,
            13 => .help,
            14 => .blank,
            else => .arrow,
        };
    }
    return null;
}

/// X11 cursorfont.h standard glyph constants for XCreateFontCursor().
pub fn x11FontGlyph(shape: CursorShape) c_uint {
    return switch (shape) {
        .arrow, .custom_rgba, .blank => 68, // XC_left_ptr
        .ibeam => 152, // XC_xterm
        .wait => 150, // XC_watch
        .cross => 34, // XC_crosshair
        .uparrow => 22, // XC_center_ptr
        .sizenwse => 134, // XC_top_left_corner
        .sizenesw => 136, // XC_top_right_corner
        .sizewe => 108, // XC_sb_h_double_arrow
        .sizens => 116, // XC_sb_v_double_arrow
        .sizeall => 52, // XC_fleur
        .no => 0, // XC_X_cursor
        .hand => 60, // XC_hand2
        .appstarting => 150, // XC_watch
        .help => 92, // XC_question_arrow
    };
}

/// Wayland wp_cursor_shape_device_v1::shape protocol enum values (v1).
pub fn waylandCursorShapeEnum(shape: CursorShape) u32 {
    return switch (shape) {
        .arrow, .custom_rgba, .blank, .uparrow => 1, // default
        .help => 3, // help
        .hand => 4, // pointer
        .wait => 5, // wait
        .appstarting => 6, // progress
        .cross => 7, // crosshair
        .ibeam => 9, // text
        .no => 11, // not_allowed
        .sizeall => 13, // move
        .sizewe => 28, // ew_resize
        .sizens => 29, // ns_resize
        .sizenesw => 30, // nesw_resize
        .sizenwse => 31, // nwse_resize
    };
}

/// Decode Win32 CreateCursor AND/XOR bitmasks into premultiplied ARGB8888 pixels.
pub fn parseMonochromeCursor(
    allocator: std.mem.Allocator,
    width_i: i32,
    height_i: i32,
    xhot_i: i32,
    yhot_i: i32,
    and_mask: [*]const u8,
    xor_mask: [*]const u8,
) ?CustomCursorImage {
    if (width_i <= 0 or height_i <= 0 or width_i > 256 or height_i > 256) return null;
    const w: u32 = @intCast(width_i);
    const h: u32 = @intCast(height_i);
    const row_bytes: usize = ((@as(usize, w) + 7) / 8);
    const pixels = allocator.alloc(u32, @as(usize, w) * @as(usize, h)) catch return null;
    var any_visible = false;

    for (0..h) |y| {
        for (0..w) |x| {
            const byte_idx = y * row_bytes + (x >> 3);
            const bit_mask: u8 = @as(u8, 0x80) >> @intCast(x & 7);
            const a_bit = (and_mask[byte_idx] & bit_mask) != 0;
            const x_bit = (xor_mask[byte_idx] & bit_mask) != 0;
            const argb: u32 = if (!a_bit and !x_bit)
                0xFF000000 // opaque black
            else if (!a_bit and x_bit)
                0xFFFFFFFF // opaque white
            else if (a_bit and !x_bit)
                0x00000000 // transparent
            else
                0xFFCCCCCC; // inverted fallback
            if ((argb >> 24) != 0) any_visible = true;
            pixels[y * w + x] = argb;
        }
    }

    const xhot: u32 = if (xhot_i >= 0 and @as(u32, @intCast(xhot_i)) < w) @intCast(xhot_i) else 0;
    const yhot: u32 = if (yhot_i >= 0 and @as(u32, @intCast(yhot_i)) < h) @intCast(yhot_i) else 0;

    if (!any_visible) {
        allocator.free(pixels);
        return .{ .width = w, .height = h, .xhot = xhot, .yhot = yhot, .is_blank = true, .pixels = &.{} };
    }
    return .{ .width = w, .height = h, .xhot = xhot, .yhot = yhot, .is_blank = false, .pixels = pixels };
}

/// Decode a Windows .cur or .ico binary payload into a 32-bit premultiplied ARGB8888 cursor image.
pub fn parseCurFileBytes(allocator: std.mem.Allocator, data: []const u8) ?CustomCursorImage {
    if (data.len < 22) return null;
    const reserved = std.mem.readInt(u16, data[0..2], .little);
    const img_type = std.mem.readInt(u16, data[2..4], .little);
    const count = std.mem.readInt(u16, data[4..6], .little);
    if (reserved != 0 or (img_type != 1 and img_type != 2) or count == 0) return null;

    // Pick the best DIB entry <= 128x128 (preferring 32x32..64x64).
    var best_off: usize = 0;
    var best_sz: usize = 0;
    var best_xhot: u32 = 0;
    var best_yhot: u32 = 0;
    var best_score: u32 = 0;

    const max_entries = @min(@as(usize, count), 32);
    for (0..max_entries) |i| {
        const eoff = 6 + i * 16;
        if (eoff + 16 > data.len) break;
        const ew: u32 = if (data[eoff] == 0) 256 else data[eoff];
        const eh: u32 = if (data[eoff + 1] == 0) 256 else data[eoff + 1];
        const xhot: u32 = if (img_type == 2) std.mem.readInt(u16, data[eoff + 4 ..][0..2], .little) else 0;
        const yhot: u32 = if (img_type == 2) std.mem.readInt(u16, data[eoff + 6 ..][0..2], .little) else 0;
        const bsize: usize = std.mem.readInt(u32, data[eoff + 8 ..][0..4], .little);
        const ioff: usize = std.mem.readInt(u32, data[eoff + 12 ..][0..4], .little);
        if (ioff + bsize > data.len or bsize < 40) continue;
        // Skip PNG-compressed entries (start with 89 50 4E 47) if a DIB entry exists.
        if (data[ioff] == 0x89 and data[ioff + 1] == 'P' and data[ioff + 2] == 'N' and data[ioff + 3] == 'G') continue;
        const score: u32 = if (ew <= 64 and eh <= 64) (ew * eh + 10000) else (if (ew <= 128 and eh <= 128) ew * eh else 1);
        if (score > best_score) {
            best_score = score;
            best_off = ioff;
            best_sz = bsize;
            best_xhot = xhot;
            best_yhot = yhot;
        }
    }
    if (best_score == 0) return null;

    const dib = data[best_off .. best_off + best_sz];
    const hdr_sz = std.mem.readInt(u32, dib[0..4], .little);
    if (hdr_sz < 40 or hdr_sz > dib.len) return null;
    const raw_w = std.mem.readInt(i32, dib[4..8], .little);
    const raw_h = std.mem.readInt(i32, dib[8..12], .little);
    const bpp = std.mem.readInt(u16, dib[14..16], .little);
    const compression = std.mem.readInt(u32, dib[16..20], .little);
    if (compression != 0 or raw_w <= 0 or raw_w > 256) return null;
    const abs_h: u32 = @intCast(@abs(raw_h));
    // ICO/CUR BITMAPINFOHEADER stores height = 2 * actual_height (XOR + AND masks).
    const h: u32 = if (abs_h >= 2) abs_h / 2 else return null;
    const w: u32 = @intCast(raw_w);
    if (h == 0 or h > 256) return null;
    const bottom_up = raw_h > 0;

    const xhot = @min(best_xhot, w - 1);
    const yhot = @min(best_yhot, h - 1);

    if (bpp == 32) {
        const xor_bytes = @as(usize, w) * @as(usize, h) * 4;
        if (hdr_sz + xor_bytes > dib.len) return null;
        const pixels = allocator.alloc(u32, @as(usize, w) * @as(usize, h)) catch return null;
        const and_off = hdr_sz + xor_bytes;
        const and_stride: usize = ((@as(usize, w) + 31) / 32) * 4;
        const has_and = and_off + and_stride * @as(usize, h) <= dib.len;

        var any_alpha = false;
        var any_visible = false;
        for (0..h) |y| {
            const src_y = if (bottom_up) (h - 1 - y) else y;
            for (0..w) |x| {
                const p = hdr_sz + (src_y * w + x) * 4;
                if (dib[p + 3] != 0) any_alpha = true;
            }
        }
        for (0..h) |y| {
            const src_y = if (bottom_up) (h - 1 - y) else y;
            for (0..w) |x| {
                const p = hdr_sz + (src_y * w + x) * 4;
                const b: u32 = dib[p];
                const g: u32 = dib[p + 1];
                const r: u32 = dib[p + 2];
                var a: u32 = dib[p + 3];
                if (!any_alpha and has_and) {
                    const ab = dib[and_off + src_y * and_stride + (x >> 3)];
                    const transparent = (ab & (@as(u8, 0x80) >> @intCast(x & 7))) != 0;
                    a = if (transparent) 0 else 255;
                }
                if (a != 0) any_visible = true;
                // Premultiply RGB for XcursorImage (ARGB8888)
                const pr = (r * a + 127) / 255;
                const pg = (g * a + 127) / 255;
                const pb = (b * a + 127) / 255;
                pixels[y * w + x] = (a << 24) | (pr << 16) | (pg << 8) | pb;
            }
        }
        if (!any_visible) {
            allocator.free(pixels);
            return .{ .width = w, .height = h, .xhot = xhot, .yhot = yhot, .is_blank = true, .pixels = &.{} };
        }
        return .{ .width = w, .height = h, .xhot = xhot, .yhot = yhot, .is_blank = false, .pixels = pixels };
    }

    if (bpp == 1) {
        const pal_bytes: usize = 8; // 2 RGBQUAD entries
        const stride: usize = ((@as(usize, w) + 31) / 32) * 4;
        const xor_off = hdr_sz + pal_bytes;
        const and_off = xor_off + stride * @as(usize, h);
        if (and_off + stride * @as(usize, h) > dib.len) return null;
        const pixels = allocator.alloc(u32, @as(usize, w) * @as(usize, h)) catch return null;
        var any_visible = false;
        for (0..h) |y| {
            const src_y = if (bottom_up) (h - 1 - y) else y;
            for (0..w) |x| {
                const bit: u8 = @as(u8, 0x80) >> @intCast(x & 7);
                const xb = (dib[xor_off + src_y * stride + (x >> 3)] & bit) != 0;
                const ab = (dib[and_off + src_y * stride + (x >> 3)] & bit) != 0;
                const argb: u32 = if (!ab and !xb) 0xFF000000 else if (!ab and xb) 0xFFFFFFFF else if (ab and !xb) 0x00000000 else 0xFFCCCCCC;
                if ((argb >> 24) != 0) any_visible = true;
                pixels[y * w + x] = argb;
            }
        }
        if (!any_visible) {
            allocator.free(pixels);
            return .{ .width = w, .height = h, .xhot = xhot, .yhot = yhot, .is_blank = true, .pixels = &.{} };
        }
        return .{ .width = w, .height = h, .xhot = xhot, .yhot = yhot, .is_blank = false, .pixels = pixels };
    }

    return null;
}

test "standard cursor resource IDs map to distinct shapes and host glyphs" {
    const arrow = cursorHandleFromResourceId(32512);
    const ibeam = cursorHandleFromResourceId(32513);
    const hand = cursorHandleFromResourceId(32649);
    const cross = cursorHandleFromResourceId(32515);
    try std.testing.expectEqual(HCURSOR_ARROW, arrow);
    try std.testing.expect(ibeam != arrow);
    try std.testing.expect(hand != ibeam);
    try std.testing.expectEqual(CursorShape.ibeam, standardShapeFromHandle(ibeam).?);
    try std.testing.expectEqual(CursorShape.hand, standardShapeFromHandle(hand).?);
    try std.testing.expectEqual(@as(c_uint, 60), x11FontGlyph(.hand));
    try std.testing.expectEqual(@as(u32, 4), waylandCursorShapeEnum(.hand));
    try std.testing.expectEqual(CursorShape.cross, standardShapeFromHandle(cross).?);
}

test "monochrome blank cursor detection and 32-bit CUR parsing" {
    const alloc = std.testing.allocator;
    // 8x2 all-transparent cursor (AND=0xFF, XOR=0x00)
    const and_blank = [_]u8{ 0xFF, 0xFF };
    const xor_blank = [_]u8{ 0x00, 0x00 };
    var blank = parseMonochromeCursor(alloc, 8, 2, 1, 1, &and_blank, &xor_blank).?;
    defer blank.deinit(alloc);
    try std.testing.expect(blank.is_blank);
    try std.testing.expectEqual(@as(usize, 0), blank.pixels.len);

    // 8x1 visible monochrome cursor (first pixel opaque white: AND=0, XOR=1)
    const and_vis = [_]u8{0x7F};
    const xor_vis = [_]u8{0x80};
    var vis = parseMonochromeCursor(alloc, 8, 1, 0, 0, &and_vis, &xor_vis).?;
    defer vis.deinit(alloc);
    try std.testing.expect(!vis.is_blank);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), vis.pixels[0]);
    try std.testing.expectEqual(@as(u32, 0x00000000), vis.pixels[1]);

    // Minimal valid 2x2 32-bit BGRA .cur container
    var cur_buf: [6 + 16 + 40 + 16]u8 = @splat(0);
    std.mem.writeInt(u16, cur_buf[2..4], 2, .little); // type = CUR
    std.mem.writeInt(u16, cur_buf[4..6], 1, .little); // count = 1
    cur_buf[6] = 2; // width
    cur_buf[7] = 2; // height
    std.mem.writeInt(u16, cur_buf[10..12], 1, .little); // xhot
    std.mem.writeInt(u16, cur_buf[12..14], 1, .little); // yhot
    std.mem.writeInt(u32, cur_buf[14..18], 40 + 16, .little); // size
    std.mem.writeInt(u32, cur_buf[18..22], 22, .little); // offset
    std.mem.writeInt(u32, cur_buf[22..26], 40, .little); // BITMAPINFOHEADER size
    std.mem.writeInt(i32, cur_buf[26..30], 2, .little); // width
    std.mem.writeInt(i32, cur_buf[30..34], 4, .little); // height * 2
    std.mem.writeInt(u16, cur_buf[36..38], 32, .little); // bpp
    // Bottom-left pixel (src_y=0, x=0 -> top-down y=1, x=0): opaque red (BGRA = 00 00 FF FF)
    cur_buf[62] = 0x00;
    cur_buf[63] = 0x00;
    cur_buf[64] = 0xFF;
    cur_buf[65] = 0xFF;
    var parsed = parseCurFileBytes(alloc, &cur_buf).?;
    defer parsed.deinit(alloc);
    try std.testing.expect(!parsed.is_blank);
    try std.testing.expectEqual(@as(u32, 1), parsed.xhot);
    try std.testing.expectEqual(@as(u32, 1), parsed.yhot);
    try std.testing.expectEqual(@as(u32, 0xFFFF0000), parsed.pixels[2]); // row 1, col 0
}
