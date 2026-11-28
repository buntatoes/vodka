// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka IDL Compiler (vodka-idl) — Abstract Syntax Tree definitions.

const std = @import("std");

/// Standard 128-bit COM/DCE GUID / UUID.
pub const Guid = struct {
    data1: u32 = 0,
    data2: u16 = 0,
    data3: u16 = 0,
    data4: [8]u8 = @splat(0),

    /// Parse `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx` (optional enclosing `{...}` or `"..."`).
    pub fn parse(raw: []const u8) !Guid {
        var s = std.mem.trim(u8, raw, " \t\r\n");
        if (s.len >= 2 and s[0] == '"' and s[s.len - 1] == '"') {
            s = s[1 .. s.len - 1];
        }
        if (s.len >= 2 and s[0] == '{' and s[s.len - 1] == '}') {
            s = s[1 .. s.len - 1];
        }
        if (s.len != 36) return error.InvalidGuid;
        if (s[8] != '-' or s[13] != '-' or s[18] != '-' or s[23] != '-') {
            return error.InvalidGuid;
        }

        var g = Guid{};
        g.data1 = std.fmt.parseInt(u32, s[0..8], 16) catch return error.InvalidGuid;
        g.data2 = std.fmt.parseInt(u16, s[9..13], 16) catch return error.InvalidGuid;
        g.data3 = std.fmt.parseInt(u16, s[14..18], 16) catch return error.InvalidGuid;
        g.data4[0] = std.fmt.parseInt(u8, s[19..21], 16) catch return error.InvalidGuid;
        g.data4[1] = std.fmt.parseInt(u8, s[21..23], 16) catch return error.InvalidGuid;
        var idx: usize = 0;
        while (idx < 6) : (idx += 1) {
            const off = 24 + idx * 2;
            g.data4[2 + idx] = std.fmt.parseInt(u8, s[off .. off + 2], 16) catch return error.InvalidGuid;
        }
        return g;
    }

    pub fn eql(self: Guid, other: Guid) bool {
        return self.data1 == other.data1 and
            self.data2 == other.data2 and
            self.data3 == other.data3 and
            std.mem.eql(u8, &self.data4, &other.data4);
    }

    /// Format canonical lowercase `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx` into a 36-byte buffer.
    pub fn formatCanonical(self: Guid, buf: *[36]u8) []const u8 {
        return std.fmt.bufPrint(buf, "{x:0>8}-{x:0>4}-{x:0>4}-{x:0>2}{x:0>2}-{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}", .{
            self.data1,
            self.data2,
            self.data3,
            self.data4[0],
            self.data4[1],
            self.data4[2],
            self.data4[3],
            self.data4[4],
            self.data4[5],
            self.data4[6],
            self.data4[7],
        }) catch unreachable;
    }

    /// Format as C initializer arguments: `0x..., 0x..., 0x..., 0x.., ...`.
    pub fn formatCArgs(self: Guid, allocator: std.mem.Allocator) ![]u8 {
        return std.fmt.allocPrint(
            allocator,
            "0x{x:0>8}, 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>2}, 0x{x:0>2}, 0x{x:0>2}, 0x{x:0>2}, 0x{x:0>2}, 0x{x:0>2}, 0x{x:0>2}, 0x{x:0>2}",
            .{
                self.data1,
                self.data2,
                self.data3,
                self.data4[0],
                self.data4[1],
                self.data4[2],
                self.data4[3],
                self.data4[4],
                self.data4[5],
                self.data4[6],
                self.data4[7],
            },
        );
    }

    /// Serialize to standard 16-byte Windows binary GUID layout (little-endian d1/d2/d3, raw d4).
    pub fn toBytes(self: Guid) [16]u8 {
        var out: [16]u8 = undefined;
        std.mem.writeInt(u32, out[0..4], self.data1, .little);
        std.mem.writeInt(u16, out[4..6], self.data2, .little);
        std.mem.writeInt(u16, out[6..8], self.data3, .little);
        @memcpy(out[8..16], &self.data4);
        return out;
    }

    /// Deserialize from 16-byte Windows binary GUID layout.
    pub fn fromBytes(raw: [16]u8) Guid {
        var g = Guid{
            .data1 = std.mem.readInt(u32, raw[0..4], .little),
            .data2 = std.mem.readInt(u16, raw[4..6], .little),
            .data3 = std.mem.readInt(u16, raw[6..8], .little),
        };
        @memcpy(&g.data4, raw[8..16]);
        return g;
    }
};

