// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Windows Resource Compiler (`vodka-rc`) - Resource AST definitions.
// Clean typed structures representing all Win32 resource types supported by vodka-rc.

const std = @import("std");

pub const MemoryFlags = struct {
    pub const MOVEABLE: u16 = 0x0010;
    pub const PURE: u16 = 0x0020;
    pub const PRELOAD: u16 = 0x0040;
    pub const DISCARDABLE: u16 = 0x1000;
    pub const DEFAULT_STD: u16 = MOVEABLE | PURE | DISCARDABLE;
    pub const DEFAULT_DATA: u16 = MOVEABLE | PURE;
};

pub const ResourceTypeId = struct {
    pub const RT_CURSOR: u16 = 1;
    pub const RT_BITMAP: u16 = 2;
    pub const RT_ICON: u16 = 3;
    pub const RT_MENU: u16 = 4;
    pub const RT_DIALOG: u16 = 5;
    pub const RT_STRING: u16 = 6;
    pub const RT_FONTDIR: u16 = 7;
    pub const RT_FONT: u16 = 8;
    pub const RT_ACCELERATOR: u16 = 9;
    pub const RT_RCDATA: u16 = 10;
    pub const RT_MESSAGETABLE: u16 = 11;
    pub const RT_GROUP_CURSOR: u16 = 12;
    pub const RT_GROUP_ICON: u16 = 14;
    pub const RT_VERSION: u16 = 16;
    pub const RT_HTML: u16 = 23;
    pub const RT_MANIFEST: u16 = 24;
};

pub const DialogClassAtom = struct {
    pub const BUTTON: u16 = 0x0080;
    pub const EDIT: u16 = 0x0081;
    pub const STATIC: u16 = 0x0082;
    pub const LISTBOX: u16 = 0x0083;
    pub const SCROLLBAR: u16 = 0x0084;
    pub const COMBOBOX: u16 = 0x0085;
};

pub const MenuFlags = struct {
    pub const GRAYED: u16 = 0x0001;
    pub const INACTIVE: u16 = 0x0002;
    pub const CHECKED: u16 = 0x0008;
    pub const POPUP: u16 = 0x0010;
    pub const MENUBARBREAK: u16 = 0x0020;
    pub const MENUBREAK: u16 = 0x0040;
    pub const END: u16 = 0x0080;
    pub const HELP: u16 = 0x4000;
};

pub const AccelFlags = struct {
    pub const VIRTKEY: u16 = 0x0001;
    pub const NOINVERT: u16 = 0x0002;
    pub const SHIFT: u16 = 0x0004;
    pub const CONTROL: u16 = 0x0008;
    pub const ALT: u16 = 0x0010;
    pub const LAST: u16 = 0x0080;
};

pub const LanguageId = struct {
    primary: u16 = 0x09, // LANG_ENGLISH
    sub: u16 = 0x01, // SUBLANG_ENGLISH_US

    pub fn toWord(self: LanguageId) u16 {
        return (self.sub << 10) | (self.primary & 0x03FF);
    }

    pub fn fromWord(word: u16) LanguageId {
        return .{
            .primary = word & 0x03FF,
            .sub = word >> 10,
        };
    }
};

pub const ResourceNameOrId = union(enum) {
    id: u16,
    name: []u8,

    pub fn deinit(self: *ResourceNameOrId, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .name => |n| allocator.free(n),
            .id => {},
        }
    }

    pub fn clone(self: ResourceNameOrId, allocator: std.mem.Allocator) !ResourceNameOrId {
        return switch (self) {
            .id => |v| .{ .id = v },
            .name => |n| .{ .name = try allocator.dupe(u8, n) },
        };
    }
};

pub const StringEntry = struct {
    id: u32,
    text: []u8,

    pub fn deinit(self: *StringEntry, allocator: std.mem.Allocator) void {
        allocator.free(self.text);
    }
};

pub const StringTable = struct {
    entries: []StringEntry,
    language: LanguageId,
    mem_flags: u16 = MemoryFlags.DEFAULT_STD,

    pub fn deinit(self: *StringTable, allocator: std.mem.Allocator) void {
        for (self.entries) |*e| e.deinit(allocator);
        allocator.free(self.entries);
    }
};

