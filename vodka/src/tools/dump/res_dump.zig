// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: Win32 binary .RES resource file parser.

const std = @import("std");

pub const res_empty_header = [32]u8{
    0x00, 0x00, 0x00, 0x00, // DataSize = 0
    0x20, 0x00, 0x00, 0x00, // HeaderSize = 32
    0xFF, 0xFF, 0x00, 0x00, // Type = 0
    0xFF, 0xFF, 0x00, 0x00, // Name = 0
    0x00, 0x00, 0x00, 0x00, // DataVersion
    0x00, 0x00, // MemoryFlags
    0x00, 0x00, // LanguageId
    0x00, 0x00, 0x00, 0x00, // Version
    0x00, 0x00, 0x00, 0x00, // Characteristics
};

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn isRes(data: []const u8) bool {
    if (data.len < 32) return false;
    return std.mem.eql(u8, data[0..16], res_empty_header[0..16]);
}

pub fn resourceTypeName(id: u16) []const u8 {
    return switch (id) {
        1 => "RT_CURSOR",
        2 => "RT_BITMAP",
        3 => "RT_ICON",
        4 => "RT_MENU",
        5 => "RT_DIALOG",
        6 => "RT_STRING",
        7 => "RT_FONTDIR",
        8 => "RT_FONT",
        9 => "RT_ACCELERATOR",
        10 => "RT_RCDATA",
        11 => "RT_MESSAGETABLE",
        12 => "RT_GROUP_CURSOR",
        14 => "RT_GROUP_ICON",
        16 => "RT_VERSION",
        17 => "RT_DLGINCLUDE",
        19 => "RT_PLUGPLAY",
        20 => "RT_VXD",
        21 => "RT_ANICURSOR",
        22 => "RT_ANIICON",
        23 => "RT_HTML",
        24 => "RT_MANIFEST",
        else => "RT_CUSTOM",
    };
}

const IdOrName = union(enum) {
    ordinal: u16,
    name: []u8,

    fn deinit(self: IdOrName, allocator: std.mem.Allocator) void {
        switch (self) {
            .ordinal => {},
            .name => |n| allocator.free(n),
        }
    }
};

fn decodeUtf16LeAlloc(bytes: []const u8, allocator: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var i: usize = 0;
    while (i + 1 < bytes.len) : (i += 2) {
        const cu = std.mem.readInt(u16, bytes[i..][0..2], .little);
        if (cu == 0) break;
        var cp: u21 = cu;
        if (cu >= 0xD800 and cu <= 0xDBFF and i + 3 < bytes.len) {
            const low = std.mem.readInt(u16, bytes[i + 2 ..][0..2], .little);
            if (low >= 0xDC00 and low <= 0xDFFF) {
                cp = 0x10000 + ((@as(u21, cu - 0xD800) << 10) | @as(u21, low - 0xDC00));
                i += 2;
            }
        }
        var utf8_buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &utf8_buf) catch 0;
        if (n > 0) {
            try out.appendSlice(allocator, utf8_buf[0..n]);
        } else {
            try out.append(allocator, '?');
        }
    }
    return try out.toOwnedSlice(allocator);
}

fn readIdOrName(data: []const u8, pos: *usize, allocator: std.mem.Allocator) !IdOrName {
    if (pos.* + 2 > data.len) return error.TruncatedRes;
    const first = std.mem.readInt(u16, data[pos.*..][0..2], .little);
    if (first == 0xFFFF) {
        if (pos.* + 4 > data.len) return error.TruncatedRes;
        const ord = std.mem.readInt(u16, data[pos.* + 2 ..][0..2], .little);
        pos.* += 4;
        return .{ .ordinal = ord };
    }
    const start = pos.*;
    while (pos.* + 2 <= data.len) {
        const cu = std.mem.readInt(u16, data[pos.*..][0..2], .little);
        pos.* += 2;
        if (cu == 0) break;
    }
    const s = try decodeUtf16LeAlloc(data[start..pos.*], allocator);
    return .{ .name = s };
}

fn align4(v: usize) usize {
    return (v + 3) & ~@as(usize, 3);
}

fn decodeVersionInfo(payload: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const sig_bytes = [4]u8{ 0xBD, 0x04, 0xEF, 0xFE };
    const idx = std.mem.indexOf(u8, payload, &sig_bytes) orelse return;
    if (idx + 52 > payload.len) return;
    const ffi = payload[idx .. idx + 52];

    const struc_ver = std.mem.readInt(u32, ffi[4..8], .little);
    const fv_ms = std.mem.readInt(u32, ffi[8..12], .little);
    const fv_ls = std.mem.readInt(u32, ffi[12..16], .little);
    const pv_ms = std.mem.readInt(u32, ffi[16..20], .little);
    const pv_ls = std.mem.readInt(u32, ffi[20..24], .little);
    const flags = std.mem.readInt(u32, ffi[28..32], .little);
    const file_os = std.mem.readInt(u32, ffi[32..36], .little);
    const file_type = std.mem.readInt(u32, ffi[36..40], .little);
    const file_subtype = std.mem.readInt(u32, ffi[40..44], .little);

    const ftype_str: []const u8 = switch (file_type) {
        1 => "VFT_APP",
        2 => "VFT_DLL",
        3 => "VFT_DRV",
        4 => "VFT_FONT",
        5 => "VFT_VXD",
        7 => "VFT_STATIC_LIB",
        else => "VFT_UNKNOWN",
    };

    try appendFmt(out, allocator, "    VS_FIXEDFILEINFO:\n", .{});
    try appendFmt(out, allocator, "      StrucVersion:   {d}.{d}\n", .{ struc_ver >> 16, struc_ver & 0xFFFF });
    try appendFmt(out, allocator, "      FileVersion:    {d}.{d}.{d}.{d}\n", .{
        fv_ms >> 16, fv_ms & 0xFFFF, fv_ls >> 16, fv_ls & 0xFFFF,
    });
    try appendFmt(out, allocator, "      ProductVersion: {d}.{d}.{d}.{d}\n", .{
        pv_ms >> 16, pv_ms & 0xFFFF, pv_ls >> 16, pv_ls & 0xFFFF,
    });
    try appendFmt(out, allocator, "      FileFlags:      0x{X:0>8}\n", .{flags});
    try appendFmt(out, allocator, "      FileOS:         0x{X:0>8}\n", .{file_os});
    try appendFmt(out, allocator, "      FileType:       {d} ({s}), Subtype: {d}\n", .{ file_type, ftype_str, file_subtype });
}

