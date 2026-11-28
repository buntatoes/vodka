// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Clean-room Windows PE32 / PE32+ (PE64) image parser, base relocator,
// and Export Directory symbol resolver for Vodka's ntdll Unix boundary.

const std = @import("std");

pub const DOS_MAGIC: u16 = 0x5A4D; // "MZ"
pub const PE_SIGNATURE: u32 = 0x00004550; // "PE\0\0"
pub const PE32_MAGIC: u16 = 0x010B;
pub const PE64_MAGIC: u16 = 0x020B;

pub const MACHINE_I386: u16 = 0x014c;
pub const MACHINE_AMD64: u16 = 0x8664;
pub const MACHINE_ARM64: u16 = 0xAA64;

pub const DIR_EXPORT: usize = 0;
pub const DIR_IMPORT: usize = 1;
pub const DIR_EXCEPTION: usize = 3;
pub const DIR_BASERELOC: usize = 5;
pub const DIR_TLS: usize = 9;

pub const IMAGE_REL_BASED_ABSOLUTE: u4 = 0;
pub const IMAGE_REL_BASED_HIGHLOW: u4 = 3;
pub const IMAGE_REL_BASED_DIR64: u4 = 10;

pub const SCN_MEM_EXECUTE: u32 = 0x20000000;
pub const SCN_MEM_READ: u32 = 0x40000000;
pub const SCN_MEM_WRITE: u32 = 0x80000000;

pub const DataDirectory = extern struct {
    virtual_address: u32,
    size: u32,
};

pub const FileHeader = extern struct {
    machine: u16,
    number_of_sections: u16,
    time_date_stamp: u32,
    pointer_to_symbol_table: u32,
    number_of_symbols: u32,
    size_of_optional_header: u16,
    characteristics: u16,
};

pub const SectionHeader = extern struct {
    name: [8]u8,
    virtual_size: u32,
    virtual_address: u32,
    size_of_raw_data: u32,
    pointer_to_raw_data: u32,
    pointer_to_relocations: u32,
    pointer_to_linenumbers: u32,
    number_of_relocations: u16,
    number_of_linenumbers: u16,
    characteristics: u32,

    pub fn nameSlice(self: *const SectionHeader) []const u8 {
        var len: usize = 0;
        while (len < self.name.len and self.name[len] != 0) : (len += 1) {}
        return self.name[0..len];
    }
};

pub const ExportDirectory = extern struct {
    characteristics: u32,
    time_date_stamp: u32,
    major_version: u16,
    minor_version: u16,
    name_rva: u32,
    ordinal_base: u32,
    number_of_functions: u32,
    number_of_names: u32,
    address_of_functions: u32,
    address_of_names: u32,
    address_of_name_ordinals: u32,
};

pub const TlsDirectory64 = extern struct {
    start_address_of_raw_data: u64,
    end_address_of_raw_data: u64,
    address_of_index: u64,
    address_of_call_backs: u64,
    size_of_zero_fill: u32,
    characteristics: u32,
};

pub const PeImageInfo = struct {
    is_64bit: bool,
    machine: u16,
    subsystem: u16,
    image_base: u64,
    entry_rva: u32,
    size_of_image: u32,
    size_of_headers: u32,
    section_alignment: u32,
    file_alignment: u32,
    section_count: u16,
    sections_offset: usize,
    data_dirs: [16]DataDirectory,
};

pub const PeError = error{
    Truncated,
    InvalidDosMagic,
    InvalidPeSignature,
    UnsupportedOptionalMagic,
    InvalidSectionTable,
    InvalidRva,
};

fn readU16(bytes: []const u8, off: usize) PeError!u16 {
    if (off + 2 > bytes.len) return error.Truncated;
    return std.mem.readInt(u16, bytes[off..][0..2], .little);
}

fn readU32(bytes: []const u8, off: usize) PeError!u32 {
    if (off + 4 > bytes.len) return error.Truncated;
    return std.mem.readInt(u32, bytes[off..][0..4], .little);
}

