// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Build Tool (vodka-build) — COFF short import object (.obj) and Unix ar (.a/.lib) builder.

const std = @import("std");
const sp = @import("spec_parser.zig");

pub const IMPORT_OBJECT_HDR_SIG1: u16 = 0x0000;
pub const IMPORT_OBJECT_HDR_SIG2: u16 = 0xFFFF;

pub const ImportType = enum(u2) {
    code = 0, // IMPORT_CODE
    data = 1, // IMPORT_DATA
    @"const" = 2, // IMPORT_CONST
};

pub const ImportNameType = enum(u3) {
    ordinal = 0, // IMPORT_OBJECT_ORDINAL
    name = 1, // IMPORT_OBJECT_NAME
    name_no_prefix = 2, // IMPORT_OBJECT_NAME_NO_PREFIX
    name_undecorate = 3, // IMPORT_OBJECT_NAME_UNDECORATE
};

pub const ShortImportSpec = struct {
    symbol_name: []const u8,
    dll_name: []const u8,
    machine: u16,
    ordinal_or_hint: u16,
    import_type: ImportType,
    name_type: ImportNameType,
};

fn putU16LE(allocator: std.mem.Allocator, out: *std.ArrayList(u8), val: u16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, val, .little);
    try out.appendSlice(allocator, &b);
}

fn putU32LE(allocator: std.mem.Allocator, out: *std.ArrayList(u8), val: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, val, .little);
    try out.appendSlice(allocator, &b);
}

fn putU32BE(allocator: std.mem.Allocator, out: *std.ArrayList(u8), val: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, val, .big);
    try out.appendSlice(allocator, &b);
}

/// Emit a Microsoft PE/COFF short import object (`.obj`) containing the 20-byte
/// `IMPORT_OBJECT_HEADER` followed by NUL-terminated symbol name and DLL name.
pub fn emitShortImportObjAlloc(allocator: std.mem.Allocator, desc: ShortImportSpec) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const size_of_data: u32 = @intCast(desc.symbol_name.len + 1 + desc.dll_name.len + 1);
    const type_field: u16 = @as(u16, @intFromEnum(desc.import_type)) |
        (@as(u16, @intFromEnum(desc.name_type)) << 2);

    // 20-byte IMPORT_OBJECT_HEADER
    try putU16LE(allocator, &out, IMPORT_OBJECT_HDR_SIG1); // Sig1 = 0x0000
    try putU16LE(allocator, &out, IMPORT_OBJECT_HDR_SIG2); // Sig2 = 0xFFFF
    try putU16LE(allocator, &out, 0); // Version = 0
    try putU16LE(allocator, &out, desc.machine); // Machine
    try putU32LE(allocator, &out, 0); // TimeDateStamp (deterministic)
    try putU32LE(allocator, &out, size_of_data); // SizeOfData
    try putU16LE(allocator, &out, desc.ordinal_or_hint); // Ordinal / Hint
    try putU16LE(allocator, &out, type_field); // Type (bits 0..1) | NameType (bits 2..4)

    // Payload: SymbolName\0 + DllName\0
    try out.appendSlice(allocator, desc.symbol_name);
    try out.append(allocator, 0);
    try out.appendSlice(allocator, desc.dll_name);
    try out.append(allocator, 0);

    return try out.toOwnedSlice(allocator);
}

const ArMember = struct {
    name: []u8,
    data: []u8,
    symbols: std.ArrayList([]u8) = .empty,
    longname_offset: ?usize = null,

    fn deinit(self: *ArMember, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.data);
        for (self.symbols.items) |s| allocator.free(s);
        self.symbols.deinit(allocator);
    }
};

