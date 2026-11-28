// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: Deep PE32 & PE32+ (PE64) parser.

const std = @import("std");
const pdb_dump = @import("pdb_dump.zig");
const res_dump = @import("res_dump.zig");
const coff_dump = @import("coff_dump.zig");

pub const DumpOptions = struct {
    headers: bool = true,
    sections: bool = true,
    exports: bool = true,
    imports: bool = true,
    relocs: bool = true,
    debug: bool = true,
    tls: bool = true,
    pdata: bool = true,
    resources: bool = true,

    pub fn headersOnly() DumpOptions {
        return .{
            .headers = true,
            .sections = false,
            .exports = false,
            .imports = false,
            .relocs = false,
            .debug = false,
            .tls = false,
            .pdata = false,
            .resources = false,
        };
    }

    pub fn none() DumpOptions {
        return .{
            .headers = false,
            .sections = false,
            .exports = false,
            .imports = false,
            .relocs = false,
            .debug = false,
            .tls = false,
            .pdata = false,
            .resources = false,
        };
    }
};

const SectionInfo = struct {
    name: [8]u8,
    virtual_size: u32,
    virtual_address: u32,
    raw_size: u32,
    raw_ptr: u32,
    reloc_ptr: u32,
    num_relocs: u16,
    characteristics: u32,
};

const DataDir = struct {
    rva: u32,
    size: u32,
};

const data_dir_names = [16][]const u8{
    "Export",
    "Import",
    "Resource",
    "Exception",
    "Security",
    "BaseReloc",
    "Debug",
    "Architecture",
    "GlobalPtr",
    "TLS",
    "LoadConfig",
    "BoundImport",
    "IAT",
    "DelayImport",
    "CLRRuntime",
    "Reserved",
};

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn isPe(data: []const u8) bool {
    if (data.len < 64 or data[0] != 'M' or data[1] != 'Z') return false;
    const lfanew = std.mem.readInt(u32, data[0x3C..0x40], .little);
    if (lfanew + 24 > data.len) return false;
    return std.mem.eql(u8, data[lfanew .. lfanew + 4], "PE\x00\x00");
}

fn readCString(data: []const u8, off: usize) []const u8 {
    if (off >= data.len) return "";
    const end = std.mem.indexOfScalarPos(u8, data, off, 0) orelse data.len;
    return data[off..end];
}

fn trimNulls(raw: []const u8) []const u8 {
    const end = std.mem.indexOfScalar(u8, raw, 0) orelse raw.len;
    return raw[0..end];
}

fn rvaToOffset(rva: u32, sections: []const SectionInfo, size_of_headers: u32, file_len: usize) ?usize {
    for (sections) |s| {
        const span = @max(s.virtual_size, s.raw_size);
        if (rva >= s.virtual_address and rva < s.virtual_address + span) {
            const delta = rva - s.virtual_address;
            if (delta < s.raw_size) {
                const off = @as(usize, s.raw_ptr) + delta;
                if (off < file_len) return off;
            }
            return null;
        }
    }
    if (rva < size_of_headers and rva < file_len) return rva;
    return null;
}

fn subsystemName(sub: u16) []const u8 {
    return switch (sub) {
        1 => "NATIVE",
        2 => "WINDOWS_GUI",
        3 => "WINDOWS_CUI",
        5 => "OS2_CUI",
        7 => "POSIX_CUI",
        9 => "WINDOWS_CE_GUI",
        10 => "EFI_APPLICATION",
        11 => "EFI_BOOT_SERVICE_DRIVER",
        12 => "EFI_RUNTIME_DRIVER",
        14 => "XBOX",
        else => "UNKNOWN",
    };
}

fn debugTypeName(dtype: u32) []const u8 {
    return switch (dtype) {
        0 => "UNKNOWN",
        1 => "COFF",
        2 => "CODEVIEW",
        3 => "FPO",
        4 => "MISC",
        5 => "EXCEPTION",
        6 => "FIXUP",
        7 => "OMAP_TO_SRC",
        8 => "OMAP_FROM_SRC",
        9 => "BORLAND",
        12 => "CLSID",
        16 => "REPRO",
        20 => "EX_DLLCHARACTERISTICS",
        else => "OTHER",
    };
}

fn relocTypeName(rtype: u4) []const u8 {
    return switch (rtype) {
        0 => "ABSOLUTE",
        1 => "HIGH",
        2 => "LOW",
        3 => "HIGHLOW",
        4 => "HIGHADJ",
        5 => "ARM_MOV32",
        7 => "THUMB_MOV32",
        9 => "IA64_IMM64",
        10 => "DIR64",
        else => "OTHER",
    };
}

