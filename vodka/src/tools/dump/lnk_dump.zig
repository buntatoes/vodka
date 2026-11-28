// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: Windows Shell Link (.LNK) parser.

const std = @import("std");

pub const shell_link_clsid = [16]u8{
    0x01, 0x14, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00,
    0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46,
};

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn isLnk(data: []const u8) bool {
    if (data.len < 76) return false;
    const hdr_size = std.mem.readInt(u32, data[0..4], .little);
    return hdr_size == 0x0000004C and std.mem.eql(u8, data[4..20], &shell_link_clsid);
}

fn formatFiletime(ft: u64, buf: *[32]u8) []const u8 {
    if (ft == 0) return "None";
    const epoch_diff: u64 = 11644473600;
    const secs_total = ft / 10_000_000;
    if (secs_total < epoch_diff) {
        return std.fmt.bufPrint(buf, "0x{X:0>16}", .{ft}) catch "0";
    }
    const unix_secs = secs_total - epoch_diff;
    const days: i64 = @intCast(unix_secs / 86400);
    const rem = unix_secs % 86400;
    const hh = rem / 3600;
    const mm = (rem % 3600) / 60;
    const ss = rem % 60;

    // Civil date from days since 1970-01-01 (Howard Hinnant algorithm)
    const z = days + 719468;
    const era = @divFloor(z, 146097);
    const doe: u64 = @intCast(z - era * 146097);
    const yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const y: i64 = @as(i64, @intCast(yoe)) + era * 400;
    const doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp = (5 * doy + 2) / 153;
    const d = doy - (153 * mp + 2) / 5 + 1;
    const m = if (mp < 10) mp + 3 else mp - 9;
    const year = y + (if (m <= 2) @as(i64, 1) else @as(i64, 0));

    return std.fmt.bufPrint(buf, "{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z", .{
        year, m, d, hh, mm, ss,
    }) catch "0";
}

fn decodeUtf16LeAlloc(bytes: []const u8, allocator: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var i: usize = 0;
    while (i + 1 < bytes.len) : (i += 2) {
        const cu = std.mem.readInt(u16, bytes[i..][0..2], .little);
        if (cu == 0) break;
        var utf8_buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(@as(u21, cu), &utf8_buf) catch 0;
        if (n > 0) {
            try out.appendSlice(allocator, utf8_buf[0..n]);
        } else {
            try out.append(allocator, '?');
        }
    }
    return try out.toOwnedSlice(allocator);
}

fn readCString(data: []const u8, off: usize) []const u8 {
    if (off >= data.len) return "";
    const end = std.mem.indexOfScalarPos(u8, data, off, 0) orelse data.len;
    return data[off..end];
}

fn readCountedStringAlloc(data: []const u8, pos: *usize, is_unicode: bool, allocator: std.mem.Allocator) ![]u8 {
    if (pos.* + 2 > data.len) return error.TruncatedLnk;
    const count = std.mem.readInt(u16, data[pos.*..][0..2], .little);
    pos.* += 2;
    if (is_unicode) {
        const byte_len = @as(usize, count) * 2;
        if (pos.* + byte_len > data.len) return error.TruncatedLnk;
        const s = try decodeUtf16LeAlloc(data[pos.* .. pos.* + byte_len], allocator);
        pos.* += byte_len;
        return s;
    } else {
        const byte_len = @as(usize, count);
        if (pos.* + byte_len > data.len) return error.TruncatedLnk;
        const s = try allocator.dupe(u8, data[pos.* .. pos.* + byte_len]);
        pos.* += byte_len;
        return s;
    }
}

fn driveTypeName(dt: u32) []const u8 {
    return switch (dt) {
        0 => "DRIVE_UNKNOWN",
        1 => "DRIVE_NO_ROOT_DIR",
        2 => "DRIVE_REMOVABLE",
        3 => "DRIVE_FIXED",
        4 => "DRIVE_REMOTE",
        5 => "DRIVE_CDROM",
        6 => "DRIVE_RAMDISK",
        else => "UNKNOWN",
    };
}

fn showCommandName(cmd: u32) []const u8 {
    return switch (cmd) {
        1 => "SW_SHOWNORMAL",
        3 => "SW_SHOWMAXIMIZED",
        7 => "SW_SHOWMINNOACTIVE",
        else => "OTHER",
    };
}

