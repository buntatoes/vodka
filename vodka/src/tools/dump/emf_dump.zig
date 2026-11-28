// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: Windows Enhanced Metafile (.EMF) & WMF record parser.

const std = @import("std");

pub const emf_signature: u32 = 0x464D4520; // " EMF" in little-endian
pub const aldus_wmf_magic: u32 = 0x9AC6CDD7;

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn isEmf(data: []const u8) bool {
    if (data.len < 88) return false;
    const rec_type = std.mem.readInt(u32, data[0..4], .little);
    const rec_size = std.mem.readInt(u32, data[4..8], .little);
    const sig = std.mem.readInt(u32, data[40..44], .little);
    return rec_type == 1 and rec_size >= 88 and sig == emf_signature;
}

pub fn isWmf(data: []const u8) bool {
    if (data.len >= 40 and std.mem.readInt(u32, data[0..4], .little) == aldus_wmf_magic) {
        return true;
    }
    if (data.len >= 18) {
        const wmf_type = std.mem.readInt(u16, data[0..2], .little);
        const hdr_size = std.mem.readInt(u16, data[2..4], .little);
        const version = std.mem.readInt(u16, data[4..6], .little);
        if ((wmf_type == 1 or wmf_type == 2) and hdr_size == 9 and (version == 0x0100 or version == 0x0300)) {
            return true;
        }
    }
    return false;
}

pub fn emrTypeName(rec_type: u32) []const u8 {
    return switch (rec_type) {
        1 => "EMR_HEADER",
        2 => "EMR_POLYBEZIER",
        3 => "EMR_POLYGON",
        4 => "EMR_POLYLINE",
        5 => "EMR_POLYBEZIERTO",
        6 => "EMR_POLYLINETO",
        7 => "EMR_POLYPOLYLINE",
        8 => "EMR_POLYPOLYGON",
        9 => "EMR_SETWINDOWEXTEX",
        10 => "EMR_SETWINDOWORGEX",
        11 => "EMR_SETVIEWPORTEXTEX",
        12 => "EMR_SETVIEWPORTORGEX",
        13 => "EMR_SETBRUSHORGEX",
        14 => "EMR_EOF",
        15 => "EMR_SETPIXELV",
        17 => "EMR_SETMAPMODE",
        18 => "EMR_SETBKMODE",
        19 => "EMR_SETPOLYFILLMODE",
        20 => "EMR_SETROP2",
        21 => "EMR_SETSTRETCHBLTMODE",
        22 => "EMR_SETTEXTALIGN",
        24 => "EMR_SETTEXTCOLOR",
        25 => "EMR_SETBKCOLOR",
        26 => "EMR_OFFSETCLIPRGN",
        27 => "EMR_MOVETOEX",
        33 => "EMR_SAVEDC",
        34 => "EMR_RESTOREDC",
        35 => "EMR_SETWORLDTRANSFORM",
        36 => "EMR_MODIFYWORLDTRANSFORM",
        37 => "EMR_SELECTOBJECT",
        38 => "EMR_CREATEPEN",
        39 => "EMR_CREATEBRUSHINDIRECT",
        40 => "EMR_DELETEOBJECT",
        42 => "EMR_ELLIPSE",
        43 => "EMR_RECTANGLE",
        44 => "EMR_ROUNDRECT",
        45 => "EMR_ARC",
        46 => "EMR_CHORD",
        47 => "EMR_PIE",
        48 => "EMR_SELECTPALETTE",
        54 => "EMR_LINETO",
        70 => "EMR_GDICOMMENT",
        76 => "EMR_BITBLT",
        81 => "EMR_STRETCHDIBITS",
        82 => "EMR_EXTCREATEFONTINDIRECTW",
        83 => "EMR_EXTTEXTOUTA",
        84 => "EMR_EXTTEXTOUTW",
        85 => "EMR_POLYBEZIER16",
        86 => "EMR_POLYGON16",
        87 => "EMR_POLYLINE16",
        88 => "EMR_POLYBEZIERTO16",
        89 => "EMR_POLYLINETO16",
        91 => "EMR_POLYPOLYGON16",
        95 => "EMR_EXTCREATEPEN",
        else => "EMR_UNKNOWN",
    };
}