fn dumpRichHeader(data: []const u8, lfanew: usize, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const stub_end = @min(lfanew, data.len);
    if (stub_end < 0x80) return;
    const rich_pos = std.mem.indexOf(u8, data[0x40..stub_end], "Rich") orelse return;
    const abs_rich = 0x40 + rich_pos;
    if (abs_rich + 8 > stub_end) return;

    const xor_key = std.mem.readInt(u32, data[abs_rich + 4 ..][0..4], .little);
    const dans_magic: u32 = 0x536E6144; // "DanS"
    const encoded_dans = dans_magic ^ xor_key;

    var dans_pos: ?usize = null;
    var scan: usize = 0x40;
    while (scan + 4 <= abs_rich) : (scan += 4) {
        if (std.mem.readInt(u32, data[scan..][0..4], .little) == encoded_dans) {
            dans_pos = scan;
            break;
        }
    }
    const start = dans_pos orelse return;
    try appendFmt(out, allocator, "\nRich Header (XOR Key: 0x{X:0>8}, DanS @ 0x{X:0>2} .. Rich @ 0x{X:0>2}):\n", .{
        xor_key, start, abs_rich,
    });

    // Skip "DanS" + 3 padding DWORDs (16 bytes total)
    var pos = start + 16;
    var idx: usize = 0;
    while (pos + 8 <= abs_rich) : (pos += 8) {
        const comp_id = std.mem.readInt(u32, data[pos..][0..4], .little) ^ xor_key;
        const count = std.mem.readInt(u32, data[pos + 4 ..][0..4], .little) ^ xor_key;
        const prod_id: u16 = @truncate(comp_id >> 16);
        const build_num: u16 = @truncate(comp_id & 0xFFFF);
        try appendFmt(out, allocator, "  [{d: >2}] ProdID=0x{X:0>4} ({d: >3}) Build={d: >5} Count={d}\n", .{
            idx, prod_id, prod_id, build_num, count,
        });
        idx += 1;
    }
}

fn dumpExports(
    data: []const u8,
    dir: DataDir,
    sections: []const SectionInfo,
    size_of_headers: u32,
    out: *std.ArrayList(u8),
    allocator: std.mem.Allocator,
) !void {
    if (dir.rva == 0 or dir.size == 0) return;
    const off = rvaToOffset(dir.rva, sections, size_of_headers, data.len) orelse return;
    if (off + 40 > data.len) return;

    const name_rva = std.mem.readInt(u32, data[off + 12 ..][0..4], .little);
    const ord_base = std.mem.readInt(u32, data[off + 16 ..][0..4], .little);
    const num_funcs = std.mem.readInt(u32, data[off + 20 ..][0..4], .little);
    const num_names = std.mem.readInt(u32, data[off + 24 ..][0..4], .little);
    const addr_funcs_rva = std.mem.readInt(u32, data[off + 28 ..][0..4], .little);
    const addr_names_rva = std.mem.readInt(u32, data[off + 32 ..][0..4], .little);
    const addr_ords_rva = std.mem.readInt(u32, data[off + 36 ..][0..4], .little);

    const dll_name = if (rvaToOffset(name_rva, sections, size_of_headers, data.len)) |no| readCString(data, no) else "";

    try appendFmt(out, allocator, "\nExport Directory (RVA=0x{X:0>8}, Size={d}):\n", .{ dir.rva, dir.size });
    try appendFmt(out, allocator, "  DLL Name:          {s}\n", .{dll_name});
    try appendFmt(out, allocator, "  Ordinal Base:      {d}\n", .{ord_base});
    try appendFmt(out, allocator, "  Functions:         {d}, Named: {d}\n", .{ num_funcs, num_names });

    const funcs_off = rvaToOffset(addr_funcs_rva, sections, size_of_headers, data.len) orelse return;
    const names_off = rvaToOffset(addr_names_rva, sections, size_of_headers, data.len);
    const ords_off = rvaToOffset(addr_ords_rva, sections, size_of_headers, data.len);

    // Map function index -> name
    var name_by_idx = try allocator.alloc(?[]const u8, num_funcs);
    defer allocator.free(name_by_idx);
    @memset(name_by_idx, null);

    if (names_off != null and ords_off != null) {
        for (0..num_names) |i| {
            const no = names_off.? + i * 4;
            const oo = ords_off.? + i * 2;
            if (no + 4 > data.len or oo + 2 > data.len) break;
            const nrva = std.mem.readInt(u32, data[no..][0..4], .little);
            const fidx = std.mem.readInt(u16, data[oo..][0..2], .little);
            if (fidx < num_funcs) {
                if (rvaToOffset(nrva, sections, size_of_headers, data.len)) |stroff| {
                    name_by_idx[fidx] = readCString(data, stroff);
                }
            }
        }
    }

    for (0..num_funcs) |i| {
        const fo = funcs_off + i * 4;
        if (fo + 4 > data.len) break;
        const frva = std.mem.readInt(u32, data[fo..][0..4], .little);
        if (frva == 0) continue;
        const ord = ord_base + @as(u32, @intCast(i));
        const ename = name_by_idx[i] orelse "<ordinal-only>";
        if (frva >= dir.rva and frva < dir.rva + dir.size) {
            const fwd = if (rvaToOffset(frva, sections, size_of_headers, data.len)) |fwdo| readCString(data, fwdo) else "";
            try appendFmt(out, allocator, "  Ord {d: >4}  RVA=0x{X:0>8}  {s}  -> {s} (forwarded)\n", .{ ord, frva, ename, fwd });
        } else {
            try appendFmt(out, allocator, "  Ord {d: >4}  RVA=0x{X:0>8}  {s}\n", .{ ord, frva, ename });
        }
    }
}

