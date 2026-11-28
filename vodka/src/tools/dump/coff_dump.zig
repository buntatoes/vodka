// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: COFF .OBJ and Unix ar .LIB/.A archive parser.

const std = @import("std");

pub const ar_magic = "!<arch>\n";

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn machineName(machine: u16) []const u8 {
    return switch (machine) {
        0x0000 => "UNKNOWN",
        0x014C => "I386",
        0x01C0 => "ARM",
        0x01C4 => "ARMNT",
        0x0200 => "IA64",
        0x8664 => "AMD64",
        0xAA64 => "ARM64",
        0x5032 => "RISCV32",
        0x5064 => "RISCV64",
        else => "OTHER",
    };
}

pub fn isKnownCoffMachine(machine: u16) bool {
    return switch (machine) {
        0x014C, 0x01C0, 0x01C4, 0x0200, 0x8664, 0xAA64, 0x5032, 0x5064 => true,
        else => false,
    };
}

pub fn isArchive(data: []const u8) bool {
    return data.len >= ar_magic.len and std.mem.eql(u8, data[0..ar_magic.len], ar_magic);
}

pub fn isCoffObj(data: []const u8) bool {
    if (data.len < 20) return false;
    const machine = std.mem.readInt(u16, data[0..2], .little);
    if (!isKnownCoffMachine(machine)) return false;
    const num_sec = std.mem.readInt(u16, data[2..4], .little);
    const opt_hdr = std.mem.readInt(u16, data[16..18], .little);
    if (opt_hdr != 0) return false;
    return 20 + @as(usize, num_sec) * 40 <= data.len;
}

pub fn isShortImportObject(data: []const u8) bool {
    if (data.len < 20) return false;
    const sig1 = std.mem.readInt(u16, data[0..2], .little);
    const sig2 = std.mem.readInt(u16, data[2..4], .little);
    return sig1 == 0x0000 and sig2 == 0xFFFF;
}

fn relocTypeName(machine: u16, rtype: u16) []const u8 {
    if (machine == 0x8664) {
        return switch (rtype) {
            0x0000 => "AMD64_ABSOLUTE",
            0x0001 => "AMD64_ADDR64",
            0x0002 => "AMD64_ADDR32",
            0x0003 => "AMD64_ADDR32NB",
            0x0004 => "AMD64_REL32",
            0x0005 => "AMD64_REL32_1",
            0x000A => "AMD64_SECTION",
            0x000B => "AMD64_SECREL",
            else => "AMD64_OTHER",
        };
    }
    if (machine == 0x014C) {
        return switch (rtype) {
            0x0000 => "I386_ABSOLUTE",
            0x0006 => "I386_DIR32",
            0x0007 => "I386_DIR32NB",
            0x000A => "I386_SECTION",
            0x000B => "I386_SECREL",
            0x0014 => "I386_REL32",
            else => "I386_OTHER",
        };
    }
    if (machine == 0xAA64) {
        return switch (rtype) {
            0x0000 => "ARM64_ABSOLUTE",
            0x0001 => "ARM64_ADDR32",
            0x0002 => "ARM64_ADDR32NB",
            0x0003 => "ARM64_BRANCH26",
            0x0004 => "ARM64_PAGEBASE_REL21",
            0x000E => "ARM64_ADDR64",
            else => "ARM64_OTHER",
        };
    }
    return "RELOC";
}

