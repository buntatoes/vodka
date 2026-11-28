// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka IDL Compiler (vodka-idl) — Microsoft TypeLib (MSFT .tlb) binary serializer & parser.
// Encoded as faithfully as a Road Poneglyph — every segment offset accounted for.

const std = @import("std");
const ast = @import("ast.zig");

/// Magic bytes for binary Microsoft TypeLib v2 format ("MSFT" little-endian).
pub const MSFT_MAGIC: u32 = 0x5446534D;
pub const MSFT_FORMAT_MAJOR: u16 = 0x0002;
pub const MSFT_FORMAT_MINOR: u16 = 0x0001;
pub const NUM_SEGMENTS: usize = 15;
pub const TYPEINFO_RECORD_SIZE: usize = 100;
pub const GUID_ENTRY_SIZE: usize = 24;
pub const IMPORTINFO_RECORD_SIZE: usize = 20;

pub const SegmentIndex = struct {
    pub const TYPEINFO: usize = 0;
    pub const IMPORTINFO: usize = 1;
    pub const IMPORTFILES: usize = 2;
    pub const REFERENCES: usize = 3;
    pub const LIBTAB: usize = 4;
    pub const GUIDTAB: usize = 5;
    pub const UNKNOWN06: usize = 6;
    pub const NAMETAB: usize = 7;
    pub const NAMES: usize = 8;
    pub const STRINGS: usize = 9;
    pub const TYPEDESC: usize = 10;
    pub const ARRAYDESC: usize = 11;
    pub const CUSTOMDATA: usize = 12;
    pub const CUSTOMDATAGUID: usize = 13;
    pub const UNKNOWN0E: usize = 14;
};

pub const TypeKind = enum(u8) {
    tkind_enum = 0,
    tkind_record = 1,
    tkind_module = 2,
    tkind_interface = 3,
    tkind_dispatch = 4,
    tkind_coclass = 5,
    tkind_alias = 6,
    tkind_union = 7,
};

pub const SegmentDesc = struct {
    offset: i32 = -1,
    length: i32 = 0,
    res08: i32 = -1,
    res0c: i32 = 0x0F,
};

fn appendInt(comptime T: type, allocator: std.mem.Allocator, list: *std.ArrayList(u8), val: T) !void {
    var buf: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &buf, val, .little);
    try list.appendSlice(allocator, &buf);
}

fn padTo4(allocator: std.mem.Allocator, list: *std.ArrayList(u8), fill: u8) !void {
    while ((list.items.len & 3) != 0) {
        try list.append(allocator, fill);
    }
}

/// Hash function matching MSFT name/GUID lookup buckets.
fn lhashName(name: []const u8) u32 {
    var h: u32 = 0;
    for (name) |c| {
        const lower: u32 = if (c >= 'A' and c <= 'Z') c + 32 else c;
        h = (h *% 33) ^ lower;
    }
    return h;
}

fn guidBucket(g: ast.Guid) usize {
    const x = g.data1 ^ (@as(u32, g.data2) << 16) ^ g.data3;
    return @as(usize, x & 0x1F);
}