pub const Version = struct {
    major: u16 = 0,
    minor: u16 = 0,
};

pub const CustomAttr = struct {
    guid: []const u8,
    value: []const u8,
};

pub const RawAttr = struct {
    name: []const u8,
    arg: ?[]const u8 = null,
};

pub const Attr = union(enum) {
    uuid: Guid,
    version: Version,
    object,
    local,
    dual,
    oleautomation,
    hidden,
    restricted,
    nonextensible,
    control,
    appobject,
    licensed,
    aggregatable,
    noncreatable,
    public_attr,
    pointer_default: []const u8,
    in_attr,
    out_attr,
    retval,
    optional_attr,
    default_attr,
    source_attr,
    unique,
    ref,
    ptr,
    string_attr,
    v1_enum,
    propget,
    propput,
    propputref,
    vararg,
    id: i64,
    lcid: u32,
    helpcontext: i64,
    helpstring: []const u8,
    size_is: []const u8,
    length_is: []const u8,
    max_is: []const u8,
    iid_is: []const u8,
    switch_type: []const u8,
    switch_is: []const u8,
    defaultvalue: []const u8,
    call_as: []const u8,
    dllname: []const u8,
    entry: []const u8,
    custom: CustomAttr,
    raw: RawAttr,

    pub fn deinit(self: *Attr, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .pointer_default,
            .helpstring,
            .size_is,
            .length_is,
            .max_is,
            .iid_is,
            .switch_type,
            .switch_is,
            .defaultvalue,
            .call_as,
            .dllname,
            .entry,
            => |s| allocator.free(s),
            .custom => |c| {
                allocator.free(c.guid);
                allocator.free(c.value);
            },
            .raw => |r| {
                allocator.free(r.name);
                if (r.arg) |a| allocator.free(a);
            },
            else => {},
        }
    }
};

pub fn freeAttrs(allocator: std.mem.Allocator, attrs: []Attr) void {
    for (attrs) |*a| a.deinit(allocator);
    if (attrs.len > 0) allocator.free(attrs);
}

pub fn findUuid(attrs: []const Attr) ?Guid {
    for (attrs) |a| {
        if (a == .uuid) return a.uuid;
    }
    return null;
}

pub fn findVersion(attrs: []const Attr) ?Version {
    for (attrs) |a| {
        if (a == .version) return a.version;
    }
    return null;
}

pub fn findHelpstring(attrs: []const Attr) ?[]const u8 {
    for (attrs) |a| {
        if (a == .helpstring) return a.helpstring;
    }
    return null;
}

pub fn findId(attrs: []const Attr) ?i64 {
    for (attrs) |a| {
        if (a == .id) return a.id;
    }
    return null;
}

pub fn findLcid(attrs: []const Attr) ?u32 {
    for (attrs) |a| {
        if (a == .lcid) return a.lcid;
    }
    return null;
}

pub fn hasAttrTag(attrs: []const Attr, tag: std.meta.Tag(Attr)) bool {
    for (attrs) |a| {
        if (std.meta.activeTag(a) == tag) return true;
    }
    return false;
}

/// C/IDL type reference including qualifiers, pointer indirection, and array bounds.
pub const TypeRef = struct {
    base: []const u8,
    is_const: bool = false,
    pointer_depth: u8 = 0,
    array_dims: [][]const u8 = &.{},

    pub fn deinit(self: *TypeRef, allocator: std.mem.Allocator) void {
        allocator.free(self.base);
        for (self.array_dims) |d| allocator.free(d);
        if (self.array_dims.len > 0) allocator.free(self.array_dims);
    }

    /// Format C type + optional declarator name, e.g. `const wchar_t *name[16]`.
    pub fn formatC(self: TypeRef, allocator: std.mem.Allocator, var_name: ?[]const u8) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);

        if (self.is_const) {
            try out.appendSlice(allocator, "const ");
        }
        try out.appendSlice(allocator, self.base);
        if (self.pointer_depth > 0 or var_name != null) {
            try out.append(allocator, ' ');
        }
        var ptr_idx: u8 = 0;
        while (ptr_idx < self.pointer_depth) : (ptr_idx += 1) {
            try out.append(allocator, '*');
        }
        if (var_name) |vn| {
            try out.appendSlice(allocator, vn);
        }
        for (self.array_dims) |dim| {
            try out.append(allocator, '[');
            try out.appendSlice(allocator, dim);
            try out.append(allocator, ']');
        }
        return try out.toOwnedSlice(allocator);
    }
};

