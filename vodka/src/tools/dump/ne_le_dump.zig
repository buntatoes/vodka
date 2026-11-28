// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: 16-bit Windows NE and 32-bit Linear Executable LE/LX parser.

const std = @import("std");

pub const NeLeKind = enum { ne, le, lx };

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn findHeaderOffset(data: []const u8) ?struct { kind: NeLeKind, offset: usize } {
    if (data.len >= 64 and data[0] == 'M' and data[1] == 'Z') {
        const lfanew = std.mem.readInt(u32, data[0x3C..0x40], .little);
        if (lfanew >= 0x40 and lfanew + 2 <= data.len) {
            const sig = data[lfanew .. lfanew + 2];
            if (std.mem.eql(u8, sig, "NE")) return .{ .kind = .ne, .offset = lfanew };
            if (std.mem.eql(u8, sig, "LE")) return .{ .kind = .le, .offset = lfanew };
            if (std.mem.eql(u8, sig, "LX")) return .{ .kind = .lx, .offset = lfanew };
        }
    }
    if (data.len >= 64) {
        const sig = data[0..2];
        if (std.mem.eql(u8, sig, "NE")) return .{ .kind = .ne, .offset = 0 };
        if (std.mem.eql(u8, sig, "LE")) return .{ .kind = .le, .offset = 0 };
        if (std.mem.eql(u8, sig, "LX")) return .{ .kind = .lx, .offset = 0 };
    }
    return null;
}

fn targetOsName(os: u16) []const u8 {
    return switch (os) {
        0 => "Unknown",
        1 => "OS/2",
        2 => "Windows 16-bit",
        3 => "MS-DOS 4.x",
        4 => "Windows 386",
        5 => "BOSS",
        else => "Other",
    };
}

fn leCpuName(cpu: u16) []const u8 {
    return switch (cpu) {
        1 => "Intel 80286",
        2 => "Intel 80386",
        3 => "Intel 80486",
        4 => "Intel Pentium",
        else => "Unknown",
    };
}

fn neResTypeName(id: u16) []const u8 {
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
        12 => "RT_GROUP_CURSOR",
        14 => "RT_GROUP_ICON",
        16 => "RT_VERSION",
        else => "RT_OTHER",
    };
}

fn dumpPascalNameTable(data: []const u8, start: usize, title: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (start == 0 or start >= data.len) return;
    try appendFmt(out, allocator, "\n{s}:\n", .{title});
    var pos = start;
    var idx: usize = 0;
    while (pos < data.len) {
        const name_len = data[pos];
        pos += 1;
        if (name_len == 0) break;
        if (pos + name_len + 2 > data.len) break;
        const name = data[pos .. pos + name_len];
        pos += name_len;
        const ordinal = std.mem.readInt(u16, data[pos..][0..2], .little);
        pos += 2;
        if (idx == 0) {
            try appendFmt(out, allocator, "  Module Name: \"{s}\" (ordinal={d})\n", .{ name, ordinal });
        } else {
            try appendFmt(out, allocator, "  Ordinal {d: >4}: {s}\n", .{ ordinal, name });
        }
        idx += 1;
    }
}