const TlbBuilder = struct {
    allocator: std.mem.Allocator,
    typeinfo_seg: std.ArrayList(u8) = .empty,
    importinfo_seg: std.ArrayList(u8) = .empty,
    importfiles_seg: std.ArrayList(u8) = .empty,
    guid_seg: std.ArrayList(u8) = .empty,
    name_seg: std.ArrayList(u8) = .empty,
    string_seg: std.ArrayList(u8) = .empty,
    custom_seg: std.ArrayList(u8) = .empty,
    custom_guid_seg: std.ArrayList(u8) = .empty,
    typeinfo_offsets: std.ArrayList(u32) = .empty,
    guid_buckets: [32]i32 = @splat(-1),
    name_buckets: [128]i32 = @splat(-1),
    name_count: u32 = 0,
    name_chars: u32 = 0,
    impinfo_count: u32 = 0,

    fn deinit(self: *TlbBuilder) void {
        self.typeinfo_seg.deinit(self.allocator);
        self.importinfo_seg.deinit(self.allocator);
        self.importfiles_seg.deinit(self.allocator);
        self.guid_seg.deinit(self.allocator);
        self.name_seg.deinit(self.allocator);
        self.string_seg.deinit(self.allocator);
        self.custom_seg.deinit(self.allocator);
        self.custom_guid_seg.deinit(self.allocator);
        self.typeinfo_offsets.deinit(self.allocator);
    }

    fn addGuid(self: *TlbBuilder, guid: ast.Guid, hreftype: i32) !u32 {
        const off: u32 = @intCast(self.guid_seg.items.len);
        const bucket = guidBucket(guid);
        const prev = self.guid_buckets[bucket];
        self.guid_buckets[bucket] = @intCast(off);

        const raw = guid.toBytes();
        try self.guid_seg.appendSlice(self.allocator, &raw);
        try appendInt(i32, self.allocator, &self.guid_seg, hreftype);
        try appendInt(i32, self.allocator, &self.guid_seg, prev);
        return off;
    }

    fn addName(self: *TlbBuilder, name: []const u8, hreftype: i32) !u32 {
        const off: u32 = @intCast(self.name_seg.items.len);
        const h = lhashName(name);
        const bucket: usize = @intCast(h & 0x7F);
        const prev = self.name_buckets[bucket];
        self.name_buckets[bucket] = @intCast(off);

        const len_clamped: u32 = @intCast(@min(name.len, 255));
        try appendInt(i32, self.allocator, &self.name_seg, hreftype);
        try appendInt(i32, self.allocator, &self.name_seg, prev);
        try appendInt(u32, self.allocator, &self.name_seg, len_clamped | ((h & 0xFFFF) << 16));
        try self.name_seg.appendSlice(self.allocator, name[0..len_clamped]);
        try padTo4(self.allocator, &self.name_seg, 'W');

        self.name_count += 1;
        self.name_chars += len_clamped;
        return off;
    }

    fn addString(self: *TlbBuilder, text: []const u8) !u32 {
        const off: u32 = @intCast(self.string_seg.items.len);
        const len16: u16 = @intCast(@min(text.len, 0xFFFF));
        try appendInt(u16, self.allocator, &self.string_seg, len16);
        try self.string_seg.appendSlice(self.allocator, text[0..len16]);
        try padTo4(self.allocator, &self.string_seg, 'W');
        return off;
    }

    fn addCustomData(self: *TlbBuilder, guid_str: []const u8, value: []const u8) !u32 {
        const val_off: u32 = @intCast(self.custom_seg.items.len);
        // VT_BSTR (0x0008) + u32 byte length + ASCII bytes + pad
        try appendInt(u16, self.allocator, &self.custom_seg, 8);
        try appendInt(u32, self.allocator, &self.custom_seg, @intCast(value.len));
        try self.custom_seg.appendSlice(self.allocator, value);
        try padTo4(self.allocator, &self.custom_seg, 0);

        const guid = ast.Guid.parse(guid_str) catch ast.Guid{};
        const goff = try self.addGuid(guid, -1);

        const entry_off: u32 = @intCast(self.custom_guid_seg.items.len);
        try appendInt(u32, self.allocator, &self.custom_guid_seg, goff);
        try appendInt(u32, self.allocator, &self.custom_guid_seg, val_off);
        try appendInt(i32, self.allocator, &self.custom_guid_seg, -1);
        return entry_off;
    }

    fn addImportLib(self: *TlbBuilder, filename: []const u8) !void {
        const file_off: u32 = @intCast(self.importfiles_seg.items.len);
        // ImportFile entry: guid_off (-1), lcid (0), major(0), minor(0), u16 encoded len + bytes
        try appendInt(i32, self.allocator, &self.importfiles_seg, -1);
        try appendInt(u32, self.allocator, &self.importfiles_seg, 0);
        try appendInt(u16, self.allocator, &self.importfiles_seg, 0);
        try appendInt(u16, self.allocator, &self.importfiles_seg, 0);
        const len_u16: u16 = @intCast(@min(filename.len, 0x3FFF));
        try appendInt(u16, self.allocator, &self.importfiles_seg, len_u16 << 2);
        try self.importfiles_seg.appendSlice(self.allocator, filename[0..len_u16]);
        try padTo4(self.allocator, &self.importfiles_seg, 'W');

        // ImportInfo entry (20 bytes)
        try appendInt(u16, self.allocator, &self.importinfo_seg, 0); // count
        try appendInt(u8, self.allocator, &self.importinfo_seg, 0); // flags
        try appendInt(u8, self.allocator, &self.importinfo_seg, @intFromEnum(TypeKind.tkind_interface));
        try appendInt(u32, self.allocator, &self.importinfo_seg, file_off);
        try appendInt(i32, self.allocator, &self.importinfo_seg, -1); // guid/id
        try appendInt(u32, self.allocator, &self.importinfo_seg, 0);
        try appendInt(u32, self.allocator, &self.importinfo_seg, 0);
        self.impinfo_count += 1;
    }

    fn addTypeInfo(
        self: *TlbBuilder,
        kind: TypeKind,
        name: []const u8,
        attrs: []const ast.Attr,
        func_count: u16,
        var_count: u16,
    ) !void {
        const ti_index: u32 = @intCast(self.typeinfo_offsets.items.len);
        const ti_offset: u32 = @intCast(self.typeinfo_seg.items.len);
        try self.typeinfo_offsets.append(self.allocator, ti_offset);

        const name_off = try self.addName(name, @intCast(ti_offset));
        const guid_off: u32 = if (ast.findUuid(attrs)) |g|
            try self.addGuid(g, @intCast(ti_offset))
        else
            0xFFFFFFFF;
        const doc_off: u32 = if (ast.findHelpstring(attrs)) |hs|
            try self.addString(hs)
        else
            0xFFFFFFFF;

        var custom_off: u32 = 0xFFFFFFFF;
        for (attrs) |a| {
            if (a == .custom) {
                custom_off = try self.addCustomData(a.custom.guid, a.custom.value);
                break;
            }
        }

        const ver = ast.findVersion(attrs) orelse ast.Version{};
        const ver_u32: u32 = (@as(u32, ver.minor) << 16) | ver.major;

        var type_flags: u32 = 0;
        if (ast.hasAttrTag(attrs, .dual)) type_flags |= 0x0040;
        if (ast.hasAttrTag(attrs, .oleautomation)) type_flags |= 0x1000;
        if (ast.hasAttrTag(attrs, .hidden)) type_flags |= 0x0010;
        if (ast.hasAttrTag(attrs, .restricted)) type_flags |= 0x0200;
        if (ast.hasAttrTag(attrs, .nonextensible)) type_flags |= 0x0080;
        if (ast.hasAttrTag(attrs, .control)) type_flags |= 0x0020;

        // Standard 100-byte MSFT TypeInfo record (25 x u32)
        const typekind_word: u32 = @as(u32, @intFromEnum(kind)) | ((ti_index & 0xFFFF) << 16);
        const c_element: u32 = @as(u32, func_count) | (@as(u32, var_count) << 16);

        try appendInt(u32, self.allocator, &self.typeinfo_seg, typekind_word); // 0x00 typekind + index
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x04 memoffset
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x08 res2
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x0C res3
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 3); // 0x10 res4
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x14 res5
        try appendInt(u32, self.allocator, &self.typeinfo_seg, c_element); // 0x18 cElement (cFuncs | cVars<<16)
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x1C res7
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x20 res8
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x24 res9
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x28 resA
        try appendInt(u32, self.allocator, &self.typeinfo_seg, guid_off); // 0x2C posguid
        try appendInt(u32, self.allocator, &self.typeinfo_seg, type_flags); // 0x30 flags
        try appendInt(u32, self.allocator, &self.typeinfo_seg, name_off); // 0x34 NameOffset
        try appendInt(u32, self.allocator, &self.typeinfo_seg, ver_u32); // 0x38 version
        try appendInt(u32, self.allocator, &self.typeinfo_seg, doc_off); // 0x3C docstringoffs
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x40 helpstringcontext
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x44 helpcontext
        try appendInt(u32, self.allocator, &self.typeinfo_seg, custom_off); // 0x48 oCustData
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 4); // 0x4C cbAlignment
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 4); // 0x50 size
        try appendInt(u32, self.allocator, &self.typeinfo_seg, (@as(u32, func_count) + 3) * 4); // 0x54 vtblsize
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0xFFFFFFFF); // 0x58 datatype1
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x5C datatype2
        try appendInt(u32, self.allocator, &self.typeinfo_seg, 0); // 0x60 res18
    }

    fn addDecls(self: *TlbBuilder, decls: []const ast.Decl) !void {
        for (decls) |d| {
            switch (d) {
                .interface_def => |iface| {
                    if (iface.is_forward) continue;
                    const kind: TypeKind = if (iface.is_dispinterface) .tkind_dispatch else .tkind_interface;
                    try self.addTypeInfo(
                        kind,
                        iface.name,
                        iface.attrs,
                        @intCast(@min(iface.methods.len, 0xFFFF)),
                        @intCast(@min(iface.properties.len, 0xFFFF)),
                    );
                },
                .coclass_def => |cc| {
                    try self.addTypeInfo(.tkind_coclass, cc.name, cc.attrs, 0, @intCast(@min(cc.interfaces.len, 0xFFFF)));
                },
                .enum_def => |en| {
                    const name = en.typedef_name orelse en.tag orelse continue;
                    try self.addTypeInfo(.tkind_enum, name, en.attrs, 0, @intCast(@min(en.items.len, 0xFFFF)));
                },
                .struct_def => |st| {
                    const name = st.typedef_name orelse st.tag orelse continue;
                    try self.addTypeInfo(.tkind_record, name, st.attrs, 0, @intCast(@min(st.fields.len, 0xFFFF)));
                },
                .union_def => |un| {
                    const name = un.typedef_name orelse un.tag orelse continue;
                    try self.addTypeInfo(.tkind_union, name, un.attrs, 0, @intCast(@min(un.fields.len + un.cases.len, 0xFFFF)));
                },
                .typedef_def => |td| {
                    try self.addTypeInfo(.tkind_alias, td.alias, td.attrs, 0, 0);
                },
                .module_def => |mod| {
                    try self.addTypeInfo(
                        .tkind_module,
                        mod.name,
                        mod.attrs,
                        @intCast(@min(mod.methods.len, 0xFFFF)),
                        @intCast(@min(mod.consts.len, 0xFFFF)),
                    );
                },
                else => {},
            }
        }
    }
};