fn decodeStringTable(block_id: u16, payload: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    var off: usize = 0;
    const base_id: u32 = if (block_id > 0) (@as(u32, block_id) - 1) * 16 else 0;
    try appendFmt(out, allocator, "    RT_STRING entries:\n", .{});
    for (0..16) |slot| {
        if (off + 2 > payload.len) break;
        const len_u16 = std.mem.readInt(u16, payload[off..][0..2], .little);
        off += 2;
        const byte_len = @as(usize, len_u16) * 2;
        if (off + byte_len > payload.len) break;
        if (len_u16 > 0) {
            const text = try decodeUtf16LeAlloc(payload[off .. off + byte_len], allocator);
            defer allocator.free(text);
            try appendFmt(out, allocator, "      [{d}] \"{s}\"\n", .{ base_id + @as(u32, @intCast(slot)), text });
        }
        off += byte_len;
    }
}

pub fn dumpRes(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (!isRes(data)) return error.InvalidRes;

    try appendFmt(out, allocator, "Win32 Binary Resource File (.RES)\n", .{});
    try appendFmt(out, allocator, "  Total Size: {d} bytes\n", .{data.len});

    var offset: usize = 32;
    var count: usize = 0;

    while (offset + 32 <= data.len) {
        const entry_start = offset;
        const data_size = std.mem.readInt(u32, data[offset..][0..4], .little);
        const header_size = std.mem.readInt(u32, data[offset + 4 ..][0..4], .little);
        if (header_size < 32 or entry_start + header_size > data.len) break;

        var pos: usize = offset + 8;
        const res_type = try readIdOrName(data, &pos, allocator);
        defer res_type.deinit(allocator);
        const res_name = try readIdOrName(data, &pos, allocator);
        defer res_name.deinit(allocator);

        pos = entry_start + align4(pos - entry_start);
        if (pos + 16 > entry_start + header_size) break;

        const data_version = std.mem.readInt(u32, data[pos..][0..4], .little);
        const mem_flags = std.mem.readInt(u16, data[pos + 4 ..][0..2], .little);
        const lang_id = std.mem.readInt(u16, data[pos + 6 ..][0..2], .little);
        const version = std.mem.readInt(u32, data[pos + 8 ..][0..4], .little);
        const chars = std.mem.readInt(u32, data[pos + 12 ..][0..4], .little);

        count += 1;
        try appendFmt(out, allocator, "\nResource #{d}:\n", .{count});
        switch (res_type) {
            .ordinal => |id| try appendFmt(out, allocator, "  Type:            {d} ({s})\n", .{ id, resourceTypeName(id) }),
            .name => |n| try appendFmt(out, allocator, "  Type:            \"{s}\"\n", .{n}),
        }
        switch (res_name) {
            .ordinal => |id| try appendFmt(out, allocator, "  Name:            {d}\n", .{id}),
            .name => |n| try appendFmt(out, allocator, "  Name:            \"{s}\"\n", .{n}),
        }
        try appendFmt(out, allocator, "  Language:        0x{X:0>4}\n", .{lang_id});
        try appendFmt(out, allocator, "  Data Size:       {d} bytes (Header: {d} bytes)\n", .{ data_size, header_size });
        try appendFmt(out, allocator, "  Memory Flags:    0x{X:0>4}  DataVersion: {d}  Version: {d}  Chars: 0x{X:0>8}\n", .{
            mem_flags, data_version, version, chars,
        });

        const payload_start = entry_start + header_size;
        const payload_end = @min(payload_start + data_size, data.len);
        const payload = data[payload_start..payload_end];

        switch (res_type) {
            .ordinal => |id| {
                if (id == 16) {
                    try decodeVersionInfo(payload, out, allocator);
                } else if (id == 6) {
                    const block_id: u16 = switch (res_name) {
                        .ordinal => |nid| nid,
                        .name => 0,
                    };
                    try decodeStringTable(block_id, payload, out, allocator);
                }
            },
            .name => {},
        }

        const next_off = align4(payload_start + data_size);
        if (next_off <= entry_start) break;
        offset = next_off;
    }

    try appendFmt(out, allocator, "\nTotal Resources: {d}\n", .{count});
}