fn dumpNe(data: []const u8, ne_off: usize, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (ne_off + 64 > data.len) return error.TruncatedNe;
    const h = data[ne_off .. ne_off + 64];

    const link_ver = h[2];
    const link_rev = h[3];
    const entry_off = std.mem.readInt(u16, h[4..6], .little);
    const entry_len = std.mem.readInt(u16, h[6..8], .little);
    const crc = std.mem.readInt(u32, h[8..12], .little);
    const prog_flags = h[12];
    const appl_flags = h[13];
    const auto_ds = std.mem.readInt(u16, h[14..16], .little);
    const heap_sz = std.mem.readInt(u16, h[16..18], .little);
    const stack_sz = std.mem.readInt(u16, h[18..20], .little);
    const ip = std.mem.readInt(u16, h[20..22], .little);
    const cs = std.mem.readInt(u16, h[22..24], .little);
    const sp = std.mem.readInt(u16, h[24..26], .little);
    const ss = std.mem.readInt(u16, h[26..28], .little);
    const seg_count = std.mem.readInt(u16, h[28..30], .little);
    const mod_refs = std.mem.readInt(u16, h[30..32], .little);
    const nonres_size = std.mem.readInt(u16, h[32..34], .little);
    const seg_tab_off = std.mem.readInt(u16, h[34..36], .little);
    const res_tab_off = std.mem.readInt(u16, h[36..38], .little);
    const resid_name_off = std.mem.readInt(u16, h[38..40], .little);
    const mod_ref_off = std.mem.readInt(u16, h[40..42], .little);
    const imp_name_off = std.mem.readInt(u16, h[42..44], .little);
    const nonres_off = std.mem.readInt(u32, h[44..48], .little);
    const align_shift_raw = std.mem.readInt(u16, h[50..52], .little);
    const align_shift: u5 = @intCast(@min(if (align_shift_raw == 0) 9 else align_shift_raw, 15));
    const target_os = h[54];
    const win_minor = h[62];
    const win_major = h[63];

    try appendFmt(out, allocator, "16-bit Windows New Executable (NE)\n", .{});
    try appendFmt(out, allocator, "  Header Offset:     0x{X:0>4}\n", .{ne_off});
    try appendFmt(out, allocator, "  Linker Version:    {d}.{d}\n", .{ link_ver, link_rev });
    try appendFmt(out, allocator, "  Target OS:         {s} ({d}), Expected WinVer: {d}.{d}\n", .{
        targetOsName(target_os), target_os, win_major, win_minor,
    });
    try appendFmt(out, allocator, "  Module Type:       {s}\n", .{if ((appl_flags & 0x80) != 0) "DLL / Library / Font" else "Executable"});
    try appendFmt(out, allocator, "  Flags:             Program=0x{X:0>2}, App=0x{X:0>2}, CRC=0x{X:0>8}\n", .{ prog_flags, appl_flags, crc });
    try appendFmt(out, allocator, "  Entry CS:IP:       {X:0>4}:{X:0>4}  Stack SS:SP: {X:0>4}:{X:0>4}\n", .{ cs, ip, ss, sp });
    try appendFmt(out, allocator, "  AutoDS:            {d}  HeapSize: {d}  StackSize: {d}  AlignShift: {d}\n", .{
        auto_ds, heap_sz, stack_sz, align_shift,
    });
    try appendFmt(out, allocator, "  Tables:            Segments={d} ModRefs={d} EntryLen={d} NonResSize={d}\n", .{
        seg_count, mod_refs, entry_len, nonres_size,
    });

    // Segment table
    if (seg_count > 0 and ne_off + seg_tab_off < data.len) {
        try appendFmt(out, allocator, "\nSegment Table ({d} segments):\n", .{seg_count});
        var pos = ne_off + seg_tab_off;
        for (0..seg_count) |i| {
            if (pos + 8 > data.len) break;
            const sector = std.mem.readInt(u16, data[pos..][0..2], .little);
            const raw_len = std.mem.readInt(u16, data[pos + 2 ..][0..2], .little);
            const flags = std.mem.readInt(u16, data[pos + 4 ..][0..2], .little);
            const min_alloc = std.mem.readInt(u16, data[pos + 6 ..][0..2], .little);
            const file_off: u32 = @as(u32, sector) << align_shift;
            const seg_kind: []const u8 = if ((flags & 0x0001) != 0) "DATA" else "CODE";
            try appendFmt(out, allocator, "  Seg #{d: >2}: {s} FileOff=0x{X:0>6} Len=0x{X:0>4} MinAlloc=0x{X:0>4} Flags=0x{X:0>4}", .{
                i + 1, seg_kind, file_off, raw_len, min_alloc, flags,
            });
            if ((flags & 0x0010) != 0) try out.appendSlice(allocator, " MOVABLE");
            if ((flags & 0x0040) != 0) try out.appendSlice(allocator, " PRELOAD");
            if ((flags & 0x0080) != 0) try out.appendSlice(allocator, " READONLY");
            if ((flags & 0x0100) != 0) try out.appendSlice(allocator, " RELOCS");
            if ((flags & 0x1000) != 0) try out.appendSlice(allocator, " DISCARDABLE");
            try out.append(allocator, '\n');
            pos += 8;
        }
    }

    // Resource table
    if (res_tab_off > 0 and res_tab_off != resid_name_off and ne_off + res_tab_off + 2 <= data.len) {
        const res_base = ne_off + res_tab_off;
        const rshift_raw = std.mem.readInt(u16, data[res_base..][0..2], .little);
        const rshift: u5 = @intCast(@min(rshift_raw, 15));
        var pos = res_base + 2;
        var printed_hdr = false;
        while (pos + 2 <= data.len) {
            const rtype = std.mem.readInt(u16, data[pos..][0..2], .little);
            if (rtype == 0) break;
            if (pos + 8 > data.len) break;
            const rcount = std.mem.readInt(u16, data[pos + 2 ..][0..2], .little);
            pos += 8;
            if (!printed_hdr) {
                try appendFmt(out, allocator, "\nNE Resource Table (shift={d}):\n", .{rshift});
                printed_hdr = true;
            }
            if ((rtype & 0x8000) != 0) {
                const tid = rtype & 0x7FFF;
                try appendFmt(out, allocator, "  Type {d} ({s}) - {d} resource(s):\n", .{ tid, neResTypeName(tid), rcount });
            } else if (res_base + rtype < data.len) {
                const nlen = data[res_base + rtype];
                const nend = @min(res_base + rtype + 1 + nlen, data.len);
                try appendFmt(out, allocator, "  Type \"{s}\" - {d} resource(s):\n", .{ data[res_base + rtype + 1 .. nend], rcount });
            }
            for (0..rcount) |_| {
                if (pos + 12 > data.len) break;
                const roff = std.mem.readInt(u16, data[pos..][0..2], .little);
                const rlen = std.mem.readInt(u16, data[pos + 2 ..][0..2], .little);
                const rflags = std.mem.readInt(u16, data[pos + 4 ..][0..2], .little);
                const rid = std.mem.readInt(u16, data[pos + 6 ..][0..2], .little);
                const file_off: u32 = @as(u32, roff) << rshift;
                const byte_len: u32 = @as(u32, rlen) << rshift;
                if ((rid & 0x8000) != 0) {
                    try appendFmt(out, allocator, "    ID={d} FileOff=0x{X:0>6} Size={d} Flags=0x{X:0>4}\n", .{
                        rid & 0x7FFF, file_off, byte_len, rflags,
                    });
                } else if (res_base + rid < data.len) {
                    const nlen = data[res_base + rid];
                    const nend = @min(res_base + rid + 1 + nlen, data.len);
                    try appendFmt(out, allocator, "    Name=\"{s}\" FileOff=0x{X:0>6} Size={d} Flags=0x{X:0>4}\n", .{
                        data[res_base + rid + 1 .. nend], file_off, byte_len, rflags,
                    });
                }
                pos += 12;
            }
        }
    }

    // Resident Name Table
    if (resid_name_off > 0 and ne_off + resid_name_off < data.len) {
        try dumpPascalNameTable(data, ne_off + resid_name_off, "Resident Name Table", out, allocator);
    }

    // Non-Resident Name Table
    if (nonres_off > 0 and nonres_size > 0 and nonres_off < data.len) {
        try dumpPascalNameTable(data, nonres_off, "Non-Resident Name Table", out, allocator);
    }

    // Module Reference Table
    if (mod_refs > 0 and mod_ref_off > 0 and imp_name_off > 0 and ne_off + mod_ref_off < data.len) {
        try appendFmt(out, allocator, "\nImported Modules ({d}):\n", .{mod_refs});
        for (0..mod_refs) |i| {
            const roff = ne_off + mod_ref_off + i * 2;
            if (roff + 2 > data.len) break;
            const name_off = std.mem.readInt(u16, data[roff..][0..2], .little);
            const abs = ne_off + imp_name_off + name_off;
            if (abs < data.len) {
                const nlen = data[abs];
                if (abs + 1 + nlen <= data.len) {
                    try appendFmt(out, allocator, "  [{d}] {s}\n", .{ i + 1, data[abs + 1 .. abs + 1 + nlen] });
                }
            }
        }
    }

    // Entry Table
    if (entry_len > 0 and entry_off > 0 and ne_off + entry_off < data.len) {
        const end = @min(ne_off + entry_off + entry_len, data.len);
        var pos = ne_off + entry_off;
        var ordinal: usize = 1;
        var printed = false;
        while (pos + 2 <= end) {
            const count = data[pos];
            pos += 1;
            if (count == 0) break;
            const ind = data[pos];
            pos += 1;
            if (ind == 0) {
                ordinal += count;
                continue;
            }
            if (!printed) {
                try appendFmt(out, allocator, "\nEntry Table:\n", .{});
                printed = true;
            }
            if (ind == 0xFF) {
                for (0..count) |_| {
                    if (pos + 6 > end) break;
                    const eflags = data[pos];
                    const seg = data[pos + 3];
                    const off = std.mem.readInt(u16, data[pos + 4 ..][0..2], .little);
                    try appendFmt(out, allocator, "  Ordinal {d: >4}: MOVABLE Seg={d} Off=0x{X:0>4} Flags=0x{X:0>2}\n", .{
                        ordinal, seg, off, eflags,
                    });
                    ordinal += 1;
                    pos += 6;
                }
            } else {
                for (0..count) |_| {
                    if (pos + 3 > end) break;
                    const eflags = data[pos];
                    const off = std.mem.readInt(u16, data[pos + 1 ..][0..2], .little);
                    try appendFmt(out, allocator, "  Ordinal {d: >4}: FIXED Seg={d} Off=0x{X:0>4} Flags=0x{X:0>2}\n", .{
                        ordinal, ind, off, eflags,
                    });
                    ordinal += 1;
                    pos += 3;
                }
            }
        }
    }
}

