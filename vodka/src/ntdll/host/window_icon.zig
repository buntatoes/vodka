// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Desktop taskbar/window identity helpers for X11/XWayland and Wayland:
// - Formats Steam AppID desktop class/app_id ("steam_app_<AppID>") for KDE/GNOME icon matching.
// - Extracts embedded Windows PE .rsrc RT_ICON (32-bit BGRA / 24-bit BGR DIB) bitmaps
//   directly from the loaded executable image into EWMH _NET_WM_ICON (u64 ARGB) format.

const std = @import("std");

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

/// Formats `"steam_app_<AppID>"` into `buf` from Steam launch environment variables,
/// falling back to `"vodka"` when not launched via Steam.
pub fn formatSteamAppId(buf: []u8) []const u8 {
    const raw = getenv("SteamAppId") orelse
        getenv("STEAM_COMPAT_APP_ID") orelse
        getenv("SteamGameId");
    if (raw) |r| {
        const s = std.mem.trim(u8, std.mem.span(r), " \t\r\n");
        var all_digits = s.len > 0 and s.len <= 16;
        for (s) |ch| {
            if (ch < '0' or ch > '9') {
                all_digits = false;
                break;
            }
        }
        if (all_digits and !std.mem.eql(u8, s, "0")) {
            return std.fmt.bufPrint(buf, "steam_app_{s}", .{s}) catch "vodka";
        }
    }
    return "vodka";
}

/// Formats an X11 `WM_CLASS` property payload (`"<name>\0<name>\0"`).
pub fn formatWmClassPayload(app_id: []const u8, buf: []u8) []const u8 {
    const need = app_id.len * 2 + 2;
    if (buf.len < need) return "vodka\x00vodka\x00";
    @memcpy(buf[0..app_id.len], app_id);
    buf[app_id.len] = 0;
    @memcpy(buf[app_id.len + 1 .. app_id.len * 2 + 1], app_id);
    buf[app_id.len * 2 + 1] = 0;
    return buf[0..need];
}

// Little-endian integer readers because parsing Windows ICO headers by hand builds character and destroys your goddamn will to live.
fn readU16Le(img: []const u8, off: usize) ?u16 {
    if (off + 2 > img.len) return null;
    return std.mem.readInt(u16, img[off..][0..2], .little);
}

fn readU32Le(img: []const u8, off: usize) ?u32 {
    if (off + 4 > img.len) return null;
    return std.mem.readInt(u32, img[off..][0..4], .little);
}

fn readI32Le(img: []const u8, off: usize) ?i32 {
    if (off + 4 > img.len) return null;
    return std.mem.readInt(i32, img[off..][0..4], .little);
}

const IconCandidate = struct {
    data_rva: u32 = 0,
    data_size: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    bpp: u16 = 0,
    score: u32 = 0,
};

fn evaluateDibIcon(img: []const u8, data_rva: u32, data_size: u32) ?IconCandidate {
    const off: usize = data_rva;
    const sz: usize = data_size;
    if (sz < 40 or off + sz > img.len) return null;
    const bi_size = readU32Le(img, off) orelse return null;
    if (bi_size < 40 or bi_size > sz) return null;
    const raw_w = readI32Le(img, off + 4) orelse return null;
    const raw_h = readI32Le(img, off + 8) orelse return null;
    const planes = readU16Le(img, off + 12) orelse return null;
    const bpp = readU16Le(img, off + 14) orelse return null;
    const compression = readU32Le(img, off + 16) orelse return null;
    if (planes != 1 or compression != 0) return null;
    if (bpp != 32 and bpp != 24 and bpp != 8 and bpp != 4) return null;
    if (raw_w < 16 or raw_w > 256) return null;
    const abs_h: u32 = @intCast(if (raw_h < 0) -raw_h else raw_h);
    // Standard RT_ICON DIBs encode biHeight = 2 * icon_height (XOR + AND masks).
    const icon_h: u32 = if (abs_h == @as(u32, @intCast(raw_w)) * 2)
        @intCast(raw_w)
    else if (abs_h >= 16 and abs_h <= 256)
        abs_h
    else
        return null;
    const icon_w: u32 = @intCast(raw_w);
    const palette_entries: usize = if (bpp <= 8) blk: {
        const clr_used = readU32Le(img, off + 32) orelse 0;
        const max_ent: usize = @as(usize, 1) << @intCast(bpp);
        break :blk if (clr_used > 0 and clr_used <= max_ent) clr_used else max_ent;
    } else 0;
    const palette_bytes: usize = palette_entries * 4;
    const xor_stride = (((@as(usize, icon_w) * bpp) + 31) / 32) * 4;
    const xor_bytes = xor_stride * icon_h;
    if (@as(usize, bi_size) + palette_bytes + xor_bytes > sz) return null;

    // Prefer 32-bit BGRA > 24-bit > 8-bit > 4-bit, and crisp 64/128/48/256 taskbar icons.
    const bpp_score: u32 = switch (bpp) {
        32 => 1000,
        24 => 600,
        8 => 300,
        else => 150,
    };
    const size_score: u32 = if (icon_w == 64 or icon_w == 128)
        250
    else if (icon_w == 48 or icon_w == 256)
        220
    else if (icon_w == 32)
        150
    else
        icon_w;
    return .{
        .data_rva = data_rva,
        .data_size = data_size,
        .width = icon_w,
        .height = icon_h,
        .bpp = bpp,
        .score = bpp_score + size_score,
    };
}