pub fn wmfFuncName(func: u16) []const u8 {
    return switch (func) {
        0x0000 => "META_EOF",
        0x001E => "META_SAVEDC",
        0x0102 => "META_SETBKMODE",
        0x0103 => "META_SETMAPMODE",
        0x0104 => "META_SETROP2",
        0x0106 => "META_SETPOLYFILLMODE",
        0x0127 => "META_RESTOREDC",
        0x012D => "META_SELECTOBJECT",
        0x012E => "META_SETTEXTALIGN",
        0x01F0 => "META_DELETEOBJECT",
        0x0201 => "META_SETBKCOLOR",
        0x0209 => "META_SETTEXTCOLOR",
        0x020B => "META_SETWINDOWORG",
        0x020C => "META_SETWINDOWEXT",
        0x0213 => "META_LINETO",
        0x0214 => "META_MOVETO",
        0x02FA => "META_CREATEPENINDIRECT",
        0x02FB => "META_CREATEFONTINDIRECT",
        0x02FC => "META_CREATEBRUSHINDIRECT",
        0x0324 => "META_POLYGON",
        0x0325 => "META_POLYLINE",
        0x0418 => "META_ELLIPSE",
        0x041B => "META_RECTANGLE",
        0x0521 => "META_TEXTOUT",
        0x0A32 => "META_EXTTEXTOUT",
        else => "META_UNKNOWN",
    };
}

fn decodeUtf16LeAlloc(bytes: []const u8, allocator: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var i: usize = 0;
    while (i + 1 < bytes.len) : (i += 2) {
        const cu = std.mem.readInt(u16, bytes[i..][0..2], .little);
        if (cu == 0) {
            if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') {
                try out.append(allocator, ' ');
            }
            continue;
        }
        var utf8_buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(@as(u21, cu), &utf8_buf) catch 0;
        if (n > 0) {
            try out.appendSlice(allocator, utf8_buf[0..n]);
        }
    }
    while (out.items.len > 0 and out.items[out.items.len - 1] == ' ') {
        _ = out.pop();
    }
    return try out.toOwnedSlice(allocator);
}

pub fn dumpEmfOrWmf(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (isEmf(data)) {
        try dumpEmf(data, out, allocator);
    } else if (isWmf(data)) {
        try dumpWmf(data, out, allocator);
    } else {
        return error.InvalidMetafile;
    }
}

pub fn dumpEmf(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (!isEmf(data)) return error.InvalidEmf;

    const bounds_l = std.mem.readInt(i32, data[8..12], .little);
    const bounds_t = std.mem.readInt(i32, data[12..16], .little);
    const bounds_r = std.mem.readInt(i32, data[16..20], .little);
    const bounds_b = std.mem.readInt(i32, data[20..24], .little);

    const frame_l = std.mem.readInt(i32, data[24..28], .little);
    const frame_t = std.mem.readInt(i32, data[28..32], .little);
    const frame_r = std.mem.readInt(i32, data[32..36], .little);
    const frame_b = std.mem.readInt(i32, data[36..40], .little);

    const version = std.mem.readInt(u32, data[44..48], .little);
    const n_bytes = std.mem.readInt(u32, data[48..52], .little);
    const n_records = std.mem.readInt(u32, data[52..56], .little);
    const n_handles = std.mem.readInt(u16, data[56..58], .little);
    const n_desc = std.mem.readInt(u32, data[60..64], .little);
    const off_desc = std.mem.readInt(u32, data[64..68], .little);
    const n_pal = std.mem.readInt(u32, data[68..72], .little);
    const dev_cx = std.mem.readInt(i32, data[72..76], .little);
    const dev_cy = std.mem.readInt(i32, data[76..80], .little);
    const mm_cx = std.mem.readInt(i32, data[80..84], .little);
    const mm_cy = std.mem.readInt(i32, data[84..88], .little);

    try appendFmt(out, allocator, "Windows Enhanced Metafile (.EMF)\n", .{});
    try appendFmt(out, allocator, "  Signature:     \" EMF\" (0x{X:0>8})\n", .{emf_signature});
    try appendFmt(out, allocator, "  Version:       0x{X:0>8}\n", .{version});
    try appendFmt(out, allocator, "  Bounds:        ({d}, {d}) - ({d}, {d})\n", .{ bounds_l, bounds_t, bounds_r, bounds_b });
    try appendFmt(out, allocator, "  Frame (0.01mm): ({d}, {d}) - ({d}, {d})\n", .{ frame_l, frame_t, frame_r, frame_b });
    try appendFmt(out, allocator, "  Size:          {d} bytes, Records: {d}, Handles: {d}, PalEntries: {d}\n", .{
        n_bytes, n_records, n_handles, n_pal,
    });
    try appendFmt(out, allocator, "  Device:        {d}x{d} px ({d}x{d} mm)\n", .{ dev_cx, dev_cy, mm_cx, mm_cy });

    if (n_desc > 0 and off_desc > 0 and off_desc + @as(usize, n_desc) * 2 <= data.len) {
        const desc = try decodeUtf16LeAlloc(data[off_desc .. off_desc + @as(usize, n_desc) * 2], allocator);
        defer allocator.free(desc);
        try appendFmt(out, allocator, "  Description:   \"{s}\"\n", .{desc});
    }

    try appendFmt(out, allocator, "\nEMF Records:\n", .{});
    var off: usize = 0;
    var rec_idx: usize = 0;
    while (off + 8 <= data.len) {
        const rec_type = std.mem.readInt(u32, data[off..][0..4], .little);
        const rec_size = std.mem.readInt(u32, data[off + 4 ..][0..4], .little);
        if (rec_size < 8 or off + rec_size > data.len) break;
        rec_idx += 1;
        try appendFmt(out, allocator, "  [{d: >4}] @0x{X:0>6} {s: <26} (type={d: >3}, size={d})\n", .{
            rec_idx, off, emrTypeName(rec_type), rec_type, rec_size,
        });
        off += rec_size;
        if (rec_type == 14) break; // EMR_EOF
    }
}