fn appendFlagList(out: *std.ArrayList(u8), allocator: std.mem.Allocator, value: u32, comptime names: []const struct { u32, []const u8 }) !void {
    var first = true;
    for (names) |entry| {
        if ((value & entry[0]) != 0) {
            if (!first) try out.appendSlice(allocator, " | ");
            try out.appendSlice(allocator, entry[1]);
            first = false;
        }
    }
    if (first) try out.appendSlice(allocator, "NONE");
}

pub fn dumpLnk(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (!isLnk(data)) return error.InvalidLnk;

    const link_flags = std.mem.readInt(u32, data[0x14..0x18], .little);
    const file_attrs = std.mem.readInt(u32, data[0x18..0x1C], .little);
    const creation_time = std.mem.readInt(u64, data[0x1C..0x24], .little);
    const access_time = std.mem.readInt(u64, data[0x24..0x2C], .little);
    const write_time = std.mem.readInt(u64, data[0x2C..0x34], .little);
    const file_size = std.mem.readInt(u32, data[0x34..0x38], .little);
    const icon_index = std.mem.readInt(i32, data[0x38..0x3C], .little);
    const show_cmd = std.mem.readInt(u32, data[0x3C..0x40], .little);
    const hot_key = std.mem.readInt(u16, data[0x40..0x42], .little);

    var ct_buf: [32]u8 = undefined;
    var at_buf: [32]u8 = undefined;
    var wt_buf: [32]u8 = undefined;

    try appendFmt(out, allocator, "Windows Shell Link (.LNK)\n", .{});
    try appendFmt(out, allocator, "  CLSID:           {{00021401-0000-0000-C000-000000000046}}\n", .{});
    try appendFmt(out, allocator, "  LinkFlags:       0x{X:0>8} (", .{link_flags});
    try appendFlagList(out, allocator, link_flags, &.{
        .{ 0x0001, "HasLinkTargetIDList" },
        .{ 0x0002, "HasLinkInfo" },
        .{ 0x0004, "HasName" },
        .{ 0x0008, "HasRelativePath" },
        .{ 0x0010, "HasWorkingDir" },
        .{ 0x0020, "HasArguments" },
        .{ 0x0040, "HasIconLocation" },
        .{ 0x0080, "IsUnicode" },
        .{ 0x0100, "ForceNoLinkInfo" },
        .{ 0x0200, "HasExpString" },
        .{ 0x0400, "RunInSeparateProcess" },
        .{ 0x1000, "HasDarwinID" },
        .{ 0x2000, "RunAsUser" },
    });
    try out.appendSlice(allocator, ")\n");

    try appendFmt(out, allocator, "  FileAttributes:  0x{X:0>8} (", .{file_attrs});
    try appendFlagList(out, allocator, file_attrs, &.{
        .{ 0x0001, "READONLY" },
        .{ 0x0002, "HIDDEN" },
        .{ 0x0004, "SYSTEM" },
        .{ 0x0010, "DIRECTORY" },
        .{ 0x0020, "ARCHIVE" },
        .{ 0x0080, "NORMAL" },
        .{ 0x0100, "TEMPORARY" },
        .{ 0x0200, "SPARSE" },
        .{ 0x0400, "REPARSE_POINT" },
        .{ 0x0800, "COMPRESSED" },
    });
    try out.appendSlice(allocator, ")\n");

    try appendFmt(out, allocator, "  CreationTime:    {s}\n", .{formatFiletime(creation_time, &ct_buf)});
    try appendFmt(out, allocator, "  AccessTime:      {s}\n", .{formatFiletime(access_time, &at_buf)});
    try appendFmt(out, allocator, "  WriteTime:       {s}\n", .{formatFiletime(write_time, &wt_buf)});
    try appendFmt(out, allocator, "  FileSize:        {d} bytes\n", .{file_size});
    try appendFmt(out, allocator, "  IconIndex:       {d}\n", .{icon_index});
    try appendFmt(out, allocator, "  ShowCommand:     {d} ({s})\n", .{ show_cmd, showCommandName(show_cmd) });
    try appendFmt(out, allocator, "  HotKey:          0x{X:0>4}\n", .{hot_key});

    var pos: usize = 76;

    // 1. LinkTargetIDList
    if ((link_flags & 0x0001) != 0 and pos + 2 <= data.len) {
        const id_list_size = std.mem.readInt(u16, data[pos..][0..2], .little);
        pos += 2;
        const list_end = @min(pos + id_list_size, data.len);
        var item_pos = pos;
        var item_count: usize = 0;
        try appendFmt(out, allocator, "\nLinkTargetIDList ({d} bytes):\n", .{id_list_size});
        while (item_pos + 2 <= list_end) {
            const item_size = std.mem.readInt(u16, data[item_pos..][0..2], .little);
            if (item_size == 0) break;
            if (item_size < 2 or item_pos + item_size > list_end) break;
            item_count += 1;
            const kind: u8 = if (item_size >= 3) data[item_pos + 2] else 0;
            try appendFmt(out, allocator, "  ItemID #{d}: size={d}, type=0x{X:0>2}\n", .{ item_count, item_size, kind });
            item_pos += item_size;
        }
        pos = list_end;
    }

    // 2. LinkInfo
    if ((link_flags & 0x0002) != 0 and pos + 28 <= data.len) {
        const li_start = pos;
        const li_size = std.mem.readInt(u32, data[li_start..][0..4], .little);
        const li_hdr_size = std.mem.readInt(u32, data[li_start + 4 ..][0..4], .little);
        const li_flags = std.mem.readInt(u32, data[li_start + 8 ..][0..4], .little);
        const vol_off = std.mem.readInt(u32, data[li_start + 12 ..][0..4], .little);
        const local_off = std.mem.readInt(u32, data[li_start + 16 ..][0..4], .little);
        const net_off = std.mem.readInt(u32, data[li_start + 20 ..][0..4], .little);
        const suffix_off = std.mem.readInt(u32, data[li_start + 24 ..][0..4], .little);
        const li_end = @min(li_start + li_size, data.len);
        const li_slice = data[li_start..li_end];

        try appendFmt(out, allocator, "\nLinkInfo ({d} bytes, HeaderSize: {d}, Flags: 0x{X:0>8}):\n", .{
            li_size, li_hdr_size, li_flags,
        });

        if ((li_flags & 0x01) != 0) {
            if (vol_off + 16 <= li_slice.len) {
                const drive_type = std.mem.readInt(u32, li_slice[vol_off + 4 ..][0..4], .little);
                const serial = std.mem.readInt(u32, li_slice[vol_off + 8 ..][0..4], .little);
                const label_off = std.mem.readInt(u32, li_slice[vol_off + 12 ..][0..4], .little);
                const label = readCString(li_slice, vol_off + label_off);
                try appendFmt(out, allocator, "  VolumeID:        Type={s}, Serial=0x{X:0>8}, Label=\"{s}\"\n", .{
                    driveTypeName(drive_type), serial, label,
                });
            }
            if (local_off < li_slice.len) {
                try appendFmt(out, allocator, "  LocalBasePath:   {s}\n", .{readCString(li_slice, local_off)});
            }
        }
        if ((li_flags & 0x02) != 0 and net_off + 20 <= li_slice.len) {
            const net_name_off = std.mem.readInt(u32, li_slice[net_off + 8 ..][0..4], .little);
            const dev_name_off = std.mem.readInt(u32, li_slice[net_off + 12 ..][0..4], .little);
            const net_name = readCString(li_slice, net_off + net_name_off);
            try appendFmt(out, allocator, "  NetworkShare:    {s}\n", .{net_name});
            if (dev_name_off > 0) {
                try appendFmt(out, allocator, "  DeviceName:      {s}\n", .{readCString(li_slice, net_off + dev_name_off)});
            }
        }
        if (suffix_off < li_slice.len) {
            const suffix = readCString(li_slice, suffix_off);
            if (suffix.len > 0) {
                try appendFmt(out, allocator, "  CommonPathSuffix: {s}\n", .{suffix});
            }
        }
        pos = li_end;
    }

    // 3. StringData
    const is_unicode = (link_flags & 0x0080) != 0;
    const string_fields = [_]struct { mask: u32, label: []const u8 }{
        .{ .mask = 0x0004, .label = "Name" },
        .{ .mask = 0x0008, .label = "RelativePath" },
        .{ .mask = 0x0010, .label = "WorkingDir" },
        .{ .mask = 0x0020, .label = "Arguments" },
        .{ .mask = 0x0040, .label = "IconLocation" },
    };

    var printed_sd_hdr = false;
    for (string_fields) |field| {
        if ((link_flags & field.mask) != 0 and pos + 2 <= data.len) {
            if (!printed_sd_hdr) {
                try appendFmt(out, allocator, "\nStringData ({s}):\n", .{if (is_unicode) "UTF-16LE" else "ANSI"});
                printed_sd_hdr = true;
            }
            const val = readCountedStringAlloc(data, &pos, is_unicode, allocator) catch break;
            defer allocator.free(val);
            try appendFmt(out, allocator, "  {s: <15}: {s}\n", .{ field.label, val });
        }
    }
}