fn dumpImports(
    data: []const u8,
    dir: DataDir,
    is_pe64: bool,
    sections: []const SectionInfo,
    size_of_headers: u32,
    out: *std.ArrayList(u8),
    allocator: std.mem.Allocator,
) !void {
    if (dir.rva == 0 or dir.size == 0) return;
    const base_off = rvaToOffset(dir.rva, sections, size_of_headers, data.len) orelse return;

    try appendFmt(out, allocator, "\nImport Directory (RVA=0x{X:0>8}, Size={d}):\n", .{ dir.rva, dir.size });

    var pos = base_off;
    while (pos + 20 <= data.len) : (pos += 20) {
        const orig_first_thunk = std.mem.readInt(u32, data[pos..][0..4], .little);
        const name_rva = std.mem.readInt(u32, data[pos + 12 ..][0..4], .little);
        const first_thunk = std.mem.readInt(u32, data[pos + 16 ..][0..4], .little);
        if (orig_first_thunk == 0 and name_rva == 0 and first_thunk == 0) break;

        const dll_name = if (rvaToOffset(name_rva, sections, size_of_headers, data.len)) |no| readCString(data, no) else "<unknown>";
        try appendFmt(out, allocator, "  DLL: {s} (ILT=0x{X:0>8}, IAT=0x{X:0>8})\n", .{
            dll_name, orig_first_thunk, first_thunk,
        });

        const thunk_rva = if (orig_first_thunk != 0) orig_first_thunk else first_thunk;
        const thunk_off = rvaToOffset(thunk_rva, sections, size_of_headers, data.len) orelse continue;
        const entry_sz: usize = if (is_pe64) 8 else 4;
        var tpos = thunk_off;
        while (tpos + entry_sz <= data.len) : (tpos += entry_sz) {
            if (is_pe64) {
                const val = std.mem.readInt(u64, data[tpos..][0..8], .little);
                if (val == 0) break;
                if ((val & (@as(u64, 1) << 63)) != 0) {
                    try appendFmt(out, allocator, "    Ordinal #{d}\n", .{val & 0xFFFF});
                } else {
                    const ibn_rva: u32 = @truncate(val);
                    if (rvaToOffset(ibn_rva, sections, size_of_headers, data.len)) |io| {
                        if (io + 2 <= data.len) {
                            const hint = std.mem.readInt(u16, data[io..][0..2], .little);
                            const fname = readCString(data, io + 2);
                            try appendFmt(out, allocator, "    Hint {d: >4}: {s}\n", .{ hint, fname });
                        }
                    }
                }
            } else {
                const val = std.mem.readInt(u32, data[tpos..][0..4], .little);
                if (val == 0) break;
                if ((val & 0x80000000) != 0) {
                    try appendFmt(out, allocator, "    Ordinal #{d}\n", .{val & 0xFFFF});
                } else {
                    if (rvaToOffset(val, sections, size_of_headers, data.len)) |io| {
                        if (io + 2 <= data.len) {
                            const hint = std.mem.readInt(u16, data[io..][0..2], .little);
                            const fname = readCString(data, io + 2);
                            try appendFmt(out, allocator, "    Hint {d: >4}: {s}\n", .{ hint, fname });
                        }
                    }
                }
            }
        }
    }
}