fn writeArHeader(allocator: std.mem.Allocator, out: *std.ArrayList(u8), name_field: []const u8, size: usize, is_special: bool) !void {
    var hdr: [60]u8 = @splat(' ');
    const nlen = @min(name_field.len, 16);
    @memcpy(hdr[0..nlen], name_field[0..nlen]);

    // mtime (12), uid (6), gid (6), mode (8)
    hdr[16] = '0';
    hdr[28] = '0';
    hdr[34] = '0';
    const mode_str: []const u8 = if (is_special) "0" else "100644";
    @memcpy(hdr[40 .. 40 + mode_str.len], mode_str);

    // size (10 decimal ASCII)
    var size_buf: [16]u8 = undefined;
    const size_str = std.fmt.bufPrint(&size_buf, "{d}", .{size}) catch return error.ArchiveMemberTooLarge;
    if (size_str.len > 10) return error.ArchiveMemberTooLarge;
    @memcpy(hdr[48 .. 48 + size_str.len], size_str);

    // fmag
    hdr[58] = '`';
    hdr[59] = '\n';

    try out.appendSlice(allocator, &hdr);
}

fn formatDecoratedSymbolAlloc(
    allocator: std.mem.Allocator,
    entry: *const sp.SpecEntry,
    arch: sp.TargetArch,
    is_unnamed: bool,
) !struct { sym: []u8, name_type: ImportNameType } {
    const base_name = if (is_unnamed)
        try std.fmt.allocPrint(allocator, "__vodka_ord_{d}", .{switch (entry.ordinal) {
            .number => |n| n,
            .auto => 0,
        }})
    else
        try allocator.dupe(u8, entry.export_name);
    errdefer allocator.free(base_name);

    if (entry.flags.noname or is_unnamed) {
        if (arch == .i386) {
            defer allocator.free(base_name);
            const sym = if (entry.call_conv == .stdcall)
                try std.fmt.allocPrint(allocator, "_{s}@{d}", .{ base_name, entry.stackBytes32() })
            else
                try std.fmt.allocPrint(allocator, "_{s}", .{base_name});
            return .{ .sym = sym, .name_type = .ordinal };
        }
        return .{ .sym = base_name, .name_type = .ordinal };
    }

    if (arch == .i386) {
        defer allocator.free(base_name);
        switch (entry.call_conv) {
            .stdcall, .pascal => {
                const sym = try std.fmt.allocPrint(allocator, "_{s}@{d}", .{ base_name, entry.stackBytes32() });
                return .{ .sym = sym, .name_type = .name_undecorate };
            },
            .fastcall => {
                const sym = try std.fmt.allocPrint(allocator, "@{s}@{d}", .{ base_name, entry.stackBytes32() });
                return .{ .sym = sym, .name_type = .name_undecorate };
            },
            else => {
                const sym = try std.fmt.allocPrint(allocator, "_{s}", .{base_name});
                return .{ .sym = sym, .name_type = .name_no_prefix };
            },
        }
    }

    // x86_64 and aarch64 use exact undecorated symbol names
    return .{ .sym = base_name, .name_type = .name };
}

