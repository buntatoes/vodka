// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: Microsoft MSF 7.0 PDB & CodeView RSDS/NB10 decoder.

const std = @import("std");

pub const msf7_magic = "Microsoft C/C++ MSF 7.00\r\n\x1aDS\x00\x00\x00";

pub const SuperBlock = struct {
    block_size: u32,
    free_block_map_block: u32,
    num_blocks: u32,
    num_directory_bytes: u32,
    unknown: u32,
    block_map_addr: u32,
};

pub const PdbInfo = struct {
    version: u32,
    signature: u32,
    age: u32,
    guid: [16]u8,
};

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn formatGuid(guid: [16]u8, buf: *[38]u8) []const u8 {
    const d1 = std.mem.readInt(u32, guid[0..4], .little);
    const d2 = std.mem.readInt(u16, guid[4..6], .little);
    const d3 = std.mem.readInt(u16, guid[6..8], .little);
    return std.fmt.bufPrint(
        buf,
        "{{{X:0>8}-{X:0>4}-{X:0>4}-{X:0>2}{X:0>2}-{X:0>2}{X:0>2}{X:0>2}{X:0>2}{X:0>2}{X:0>2}}}",
        .{
            d1,       d2,       d3,
            guid[8],  guid[9],  guid[10],
            guid[11], guid[12], guid[13],
            guid[14], guid[15],
        },
    ) catch "{00000000-0000-0000-0000-000000000000}";
}

pub fn isMsf7(data: []const u8) bool {
    return data.len >= msf7_magic.len and std.mem.eql(u8, data[0..msf7_magic.len], msf7_magic);
}

pub fn isCodeView(data: []const u8) bool {
    if (data.len < 4) return false;
    return std.mem.eql(u8, data[0..4], "RSDS") or std.mem.eql(u8, data[0..4], "NB10");
}

pub fn dumpCodeView(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (data.len < 4) return error.TruncatedCodeView;
    const sig = data[0..4];
    if (std.mem.eql(u8, sig, "RSDS")) {
        if (data.len < 24) return error.TruncatedCodeView;
        var guid: [16]u8 = undefined;
        @memcpy(&guid, data[4..20]);
        const age = std.mem.readInt(u32, data[20..24], .little);
        const path_slice = data[24..];
        const path_end = std.mem.indexOfScalar(u8, path_slice, 0) orelse path_slice.len;
        var guid_buf: [38]u8 = undefined;
        const guid_str = formatGuid(guid, &guid_buf);
        try appendFmt(out, allocator, "  CodeView Format: RSDS (PDB 7.0)\n", .{});
        try appendFmt(out, allocator, "  GUID:            {s}\n", .{guid_str});
        try appendFmt(out, allocator, "  Age:             {d}\n", .{age});
        try appendFmt(out, allocator, "  PDB Path:        {s}\n", .{path_slice[0..path_end]});
        return;
    }
    if (std.mem.eql(u8, sig, "NB10")) {
        if (data.len < 16) return error.TruncatedCodeView;
        const offset = std.mem.readInt(u32, data[4..8], .little);
        const timestamp = std.mem.readInt(u32, data[8..12], .little);
        const age = std.mem.readInt(u32, data[12..16], .little);
        const path_slice = data[16..];
        const path_end = std.mem.indexOfScalar(u8, path_slice, 0) orelse path_slice.len;
        try appendFmt(out, allocator, "  CodeView Format: NB10 (PDB 2.0)\n", .{});
        try appendFmt(out, allocator, "  Offset:          0x{X:0>8}\n", .{offset});
        try appendFmt(out, allocator, "  Signature:       0x{X:0>8}\n", .{timestamp});
        try appendFmt(out, allocator, "  Age:             {d}\n", .{age});
        try appendFmt(out, allocator, "  PDB Path:        {s}\n", .{path_slice[0..path_end]});
        return;
    }
    try appendFmt(out, allocator, "  CodeView Format: Unknown ('{s}')\n", .{sig});
}

fn streamName(index: usize) []const u8 {
    return switch (index) {
        0 => "Old MSF Directory",
        1 => "PDB Info Stream",
        2 => "TPI Stream",
        3 => "DBI Stream",
        4 => "IPI Stream",
        else => "Data Stream",
    };
}

fn pdbVersionName(ver: u32) []const u8 {
    return switch (ver) {
        19941610 => "VC2",
        19950623 => "VC4",
        19950814 => "VC41",
        19960307 => "VC50",
        19970604 => "VC98",
        19990604 => "VC70Dep",
        20000404 => "VC70",
        20030901 => "VC80",
        20091201 => "VC110",
        20140508 => "VC140",
        else => "Unknown",
    };
}

fn readBlocksAlloc(
    data: []const u8,
    block_size: usize,
    block_indices: []const u32,
    total_bytes: usize,
    allocator: std.mem.Allocator,
) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(allocator);
    var remaining = total_bytes;
    for (block_indices) |blk| {
        if (remaining == 0) break;
        const off = @as(usize, blk) * block_size;
        if (off >= data.len) break;
        const avail = @min(block_size, data.len - off);
        const take = @min(avail, remaining);
        try buf.appendSlice(allocator, data[off .. off + take]);
        remaining -= take;
    }
    return try buf.toOwnedSlice(allocator);
}