fn dumpRelocs(
    data: []const u8,
    dir: DataDir,
    sections: []const SectionInfo,
    size_of_headers: u32,
    out: *std.ArrayList(u8),
    allocator: std.mem.Allocator,
) !void {
    if (dir.rva == 0 or dir.size == 0) return;
    const base_off = rvaToOffset(dir.rva, sections, size_of_headers, data.len) orelse return;
    const end_off = @min(base_off + dir.size, data.len);

    try appendFmt(out, allocator, "\nBase Relocations (RVA=0x{X:0>8}, Size={d}):\n", .{ dir.rva, dir.size });

    var pos = base_off;
    while (pos + 8 <= end_off) {
        const page_rva = std.mem.readInt(u32, data[pos..][0..4], .little);
        const block_size = std.mem.readInt(u32, data[pos + 4 ..][0..4], .little);
        if (block_size < 8 or pos + block_size > end_off) break;
        const count = (block_size - 8) / 2;
        try appendFmt(out, allocator, "  Page RVA=0x{X:0>8} (BlockSize={d}, {d} entries):\n", .{ page_rva, block_size, count });
        for (0..count) |i| {
            const entry = std.mem.readInt(u16, data[pos + 8 + i * 2 ..][0..2], .little);
            const rtype: u4 = @truncate(entry >> 12);
            const roff: u12 = @truncate(entry & 0x0FFF);
            try appendFmt(out, allocator, "    +0x{X:0>3} -> RVA 0x{X:0>8} ({s})\n", .{
                roff, page_rva + roff, relocTypeName(rtype),
            });
        }
        pos += block_size;
    }
}

fn dumpDebug(
    data: []const u8,
    dir: DataDir,
    sections: []const SectionInfo,
    size_of_headers: u32,
    out: *std.ArrayList(u8),
    allocator: std.mem.Allocator,
) !void {
    if (dir.rva == 0 or dir.size < 28) return;
    const base_off = rvaToOffset(dir.rva, sections, size_of_headers, data.len) orelse return;
    const count = dir.size / 28;

    try appendFmt(out, allocator, "\nDebug Directory ({d} entries):\n", .{count});
    for (0..count) |i| {
        const off = base_off + i * 28;
        if (off + 28 > data.len) break;
        const timestamp = std.mem.readInt(u32, data[off + 4 ..][0..4], .little);
        const maj = std.mem.readInt(u16, data[off + 8 ..][0..2], .little);
        const min = std.mem.readInt(u16, data[off + 10 ..][0..2], .little);
        const dtype = std.mem.readInt(u32, data[off + 12 ..][0..4], .little);
        const sz = std.mem.readInt(u32, data[off + 16 ..][0..4], .little);
        const addr_raw = std.mem.readInt(u32, data[off + 20 ..][0..4], .little);
        const ptr_raw = std.mem.readInt(u32, data[off + 24 ..][0..4], .little);

        try appendFmt(out, allocator, "  [{d}] Type={s} ({d}) Ver={d}.{d} TimeStamp=0x{X:0>8} Size={d} RVA=0x{X:0>8} FileOff=0x{X:0>8}\n", .{
            i, debugTypeName(dtype), dtype, maj, min, timestamp, sz, addr_raw, ptr_raw,
        });

        if (dtype == 2 and sz >= 4) {
            const raw_off: ?usize = if (ptr_raw > 0 and @as(usize, ptr_raw) + sz <= data.len)
                ptr_raw
            else if (addr_raw > 0)
                rvaToOffset(addr_raw, sections, size_of_headers, data.len)
            else
                null;
            if (raw_off) |ro| {
                const payload = data[ro..@min(ro + sz, data.len)];
                try pdb_dump.dumpCodeView(payload, out, allocator);
            }
        }
    }
}