pub const VersionStringEntry = struct {
    key: []u8,
    value: []u8,

    pub fn deinit(self: *VersionStringEntry, allocator: std.mem.Allocator) void {
        allocator.free(self.key);
        allocator.free(self.value);
    }
};

pub const VersionStringTable = struct {
    lang_charset: []u8,
    entries: []VersionStringEntry,

    pub fn deinit(self: *VersionStringTable, allocator: std.mem.Allocator) void {
        allocator.free(self.lang_charset);
        for (self.entries) |*e| e.deinit(allocator);
        allocator.free(self.entries);
    }
};

pub const VersionVarEntry = struct {
    key: []u8,
    values: []u16,

    pub fn deinit(self: *VersionVarEntry, allocator: std.mem.Allocator) void {
        allocator.free(self.key);
        allocator.free(self.values);
    }
};

pub const VersionInfo = struct {
    name: ResourceNameOrId,
    file_version: [4]u16 = .{ 0, 0, 0, 0 },
    product_version: [4]u16 = .{ 0, 0, 0, 0 },
    file_flags_mask: u32 = 0x3F,
    file_flags: u32 = 0,
    file_os: u32 = 0x00040004, // VOS_NT_WINDOWS32
    file_type: u32 = 1, // VFT_APP
    file_subtype: u32 = 0,
    string_tables: []VersionStringTable = &.{},
    var_entries: []VersionVarEntry = &.{},
    language: LanguageId,
    mem_flags: u16 = MemoryFlags.DEFAULT_DATA,

    pub fn deinit(self: *VersionInfo, allocator: std.mem.Allocator) void {
        self.name.deinit(allocator);
        for (self.string_tables) |*st| st.deinit(allocator);
        allocator.free(self.string_tables);
        for (self.var_entries) |*ve| ve.deinit(allocator);
        allocator.free(self.var_entries);
    }
};

pub const DialogFont = struct {
    point_size: u16,
    face_name: []u8,
    weight: u16 = 400,
    italic: bool = false,
    charset: u8 = 1, // DEFAULT_CHARSET

    pub fn deinit(self: *DialogFont, allocator: std.mem.Allocator) void {
        allocator.free(self.face_name);
    }
};

pub const DialogControl = struct {
    id: u32,
    class: ResourceNameOrId,
    text: ResourceNameOrId,
    style: u32,
    ex_style: u32 = 0,
    x: i16,
    y: i16,
    cx: i16,
    cy: i16,
    help_id: u32 = 0,

    pub fn deinit(self: *DialogControl, allocator: std.mem.Allocator) void {
        self.class.deinit(allocator);
        self.text.deinit(allocator);
    }
};

pub const Dialog = struct {
    name: ResourceNameOrId,
    is_ex: bool = false,
    x: i16,
    y: i16,
    cx: i16,
    cy: i16,
    help_id: u32 = 0,
    style: u32 = 0x80000000, // WS_POPUP
    ex_style: u32 = 0,
    caption: ?[]u8 = null,
    menu: ?ResourceNameOrId = null,
    class: ?ResourceNameOrId = null,
    font: ?DialogFont = null,
    controls: []DialogControl,
    language: LanguageId,
    mem_flags: u16 = MemoryFlags.DEFAULT_STD,

    pub fn deinit(self: *Dialog, allocator: std.mem.Allocator) void {
        self.name.deinit(allocator);
        if (self.caption) |c| allocator.free(c);
        if (self.menu) |*m| m.deinit(allocator);
        if (self.class) |*cl| cl.deinit(allocator);
        if (self.font) |*f| f.deinit(allocator);
        for (self.controls) |*ctrl| ctrl.deinit(allocator);
        allocator.free(self.controls);
    }
};

pub const MenuItemKind = enum {
    item,
    popup,
    separator,
};

