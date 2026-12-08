// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows PE32 / PE32+ (PE64) image parser, base relocator,
// and Export Directory symbol resolver for Vodka's ntdll Unix boundary.

const std = @import("std");
const pe_h = @import("pe_core_h");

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

fn mapPeStatus(status: u32) PeError {
    return switch (status) {
        1 => error.Truncated,
        2 => error.InvalidDosMagic,
        3 => error.InvalidPeSignature,
        4 => error.UnsupportedOptionalMagic,
        5 => error.InvalidSectionTable,
        else => error.InvalidRva,
    };
}

pub fn parsePeHeaders(bytes: []const u8) PeError!PeImageInfo {
    var raw_dirs: [16]pe_h.PeDataDirRaw = @splat(.{ .virtual_address = 0, .size = 0 });
    const bp: [*c]u8 = if (bytes.len == 0) null else @constCast(bytes.ptr);
    const res = pe_h.pe_core_h__pe_parse_headers(bp, bytes.len, &raw_dirs);
    if (res.status != 0) return mapPeStatus(res.status);

    var dirs: [16]DataDirectory = undefined;
    for (0..16) |i| {
        dirs[i] = .{
            .virtual_address = raw_dirs[i].virtual_address,
            .size = raw_dirs[i].size,
        };
    }

    return .{
        .is_64bit = res.is_64bit,
        .machine = res.machine,
        .subsystem = res.subsystem,
        .image_base = res.image_base,
        .entry_rva = res.entry_rva,
        .size_of_image = res.size_of_image,
        .size_of_headers = res.size_of_headers,
        .section_alignment = res.section_alignment,
        .file_alignment = res.file_alignment,
        .section_count = res.section_count,
        .sections_offset = res.sections_offset,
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
    const bp: [*c]u8 = if (bytes.len == 0) null else @constCast(bytes.ptr);
    const res = pe_h.pe_core_h__pe_rva_to_file_offset(bp, bytes.len, info.size_of_headers, info.section_count, info.sections_offset, rva);
    if (res.status != 0) return mapPeStatus(res.status);
    return res.offset;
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
    const mp: [*c]u8 = if (mapped.len == 0) null else mapped.ptr;
    const res = pe_h.pe_core_h__pe_apply_base_relocations(mp, mapped.len, dir.virtual_address, dir.size, info.image_base, actual_base);
    if (res.status != 0) return mapPeStatus(res.status);
    return res.applied;
}

/// Resolve an exported function RVA by ASCII name from a mapped PE image.
pub const ExportResolution = union(enum) {
    rva: u32,
    forwarder: []const u8,
};

pub fn resolveExport(mapped: []const u8, info: *const PeImageInfo, sym_name: []const u8) PeError!?ExportResolution {
    const dir = info.data_dirs[DIR_EXPORT];
    const mp: [*c]u8 = if (mapped.len == 0) null else @constCast(mapped.ptr);
    const sp: [*c]u8 = if (sym_name.len == 0) null else @constCast(sym_name.ptr);
    const res = pe_h.pe_core_h__pe_resolve_export(mp, mapped.len, dir.virtual_address, dir.size, sp, sym_name.len);
    if (res.status != 0) return mapPeStatus(res.status);
    if (res.kind == 1) return .{ .rva = res.rva };
    if (res.kind == 2) return .{ .forwarder = mapped[res.fwd_offset .. res.fwd_offset + res.fwd_len] };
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