fn readU64(bytes: []const u8, off: usize) PeError!u64 {
    if (off + 8 > bytes.len) return error.Truncated;
    return std.mem.readInt(u64, bytes[off..][0..8], .little);
}

pub fn parsePeHeaders(bytes: []const u8) PeError!PeImageInfo {
    if (bytes.len < 64) return error.Truncated;
    if (try readU16(bytes, 0) != DOS_MAGIC) return error.InvalidDosMagic;

    const pe_off: usize = try readU32(bytes, 0x3C);
    if (pe_off + 4 + @sizeOf(FileHeader) > bytes.len) return error.Truncated;
    if (try readU32(bytes, pe_off) != PE_SIGNATURE) return error.InvalidPeSignature;

    const fh_off = pe_off + 4;
    const machine = try readU16(bytes, fh_off);
    const num_sections = try readU16(bytes, fh_off + 2);
    const opt_size = try readU16(bytes, fh_off + 16);

    const opt_off = fh_off + @sizeOf(FileHeader);
    if (opt_off + opt_size > bytes.len) return error.Truncated;

    const opt_magic = try readU16(bytes, opt_off);
    const is_64 = switch (opt_magic) {
        PE32_MAGIC => false,
        PE64_MAGIC => true,
        else => return error.UnsupportedOptionalMagic,
    };

    const entry_rva = try readU32(bytes, opt_off + 16);
    const image_base: u64 = if (is_64)
        try readU64(bytes, opt_off + 24)
    else
        try readU32(bytes, opt_off + 28);
    const section_align = try readU32(bytes, opt_off + 32);
    const file_align = try readU32(bytes, opt_off + 36);
    const size_of_image = try readU32(bytes, opt_off + 56);
    const size_of_headers = try readU32(bytes, opt_off + 60);
    const subsystem = try readU16(bytes, opt_off + 68);

    const dd_count_off: usize = if (is_64) opt_off + 108 else opt_off + 92;
    const dd_table_off: usize = dd_count_off + 4;
    const num_rva = try readU32(bytes, dd_count_off);

    var dirs: [16]DataDirectory = @splat(.{ .virtual_address = 0, .size = 0 });
    const to_read = @min(@as(usize, num_rva), dirs.len);
    for (0..to_read) |i| {
        const off = dd_table_off + i * 8;
        if (off + 8 <= opt_off + opt_size) {
            dirs[i] = .{
                .virtual_address = try readU32(bytes, off),
                .size = try readU32(bytes, off + 4),
            };
        }
    }

    const sections_offset = opt_off + opt_size;
    if (sections_offset + @as(usize, num_sections) * @sizeOf(SectionHeader) > bytes.len) {
        return error.InvalidSectionTable;
    }

    return .{
        .is_64bit = is_64,
        .machine = machine,
        .subsystem = subsystem,
        .image_base = image_base,
        .entry_rva = entry_rva,
        .size_of_image = size_of_image,
        .size_of_headers = size_of_headers,
        .section_alignment = section_align,
        .file_alignment = file_align,
        .section_count = num_sections,
        .sections_offset = sections_offset,
        .data_dirs = dirs,
    };
}

pub fn getSection(bytes: []const u8, info: *const PeImageInfo, index: usize) PeError!SectionHeader {
    if (index >= info.section_count) return error.InvalidSectionTable;
    const off = info.sections_offset + index * @sizeOf(SectionHeader);
    var hdr: SectionHeader = undefined;
    @memcpy(std.mem.asBytes(&hdr), bytes[off .. off + @sizeOf(SectionHeader)]);
    return hdr;
}

pub fn rvaToFileOffset(bytes: []const u8, info: *const PeImageInfo, rva: u32) PeError!usize {
    if (rva < info.size_of_headers) return rva;
    for (0..info.section_count) |i| {
        const sec = try getSection(bytes, info, i);
        const span = @max(sec.virtual_size, sec.size_of_raw_data);
        if (rva >= sec.virtual_address and rva < sec.virtual_address + span) {
            const delta = rva - sec.virtual_address;
            if (delta >= sec.size_of_raw_data) return error.InvalidRva;
            const file_off: usize = @as(usize, sec.pointer_to_raw_data) + delta;
            if (file_off >= bytes.len) return error.InvalidRva;
            return file_off;
        }
    }
    return error.InvalidRva;
}