pub fn dumpPdb(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (isCodeView(data)) {
        try appendFmt(out, allocator, "CodeView Debug Record\n", .{});
        try dumpCodeView(data, out, allocator);
        return;
    }
    if (!isMsf7(data) or data.len < 56) return error.InvalidPdb;

    const sb = SuperBlock{
        .block_size = std.mem.readInt(u32, data[32..36], .little),
        .free_block_map_block = std.mem.readInt(u32, data[36..40], .little),
        .num_blocks = std.mem.readInt(u32, data[40..44], .little),
        .num_directory_bytes = std.mem.readInt(u32, data[44..48], .little),
        .unknown = std.mem.readInt(u32, data[48..52], .little),
        .block_map_addr = std.mem.readInt(u32, data[52..56], .little),
    };

    try appendFmt(out, allocator, "Microsoft MSF 7.0 PDB\n", .{});
    try appendFmt(out, allocator, "  Block Size:          {d} bytes\n", .{sb.block_size});
    try appendFmt(out, allocator, "  Free Block Map:      {d}\n", .{sb.free_block_map_block});
    try appendFmt(out, allocator, "  Num Blocks:          {d}\n", .{sb.num_blocks});
    try appendFmt(out, allocator, "  Directory Bytes:     {d}\n", .{sb.num_directory_bytes});
    try appendFmt(out, allocator, "  Block Map Addr:      {d}\n", .{sb.block_map_addr});

    if (sb.block_size == 0 or sb.block_size > 1024 * 1024) return error.InvalidPdb;
    const bs: usize = sb.block_size;
    const dir_block_count: usize = (sb.num_directory_bytes + sb.block_size - 1) / sb.block_size;
    const block_map_off = @as(usize, sb.block_map_addr) * bs;
    if (block_map_off + dir_block_count * 4 > data.len) return;

    var dir_blocks: std.ArrayList(u32) = .empty;
    defer dir_blocks.deinit(allocator);
    for (0..dir_block_count) |i| {
        const off = block_map_off + i * 4;
        try dir_blocks.append(allocator, std.mem.readInt(u32, data[off..][0..4], .little));
    }

    const dir_bytes = try readBlocksAlloc(data, bs, dir_blocks.items, sb.num_directory_bytes, allocator);
    defer allocator.free(dir_bytes);
    if (dir_bytes.len < 4) return;

    const num_streams = std.mem.readInt(u32, dir_bytes[0..4], .little);
    const sizes_end = 4 + @as(usize, num_streams) * 4;
    if (sizes_end > dir_bytes.len) return;

    try appendFmt(out, allocator, "\nStream Directory ({d} streams):\n", .{num_streams});

    var stream_sizes: std.ArrayList(u32) = .empty;
    defer stream_sizes.deinit(allocator);
    for (0..num_streams) |i| {
        const off = 4 + i * 4;
        try stream_sizes.append(allocator, std.mem.readInt(u32, dir_bytes[off..][0..4], .little));
    }

    var cursor: usize = sizes_end;
    var pdb_info_blocks: std.ArrayList(u32) = .empty;
    defer pdb_info_blocks.deinit(allocator);
    var pdb_info_size: usize = 0;

    for (stream_sizes.items, 0..) |sz, idx| {
        const is_nil = (sz == 0xFFFFFFFF);
        const nblks: usize = if (is_nil or sz == 0) 0 else (@as(usize, sz) + bs - 1) / bs;
        if (is_nil) {
            try appendFmt(out, allocator, "  Stream {d: >3}: (nil)                 [{s}]\n", .{ idx, streamName(idx) });
            continue;
        }
        try appendFmt(out, allocator, "  Stream {d: >3}: {d: >10} bytes ({d} blocks) [{s}]\n", .{ idx, sz, nblks, streamName(idx) });
        if (cursor + nblks * 4 <= dir_bytes.len) {
            if (idx == 1) {
                pdb_info_size = sz;
                for (0..nblks) |b| {
                    const boff = cursor + b * 4;
                    try pdb_info_blocks.append(allocator, std.mem.readInt(u32, dir_bytes[boff..][0..4], .little));
                }
            }
            cursor += nblks * 4;
        }
    }

    if (pdb_info_size >= 28 and pdb_info_blocks.items.len > 0) {
        const info_bytes = try readBlocksAlloc(data, bs, pdb_info_blocks.items, pdb_info_size, allocator);
        defer allocator.free(info_bytes);
        if (info_bytes.len >= 28) {
            var info = PdbInfo{
                .version = std.mem.readInt(u32, info_bytes[0..4], .little),
                .signature = std.mem.readInt(u32, info_bytes[4..8], .little),
                .age = std.mem.readInt(u32, info_bytes[8..12], .little),
                .guid = undefined,
            };
            @memcpy(&info.guid, info_bytes[12..28]);
            var guid_buf: [38]u8 = undefined;
            const guid_str = formatGuid(info.guid, &guid_buf);

            try appendFmt(out, allocator, "\nPDB Info Stream (Stream 1):\n", .{});
            try appendFmt(out, allocator, "  Version:             {d} ({s})\n", .{ info.version, pdbVersionName(info.version) });
            try appendFmt(out, allocator, "  Signature:           0x{X:0>8}\n", .{info.signature});
            try appendFmt(out, allocator, "  Age:                 {d}\n", .{info.age});
            try appendFmt(out, allocator, "  GUID:                {s}\n", .{guid_str});

            if (info_bytes.len >= 32) {
                const names_len = std.mem.readInt(u32, info_bytes[28..32], .little);
                if (names_len > 0 and 32 + @as(usize, names_len) <= info_bytes.len) {
                    const names_buf = info_bytes[32 .. 32 + names_len];
                    try appendFmt(out, allocator, "  Named Streams Buffer: {d} bytes\n", .{names_len});
                    var p: usize = 0;
                    while (p < names_buf.len) {
                        const end = std.mem.indexOfScalarPos(u8, names_buf, p, 0) orelse names_buf.len;
                        if (end > p) {
                            try appendFmt(out, allocator, "    - {s}\n", .{names_buf[p..end]});
                        }
                        p = end + 1;
                    }
                }
            }
        }
    }
}