/// Serialize an `IdlUnit` into a binary Microsoft TypeLib (`MSFT` `.tlb`).
pub fn serializeTypeLib(allocator: std.mem.Allocator, unit: *const ast.IdlUnit) ![]u8 {
    var b = TlbBuilder{ .allocator = allocator };
    defer b.deinit();

    // Find primary library declaration if present; otherwise synthesize from top-level decls.
    var primary_lib: ?*const ast.LibraryDef = null;
    for (unit.decls.items) |*d| {
        if (d.* == .library_def) {
            primary_lib = &d.library_def;
            break;
        }
    }

    const lib_name: []const u8 = if (primary_lib) |lib| lib.name else "VodkaTypeLib";
    const lib_attrs: []const ast.Attr = if (primary_lib) |lib| lib.attrs else &.{};

    const lib_name_off = try b.addName(lib_name, -1);
    const lib_guid_off: u32 = if (ast.findUuid(lib_attrs)) |g|
        try b.addGuid(g, -2)
    else
        0xFFFFFFFF;
    const lib_help_off: u32 = if (ast.findHelpstring(lib_attrs)) |hs|
        try b.addString(hs)
    else
        0xFFFFFFFF;
    const lib_lcid: u32 = ast.findLcid(lib_attrs) orelse 0x0409;
    const lib_ver = ast.findVersion(lib_attrs) orelse ast.Version{ .major = 1, .minor = 0 };
    const lib_ver_u32: u32 = (@as(u32, lib_ver.minor) << 16) | lib_ver.major;

    var lib_custom_off: u32 = 0xFFFFFFFF;
    for (lib_attrs) |a| {
        if (a == .custom) {
            lib_custom_off = try b.addCustomData(a.custom.guid, a.custom.value);
            break;
        }
    }

    // Add top-level non-library type definitions first, then library contents
    try b.addDecls(unit.decls.items);
    if (primary_lib) |lib| {
        for (lib.importlibs) |imp| {
            try b.addImportLib(imp);
        }
        try b.addDecls(lib.decls);
    }

    // Build hash table segments (LibTab = 32 x i32 = 128 bytes, NameTab = 128 x i32 = 512 bytes)
    var libtab_bytes: [128]u8 = undefined;
    for (b.guid_buckets, 0..) |v, idx| {
        std.mem.writeInt(i32, libtab_bytes[idx * 4 ..][0..4], v, .little);
    }
    var nametab_bytes: [512]u8 = undefined;
    for (b.name_buckets, 0..) |v, idx| {
        std.mem.writeInt(i32, nametab_bytes[idx * 4 ..][0..4], v, .little);
    }

    const seg_slices = [NUM_SEGMENTS][]const u8{
        b.typeinfo_seg.items, // 0: TypeInfo
        b.importinfo_seg.items, // 1: ImportInfo
        b.importfiles_seg.items, // 2: ImportFiles
        &.{}, // 3: References
        &libtab_bytes, // 4: LibTab
        b.guid_seg.items, // 5: GuidTab
        &.{}, // 6: Unknown06
        &nametab_bytes, // 7: NameTab
        b.name_seg.items, // 8: Names
        b.string_seg.items, // 9: Strings
        &.{}, // 10: TypeDesc
        &.{}, // 11: ArrayDesc
        b.custom_seg.items, // 12: CustomData
        b.custom_guid_seg.items, // 13: CustomDataGuid
        &.{}, // 14: Unknown0E
    };

    // Fixed header (84 bytes = 21 x u32) + TypeInfo offset table (N * 4) + Segment Directory (15 * 16 = 240 bytes)
    const header_size: usize = 84;
    const ti_table_size: usize = b.typeinfo_offsets.items.len * 4;
    const seg_dir_size: usize = NUM_SEGMENTS * 16;
    var cursor: usize = header_size + ti_table_size + seg_dir_size;

    var seg_descs: [NUM_SEGMENTS]SegmentDesc = undefined;
    for (seg_slices, 0..) |sl, idx| {
        if (sl.len > 0) {
            seg_descs[idx] = .{
                .offset = @intCast(cursor),
                .length = @intCast(sl.len),
                .res08 = -1,
                .res0c = 0x0F,
            };
            cursor += sl.len;
        } else {
            seg_descs[idx] = .{
                .offset = -1,
                .length = 0,
                .res08 = -1,
                .res0c = 0x0F,
            };
        }
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.ensureTotalCapacity(allocator, cursor);

    // 1. MSFT Header (84 bytes)
    try appendInt(u32, allocator, &out, MSFT_MAGIC); // 0x00 magic ("MSFT")
    try appendInt(u16, allocator, &out, MSFT_FORMAT_MAJOR); // 0x04 format major
    try appendInt(u16, allocator, &out, MSFT_FORMAT_MINOR); // 0x06 format minor
    try appendInt(u32, allocator, &out, lib_guid_off); // 0x08 guid offset
    try appendInt(u32, allocator, &out, lib_lcid); // 0x0C lcid
    try appendInt(u32, allocator, &out, 0); // 0x10 lcid2
    try appendInt(u32, allocator, &out, 0x00000101); // 0x14 varflags (SYS_WIN32 | has_custom/etc)
    try appendInt(u32, allocator, &out, lib_ver_u32); // 0x18 library version
    try appendInt(u32, allocator, &out, 0); // 0x1C flags
    try appendInt(u32, allocator, &out, @intCast(b.typeinfo_offsets.items.len)); // 0x20 nrtypeinfos
    try appendInt(u32, allocator, &out, lib_help_off); // 0x24 helpstring offset
    try appendInt(u32, allocator, &out, 0); // 0x28 helpstringcontext
    try appendInt(u32, allocator, &out, 0); // 0x2C helpcontext
    try appendInt(u32, allocator, &out, b.name_count); // 0x30 nametablecount
    try appendInt(u32, allocator, &out, b.name_chars); // 0x34 nametablechars
    try appendInt(u32, allocator, &out, lib_name_off); // 0x38 library name offset
    try appendInt(u32, allocator, &out, 0xFFFFFFFF); // 0x3C helpfile offset
    try appendInt(u32, allocator, &out, lib_custom_off); // 0x40 customdataoffset
    try appendInt(u32, allocator, &out, 0x20); // 0x44 res44
    try appendInt(u32, allocator, &out, 0x80); // 0x48 res48
    try appendInt(u32, allocator, &out, 0xFFFFFFFF); // 0x4C dispatchpos
    try appendInt(u32, allocator, &out, b.impinfo_count); // 0x50 nimpinfos

    // 2. TypeInfo offset table
    for (b.typeinfo_offsets.items) |off| {
        try appendInt(u32, allocator, &out, off);
    }

    // 3. Segment Directory (15 x 16 bytes)
    for (seg_descs) |sd| {
        try appendInt(i32, allocator, &out, sd.offset);
        try appendInt(i32, allocator, &out, sd.length);
        try appendInt(i32, allocator, &out, sd.res08);
        try appendInt(i32, allocator, &out, sd.res0c);
    }

    // 4. Segment Payloads
    for (seg_slices) |sl| {
        if (sl.len > 0) {
            try out.appendSlice(allocator, sl);
        }
    }

    return try out.toOwnedSlice(allocator);
}

pub const ParsedTypeInfo = struct {
    kind: TypeKind,
    name: []u8,
    guid: ?ast.Guid = null,
    version_major: u16 = 0,
    version_minor: u16 = 0,
    helpstring: ?[]u8 = null,
    func_count: u16 = 0,
    var_count: u16 = 0,

    pub fn deinit(self: *ParsedTypeInfo, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        if (self.helpstring) |hs| allocator.free(hs);
    }
};

pub const ParsedTypeLib = struct {
    format_major: u16,
    format_minor: u16,
    lcid: u32,
    version_major: u16,
    version_minor: u16,
    name: []u8,
    guid: ?ast.Guid = null,
    helpstring: ?[]u8 = null,
    typeinfos: []ParsedTypeInfo,
    import_count: u32,

    pub fn deinit(self: *ParsedTypeLib, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        if (self.helpstring) |hs| allocator.free(hs);
        for (self.typeinfos) |*ti| ti.deinit(allocator);
        if (self.typeinfos.len > 0) allocator.free(self.typeinfos);
    }
};

fn readSegmentSlice(data: []const u8, desc: SegmentDesc) ![]const u8 {
    if (desc.offset < 0 or desc.length <= 0) return &.{};
    const start: usize = @intCast(desc.offset);
    const len: usize = @intCast(desc.length);
    if (start + len > data.len) return error.InvalidTypeLib;
    return data[start .. start + len];
}

fn readNameAt(allocator: std.mem.Allocator, names_seg: []const u8, offset: u32) ![]u8 {
    if (offset == 0xFFFFFFFF) return error.InvalidTypeLib;
    const off: usize = offset;
    if (off + 12 > names_seg.len) return error.InvalidTypeLib;
    const len_flags = std.mem.readInt(u32, names_seg[off + 8 ..][0..4], .little);
    const str_len: usize = len_flags & 0xFF;
    if (off + 12 + str_len > names_seg.len) return error.InvalidTypeLib;
    return try allocator.dupe(u8, names_seg[off + 12 .. off + 12 + str_len]);
}

fn readStringAt(allocator: std.mem.Allocator, strings_seg: []const u8, offset: u32) !?[]u8 {
    if (offset == 0xFFFFFFFF) return null;
    const off: usize = offset;
    if (off + 2 > strings_seg.len) return error.InvalidTypeLib;
    const str_len: usize = std.mem.readInt(u16, strings_seg[off..][0..2], .little);
    if (off + 2 + str_len > strings_seg.len) return error.InvalidTypeLib;
    return try allocator.dupe(u8, strings_seg[off + 2 .. off + 2 + str_len]);
}

fn readGuidAt(guid_seg: []const u8, offset: u32) !?ast.Guid {
    if (offset == 0xFFFFFFFF) return null;
    const off: usize = offset;
    if (off + 16 > guid_seg.len) return error.InvalidTypeLib;
    var raw: [16]u8 = undefined;
    @memcpy(&raw, guid_seg[off .. off + 16]);
    return ast.Guid.fromBytes(raw);
}

/// Parse and validate a binary MSFT `.tlb` buffer.
pub fn parseTypeLib(allocator: std.mem.Allocator, data: []const u8) !ParsedTypeLib {
    if (data.len < 84 + NUM_SEGMENTS * 16) return error.InvalidTypeLib;

    const magic = std.mem.readInt(u32, data[0..4], .little);
    if (magic != MSFT_MAGIC) return error.InvalidMagic;

    const fmt_maj = std.mem.readInt(u16, data[4..6], .little);
    const fmt_min = std.mem.readInt(u16, data[6..8], .little);
    const lib_guid_off = std.mem.readInt(u32, data[8..12], .little);
    const lcid = std.mem.readInt(u32, data[12..16], .little);
    const lib_ver = std.mem.readInt(u32, data[24..28], .little);
    const nrtypeinfos = std.mem.readInt(u32, data[32..36], .little);
    const help_off = std.mem.readInt(u32, data[36..40], .little);
    const lib_name_off = std.mem.readInt(u32, data[56..60], .little);
    const nimpinfos = std.mem.readInt(u32, data[80..84], .little);

    const ti_table_off: usize = 84;
    const seg_dir_off: usize = ti_table_off + @as(usize, nrtypeinfos) * 4;
    if (seg_dir_off + NUM_SEGMENTS * 16 > data.len) return error.InvalidTypeLib;

    var segs: [NUM_SEGMENTS]SegmentDesc = undefined;
    for (0..NUM_SEGMENTS) |idx| {
        const p = seg_dir_off + idx * 16;
        segs[idx] = .{
            .offset = std.mem.readInt(i32, data[p..][0..4], .little),
            .length = std.mem.readInt(i32, data[p + 4 ..][0..4], .little),
            .res08 = std.mem.readInt(i32, data[p + 8 ..][0..4], .little),
            .res0c = std.mem.readInt(i32, data[p + 12 ..][0..4], .little),
        };
    }

    const ti_seg = try readSegmentSlice(data, segs[SegmentIndex.TYPEINFO]);
    const guid_seg = try readSegmentSlice(data, segs[SegmentIndex.GUIDTAB]);
    const names_seg = try readSegmentSlice(data, segs[SegmentIndex.NAMES]);
    const strings_seg = try readSegmentSlice(data, segs[SegmentIndex.STRINGS]);

    const lib_name = try readNameAt(allocator, names_seg, lib_name_off);
    errdefer allocator.free(lib_name);
    const lib_guid = try readGuidAt(guid_seg, lib_guid_off);
    const lib_help = try readStringAt(allocator, strings_seg, help_off);
    errdefer if (lib_help) |lh| allocator.free(lh);

    var tis: std.ArrayList(ParsedTypeInfo) = .empty;
    errdefer {
        for (tis.items) |*t| t.deinit(allocator);
        tis.deinit(allocator);
    }

    for (0..nrtypeinfos) |idx| {
        const ti_off: usize = std.mem.readInt(u32, data[ti_table_off + idx * 4 ..][0..4], .little);
        if (ti_off + TYPEINFO_RECORD_SIZE > ti_seg.len) return error.InvalidTypeLib;
        const rec = ti_seg[ti_off .. ti_off + TYPEINFO_RECORD_SIZE];

        const tk_raw: u8 = @intCast(std.mem.readInt(u32, rec[0..4], .little) & 0x0F);
        if (tk_raw > 7) return error.InvalidTypeLib;
        const kind: TypeKind = @enumFromInt(tk_raw);
        const c_elem = std.mem.readInt(u32, rec[24..28], .little);
        const pos_guid = std.mem.readInt(u32, rec[44..48], .little);
        const name_off = std.mem.readInt(u32, rec[52..56], .little);
        const ver_u32 = std.mem.readInt(u32, rec[56..60], .little);
        const doc_off = std.mem.readInt(u32, rec[60..64], .little);

        const ti_name = try readNameAt(allocator, names_seg, name_off);
        errdefer allocator.free(ti_name);
        const ti_guid = try readGuidAt(guid_seg, pos_guid);
        const ti_help = try readStringAt(allocator, strings_seg, doc_off);
        errdefer if (ti_help) |th| allocator.free(th);

        try tis.append(allocator, .{
            .kind = kind,
            .name = ti_name,
            .guid = ti_guid,
            .version_major = @intCast(ver_u32 & 0xFFFF),
            .version_minor = @intCast((ver_u32 >> 16) & 0xFFFF),
            .helpstring = ti_help,
            .func_count = @intCast(c_elem & 0xFFFF),
            .var_count = @intCast((c_elem >> 16) & 0xFFFF),
        });
    }

    return .{
        .format_major = fmt_maj,
        .format_minor = fmt_min,
        .lcid = lcid,
        .version_major = @intCast(lib_ver & 0xFFFF),
        .version_minor = @intCast((lib_ver >> 16) & 0xFFFF),
        .name = lib_name,
        .guid = lib_guid,
        .helpstring = lib_help,
        .typeinfos = if (tis.items.len > 0) try tis.toOwnedSlice(allocator) else blk: {
            tis.deinit(allocator);
            break :blk &.{};
        },
        .import_count = nimpinfos,
    };
}

test "typelib: MSFT binary serialization and round-trip decoding" {
    const allocator = std.testing.allocator;
    const parser = @import("parser.zig");

    const src =
        \\[
        \\    uuid(12345678-1111-2222-3333-444455556666),
        \\    version(2.3),
        \\    lcid(0x0409),
        \\    helpstring("Vodka Sample Library"),
        \\    custom(abcdef01-2345-6789-abcd-ef0123456789, "meta-v1")
        \\]
        \\library SampleLib {
        \\    importlib("stdole2.tlb");
        \\    [object, dual, uuid(aaaa1111-bbbb-cccc-dddd-eeeeffff0001), helpstring("Main interface")]
        \\    interface ISample : IDispatch {
        \\        [id(1)] HRESULT Run([in] long x);
        \\        [id(2)] HRESULT Stop(void);
        \\    };
        \\    [uuid(aaaa1111-bbbb-cccc-dddd-eeeeffff0002)]
        \\    coclass SampleClass {
        \\        [default] interface ISample;
        \\    };
        \\};
    ;

    var unit = try parser.parseSource(allocator, src, .{});
    defer unit.deinit(allocator);

    const tlb_bytes = try serializeTypeLib(allocator, &unit);
    defer allocator.free(tlb_bytes);

    // Check raw MSFT magic header
    try std.testing.expectEqual(MSFT_MAGIC, std.mem.readInt(u32, tlb_bytes[0..4], .little));

    // Round-trip decode and verify all metadata and TypeInfos
    var decoded = try parseTypeLib(allocator, tlb_bytes);
    defer decoded.deinit(allocator);

    try std.testing.expectEqual(MSFT_FORMAT_MAJOR, decoded.format_major);
    try std.testing.expectEqual(MSFT_FORMAT_MINOR, decoded.format_minor);
    try std.testing.expectEqual(@as(u32, 0x0409), decoded.lcid);
    try std.testing.expectEqual(@as(u16, 2), decoded.version_major);
    try std.testing.expectEqual(@as(u16, 3), decoded.version_minor);
    try std.testing.expectEqualStrings("SampleLib", decoded.name);
    try std.testing.expectEqualStrings("Vodka Sample Library", decoded.helpstring.?);
    try std.testing.expectEqual(@as(u32, 1), decoded.import_count);

    const expected_lib_guid = try ast.Guid.parse("12345678-1111-2222-3333-444455556666");
    try std.testing.expect(decoded.guid.?.eql(expected_lib_guid));

    try std.testing.expectEqual(@as(usize, 2), decoded.typeinfos.len);
    try std.testing.expectEqual(TypeKind.tkind_interface, decoded.typeinfos[0].kind);
    try std.testing.expectEqualStrings("ISample", decoded.typeinfos[0].name);
    try std.testing.expectEqual(@as(u16, 2), decoded.typeinfos[0].func_count);
    try std.testing.expectEqualStrings("Main interface", decoded.typeinfos[0].helpstring.?);

    try std.testing.expectEqual(TypeKind.tkind_coclass, decoded.typeinfos[1].kind);
    try std.testing.expectEqualStrings("SampleClass", decoded.typeinfos[1].name);
}