/// Map raw PE file into a contiguous virtual image buffer (zero-initialized).
pub fn mapIntoBuffer(allocator: std.mem.Allocator, raw: []const u8, info: *const PeImageInfo) ![]u8 {
    const img = try allocator.alloc(u8, info.size_of_image);
    errdefer allocator.free(img);
    @memset(img, 0);

    const hdr_copy = @min(@as(usize, info.size_of_headers), @min(raw.len, img.len));
    @memcpy(img[0..hdr_copy], raw[0..hdr_copy]);

    for (0..info.section_count) |i| {
        const sec = try getSection(raw, info, i);
        if (sec.size_of_raw_data == 0) continue;
        const dst_off: usize = sec.virtual_address;
        const src_off: usize = sec.pointer_to_raw_data;
        if (src_off >= raw.len or dst_off >= img.len) continue;
        const copy_len = @min(@as(usize, sec.size_of_raw_data), @min(raw.len - src_off, img.len - dst_off));
        @memcpy(img[dst_off .. dst_off + copy_len], raw[src_off .. src_off + copy_len]);
    }
    return img;
}

/// Apply PE base relocations (.reloc) to a mapped image buffer when loaded at `actual_base`.
pub fn applyBaseRelocations(mapped: []u8, info: *const PeImageInfo, actual_base: u64) PeError!usize {
    const dir = info.data_dirs[DIR_BASERELOC];
    if (dir.virtual_address == 0 or dir.size == 0) return 0;

    const delta: i64 = @bitCast(actual_base -% info.image_base);
    if (delta == 0) return 0;

    var off: usize = dir.virtual_address;
    const end: usize = off + dir.size;
    if (end > mapped.len) return error.Truncated;

    var applied: usize = 0;
    while (off + 8 <= end) {
        const page_rva = try readU32(mapped, off);
        const block_size = try readU32(mapped, off + 4);
        if (block_size < 8 or off + block_size > end) break;

        const count = (block_size - 8) / 2;
        for (0..count) |i| {
            const entry = try readU16(mapped, off + 8 + i * 2);
            const rel_type: u4 = @truncate(entry >> 12);
            const page_off: usize = entry & 0x0fff;
            const target_rva = @as(usize, page_rva) + page_off;

            switch (rel_type) {
                IMAGE_REL_BASED_ABSOLUTE => {},
                IMAGE_REL_BASED_DIR64 => {
                    if (target_rva + 8 > mapped.len) return error.InvalidRva;
                    const old_val = std.mem.readInt(u64, mapped[target_rva..][0..8], .little);
                    const new_val = old_val +% @as(u64, @bitCast(delta));
                    std.mem.writeInt(u64, mapped[target_rva..][0..8], new_val, .little);
                    applied += 1;
                },
                IMAGE_REL_BASED_HIGHLOW => {
                    if (target_rva + 4 > mapped.len) return error.InvalidRva;
                    const old_val = std.mem.readInt(u32, mapped[target_rva..][0..4], .little);
                    const delta32: u32 = @truncate(@as(u64, @bitCast(delta)));
                    std.mem.writeInt(u32, mapped[target_rva..][0..4], old_val +% delta32, .little);
                    applied += 1;
                },
                else => {},
            }
        }
        off += block_size;
    }
    return applied;
}

/// Resolve an exported function RVA by ASCII name from a mapped PE image.
pub const ExportResolution = union(enum) {
    rva: u32,
    forwarder: []const u8,
};