/// Walks a mapped PE32/PE32+ image's `.rsrc` table (`RT_ICON`, type 3) and decodes
/// the best uncompressed 32-bit/24-bit DIB icon into an X11 EWMH `_NET_WM_ICON`
/// array (`[width, height, ARGB32...]`, stored in `u64` words for 64-bit Xlib format=32).
pub fn extractNetWmIconFromPeSlice(allocator: std.mem.Allocator, img: []const u8) ?[]u64 {
    if (img.len < 0x100) return null;
    if (img[0] != 'M' or img[1] != 'Z') return null;
    const pe_off: usize = readU32Le(img, 0x3C) orelse return null;
    if (pe_off + 24 > img.len) return null;
    if (!std.mem.eql(u8, img[pe_off .. pe_off + 4], "PE\x00\x00")) return null;

    const opt_off = pe_off + 24;
    const magic = readU16Le(img, opt_off) orelse return null;
    const dd_off: usize = switch (magic) {
        0x20B => opt_off + 112, // PE32+ (x86_64)
        0x10B => opt_off + 96, // PE32 (x86)
        else => return null,
    };
    const rsrc_dd_off = dd_off + 2 * 8; // IMAGE_DIRECTORY_ENTRY_RESOURCE = 2
    const rsrc_rva: usize = readU32Le(img, rsrc_dd_off) orelse return null;
    const rsrc_size: usize = readU32Le(img, rsrc_dd_off + 4) orelse return null;
    if (rsrc_rva == 0 or rsrc_size < 16 or rsrc_rva + rsrc_size > img.len) return null;

    // Level 1: Resource Type Directory -> find Type ID 3 (RT_ICON)
    const l1_named = readU16Le(img, rsrc_rva + 12) orelse return null;
    const l1_ids = readU16Le(img, rsrc_rva + 14) orelse return null;
    const l1_total: usize = @as(usize, l1_named) + @as(usize, l1_ids);
    var rt_icon_dir_off: ?usize = null;
    for (0..@min(l1_total, 64)) |i| {
        const ent_off = rsrc_rva + 16 + i * 8;
        const name_or_id = readU32Le(img, ent_off) orelse break;
        const offset_to_data = readU32Le(img, ent_off + 4) orelse break;
        if (name_or_id == 3 and (offset_to_data & 0x8000_0000) != 0) {
            rt_icon_dir_off = rsrc_rva + (offset_to_data & 0x7FFF_FFFF);
            break;
        }
    }
    const l2_off = rt_icon_dir_off orelse return null;
    if (l2_off + 16 > img.len) return null;

    // Level 2: Icon Name/ID Directory -> inspect each icon entry's Level 3 language leaf
    const l2_named = readU16Le(img, l2_off + 12) orelse return null;
    const l2_ids = readU16Le(img, l2_off + 14) orelse return null;
    const l2_total: usize = @as(usize, l2_named) + @as(usize, l2_ids);

    var best: ?IconCandidate = null;
    for (0..@min(l2_total, 64)) |i| {
        const ent2 = l2_off + 16 + i * 8;
        const off2 = readU32Le(img, ent2 + 4) orelse break;
        if ((off2 & 0x8000_0000) == 0) continue;
        const l3_off = rsrc_rva + (off2 & 0x7FFF_FFFF);
        if (l3_off + 24 > img.len) continue;
        const l3_named = readU16Le(img, l3_off + 12) orelse continue;
        const l3_ids = readU16Le(img, l3_off + 14) orelse continue;
        if (@as(usize, l3_named) + @as(usize, l3_ids) == 0) continue;
        const data_ent_rel = readU32Le(img, l3_off + 16 + 4) orelse continue;
        if ((data_ent_rel & 0x8000_0000) != 0) continue;
        const data_ent_off = rsrc_rva + data_ent_rel;
        if (data_ent_off + 16 > img.len) continue;
        const data_rva = readU32Le(img, data_ent_off) orelse continue;
        const data_size = readU32Le(img, data_ent_off + 4) orelse continue;
        if (evaluateDibIcon(img, data_rva, data_size)) |cand| {
            if (best == null or cand.score > best.?.score) {
                best = cand;
            }
        }
    }

    const chosen = best orelse return null;
    const off: usize = chosen.data_rva;
    const bi_size: usize = readU32Le(img, off) orelse return null;
    const raw_h = readI32Le(img, off + 8) orelse return null;
    const top_down = raw_h < 0;
    const w: usize = chosen.width;
    const h: usize = chosen.height;
    const bpp: usize = chosen.bpp;
    const palette_entries: usize = if (bpp <= 8) blk: {
        const clr_used = readU32Le(img, off + 32) orelse 0;
        const max_ent: usize = @as(usize, 1) << @intCast(bpp);
        break :blk if (clr_used > 0 and clr_used <= max_ent) clr_used else max_ent;
    } else 0;
    const palette_off = off + bi_size;
    const xor_stride = (((w * bpp) + 31) / 32) * 4;
    const xor_off = palette_off + palette_entries * 4;
    const and_stride = (((w + 7) / 8) + 3) & ~@as(usize, 3);
    const and_off = xor_off + xor_stride * h;
    const has_and_mask = (and_off + and_stride * h <= off + chosen.data_size);

    const out = allocator.alloc(u64, 2 + w * h) catch return null;
    out[0] = w;
    out[1] = h;

    // Check if 32-bit DIB actually uses non-zero alpha channel; if all alpha==0, fall back to AND mask / opaque.
    var any_nonzero_alpha = false;
    if (bpp == 32) {
        for (0..h) |y| {
            const row = xor_off + y * xor_stride;
            for (0..w) |x| {
                if (img[row + x * 4 + 3] != 0) {
                    any_nonzero_alpha = true;
                    break;
                }
            }
            if (any_nonzero_alpha) break;
        }
    }

    for (0..h) |dst_y| {
        const src_y = if (top_down) dst_y else (h - 1 - dst_y);
        const xor_row = xor_off + src_y * xor_stride;
        const and_row = and_off + src_y * and_stride;
        for (0..w) |x| {
            var b: u64 = 0;
            var g: u64 = 0;
            var r: u64 = 0;
            var a: u64 = 0xFF;
            if (bpp == 32 or bpp == 24) {
                const bpp_bytes = bpp / 8;
                b = img[xor_row + x * bpp_bytes + 0];
                g = img[xor_row + x * bpp_bytes + 1];
                r = img[xor_row + x * bpp_bytes + 2];
                if (bpp == 32 and any_nonzero_alpha) {
                    a = img[xor_row + x * 4 + 3];
                }
            } else if (bpp == 8) {
                const idx: usize = img[xor_row + x];
                if (idx < palette_entries) {
                    b = img[palette_off + idx * 4 + 0];
                    g = img[palette_off + idx * 4 + 1];
                    r = img[palette_off + idx * 4 + 2];
                }
            } else if (bpp == 4) {
                const byte_val = img[xor_row + (x >> 1)];
                const idx: usize = if ((x & 1) == 0) (byte_val >> 4) else (byte_val & 0x0F);
                if (idx < palette_entries) {
                    b = img[palette_off + idx * 4 + 0];
                    g = img[palette_off + idx * 4 + 1];
                    r = img[palette_off + idx * 4 + 2];
                }
            }
            if ((!any_nonzero_alpha or bpp != 32) and has_and_mask) {
                const mask_byte = img[and_row + (x >> 3)];
                const bit: u3 = @intCast(7 - (x & 7));
                if (((mask_byte >> bit) & 1) != 0) a = 0;
            }
            out[2 + dst_y * w + x] = (a << 24) | (r << 16) | (g << 8) | b;
        }
    }
    return out;
}