fn dumpTls(
    data: []const u8,
    dir: DataDir,
    is_pe64: bool,
    sections: []const SectionInfo,
    size_of_headers: u32,
    out: *std.ArrayList(u8),
    allocator: std.mem.Allocator,
) !void {
    if (dir.rva == 0 or dir.size == 0) return;
    const off = rvaToOffset(dir.rva, sections, size_of_headers, data.len) orelse return;

    try appendFmt(out, allocator, "\nTLS Directory (RVA=0x{X:0>8}):\n", .{dir.rva});
    if (is_pe64) {
        if (off + 40 > data.len) return;
        const start_raw = std.mem.readInt(u64, data[off..][0..8], .little);
        const end_raw = std.mem.readInt(u64, data[off + 8 ..][0..8], .little);
        const addr_idx = std.mem.readInt(u64, data[off + 16 ..][0..8], .little);
        const addr_cb = std.mem.readInt(u64, data[off + 24 ..][0..8], .little);
        const zero_fill = std.mem.readInt(u32, data[off + 32 ..][0..4], .little);
        const chars = std.mem.readInt(u32, data[off + 36 ..][0..4], .little);
        try appendFmt(out, allocator, "  RawData:   0x{X:0>16} .. 0x{X:0>16}\n", .{ start_raw, end_raw });
        try appendFmt(out, allocator, "  IndexAddr: 0x{X:0>16}  Callbacks: 0x{X:0>16}\n", .{ addr_idx, addr_cb });
        try appendFmt(out, allocator, "  ZeroFill:  {d} bytes  Characteristics: 0x{X:0>8}\n", .{ zero_fill, chars });
    } else {
        if (off + 24 > data.len) return;
        const start_raw = std.mem.readInt(u32, data[off..][0..4], .little);
        const end_raw = std.mem.readInt(u32, data[off + 4 ..][0..4], .little);
        const addr_idx = std.mem.readInt(u32, data[off + 8 ..][0..4], .little);
        const addr_cb = std.mem.readInt(u32, data[off + 12 ..][0..4], .little);
        const zero_fill = std.mem.readInt(u32, data[off + 16 ..][0..4], .little);
        const chars = std.mem.readInt(u32, data[off + 20 ..][0..4], .little);
        try appendFmt(out, allocator, "  RawData:   0x{X:0>8} .. 0x{X:0>8}\n", .{ start_raw, end_raw });
        try appendFmt(out, allocator, "  IndexAddr: 0x{X:0>8}  Callbacks: 0x{X:0>8}\n", .{ addr_idx, addr_cb });
        try appendFmt(out, allocator, "  ZeroFill:  {d} bytes  Characteristics: 0x{X:0>8}\n", .{ zero_fill, chars });
    }
}

fn dumpPdata(
    data: []const u8,
    dir: DataDir,
    sections: []const SectionInfo,
    size_of_headers: u32,
    out: *std.ArrayList(u8),
    allocator: std.mem.Allocator,
) !void {
    if (dir.rva == 0 or dir.size < 12) return;
    const off = rvaToOffset(dir.rva, sections, size_of_headers, data.len) orelse return;
    const count = dir.size / 12;

    try appendFmt(out, allocator, "\nException Directory / .pdata ({d} RUNTIME_FUNCTION entries):\n", .{count});
    const show = @min(count, 32);
    for (0..show) |i| {
        const eoff = off + i * 12;
        if (eoff + 12 > data.len) break;
        const begin_rva = std.mem.readInt(u32, data[eoff..][0..4], .little);
        const end_rva = std.mem.readInt(u32, data[eoff + 4 ..][0..4], .little);
        const unwind_rva = std.mem.readInt(u32, data[eoff + 8 ..][0..4], .little);
        try appendFmt(out, allocator, "  [{d: >3}] Begin=0x{X:0>8} End=0x{X:0>8} UnwindInfo=0x{X:0>8}\n", .{
            i, begin_rva, end_rva, unwind_rva,
        });
    }
    if (count > show) {
        try appendFmt(out, allocator, "  ... ({d} more entries omitted)\n", .{count - show});
    }
}

fn readResDirStringAlloc(data: []const u8, abs_off: usize, allocator: std.mem.Allocator) ![]u8 {
    if (abs_off + 2 > data.len) return try allocator.dupe(u8, "");
    const char_len = std.mem.readInt(u16, data[abs_off..][0..2], .little);
    const start = abs_off + 2;
    const end = @min(start + @as(usize, char_len) * 2, data.len);
    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(allocator);
    var p = start;
    while (p + 1 < end) : (p += 2) {
        const cu = std.mem.readInt(u16, data[p..][0..2], .little);
        var u8b: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(@as(u21, cu), &u8b) catch 0;
        if (n > 0) try buf.appendSlice(allocator, u8b[0..n]);
    }
    return try buf.toOwnedSlice(allocator);
}