fn dumpLeLx(data: []const u8, off: usize, kind: NeLeKind, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (off + 132 > data.len) return error.TruncatedLeLx;
    const h = data[off..];
    const sig = if (kind == .le) "LE" else "LX";

    const cpu = std.mem.readInt(u16, h[8..10], .little);
    const os = std.mem.readInt(u16, h[10..12], .little);
    const mod_ver = std.mem.readInt(u32, h[12..16], .little);
    const mod_flags = std.mem.readInt(u32, h[16..20], .little);
    const mod_pages = std.mem.readInt(u32, h[20..24], .little);
    const eip_obj = std.mem.readInt(u32, h[24..28], .little);
    const eip = std.mem.readInt(u32, h[28..32], .little);
    const esp_obj = std.mem.readInt(u32, h[32..36], .little);
    const esp = std.mem.readInt(u32, h[36..40], .little);
    const page_size = std.mem.readInt(u32, h[40..44], .little);
    const last_page_or_shift = std.mem.readInt(u32, h[44..48], .little);
    const obj_tab_off = std.mem.readInt(u32, h[64..68], .little);
    const obj_count = std.mem.readInt(u32, h[68..72], .little);
    const res_count = std.mem.readInt(u32, h[88..92], .little);
    const resid_name_off = std.mem.readInt(u32, h[92..96], .little);
    const data_pages_off = std.mem.readInt(u32, h[128..132], .little);

    try appendFmt(out, allocator, "Linear Executable ({s})\n", .{sig});
    try appendFmt(out, allocator, "  Header Offset:     0x{X:0>4}\n", .{off});
    try appendFmt(out, allocator, "  CPU / OS:          {s} / {s}\n", .{ leCpuName(cpu), targetOsName(os) });
    try appendFmt(out, allocator, "  Module Version:    {d}, Flags: 0x{X:0>8}{s}\n", .{
        mod_ver, mod_flags, if ((mod_flags & 0x00008000) != 0) " (DLL/VxD)" else "",
    });
    try appendFmt(out, allocator, "  Pages:             {d} (PageSize: {d}, LastPage/Shift: {d})\n", .{
        mod_pages, page_size, last_page_or_shift,
    });
    try appendFmt(out, allocator, "  Entry EIP:         Obj {d}:0x{X:0>8}  Stack ESP: Obj {d}:0x{X:0>8}\n", .{
        eip_obj, eip, esp_obj, esp,
    });
    try appendFmt(out, allocator, "  Objects:           {d}  Resources: {d}  DataPagesOff: 0x{X:0>8}\n", .{
        obj_count, res_count, data_pages_off,
    });

    if (obj_count > 0 and obj_tab_off > 0 and off + obj_tab_off < data.len) {
        try appendFmt(out, allocator, "\nObject Table ({d} objects):\n", .{obj_count});
        var pos = off + obj_tab_off;
        for (0..obj_count) |i| {
            if (pos + 24 > data.len) break;
            const vsize = std.mem.readInt(u32, data[pos..][0..4], .little);
            const base = std.mem.readInt(u32, data[pos + 4 ..][0..4], .little);
            const flags = std.mem.readInt(u32, data[pos + 8 ..][0..4], .little);
            const p_idx = std.mem.readInt(u32, data[pos + 12 ..][0..4], .little);
            const p_cnt = std.mem.readInt(u32, data[pos + 16 ..][0..4], .little);

            try appendFmt(out, allocator, "  Obj #{d: >2}: Base=0x{X:0>8} VSize=0x{X:0>8} Pages={d}+{d} Flags=0x{X:0>8}", .{
                i + 1, base, vsize, p_idx, p_cnt, flags,
            });
            if ((flags & 0x0001) != 0) try out.appendSlice(allocator, " READ");
            if ((flags & 0x0002) != 0) try out.appendSlice(allocator, " WRITE");
            if ((flags & 0x0004) != 0) try out.appendSlice(allocator, " EXEC");
            if ((flags & 0x0008) != 0) try out.appendSlice(allocator, " RESOURCE");
            if ((flags & 0x0010) != 0) try out.appendSlice(allocator, " DISCARDABLE");
            if ((flags & 0x0020) != 0) try out.appendSlice(allocator, " SHARED");
            if ((flags & 0x2000) != 0) try out.appendSlice(allocator, " 32BIT");
            try out.append(allocator, '\n');
            pos += 24;
        }
    }

    if (resid_name_off > 0 and off + resid_name_off < data.len) {
        try dumpPascalNameTable(data, off + resid_name_off, "Resident Name Table", out, allocator);
    }
}

pub fn dumpNeLe(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const found = findHeaderOffset(data) orelse return error.InvalidNeLe;
    switch (found.kind) {
        .ne => try dumpNe(data, found.offset, out, allocator),
        .le, .lx => try dumpLeLx(data, found.offset, found.kind, out, allocator),
    }
}