/// Extracts `_NET_WM_ICON` data from a live mapped PE image at `image_base`.
pub fn extractNetWmIconFromPeBase(allocator: std.mem.Allocator, image_base: usize) ?[]u64 {
    if (image_base < 0x10000) return null;
    const hdr: [*]const u8 = @ptrFromInt(image_base);
    if (hdr[0] != 'M' or hdr[1] != 'Z') return null;
    const pe_off = std.mem.readInt(u32, hdr[0x3C..0x40], .little);
    if (pe_off < 0x40 or pe_off > 0x1000) return null;
    if (hdr[pe_off] != 'P' or hdr[pe_off + 1] != 'E' or hdr[pe_off + 2] != 0 or hdr[pe_off + 3] != 0) return null;
    const opt_off: usize = pe_off + 24;
    const magic = std.mem.readInt(u16, hdr[opt_off..][0..2], .little);
    if (magic != 0x20B and magic != 0x10B) return null;
    const size_of_image = std.mem.readInt(u32, hdr[opt_off + 56 ..][0..4], .little);
    if (size_of_image < 0x200 or size_of_image > 512 * 1024 * 1024) return null;
    return extractNetWmIconFromPeSlice(allocator, hdr[0..size_of_image]);
}

test "window_icon extracts 32-bit BGRA RT_ICON from synthetic PE64 image into EWMH _NET_WM_ICON" {
    const allocator = std.testing.allocator;
    // Build minimal PE64 image with a 16x16 32-bit BGRA RT_ICON at RVA 0x400.
    var img = try allocator.alloc(u8, 0x1000);
    defer allocator.free(img);
    @memset(img, 0);

    img[0] = 'M';
    img[1] = 'Z';
    std.mem.writeInt(u32, img[0x3C..0x40], 0x80, .little);
    @memcpy(img[0x80..0x84], "PE\x00\x00");
    // Optional header (PE32+) at 0x98
    std.mem.writeInt(u16, img[0x98..0x9A], 0x20B, .little);
    std.mem.writeInt(u32, img[0x98 + 56 .. 0x98 + 60], 0x1000, .little); // SizeOfImage
    // DataDirectory[2] (Resource Table) at 0x98 + 112 + 16 = 0x118
    const rsrc_rva: u32 = 0x200;
    std.mem.writeInt(u32, img[0x118..0x11C], rsrc_rva, .little);
    std.mem.writeInt(u32, img[0x11C..0x120], 0x200, .little);

    // Level 1 at 0x200: 1 ID entry (Type = 3 RT_ICON -> subdir at rel 0x20)
    std.mem.writeInt(u16, img[0x200 + 14 .. 0x200 + 16], 1, .little);
    std.mem.writeInt(u32, img[0x210..0x214], 3, .little);
    std.mem.writeInt(u32, img[0x214..0x218], 0x8000_0020, .little);

    // Level 2 at 0x220: 1 ID entry (ID = 1 -> subdir at rel 0x40)
    std.mem.writeInt(u16, img[0x220 + 14 .. 0x220 + 16], 1, .little);
    std.mem.writeInt(u32, img[0x230..0x234], 1, .little);
    std.mem.writeInt(u32, img[0x234..0x238], 0x8000_0040, .little);

    // Level 3 at 0x240: 1 language leaf -> data entry at rel 0x60
    std.mem.writeInt(u16, img[0x240 + 14 .. 0x240 + 16], 1, .little);
    std.mem.writeInt(u32, img[0x250..0x254], 0x0409, .little);
    std.mem.writeInt(u32, img[0x254..0x258], 0x60, .little);

    // IMAGE_RESOURCE_DATA_ENTRY at 0x260 -> DIB at RVA 0x400, size = 40 + 16*16*4 = 1064
    const dib_rva: u32 = 0x400;
    const dib_sz: u32 = 40 + 16 * 16 * 4;
    std.mem.writeInt(u32, img[0x260..0x264], dib_rva, .little);
    std.mem.writeInt(u32, img[0x264..0x268], dib_sz, .little);

    // BITMAPINFOHEADER (16x16, biHeight=32 bottom-up, 32bpp BGRA)
    std.mem.writeInt(u32, img[dib_rva + 0 .. dib_rva + 4], 40, .little);
    std.mem.writeInt(i32, img[dib_rva + 4 .. dib_rva + 8], 16, .little);
    std.mem.writeInt(i32, img[dib_rva + 8 .. dib_rva + 12], 32, .little);
    std.mem.writeInt(u16, img[dib_rva + 12 .. dib_rva + 14], 1, .little);
    std.mem.writeInt(u16, img[dib_rva + 14 .. dib_rva + 16], 32, .little);
    // Top row of icon is row 15 in bottom-up DIB: set pixel (0,0) = RGBA(0xAA, 0xBB, 0xCC, 0xFF) -> BGRA(CC, BB, AA, FF)
    const top_row_off = dib_rva + 40 + 15 * 16 * 4;
    img[top_row_off + 0] = 0xCC; // B
    img[top_row_off + 1] = 0xBB; // G
    img[top_row_off + 2] = 0xAA; // R
    img[top_row_off + 3] = 0xFF; // A

    const icon = extractNetWmIconFromPeSlice(allocator, img) orelse return error.TestUnexpectedResult;
    defer allocator.free(icon);
    try std.testing.expectEqual(@as(usize, 2 + 16 * 16), icon.len);
    try std.testing.expectEqual(@as(u64, 16), icon[0]);
    try std.testing.expectEqual(@as(u64, 16), icon[1]);
    try std.testing.expectEqual(@as(u64, 0xFF_AA_BB_CC), icon[2]);

    var cls_buf: [64]u8 = undefined;
    const cls = formatWmClassPayload("steam_app_2379780", &cls_buf);
    try std.testing.expectEqualStrings("steam_app_2379780\x00steam_app_2379780\x00", cls);
}