/// Build a complete Unix/COFF `ar` static import library (`.a` / `.lib`) for `x86_64`, `i386`,
/// or `aarch64` from a parsed `.spec` file.
/// Layout:
/// 1. 8-byte `"!<arch>\n"` magic
/// 2. `/` SVR4/COFF big-endian symbol table member
/// 3. `//` longnames table member (when any member filename exceeds 15 bytes)
/// 4. One 2-byte-aligned COFF short import `.obj` member per active public export
pub fn emitImportLibAlloc(
    allocator: std.mem.Allocator,
    spec: *const sp.SpecFile,
    dll_name: []const u8,
    arch: sp.TargetArch,
) ![]u8 {
    var members: std.ArrayList(ArMember) = .empty;
    defer {
        for (members.items) |*m| m.deinit(allocator);
        members.deinit(allocator);
    }

    var longnames: std.ArrayList(u8) = .empty;
    defer longnames.deinit(allocator);

    var auto_hint: u16 = 1;
    var member_idx: usize = 0;

    for (spec.entries.items) |*entry| {
        if (!entry.appliesToArch(arch)) continue;
        if (entry.call_conv == .equate) continue;
        if (entry.flags.private) continue;

        const is_unnamed = std.mem.eql(u8, entry.export_name, "@");
        const ord_or_hint: u16 = switch (entry.ordinal) {
            .number => |n| n,
            .auto => blk: {
                const h = auto_hint;
                auto_hint +%= 1;
                break :blk h;
            },
        };

        const dec = try formatDecoratedSymbolAlloc(allocator, entry, arch, is_unnamed);
        defer allocator.free(dec.sym);

        const imp_type: ImportType = if (entry.call_conv == .@"extern") .data else .code;

        const obj_bytes = try emitShortImportObjAlloc(allocator, .{
            .symbol_name = dec.sym,
            .dll_name = dll_name,
            .machine = arch.coffMachine(),
            .ordinal_or_hint = ord_or_hint,
            .import_type = imp_type,
            .name_type = dec.name_type,
        });
        errdefer allocator.free(obj_bytes);

        const member_name = try std.fmt.allocPrint(allocator, "{s}_{d}.o", .{ dll_name, member_idx });
        errdefer allocator.free(member_name);
        member_idx += 1;

        var m = ArMember{
            .name = member_name,
            .data = obj_bytes,
        };
        errdefer m.deinit(allocator);

        // Register symbols in archive index: __imp_<sym> and (for code) <sym>
        const imp_sym = try std.fmt.allocPrint(allocator, "__imp_{s}", .{dec.sym});
        try m.symbols.append(allocator, imp_sym);
        if (imp_type == .code) {
            try m.symbols.append(allocator, try allocator.dupe(u8, dec.sym));
        }

        // If "<name>/" exceeds 16 bytes, store in the "//" longnames member
        if (m.name.len + 1 > 16) {
            m.longname_offset = longnames.items.len;
            try longnames.appendSlice(allocator, m.name);
            try longnames.appendSlice(allocator, "/\n");
        }

        try members.append(allocator, m);
    }

    // Compute exact symbol table size so member offsets can be written in a single pass
    var total_symbols: usize = 0;
    var strtab_len: usize = 0;
    for (members.items) |m| {
        for (m.symbols.items) |sym| {
            total_symbols += 1;
            strtab_len += sym.len + 1;
        }
    }

    const symtab_data_size: usize = 4 + total_symbols * 4 + strtab_len;
    const symtab_padded_size: usize = symtab_data_size + (symtab_data_size & 1);

    const has_longnames = longnames.items.len > 0;
    const longnames_padded_size: usize = if (has_longnames)
        60 + longnames.items.len + (longnames.items.len & 1)
    else
        0;

    // First object member begins after: 8-byte magic + (60 + symtab_padded_size) + longnames_padded_size
    var cur_offset: usize = 8 + 60 + symtab_padded_size + longnames_padded_size;

    var member_offsets = try allocator.alloc(u32, members.items.len);
    defer allocator.free(member_offsets);
    for (members.items, 0..) |m, i| {
        member_offsets[i] = @intCast(cur_offset);
        const m_padded = m.data.len + (m.data.len & 1);
        cur_offset += 60 + m_padded;
    }

    // Serialize complete archive
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    // 1. Global AR magic
    try out.appendSlice(allocator, "!<arch>\n");

    // 2. First linker member "/" (big-endian symbol table)
    try writeArHeader(allocator, &out, "/", symtab_data_size, true);
    try putU32BE(allocator, &out, @intCast(total_symbols));
    for (members.items, 0..) |m, i| {
        for (m.symbols.items) |_| {
            try putU32BE(allocator, &out, member_offsets[i]);
        }
    }
    for (members.items) |m| {
        for (m.symbols.items) |sym| {
            try out.appendSlice(allocator, sym);
            try out.append(allocator, 0);
        }
    }
    if ((symtab_data_size & 1) != 0) try out.append(allocator, '\n');

    // 3. Longnames member "//" if needed
    if (has_longnames) {
        try writeArHeader(allocator, &out, "//", longnames.items.len, true);
        try out.appendSlice(allocator, longnames.items);
        if ((longnames.items.len & 1) != 0) try out.append(allocator, '\n');
    }

    // 4. Short import object members
    var name_buf: [32]u8 = undefined;
    for (members.items, 0..) |m, i| {
        std.debug.assert(out.items.len == member_offsets[i]);
        const hdr_name = if (m.longname_offset) |loff|
            std.fmt.bufPrint(&name_buf, "/{d}", .{loff}) catch unreachable
        else
            std.fmt.bufPrint(&name_buf, "{s}/", .{m.name}) catch unreachable;

        try writeArHeader(allocator, &out, hdr_name, m.data.len, false);
        try out.appendSlice(allocator, m.data);
        if ((m.data.len & 1) != 0) try out.append(allocator, '\n');
    }

    return try out.toOwnedSlice(allocator);
}