fn walkResourceDir(
    data: []const u8,
    res_base: usize,
    dir_rel: usize,
    depth: usize,
    out: *std.ArrayList(u8),
    allocator: std.mem.Allocator,
) !void {
    if (depth > 6) return;
    const dir_off = res_base + dir_rel;
    if (dir_off + 16 > data.len) return;

    const num_named = std.mem.readInt(u16, data[dir_off + 12 ..][0..2], .little);
    const num_id = std.mem.readInt(u16, data[dir_off + 14 ..][0..2], .little);
    const total: usize = @as(usize, num_named) + @as(usize, num_id);

    for (0..total) |i| {
        const eoff = dir_off + 16 + i * 8;
        if (eoff + 8 > data.len) break;
        const name_or_id = std.mem.readInt(u32, data[eoff..][0..4], .little);
        const offset_to_data = std.mem.readInt(u32, data[eoff + 4 ..][0..4], .little);

        for (0..depth + 1) |_| try out.appendSlice(allocator, "  ");

        if ((name_or_id & 0x80000000) != 0) {
            const str_rel = name_or_id & 0x7FFFFFFF;
            const s = try readResDirStringAlloc(data, res_base + str_rel, allocator);
            defer allocator.free(s);
            try appendFmt(out, allocator, "Name=\"{s}\"", .{s});
        } else {
            const id: u16 = @truncate(name_or_id & 0xFFFF);
            if (depth == 0) {
                try appendFmt(out, allocator, "Type={d} ({s})", .{ id, res_dump.resourceTypeName(id) });
            } else if (depth == 1) {
                try appendFmt(out, allocator, "ID={d}", .{id});
            } else {
                try appendFmt(out, allocator, "Lang=0x{X:0>4}", .{id});
            }
        }

        if ((offset_to_data & 0x80000000) != 0) {
            try out.append(allocator, '\n');
            const sub_rel = offset_to_data & 0x7FFFFFFF;
            try walkResourceDir(data, res_base, sub_rel, depth + 1, out, allocator);
        } else {
            const data_entry_off = res_base + offset_to_data;
            if (data_entry_off + 16 <= data.len) {
                const data_rva = std.mem.readInt(u32, data[data_entry_off..][0..4], .little);
                const data_sz = std.mem.readInt(u32, data[data_entry_off + 4 ..][0..4], .little);
                const codepage = std.mem.readInt(u32, data[data_entry_off + 8 ..][0..4], .little);
                try appendFmt(out, allocator, " -> DataRVA=0x{X:0>8} Size={d} CodePage={d}\n", .{
                    data_rva, data_sz, codepage,
                });
            } else {
                try out.append(allocator, '\n');
            }
        }
    }
}