pub const ParamDef = struct {
    attrs: []Attr = &.{},
    param_type: TypeRef,
    name: []const u8,

    pub fn deinit(self: *ParamDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        self.param_type.deinit(allocator);
        allocator.free(self.name);
    }
};

pub const MethodDef = struct {
    attrs: []Attr = &.{},
    return_type: TypeRef,
    calling_conv: ?[]const u8 = null,
    name: []const u8,
    params: []ParamDef = &.{},

    pub fn deinit(self: *MethodDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        self.return_type.deinit(allocator);
        if (self.calling_conv) |cc| allocator.free(cc);
        allocator.free(self.name);
        for (self.params) |*p| p.deinit(allocator);
        if (self.params.len > 0) allocator.free(self.params);
    }
};

pub const StructField = struct {
    attrs: []Attr = &.{},
    field_type: TypeRef,
    name: []const u8,
    bitfield: ?u32 = null,

    pub fn deinit(self: *StructField, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        self.field_type.deinit(allocator);
        allocator.free(self.name);
    }
};

pub const StructDef = struct {
    attrs: []Attr = &.{},
    tag: ?[]const u8 = null,
    typedef_name: ?[]const u8 = null,
    fields: []StructField = &.{},

    pub fn deinit(self: *StructDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        if (self.tag) |t| allocator.free(t);
        if (self.typedef_name) |tn| allocator.free(tn);
        for (self.fields) |*f| f.deinit(allocator);
        if (self.fields.len > 0) allocator.free(self.fields);
    }
};

pub const EnumItem = struct {
    name: []const u8,
    value: ?[]const u8 = null,
    int_value: ?i64 = null,

    pub fn deinit(self: *EnumItem, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        if (self.value) |v| allocator.free(v);
    }
};

pub const EnumDef = struct {
    attrs: []Attr = &.{},
    tag: ?[]const u8 = null,
    typedef_name: ?[]const u8 = null,
    items: []EnumItem = &.{},

    pub fn deinit(self: *EnumDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        if (self.tag) |t| allocator.free(t);
        if (self.typedef_name) |tn| allocator.free(tn);
        for (self.items) |*item| item.deinit(allocator);
        if (self.items.len > 0) allocator.free(self.items);
    }
};

pub const UnionCase = struct {
    case_expr: ?[]const u8 = null,
    field: ?StructField = null,

    pub fn deinit(self: *UnionCase, allocator: std.mem.Allocator) void {
        if (self.case_expr) |ce| allocator.free(ce);
        if (self.field) |*f| f.deinit(allocator);
    }
};

pub const UnionDef = struct {
    attrs: []Attr = &.{},
    tag: ?[]const u8 = null,
    typedef_name: ?[]const u8 = null,
    switch_type: ?TypeRef = null,
    switch_name: ?[]const u8 = null,
    cases: []UnionCase = &.{},
    fields: []StructField = &.{},

    pub fn deinit(self: *UnionDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        if (self.tag) |t| allocator.free(t);
        if (self.typedef_name) |tn| allocator.free(tn);
        if (self.switch_type) |*st| st.deinit(allocator);
        if (self.switch_name) |sn| allocator.free(sn);
        for (self.cases) |*c| c.deinit(allocator);
        if (self.cases.len > 0) allocator.free(self.cases);
        for (self.fields) |*f| f.deinit(allocator);
        if (self.fields.len > 0) allocator.free(self.fields);
    }
};

pub const TypedefDef = struct {
    attrs: []Attr = &.{},
    target_type: TypeRef,
    alias: []const u8,

    pub fn deinit(self: *TypedefDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        self.target_type.deinit(allocator);
        allocator.free(self.alias);
    }
};

pub const ConstDef = struct {
    attrs: []Attr = &.{},
    const_type: TypeRef,
    name: []const u8,
    value: []const u8,

    pub fn deinit(self: *ConstDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        self.const_type.deinit(allocator);
        allocator.free(self.name);
        allocator.free(self.value);
    }
};

pub const CoclassInterface = struct {
    attrs: []Attr = &.{},
    is_dispinterface: bool = false,
    name: []const u8,

    pub fn deinit(self: *CoclassInterface, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        allocator.free(self.name);
    }
};

pub const CoclassDef = struct {
    attrs: []Attr = &.{},
    name: []const u8,
    interfaces: []CoclassInterface = &.{},

    pub fn deinit(self: *CoclassDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        allocator.free(self.name);
        for (self.interfaces) |*iface| iface.deinit(allocator);
        if (self.interfaces.len > 0) allocator.free(self.interfaces);
    }
};