test "implib builds valid COFF short import objects and ar archives for x86_64, i386, aarch64" {
    const src =
        \\1 stdcall GetLastError()
        \\2 stdcall CreateFileW(wstr long long ptr long long ptr)
        \\10 stdcall -noname @ (long) ord_func
        \\@ extern GlobalVar
        \\@ cdecl -private HiddenFunc()
    ;
    var spec = try sp.parseSpec(std.testing.allocator, src);
    defer spec.deinit(std.testing.allocator);

    // Test x86_64 archive including longnames member (dll name > 12 chars triggers "//")
    const lib64 = try emitImportLibAlloc(std.testing.allocator, &spec, "vodka_kernel32.dll", .x86_64);
    defer std.testing.allocator.free(lib64);

    // Verify AR magic
    try std.testing.expectEqualStrings("!<arch>\n", lib64[0..8]);
    // Verify "/" header fmag
    try std.testing.expectEqualStrings("/", lib64[8..9]);
    try std.testing.expectEqualStrings("`\n", lib64[8 + 58 .. 8 + 60]);

    // Parse symbol table at offset 68
    const num_syms = std.mem.readInt(u32, lib64[68..72], .big);
    // 3 code exports * 2 syms + 1 data export * 1 sym = 7 symbols (HiddenFunc excluded)
    try std.testing.expectEqual(@as(u32, 7), num_syms);

    // Check first symbol's offset points to a valid AR member + COFF IMPORT_OBJECT_HEADER
    const first_off = std.mem.readInt(u32, lib64[72..76], .big);
    try std.testing.expectEqualStrings("`\n", lib64[first_off + 58 .. first_off + 60]);

    const obj0 = lib64[first_off + 60 ..];
    try std.testing.expectEqual(IMPORT_OBJECT_HDR_SIG1, std.mem.readInt(u16, obj0[0..2], .little));
    try std.testing.expectEqual(IMPORT_OBJECT_HDR_SIG2, std.mem.readInt(u16, obj0[2..4], .little));
    try std.testing.expectEqual(@as(u16, 0x8664), std.mem.readInt(u16, obj0[6..8], .little));
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, obj0[16..18], .little)); // ordinal/hint
    // Type=code(0), NameType=name(1) -> (1 << 2) | 0 = 4
    try std.testing.expectEqual(@as(u16, 4), std.mem.readInt(u16, obj0[18..20], .little));
    try std.testing.expectEqualStrings("GetLastError", obj0[20 .. 20 + 12]);
    try std.testing.expectEqual(@as(u8, 0), obj0[20 + 12]);
    try std.testing.expectEqualStrings("vodka_kernel32.dll", obj0[33 .. 33 + 18]);

    // Verify i386 machine & stdcall decoration
    const lib32 = try emitImportLibAlloc(std.testing.allocator, &spec, "k32.dll", .i386);
    defer std.testing.allocator.free(lib32);
    const off32_second = std.mem.readInt(u32, lib32[72 + 8 .. 72 + 12], .big);
    const obj32 = lib32[off32_second + 60 ..];
    try std.testing.expectEqual(@as(u16, 0x014C), std.mem.readInt(u16, obj32[6..8], .little));
    // CreateFileW has 7 4-byte args -> _CreateFileW@28 with IMPORT_OBJECT_NAME_UNDECORATE (3 << 2 = 12)
    try std.testing.expectEqual(@as(u16, 12), std.mem.readInt(u16, obj32[18..20], .little));
    try std.testing.expectEqualStrings("_CreateFileW@28", obj32[20 .. 20 + 15]);

    // Verify aarch64 machine header
    const lib_arm = try emitImportLibAlloc(std.testing.allocator, &spec, "k32.dll", .aarch64);
    defer std.testing.allocator.free(lib_arm);
    const off_arm = std.mem.readInt(u32, lib_arm[72..76], .big);
    try std.testing.expectEqual(@as(u16, 0xAA64), std.mem.readInt(u16, lib_arm[off_arm + 60 + 6 ..][0..2], .little));
}