pub fn dumpPe(data: []const u8, opts: DumpOptions, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (!isPe(data)) return error.InvalidPe;

    const lfanew: usize = std.mem.readInt(u32, data[0x3C..0x40], .little);
    const coff_off = lfanew + 4;
    if (coff_off + 20 > data.len) return error.TruncatedPe;

    const machine = std.mem.readInt(u16, data[coff_off..][0..2], .little);
    const num_sections = std.mem.readInt(u16, data[coff_off + 2 ..][0..2], .little);
    const timestamp = std.mem.readInt(u32, data[coff_off + 4 ..][0..4], .little);
    const ptr_symtab = std.mem.readInt(u32, data[coff_off + 8 ..][0..4], .little);
    const num_syms = std.mem.readInt(u32, data[coff_off + 12 ..][0..4], .little);
    const size_opt_hdr = std.mem.readInt(u16, data[coff_off + 16 ..][0..2], .little);
    const coff_chars = std.mem.readInt(u16, data[coff_off + 18 ..][0..2], .little);

    const opt_off = coff_off + 20;
    if (opt_off + size_opt_hdr > data.len or size_opt_hdr < 96) return error.TruncatedPe;
    const magic = std.mem.readInt(u16, data[opt_off..][0..2], .little);
    const is_pe64 = (magic == 0x020B);
    if (magic != 0x010B and !is_pe64) return error.InvalidPeOptionalMagic;

    const entry_point = std.mem.readInt(u32, data[opt_off + 16 ..][0..4], .little);
    const base_of_code = std.mem.readInt(u32, data[opt_off + 20 ..][0..4], .little);
    const image_base: u64 = if (is_pe64)
        std.mem.readInt(u64, data[opt_off + 24 ..][0..8], .little)
    else
        std.mem.readInt(u32, data[opt_off + 28 ..][0..4], .little);
    const sec_align = std.mem.readInt(u32, data[opt_off + 32 ..][0..4], .little);
    const file_align = std.mem.readInt(u32, data[opt_off + 36 ..][0..4], .little);
    const size_of_image = std.mem.readInt(u32, data[opt_off + 56 ..][0..4], .little);
    const size_of_headers = std.mem.readInt(u32, data[opt_off + 60 ..][0..4], .little);
    const checksum = std.mem.readInt(u32, data[opt_off + 64 ..][0..4], .little);
    const subsystem = std.mem.readInt(u16, data[opt_off + 68 ..][0..2], .little);
    const dll_chars = std.mem.readInt(u16, data[opt_off + 70 ..][0..2], .little);

    const dd_count_off: usize = if (is_pe64) opt_off + 108 else opt_off + 92;
    const dd_base_off: usize = if (is_pe64) opt_off + 112 else opt_off + 96;
    const num_rva_sizes: usize = if (dd_count_off + 4 <= opt_off + size_opt_hdr)
        @min(std.mem.readInt(u32, data[dd_count_off..][0..4], .little), 16)
    else
        0;

    var dirs: [16]DataDir = @splat(.{ .rva = 0, .size = 0 });
    for (0..num_rva_sizes) |i| {
        const doff = dd_base_off + i * 8;
        if (doff + 8 > opt_off + size_opt_hdr) break;
        dirs[i] = .{
            .rva = std.mem.readInt(u32, data[doff..][0..4], .little),
            .size = std.mem.readInt(u32, data[doff + 4 ..][0..4], .little),
        };
    }

    // Parse section table
    var sections: std.ArrayList(SectionInfo) = .empty;
    defer sections.deinit(allocator);
    const sec_off = opt_off + size_opt_hdr;
    for (0..num_sections) |i| {
        const so = sec_off + i * 40;
        if (so + 40 > data.len) break;
        var s = SectionInfo{
            .name = undefined,
            .virtual_size = std.mem.readInt(u32, data[so + 8 ..][0..4], .little),
            .virtual_address = std.mem.readInt(u32, data[so + 12 ..][0..4], .little),
            .raw_size = std.mem.readInt(u32, data[so + 16 ..][0..4], .little),
            .raw_ptr = std.mem.readInt(u32, data[so + 20 ..][0..4], .little),
            .reloc_ptr = std.mem.readInt(u32, data[so + 24 ..][0..4], .little),
            .num_relocs = std.mem.readInt(u16, data[so + 32 ..][0..2], .little),
            .characteristics = std.mem.readInt(u32, data[so + 36 ..][0..4], .little),
        };
        @memcpy(&s.name, data[so .. so + 8]);
        try sections.append(allocator, s);
    }

    if (opts.headers) {
        try appendFmt(out, allocator, "Portable Executable ({s})\n", .{if (is_pe64) "PE32+" else "PE32"});
        try appendFmt(out, allocator, "DOS Header:\n", .{});
        try appendFmt(out, allocator, "  e_magic:             MZ (0x5A4D)\n", .{});
        try appendFmt(out, allocator, "  e_lfanew:            0x{X:0>8}\n", .{lfanew});

        try dumpRichHeader(data, lfanew, out, allocator);

        try appendFmt(out, allocator, "\nCOFF File Header:\n", .{});
        try appendFmt(out, allocator, "  Machine:             {s} (0x{X:0>4})\n", .{ coff_dump.machineName(machine), machine });
        try appendFmt(out, allocator, "  NumberOfSections:    {d}\n", .{num_sections});
        try appendFmt(out, allocator, "  TimeDateStamp:       0x{X:0>8}\n", .{timestamp});
        try appendFmt(out, allocator, "  SymbolTable:         0x{X:0>8} ({d} symbols)\n", .{ ptr_symtab, num_syms });
        try appendFmt(out, allocator, "  SizeOfOptionalHdr:   {d}\n", .{size_opt_hdr});
        try appendFmt(out, allocator, "  Characteristics:     0x{X:0>4}", .{coff_chars});
        if ((coff_chars & 0x0002) != 0) try out.appendSlice(allocator, " EXECUTABLE_IMAGE");
        if ((coff_chars & 0x0020) != 0) try out.appendSlice(allocator, " LARGE_ADDRESS_AWARE");
        if ((coff_chars & 0x0100) != 0) try out.appendSlice(allocator, " 32BIT_MACHINE");
        if ((coff_chars & 0x2000) != 0) try out.appendSlice(allocator, " DLL");
        try out.append(allocator, '\n');

        try appendFmt(out, allocator, "\nOptional Header ({s}):\n", .{if (is_pe64) "PE32+ 0x020B" else "PE32 0x010B"});
        try appendFmt(out, allocator, "  LinkerVersion:       {d}.{d}\n", .{ data[opt_off + 2], data[opt_off + 3] });
        try appendFmt(out, allocator, "  AddressOfEntryPoint: 0x{X:0>8}\n", .{entry_point});
        try appendFmt(out, allocator, "  BaseOfCode:          0x{X:0>8}\n", .{base_of_code});
        try appendFmt(out, allocator, "  ImageBase:           0x{X:0>16}\n", .{image_base});
        try appendFmt(out, allocator, "  SectionAlignment:    0x{X:0>8}  FileAlignment: 0x{X:0>8}\n", .{ sec_align, file_align });
        try appendFmt(out, allocator, "  SizeOfImage:         0x{X:0>8}  SizeOfHeaders: 0x{X:0>8}\n", .{ size_of_image, size_of_headers });
        try appendFmt(out, allocator, "  CheckSum:            0x{X:0>8}\n", .{checksum});
        try appendFmt(out, allocator, "  Subsystem:           {s} ({d})\n", .{ subsystemName(subsystem), subsystem });
        try appendFmt(out, allocator, "  DllCharacteristics:  0x{X:0>4}", .{dll_chars});
        if ((dll_chars & 0x0020) != 0) try out.appendSlice(allocator, " HIGH_ENTROPY_VA");
        if ((dll_chars & 0x0040) != 0) try out.appendSlice(allocator, " DYNAMIC_BASE");
        if ((dll_chars & 0x0100) != 0) try out.appendSlice(allocator, " NX_COMPAT");
        if ((dll_chars & 0x4000) != 0) try out.appendSlice(allocator, " GUARD_CF");
        try out.append(allocator, '\n');

        try appendFmt(out, allocator, "\nData Directories ({d}):\n", .{num_rva_sizes});
        for (0..num_rva_sizes) |i| {
            try appendFmt(out, allocator, "  [{d: >2}] {s: <14} RVA=0x{X:0>8}  Size=0x{X:0>8}\n", .{
                i, data_dir_names[i], dirs[i].rva, dirs[i].size,
            });
        }
    }

    if (opts.sections) {
        try appendFmt(out, allocator, "\nSection Headers ({d}):\n", .{sections.items.len});
        for (sections.items, 0..) |s, idx| {
            try appendFmt(out, allocator, "  [{d: >2}] {s: <8} VAddr=0x{X:0>8} VSize=0x{X:0>8} RawOff=0x{X:0>8} RawSz=0x{X:0>8} Flags=0x{X:0>8}", .{
                idx, trimNulls(&s.name), s.virtual_address, s.virtual_size, s.raw_ptr, s.raw_size, s.characteristics,
            });
            if ((s.characteristics & 0x00000020) != 0) try out.appendSlice(allocator, " CODE");
            if ((s.characteristics & 0x00000040) != 0) try out.appendSlice(allocator, " IDATA");
            if ((s.characteristics & 0x00000080) != 0) try out.appendSlice(allocator, " UDATA");
            if ((s.characteristics & 0x02000000) != 0) try out.appendSlice(allocator, " MEM_DISCARDABLE");
            if ((s.characteristics & 0x10000000) != 0) try out.appendSlice(allocator, " MEM_SHARED");
            if ((s.characteristics & 0x20000000) != 0) try out.appendSlice(allocator, " MEM_EXECUTE");
            if ((s.characteristics & 0x40000000) != 0) try out.appendSlice(allocator, " MEM_READ");
            if ((s.characteristics & 0x80000000) != 0) try out.appendSlice(allocator, " MEM_WRITE");
            try out.append(allocator, '\n');
        }
    }

    if (opts.exports) try dumpExports(data, dirs[0], sections.items, size_of_headers, out, allocator);
    if (opts.imports) try dumpImports(data, dirs[1], is_pe64, sections.items, size_of_headers, out, allocator);
    if (opts.resources and dirs[2].rva != 0 and dirs[2].size != 0) {
        if (rvaToOffset(dirs[2].rva, sections.items, size_of_headers, data.len)) |res_off| {
            try appendFmt(out, allocator, "\nResource Directory (RVA=0x{X:0>8}, Size={d}):\n", .{ dirs[2].rva, dirs[2].size });
            try walkResourceDir(data, res_off, 0, 0, out, allocator);
        }
    }
    if (opts.pdata) try dumpPdata(data, dirs[3], sections.items, size_of_headers, out, allocator);
    if (opts.relocs) try dumpRelocs(data, dirs[5], sections.items, size_of_headers, out, allocator);
    if (opts.debug) try dumpDebug(data, dirs[6], sections.items, size_of_headers, out, allocator);
    if (opts.tls) try dumpTls(data, dirs[9], is_pe64, sections.items, size_of_headers, out, allocator);
}