fn storageClassName(sc: u8) []const u8 {
    return switch (sc) {
        0 => "NULL",
        1 => "AUTOMATIC",
        2 => "EXTERNAL",
        3 => "STATIC",
        4 => "REGISTER",
        6 => "LABEL",
        101 => "FUNCTION",
        103 => "FILE",
        104 => "SECTION",
        105 => "WEAK_EXTERNAL",
        else => "OTHER",
    };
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

fn resolveSectionName(raw: []const u8, strtab: []const u8) []const u8 {
    const s = trimNulls(raw);
    if (s.len > 1 and s[0] == '/' and strtab.len > 4) {
        if (std.fmt.parseInt(usize, s[1..], 10)) |off| {
            if (off < strtab.len) return readCString(strtab, off);
        } else |_| {}
    }
    return s;
}

fn resolveSymbolName(entry: []const u8, strtab: []const u8) []const u8 {
    const zeroes = std.mem.readInt(u32, entry[0..4], .little);
    if (zeroes == 0) {
        const off = std.mem.readInt(u32, entry[4..8], .little);
        if (off < strtab.len) return readCString(strtab, off);
        return "";
    }
    return trimNulls(entry[0..8]);
}

pub fn dumpShortImport(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (!isShortImportObject(data)) return error.InvalidShortImport;
    const version = std.mem.readInt(u16, data[4..6], .little);
    const machine = std.mem.readInt(u16, data[6..8], .little);
    const timestamp = std.mem.readInt(u32, data[8..12], .little);
    const data_size = std.mem.readInt(u32, data[12..16], .little);
    const ord_or_hint = std.mem.readInt(u16, data[16..18], .little);
    const type_field = std.mem.readInt(u16, data[18..20], .little);

    const imp_type = type_field & 0x3;
    const name_type = (type_field >> 2) & 0x7;
    const imp_type_str: []const u8 = switch (imp_type) {
        0 => "CODE",
        1 => "DATA",
        2 => "CONST",
        else => "UNKNOWN",
    };
    const name_type_str: []const u8 = switch (name_type) {
        0 => "ORDINAL",
        1 => "NAME",
        2 => "NAME_NOPREFIX",
        3 => "NAME_UNDECORATE",
        else => "OTHER",
    };

    const sym_name = readCString(data, 20);
    const dll_off = 20 + sym_name.len + 1;
    const dll_name = if (dll_off < data.len) readCString(data, dll_off) else "";

    try appendFmt(out, allocator, "  COFF Short Import Object (0x0000 0xFFFF):\n", .{});
    try appendFmt(out, allocator, "    Version: {d}, Machine: {s} (0x{X:0>4}), TimeStamp: 0x{X:0>8}, Size: {d}\n", .{
        version, machineName(machine), machine, timestamp, data_size,
    });
    try appendFmt(out, allocator, "    Type: {s}, NameType: {s}, Ordinal/Hint: {d}\n", .{
        imp_type_str, name_type_str, ord_or_hint,
    });
    try appendFmt(out, allocator, "    Symbol: {s}  ->  DLL: {s}\n", .{ sym_name, dll_name });
}

pub fn dumpCoff(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (isShortImportObject(data)) {
        try dumpShortImport(data, out, allocator);
        return;
    }
    if (data.len < 20) return error.TruncatedCoff;

    const machine = std.mem.readInt(u16, data[0..2], .little);
    const num_sec = std.mem.readInt(u16, data[2..4], .little);
    const timestamp = std.mem.readInt(u32, data[4..8], .little);
    const ptr_symtab = std.mem.readInt(u32, data[8..12], .little);
    const num_syms = std.mem.readInt(u32, data[12..16], .little);
    const opt_hdr = std.mem.readInt(u16, data[16..18], .little);
    const chars = std.mem.readInt(u16, data[18..20], .little);

    const symtab_end = @as(usize, ptr_symtab) + @as(usize, num_syms) * 18;
    var strtab: []const u8 = &.{};
    if (ptr_symtab > 0 and symtab_end + 4 <= data.len) {
        const st_size = std.mem.readInt(u32, data[symtab_end..][0..4], .little);
        const st_end = @min(symtab_end + st_size, data.len);
        strtab = data[symtab_end..st_end];
    }

    try appendFmt(out, allocator, "COFF Object File (.OBJ)\n", .{});
    try appendFmt(out, allocator, "  Machine:              {s} (0x{X:0>4})\n", .{ machineName(machine), machine });
    try appendFmt(out, allocator, "  NumberOfSections:     {d}\n", .{num_sec});
    try appendFmt(out, allocator, "  TimeDateStamp:        0x{X:0>8}\n", .{timestamp});
    try appendFmt(out, allocator, "  PointerToSymbolTable: 0x{X:0>8}\n", .{ptr_symtab});
    try appendFmt(out, allocator, "  NumberOfSymbols:      {d}\n", .{num_syms});
    try appendFmt(out, allocator, "  SizeOfOptionalHeader: {d}\n", .{opt_hdr});
    try appendFmt(out, allocator, "  Characteristics:      0x{X:0>4}\n", .{chars});

    // Sections + relocations
    const sec_table_off: usize = 20 + opt_hdr;
    try appendFmt(out, allocator, "\nSections ({d}):\n", .{num_sec});
    for (0..num_sec) |i| {
        const off = sec_table_off + i * 40;
        if (off + 40 > data.len) break;
        const name = resolveSectionName(data[off .. off + 8], strtab);
        const vsize = std.mem.readInt(u32, data[off + 8 ..][0..4], .little);
        const vaddr = std.mem.readInt(u32, data[off + 12 ..][0..4], .little);
        const raw_sz = std.mem.readInt(u32, data[off + 16 ..][0..4], .little);
        const raw_ptr = std.mem.readInt(u32, data[off + 20 ..][0..4], .little);
        const rel_ptr = std.mem.readInt(u32, data[off + 24 ..][0..4], .little);
        const num_rel = std.mem.readInt(u16, data[off + 32 ..][0..2], .little);
        const sflags = std.mem.readInt(u32, data[off + 36 ..][0..4], .little);

        try appendFmt(out, allocator, "  [{d: >2}] {s: <16} VAddr=0x{X:0>8} VSize=0x{X:0>6} RawOff=0x{X:0>6} RawSz=0x{X:0>6} Relocs={d} Flags=0x{X:0>8}\n", .{
            i + 1, name, vaddr, vsize, raw_ptr, raw_sz, num_rel, sflags,
        });

        if (num_rel > 0 and rel_ptr > 0) {
            for (0..num_rel) |r| {
                const roff = @as(usize, rel_ptr) + r * 10;
                if (roff + 10 > data.len) break;
                const rvaddr = std.mem.readInt(u32, data[roff..][0..4], .little);
                const sym_idx = std.mem.readInt(u32, data[roff + 4 ..][0..4], .little);
                const rtype = std.mem.readInt(u16, data[roff + 8 ..][0..2], .little);
                try appendFmt(out, allocator, "       Reloc[{d}]: VAddr=0x{X:0>8} SymIdx={d} Type={s} (0x{X:0>4})\n", .{
                    r, rvaddr, sym_idx, relocTypeName(machine, rtype), rtype,
                });
            }
        }
    }

    // Symbol Table
    if (ptr_symtab > 0 and num_syms > 0 and @as(usize, ptr_symtab) < data.len) {
        try appendFmt(out, allocator, "\nSymbol Table ({d} entries):\n", .{num_syms});
        var idx: usize = 0;
        while (idx < num_syms) {
            const soff = @as(usize, ptr_symtab) + idx * 18;
            if (soff + 18 > data.len) break;
            const sym = data[soff .. soff + 18];
            const sname = resolveSymbolName(sym, strtab);
            const value = std.mem.readInt(u32, sym[8..12], .little);
            const sec_num = std.mem.readInt(i16, sym[12..14], .little);
            const stype = std.mem.readInt(u16, sym[14..16], .little);
            const sclass = sym[16];
            const num_aux = sym[17];

            const sec_label: []const u8 = switch (sec_num) {
                0 => "UNDEF",
                -1 => "ABS",
                -2 => "DEBUG",
                else => "SECT",
            };
            if (sec_num > 0) {
                try appendFmt(out, allocator, "  [{d: >3}] {s: <24} Val=0x{X:0>8} Sec={d: >3} Type=0x{X:0>4} Class={s: <10} Aux={d}\n", .{
                    idx, sname, value, sec_num, stype, storageClassName(sclass), num_aux,
                });
            } else {
                try appendFmt(out, allocator, "  [{d: >3}] {s: <24} Val=0x{X:0>8} Sec={s: <5} Type=0x{X:0>4} Class={s: <10} Aux={d}\n", .{
                    idx, sname, value, sec_label, stype, storageClassName(sclass), num_aux,
                });
            }

            for (0..num_aux) |a| {
                const aoff = @as(usize, ptr_symtab) + (idx + 1 + a) * 18;
                if (aoff + 18 > data.len) break;
                const aux = data[aoff .. aoff + 18];
                if (sclass == 103) {
                    try appendFmt(out, allocator, "        Aux(FILE): \"{s}\"\n", .{trimNulls(aux)});
                } else if (sclass == 3 and stype == 0) {
                    const aux_len = std.mem.readInt(u32, aux[0..4], .little);
                    const aux_rel = std.mem.readInt(u16, aux[4..6], .little);
                    const aux_line = std.mem.readInt(u16, aux[6..8], .little);
                    const aux_crc = std.mem.readInt(u32, aux[8..12], .little);
                    try appendFmt(out, allocator, "        Aux(SECTION): Len={d} Relocs={d} Linenums={d} CheckSum=0x{X:0>8}\n", .{
                        aux_len, aux_rel, aux_line, aux_crc,
                    });
                } else {
                    try appendFmt(out, allocator, "        Aux[{d}]: 18 bytes\n", .{a});
                }
            }

            idx += 1 + num_aux;
        }
    }

    if (strtab.len >= 4) {
        try appendFmt(out, allocator, "\nString Table: {d} bytes\n", .{strtab.len});
    }
}

pub fn dumpArchive(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (!isArchive(data)) return error.InvalidArchive;

    try appendFmt(out, allocator, "Unix Archive (.LIB / .A)\n", .{});
    try appendFmt(out, allocator, "  Total Size: {d} bytes\n", .{data.len});

    var longnames: []const u8 = &.{};
    var pos: usize = ar_magic.len;
    var member_idx: usize = 0;

    while (pos + 60 <= data.len) {
        if ((pos & 1) != 0) pos += 1;
        if (pos + 60 > data.len) break;
        const hdr = data[pos .. pos + 60];
        if (hdr[58] != '`' or hdr[59] != '\n') break;

        const raw_name = std.mem.trimEnd(u8, hdr[0..16], " ");
        const raw_size = std.mem.trim(u8, hdr[48..58], " ");
        const size = std.fmt.parseInt(usize, raw_size, 10) catch break;
        const body_start = pos + 60;
        const body_end = @min(body_start + size, data.len);
        const body = data[body_start..body_end];
        member_idx += 1;

        var display_name: []const u8 = raw_name;
        if (std.mem.eql(u8, raw_name, "//")) {
            longnames = body;
            display_name = "// (Longnames Table)";
        } else if (std.mem.eql(u8, raw_name, "/")) {
            display_name = "/ (Linker Symbol Member)";
        } else if (raw_name.len > 1 and raw_name[0] == '/' and longnames.len > 0) {
            if (std.fmt.parseInt(usize, raw_name[1..], 10)) |loff| {
                if (loff < longnames.len) {
                    const tail = longnames[loff..];
                    const end = std.mem.indexOfAny(u8, tail, "/\n\x00") orelse tail.len;
                    display_name = tail[0..end];
                }
            } else |_| {}
        } else if (raw_name.len > 1 and raw_name[raw_name.len - 1] == '/') {
            display_name = raw_name[0 .. raw_name.len - 1];
        }

        try appendFmt(out, allocator, "\nMember #{d}: {s} ({d} bytes @ 0x{X:0>6})\n", .{
            member_idx, display_name, size, body_start,
        });

        if (std.mem.eql(u8, raw_name, "/") and body.len >= 4) {
            const sym_count = std.mem.readInt(u32, body[0..4], .big);
            try appendFmt(out, allocator, "  First Linker Member: {d} symbols\n", .{sym_count});
        } else if (isShortImportObject(body)) {
            try dumpShortImport(body, out, allocator);
        } else if (isCoffObj(body)) {
            const machine = std.mem.readInt(u16, body[0..2], .little);
            const num_sec = std.mem.readInt(u16, body[2..4], .little);
            const num_syms = std.mem.readInt(u32, body[12..16], .little);
            try appendFmt(out, allocator, "  COFF Object: Machine={s}, Sections={d}, Symbols={d}\n", .{
                machineName(machine), num_sec, num_syms,
            });
        }

        pos = body_end;
        if ((pos & 1) != 0) pos += 1;
    }

    try appendFmt(out, allocator, "\nTotal Archive Members: {d}\n", .{member_idx});
}