pub fn resolveExport(mapped: []const u8, info: *const PeImageInfo, sym_name: []const u8) PeError!?ExportResolution {
    const dir = info.data_dirs[DIR_EXPORT];
    if (dir.virtual_address == 0 or dir.size < @sizeOf(ExportDirectory)) return null;
    const exp_off: usize = dir.virtual_address;
    if (exp_off + @sizeOf(ExportDirectory) > mapped.len) return error.Truncated;

    var exp: ExportDirectory = undefined;
    @memcpy(std.mem.asBytes(&exp), mapped[exp_off .. exp_off + @sizeOf(ExportDirectory)]);

    for (0..exp.number_of_names) |i| {
        const name_rva_off = @as(usize, exp.address_of_names) + i * 4;
        const name_rva = try readU32(mapped, name_rva_off);
        if (name_rva >= mapped.len) continue;

        var end_pos: usize = name_rva;
        while (end_pos < mapped.len and mapped[end_pos] != 0) : (end_pos += 1) {}
        const candidate = mapped[name_rva..end_pos];
        if (std.mem.eql(u8, candidate, sym_name)) {
            const ord_idx = try readU16(mapped, @as(usize, exp.address_of_name_ordinals) + i * 2);
            const func_rva = try readU32(mapped, @as(usize, exp.address_of_functions) + @as(usize, ord_idx) * 4);
            if (func_rva >= dir.virtual_address and func_rva < dir.virtual_address + dir.size and func_rva < mapped.len) {
                var fwd_end: usize = func_rva;
                while (fwd_end < mapped.len and mapped[fwd_end] != 0) : (fwd_end += 1) {}
                return .{ .forwarder = mapped[func_rva..fwd_end] };
            }
            return .{ .rva = func_rva };
        }
    }
    return null;
}

pub fn findExportRva(mapped: []const u8, info: *const PeImageInfo, sym_name: []const u8) PeError!?u32 {
    const res = (try resolveExport(mapped, info, sym_name)) orelse return null;
    return switch (res) {
        .rva => |r| r,
        .forwarder => null,
    };
}