pub fn dumpWmf(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    var pos: usize = 0;
    try appendFmt(out, allocator, "Windows Metafile (.WMF)\n", .{});

    if (data.len >= 22 and std.mem.readInt(u32, data[0..4], .little) == aldus_wmf_magic) {
        const left = std.mem.readInt(i16, data[6..8], .little);
        const top = std.mem.readInt(i16, data[8..10], .little);
        const right = std.mem.readInt(i16, data[10..12], .little);
        const bottom = std.mem.readInt(i16, data[12..14], .little);
        const inch = std.mem.readInt(u16, data[14..16], .little);
        const checksum = std.mem.readInt(u16, data[20..22], .little);
        try appendFmt(out, allocator, "  Aldus Placeable Header:\n", .{});
        try appendFmt(out, allocator, "    BBox:        ({d}, {d}) - ({d}, {d})\n", .{ left, top, right, bottom });
        try appendFmt(out, allocator, "    Units/Inch:  {d}, Checksum: 0x{X:0>4}\n", .{ inch, checksum });
        pos = 22;
    }

    if (pos + 18 > data.len) return error.InvalidWmf;
    const wmf_type = std.mem.readInt(u16, data[pos..][0..2], .little);
    const hdr_size = std.mem.readInt(u16, data[pos + 2 ..][0..2], .little);
    const version = std.mem.readInt(u16, data[pos + 4 ..][0..2], .little);
    const size_words = std.mem.readInt(u32, data[pos + 6 ..][0..4], .little);
    const no_objects = std.mem.readInt(u16, data[pos + 10 ..][0..2], .little);
    const max_rec = std.mem.readInt(u32, data[pos + 12 ..][0..4], .little);

    try appendFmt(out, allocator, "  METAHEADER:\n", .{});
    try appendFmt(out, allocator, "    Type:        {d} ({s})\n", .{ wmf_type, if (wmf_type == 1) "MEMORY" else "DISK" });
    try appendFmt(out, allocator, "    Version:     0x{X:0>4}\n", .{version});
    try appendFmt(out, allocator, "    Size:        {d} words ({d} bytes)\n", .{ size_words, size_words * 2 });
    try appendFmt(out, allocator, "    Objects:     {d}, MaxRecord: {d} words\n", .{ no_objects, max_rec });

    pos += @as(usize, hdr_size) * 2;
    try appendFmt(out, allocator, "\nWMF Records:\n", .{});
    var idx: usize = 0;
    while (pos + 6 <= data.len) {
        const rec_words = std.mem.readInt(u32, data[pos..][0..4], .little);
        const func = std.mem.readInt(u16, data[pos + 4 ..][0..2], .little);
        const rec_bytes = @as(usize, rec_words) * 2;
        if (rec_words < 3 or pos + rec_bytes > data.len) break;
        idx += 1;
        try appendFmt(out, allocator, "  [{d: >4}] @0x{X:0>6} {s: <24} (func=0x{X:0>4}, size={d} bytes)\n", .{
            idx, pos, wmfFuncName(func), func, rec_bytes,
        });
        pos += rec_bytes;
        if (func == 0) break; // META_EOF
    }
}