pub const MenuItem = struct {
    kind: MenuItemKind,
    text: []u8,
    id: u32 = 0,
    flags: u16 = 0,
    ex_type: u32 = 0,
    ex_state: u32 = 0,
    help_id: u32 = 0,
    children: []MenuItem = &.{},

    pub fn deinit(self: *MenuItem, allocator: std.mem.Allocator) void {
        allocator.free(self.text);
        for (self.children) |*ch| ch.deinit(allocator);
        if (self.children.len > 0) allocator.free(self.children);
    }
};

pub const Menu = struct {
    name: ResourceNameOrId,
    is_ex: bool = false,
    help_id: u32 = 0,
    items: []MenuItem,
    language: LanguageId,
    mem_flags: u16 = MemoryFlags.DEFAULT_STD,

    pub fn deinit(self: *Menu, allocator: std.mem.Allocator) void {
        self.name.deinit(allocator);
        for (self.items) |*it| it.deinit(allocator);
        allocator.free(self.items);
    }
};

pub const AccelEntry = struct {
    flags: u16,
    key: u16,
    id: u16,
};

pub const Accelerators = struct {
    name: ResourceNameOrId,
    entries: []AccelEntry,
    language: LanguageId,
    mem_flags: u16 = MemoryFlags.DEFAULT_STD,

    pub fn deinit(self: *Accelerators, allocator: std.mem.Allocator) void {
        self.name.deinit(allocator);
        allocator.free(self.entries);
    }
};

pub const RawData = struct {
    name: ResourceNameOrId,
    res_type: ResourceNameOrId = .{ .id = ResourceTypeId.RT_RCDATA },
    data: []u8,
    language: LanguageId,
    mem_flags: u16 = MemoryFlags.DEFAULT_DATA,

    pub fn deinit(self: *RawData, allocator: std.mem.Allocator) void {
        self.name.deinit(allocator);
        self.res_type.deinit(allocator);
        allocator.free(self.data);
    }
};

pub const BinaryAssetKind = enum {
    icon,
    cursor,
    bitmap,
    manifest,
    html,
    rcdata,
};

pub const BinaryAsset = struct {
    name: ResourceNameOrId,
    kind: BinaryAssetKind,
    file_path: ?[]u8 = null,
    inline_data: ?[]u8 = null,
    language: LanguageId,
    mem_flags: u16 = MemoryFlags.DEFAULT_DATA,

    pub fn resourceTypeId(self: BinaryAsset) u16 {
        return switch (self.kind) {
            .cursor => ResourceTypeId.RT_CURSOR,
            .bitmap => ResourceTypeId.RT_BITMAP,
            .icon => ResourceTypeId.RT_ICON,
            .manifest => ResourceTypeId.RT_MANIFEST,
            .html => ResourceTypeId.RT_HTML,
            .rcdata => ResourceTypeId.RT_RCDATA,
        };
    }

    pub fn deinit(self: *BinaryAsset, allocator: std.mem.Allocator) void {
        self.name.deinit(allocator);
        if (self.file_path) |p| allocator.free(p);
        if (self.inline_data) |d| allocator.free(d);
    }
};

pub const Resource = union(enum) {
    string_table: StringTable,
    version_info: VersionInfo,
    dialog: Dialog,
    menu: Menu,
    accelerators: Accelerators,
    raw_data: RawData,
    binary_asset: BinaryAsset,

    pub fn deinit(self: *Resource, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .string_table => |*st| st.deinit(allocator),
            .version_info => |*vi| vi.deinit(allocator),
            .dialog => |*d| d.deinit(allocator),
            .menu => |*m| m.deinit(allocator),
            .accelerators => |*a| a.deinit(allocator),
            .raw_data => |*r| r.deinit(allocator),
            .binary_asset => |*b| b.deinit(allocator),
        }
    }
};

pub const ResourceScript = struct {
    resources: []Resource,
    default_language: LanguageId,

    pub fn deinit(self: *ResourceScript, allocator: std.mem.Allocator) void {
        for (self.resources) |*r| r.deinit(allocator);
        allocator.free(self.resources);
        self.* = undefined;
    }
};