test "PE64 header parsing, mapping, DIR64 relocation, and export lookup" {
    const allocator = std.testing.allocator;

    // Construct a minimal valid PE64 image in memory with .text, .rdata (exports), and .reloc.
    var raw: [0x600]u8 = @splat(0);
    std.mem.writeInt(u16, raw[0..2], DOS_MAGIC, .little);
    std.mem.writeInt(u32, raw[0x3C..0x40], 0x80, .little);

    // PE\0\0 + FileHeader at 0x80
    std.mem.writeInt(u32, raw[0x80..0x84], PE_SIGNATURE, .little);
    std.mem.writeInt(u16, raw[0x84..0x86], MACHINE_AMD64, .little);
    std.mem.writeInt(u16, raw[0x86..0x88], 2, .little); // 2 sections
    std.mem.writeInt(u16, raw[0x94..0x96], 0xF0, .little); // SizeOfOptionalHeader (PE32+)

    // OptionalHeader at 0x98
    const opt = 0x98;
    std.mem.writeInt(u16, raw[opt .. opt + 2], PE64_MAGIC, .little);
    std.mem.writeInt(u32, raw[opt + 16 .. opt + 20], 0x1000, .little); // entry RVA
    std.mem.writeInt(u64, raw[opt + 24 .. opt + 32], 0x140000000, .little); // ImageBase
    std.mem.writeInt(u32, raw[opt + 32 .. opt + 36], 0x1000, .little); // SectionAlignment
    std.mem.writeInt(u32, raw[opt + 36 .. opt + 40], 0x200, .little); // FileAlignment
    std.mem.writeInt(u32, raw[opt + 56 .. opt + 60], 0x3000, .little); // SizeOfImage
    std.mem.writeInt(u32, raw[opt + 60 .. opt + 64], 0x200, .little); // SizeOfHeaders
    std.mem.writeInt(u16, raw[opt + 68 .. opt + 70], 3, .little); // Subsystem CUI
    std.mem.writeInt(u32, raw[opt + 108 .. opt + 112], 16, .little); // NumberOfRvaAndSizes
    // Export Dir at RVA 0x2000, size 0x100
    std.mem.writeInt(u32, raw[opt + 112 .. opt + 116], 0x2000, .little);
    std.mem.writeInt(u32, raw[opt + 116 .. opt + 120], 0x100, .little);
    // BaseReloc Dir at RVA 0x2100, size 12
    std.mem.writeInt(u32, raw[opt + 112 + 5 * 8 .. opt + 116 + 5 * 8], 0x2100, .little);
    std.mem.writeInt(u32, raw[opt + 116 + 5 * 8 .. opt + 120 + 5 * 8], 12, .little);

    // Section 0 (.text): VA=0x1000, raw=0x200, size=0x200
    const s0 = opt + 0xF0;
    @memcpy(raw[s0 .. s0 + 5], ".text");
    std.mem.writeInt(u32, raw[s0 + 8 .. s0 + 12], 0x200, .little);
    std.mem.writeInt(u32, raw[s0 + 12 .. s0 + 16], 0x1000, .little);
    std.mem.writeInt(u32, raw[s0 + 16 .. s0 + 20], 0x200, .little);
    std.mem.writeInt(u32, raw[s0 + 20 .. s0 + 24], 0x200, .little);
    // Put a 64-bit pointer at RVA 0x1010 pointing to 0x140001234
    std.mem.writeInt(u64, raw[0x210..0x218], 0x140001234, .little);

    // Section 1 (.rdata): VA=0x2000, raw=0x400, size=0x200
    const s1 = s0 + @sizeOf(SectionHeader);
    @memcpy(raw[s1 .. s1 + 6], ".rdata");
    std.mem.writeInt(u32, raw[s1 + 8 .. s1 + 12], 0x200, .little);
    std.mem.writeInt(u32, raw[s1 + 12 .. s1 + 16], 0x2000, .little);
    std.mem.writeInt(u32, raw[s1 + 16 .. s1 + 20], 0x200, .little);
    std.mem.writeInt(u32, raw[s1 + 20 .. s1 + 24], 0x400, .little);

    // ExportDirectory at raw 0x400 (RVA 0x2000)
    const exp = ExportDirectory{
        .characteristics = 0,
        .time_date_stamp = 0,
        .major_version = 0,
        .minor_version = 0,
        .name_rva = 0x2060,
        .ordinal_base = 1,
        .number_of_functions = 1,
        .number_of_names = 1,
        .address_of_functions = 0x2040,
        .address_of_names = 0x2044,
        .address_of_name_ordinals = 0x2048,
    };
    @memcpy(raw[0x400 .. 0x400 + @sizeOf(ExportDirectory)], std.mem.asBytes(&exp));
    std.mem.writeInt(u32, raw[0x440..0x444], 0x1050, .little); // func RVA
    std.mem.writeInt(u32, raw[0x444..0x448], 0x2050, .little); // name RVA
    std.mem.writeInt(u16, raw[0x448..0x44A], 0, .little); // ordinal idx
    @memcpy(raw[0x450..0x45B], "VodkaExport");

    // BaseReloc block at raw 0x500 (RVA 0x2100): page=0x1000, size=12, DIR64 at +0x10
    std.mem.writeInt(u32, raw[0x500..0x504], 0x1000, .little);
    std.mem.writeInt(u32, raw[0x504..0x508], 12, .little);
    std.mem.writeInt(u16, raw[0x508..0x50A], (@as(u16, IMAGE_REL_BASED_DIR64) << 12) | 0x010, .little);

    const info = try parsePeHeaders(&raw);
    try std.testing.expect(info.is_64bit);
    try std.testing.expectEqual(MACHINE_AMD64, info.machine);
    try std.testing.expectEqual(@as(u64, 0x140000000), info.image_base);

    const mapped = try mapIntoBuffer(allocator, &raw, &info);
    defer allocator.free(mapped);

    const rel_count = try applyBaseRelocations(mapped, &info, 0x150000000);
    try std.testing.expectEqual(@as(usize, 1), rel_count);
    const patched = std.mem.readInt(u64, mapped[0x1010..0x1018], .little);
    try std.testing.expectEqual(@as(u64, 0x150001234), patched);

    const found_rva = (try findExportRva(mapped, &info, "VodkaExport")).?;
    try std.testing.expectEqual(@as(u32, 0x1050), found_rva);
    try std.testing.expect((try findExportRva(mapped, &info, "NonExistent")) == null);
}