pub const ModuleDef = struct {
    attrs: []Attr = &.{},
    name: []const u8,
    consts: []ConstDef = &.{},
    methods: []MethodDef = &.{},

    pub fn deinit(self: *ModuleDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        allocator.free(self.name);
        for (self.consts) |*c| c.deinit(allocator);
        if (self.consts.len > 0) allocator.free(self.consts);
        for (self.methods) |*m| m.deinit(allocator);
        if (self.methods.len > 0) allocator.free(self.methods);
    }
};

pub const InterfaceDef = struct {
    attrs: []Attr = &.{},
    name: []const u8,
    base: ?[]const u8 = null,
    is_forward: bool = false,
    is_dispinterface: bool = false,
    properties: []ParamDef = &.{},
    methods: []MethodDef = &.{},
    decls: []Decl = &.{},

    pub fn deinit(self: *InterfaceDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        allocator.free(self.name);
        if (self.base) |b| allocator.free(b);
        for (self.properties) |*p| p.deinit(allocator);
        if (self.properties.len > 0) allocator.free(self.properties);
        for (self.methods) |*m| m.deinit(allocator);
        if (self.methods.len > 0) allocator.free(self.methods);
        for (self.decls) |*d| d.deinit(allocator);
        if (self.decls.len > 0) allocator.free(self.decls);
    }
};

pub const LibraryDef = struct {
    attrs: []Attr = &.{},
    name: []const u8,
    importlibs: [][]const u8 = &.{},
    decls: []Decl = &.{},

    pub fn deinit(self: *LibraryDef, allocator: std.mem.Allocator) void {
        freeAttrs(allocator, self.attrs);
        allocator.free(self.name);
        for (self.importlibs) |imp| allocator.free(imp);
        if (self.importlibs.len > 0) allocator.free(self.importlibs);
        for (self.decls) |*d| d.deinit(allocator);
        if (self.decls.len > 0) allocator.free(self.decls);
    }
};

pub const Decl = union(enum) {
    import_stmt: []const u8,
    importlib_stmt: []const u8,
    cpp_quote: []const u8,
    interface_def: InterfaceDef,
    struct_def: StructDef,
    enum_def: EnumDef,
    union_def: UnionDef,
    typedef_def: TypedefDef,
    const_def: ConstDef,
    coclass_def: CoclassDef,
    module_def: ModuleDef,
    library_def: LibraryDef,

    pub fn deinit(self: *Decl, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .import_stmt, .importlib_stmt, .cpp_quote => |s| allocator.free(s),
            .interface_def => |*v| v.deinit(allocator),
            .struct_def => |*v| v.deinit(allocator),
            .enum_def => |*v| v.deinit(allocator),
            .union_def => |*v| v.deinit(allocator),
            .typedef_def => |*v| v.deinit(allocator),
            .const_def => |*v| v.deinit(allocator),
            .coclass_def => |*v| v.deinit(allocator),
            .module_def => |*v| v.deinit(allocator),
            .library_def => |*v| v.deinit(allocator),
        }
    }
};

pub const IdlUnit = struct {
    decls: std.ArrayList(Decl) = .empty,

    pub fn deinit(self: *IdlUnit, allocator: std.mem.Allocator) void {
        for (self.decls.items) |*d| d.deinit(allocator);
        self.decls.deinit(allocator);
    }
};

test "ast: Guid parse, canonical format, C args, and binary round-trip" {
    const allocator = std.testing.allocator;
    const g = try Guid.parse("{12345678-9ABC-DEF0-1234-56789ABCDEF0}");
    try std.testing.expectEqual(@as(u32, 0x12345678), g.data1);
    try std.testing.expectEqual(@as(u16, 0x9ABC), g.data2);
    try std.testing.expectEqual(@as(u16, 0xDEF0), g.data3);
    try std.testing.expectEqual(@as(u8, 0x12), g.data4[0]);
    try std.testing.expectEqual(@as(u8, 0xF0), g.data4[7]);

    var buf: [36]u8 = undefined;
    try std.testing.expectEqualStrings("12345678-9abc-def0-1234-56789abcdef0", g.formatCanonical(&buf));

    const bytes = g.toBytes();
    const g2 = Guid.fromBytes(bytes);
    try std.testing.expect(g.eql(g2));

    const c_args = try g.formatCArgs(allocator);
    defer allocator.free(c_args);
    try std.testing.expectEqualStrings(
        "0x12345678, 0x9abc, 0xdef0, 0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0",
        c_args,
    );
}
