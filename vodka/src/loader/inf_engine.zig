// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Prefix Setup INF Engine: pure-Zig Windows Setup INF parser, DIRID/string
// macro expander, architecture install planner, and Registry Editor v5 .reg compiler.
// Management approves this prefix manifest — Space Rig 17 ready for deployment.

const std = @import("std");

pub const DEFAULT_VODKA_INF = @embedFile("vodka.inf");

pub const Arch = enum {
    ntamd64,
    ntx86,
    ntarm64,

    pub fn installSection(self: Arch) []const u8 {
        return switch (self) {
            .ntamd64 => "DefaultInstall.ntamd64",
            .ntx86 => "DefaultInstall.ntx86",
            .ntarm64 => "DefaultInstall.ntarm64",
        };
    }

    pub fn servicesSection(self: Arch) []const u8 {
        return switch (self) {
            .ntamd64 => "DefaultInstall.ntamd64.Services",
            .ntx86 => "DefaultInstall.ntx86.Services",
            .ntarm64 => "DefaultInstall.ntarm64.Services",
        };
    }
};

pub const RegRoot = enum {
    HKCR,
    HKCU,
    HKLM,
    HKU,
    HKR,

    pub fn parse(token: []const u8) ?RegRoot {
        if (std.ascii.eqlIgnoreCase(token, "HKCR") or std.ascii.eqlIgnoreCase(token, "HKEY_CLASSES_ROOT")) return .HKCR;
        if (std.ascii.eqlIgnoreCase(token, "HKCU") or std.ascii.eqlIgnoreCase(token, "HKEY_CURRENT_USER")) return .HKCU;
        if (std.ascii.eqlIgnoreCase(token, "HKLM") or std.ascii.eqlIgnoreCase(token, "HKEY_LOCAL_MACHINE")) return .HKLM;
        if (std.ascii.eqlIgnoreCase(token, "HKU") or std.ascii.eqlIgnoreCase(token, "HKEY_USERS")) return .HKU;
        if (std.ascii.eqlIgnoreCase(token, "HKR")) return .HKR;
        return null;
    }

    pub fn toFullRegPath(self: RegRoot) []const u8 {
        return switch (self) {
            .HKCR => "HKEY_CLASSES_ROOT",
            .HKCU => "HKEY_CURRENT_USER",
            .HKLM => "HKEY_LOCAL_MACHINE",
            .HKU => "HKEY_USERS",
            .HKR => "HKEY_CURRENT_USER",
        };
    }
};

pub const RegValueType = enum {
    sz,
    expand_sz,
    binary,
    dword,
    multi_sz,
    noclobber,
};

pub const FLG_ADDREG_BINVALUETYPE: u32 = 0x00000001;
pub const FLG_ADDREG_NOCLOBBER: u32 = 0x00000002;
pub const FLG_ADDREG_DELVAL: u32 = 0x00000004;
pub const FLG_ADDREG_APPEND: u32 = 0x00000008;
pub const FLG_ADDREG_KEYONLY: u32 = 0x00000010;
pub const FLG_ADDREG_TYPE_MULTI_SZ: u32 = 0x00010000;
pub const FLG_ADDREG_TYPE_DWORD: u32 = 0x00010001;
pub const FLG_ADDREG_TYPE_EXPAND_SZ: u32 = 0x00020000;

pub fn decodeAddRegFlags(flags: u32) RegValueType {
    const type_bits = flags & 0xFFFF0001;
    if (type_bits == FLG_ADDREG_TYPE_DWORD) return .dword;
    if ((flags & FLG_ADDREG_TYPE_EXPAND_SZ) != 0) return .expand_sz;
    if ((flags & FLG_ADDREG_TYPE_MULTI_SZ) != 0) return .multi_sz;
    if ((flags & FLG_ADDREG_BINVALUETYPE) != 0) return .binary;
    if ((flags & FLG_ADDREG_NOCLOBBER) != 0) return .noclobber;
    return .sz;
}

pub const InfLine = struct {
    key: ?[]u8,
    fields: [][]u8,

    pub fn deinit(self: *InfLine, allocator: std.mem.Allocator) void {
        if (self.key) |k| allocator.free(k);
        for (self.fields) |f| allocator.free(f);
        allocator.free(self.fields);
    }
};

pub const InfSection = struct {
    name: []u8,
    lines: std.ArrayList(InfLine) = .empty,

    pub fn deinit(self: *InfSection, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        for (self.lines.items) |*line| line.deinit(allocator);
        self.lines.deinit(allocator);
    }
};

pub const StringEntry = struct {
    key: []u8,
    value: []u8,

    pub fn deinit(self: *StringEntry, allocator: std.mem.Allocator) void {
        allocator.free(self.key);
        allocator.free(self.value);
    }
};

pub const AddRegEntry = struct {
    root: RegRoot,
    subkey: []u8,
    value_name: []u8,
    flags: u32,
    value_type: RegValueType,
    no_clobber: bool,
    string_data: []u8,
    dword_data: u32,
    binary_data: []u8,
    multi_sz_data: [][]u8,

    pub fn deinit(self: *AddRegEntry, allocator: std.mem.Allocator) void {
        allocator.free(self.subkey);
        allocator.free(self.value_name);
        allocator.free(self.string_data);
        allocator.free(self.binary_data);
        for (self.multi_sz_data) |s| allocator.free(s);
        allocator.free(self.multi_sz_data);
    }
};

pub const DelRegEntry = struct {
    root: RegRoot,
    subkey: []u8,
    value_name: ?[]u8,

    pub fn deinit(self: *DelRegEntry, allocator: std.mem.Allocator) void {
        allocator.free(self.subkey);
        if (self.value_name) |vn| allocator.free(vn);
    }
};

pub const ServiceDef = struct {
    name: []u8,
    flags: u32,
    display_name: []u8,
    description: []u8,
    service_type: u32,
    start_type: u32,
    error_control: u32,
    service_binary: []u8,
    load_order_group: []u8,
    dependencies: [][]u8,
    start_name: []u8,

    pub fn deinit(self: *ServiceDef, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.display_name);
        allocator.free(self.description);
        allocator.free(self.service_binary);
        allocator.free(self.load_order_group);
        for (self.dependencies) |d| allocator.free(d);
        allocator.free(self.dependencies);
        allocator.free(self.start_name);
    }
};

pub const RegisterDll = struct {
    dir_path: []u8,
    subdir: []u8,
    filename: []u8,
    flags: u32,

    pub fn deinit(self: *RegisterDll, allocator: std.mem.Allocator) void {
        allocator.free(self.dir_path);
        allocator.free(self.subdir);
        allocator.free(self.filename);
    }
};

pub const InstallPlan = struct {
    arch: Arch,
    add_reg: std.ArrayList(AddRegEntry) = .empty,
    del_reg: std.ArrayList(DelRegEntry) = .empty,
    services: std.ArrayList(ServiceDef) = .empty,
    register_dlls: std.ArrayList(RegisterDll) = .empty,

    pub fn deinit(self: *InstallPlan, allocator: std.mem.Allocator) void {
        for (self.add_reg.items) |*e| e.deinit(allocator);
        self.add_reg.deinit(allocator);
        for (self.del_reg.items) |*e| e.deinit(allocator);
        self.del_reg.deinit(allocator);
        for (self.services.items) |*s| s.deinit(allocator);
        self.services.deinit(allocator);
        for (self.register_dlls.items) |*r| r.deinit(allocator);
        self.register_dlls.deinit(allocator);
    }
};

pub fn resolveDirId(dirid: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, dirid, "10")) return "C:\\windows";
    if (std.mem.eql(u8, dirid, "11")) return "C:\\windows\\system32";
    if (std.mem.eql(u8, dirid, "12")) return "C:\\windows\\system32\\drivers";
    if (std.mem.eql(u8, dirid, "17")) return "C:\\windows\\inf";
    if (std.mem.eql(u8, dirid, "18")) return "C:\\windows\\help";
    if (std.mem.eql(u8, dirid, "20")) return "C:\\windows\\Fonts";
    if (std.mem.eql(u8, dirid, "24")) return "C:";
    if (std.mem.eql(u8, dirid, "30")) return "C:\\";
    if (std.mem.eql(u8, dirid, "53")) return "C:\\users\\Public";
    if (std.mem.eql(u8, dirid, "16389")) return "C:\\users\\Public\\Documents";
    if (std.mem.eql(u8, dirid, "16406")) return "C:\\ProgramData\\Microsoft\\Windows\\Start Menu";
    if (std.mem.eql(u8, dirid, "16409")) return "C:\\users\\Public\\Desktop";
    if (std.mem.eql(u8, dirid, "16419")) return "C:\\ProgramData";
    if (std.mem.eql(u8, dirid, "16422")) return "C:\\Program Files";
    if (std.mem.eql(u8, dirid, "16425")) return "C:\\windows\\syswow64";
    if (std.mem.eql(u8, dirid, "16426")) return "C:\\Program Files (x86)";
    if (std.mem.eql(u8, dirid, "16427")) return "C:\\Program Files\\Common Files";
    if (std.mem.eql(u8, dirid, "16428")) return "C:\\Program Files (x86)\\Common Files";
    return null;
}

fn stripCommentOutsideQuotes(line: []const u8) []const u8 {
    var in_quotes = false;
    var i: usize = 0;
    while (i < line.len) : (i += 1) {
        const ch = line[i];
        if (ch == '"') {
            if (in_quotes and i + 1 < line.len and line[i + 1] == '"') {
                i += 1;
                continue;
            }
            in_quotes = !in_quotes;
        } else if (ch == ';' and !in_quotes) {
            return line[0..i];
        }
    }
    return line;
}

fn unquoteField(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    const trimmed = std.mem.trim(u8, raw, " \t\r");
    if (trimmed.len >= 2 and trimmed[0] == '"' and trimmed[trimmed.len - 1] == '"') {
        const inner = trimmed[1 .. trimmed.len - 1];
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);
        var i: usize = 0;
        while (i < inner.len) : (i += 1) {
            if (inner[i] == '"' and i + 1 < inner.len and inner[i + 1] == '"') {
                try out.append(allocator, '"');
                i += 1;
            } else {
                try out.append(allocator, inner[i]);
            }
        }
        return try out.toOwnedSlice(allocator);
    }
    return try allocator.dupe(u8, trimmed);
}

fn findKeySeparator(line: []const u8) ?usize {
    var in_quotes = false;
    var i: usize = 0;
    while (i < line.len) : (i += 1) {
        const ch = line[i];
        if (ch == '"') {
            if (in_quotes and i + 1 < line.len and line[i + 1] == '"') {
                i += 1;
                continue;
            }
            in_quotes = !in_quotes;
        } else if (!in_quotes) {
            if (ch == ',') return null;
            if (ch == '=') return i;
        }
    }
    return null;
}

fn splitCsvFields(allocator: std.mem.Allocator, text: []const u8) ![][]u8 {
    var fields: std.ArrayList([]u8) = .empty;
    errdefer {
        for (fields.items) |f| allocator.free(f);
        fields.deinit(allocator);
    }

    var in_quotes = false;
    var start: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const ch = text[i];
        if (ch == '"') {
            if (in_quotes and i + 1 < text.len and text[i + 1] == '"') {
                i += 1;
                continue;
            }
            in_quotes = !in_quotes;
        } else if (ch == ',' and !in_quotes) {
            const field = try unquoteField(allocator, text[start..i]);
            try fields.append(allocator, field);
            start = i + 1;
        }
    }
    const last_field = try unquoteField(allocator, text[start..]);
    try fields.append(allocator, last_field);
    return try fields.toOwnedSlice(allocator);
}

fn parseIntFlexible(text: []const u8) ?u32 {
    const t = std.mem.trim(u8, text, " \t\r");
    if (t.len == 0) return 0;
    if (std.mem.startsWith(u8, t, "0x") or std.mem.startsWith(u8, t, "0X")) {
        return std.fmt.parseInt(u32, t[2..], 16) catch null;
    }
    return std.fmt.parseInt(u32, t, 10) catch null;
}

fn isMacroIdentChar(ch: u8) bool {
    return std.ascii.isAlphanumeric(ch) or ch == '_' or ch == '.' or ch == '-';
}

pub const InfDocument = struct {
    allocator: std.mem.Allocator,
    sections: std.ArrayList(InfSection) = .empty,
    strings: std.ArrayList(StringEntry) = .empty,

    pub fn parse(allocator: std.mem.Allocator, source: []const u8) !InfDocument {
        var doc = InfDocument{ .allocator = allocator };
        errdefer doc.deinit();

        var cur_section_idx: ?usize = null;
        var logical_line: std.ArrayList(u8) = .empty;
        defer logical_line.deinit(allocator);

        var raw_lines = std.mem.splitScalar(u8, source, '\n');
        while (raw_lines.next()) |raw| {
            const stripped = std.mem.trim(u8, stripCommentOutsideQuotes(raw), " \t\r");
            if (stripped.len == 0 and logical_line.items.len == 0) continue;

            if (stripped.len > 0 and stripped[stripped.len - 1] == '\\') {
                const seg = std.mem.trimEnd(u8, stripped[0 .. stripped.len - 1], " \t");
                try logical_line.appendSlice(allocator, seg);
                continue;
            }
            if (logical_line.items.len > 0) {
                try logical_line.appendSlice(allocator, stripped);
            }

            const line = if (logical_line.items.len > 0)
                std.mem.trim(u8, logical_line.items, " \t\r")
            else
                stripped;
            defer logical_line.clearRetainingCapacity();

            if (line.len == 0) continue;

            if (line[0] == '[') {
                const close = std.mem.indexOfScalar(u8, line, ']') orelse continue;
                const sec_name = std.mem.trim(u8, line[1..close], " \t");
                if (sec_name.len == 0) continue;

                if (doc.findSectionIndex(sec_name)) |existing_idx| {
                    cur_section_idx = existing_idx;
                } else {
                    const name_dup = try allocator.dupe(u8, sec_name);
                    errdefer allocator.free(name_dup);
                    try doc.sections.append(allocator, .{ .name = name_dup });
                    cur_section_idx = doc.sections.items.len - 1;
                }
                continue;
            }

            const sec_idx = cur_section_idx orelse continue;
            const eq_pos = findKeySeparator(line);
            var key_opt: ?[]u8 = null;
            errdefer if (key_opt) |k| allocator.free(k);

            const rhs = if (eq_pos) |pos| blk: {
                key_opt = try unquoteField(allocator, line[0..pos]);
                break :blk line[pos + 1 ..];
            } else line;

            const fields = try splitCsvFields(allocator, rhs);
            errdefer {
                for (fields) |f| allocator.free(f);
                allocator.free(fields);
            }

            // Record [Strings] definitions immediately for fast macro lookup.
            if (std.ascii.eqlIgnoreCase(doc.sections.items[sec_idx].name, "Strings")) {
                if (key_opt) |k| {
                    const val = if (fields.len > 0) fields[0] else "";
                    try doc.putString(k, val);
                }
            }

            try doc.sections.items[sec_idx].lines.append(allocator, .{
                .key = key_opt,
                .fields = fields,
            });
        }

        return doc;
    }

    pub fn deinit(self: *InfDocument) void {
        for (self.sections.items) |*sec| sec.deinit(self.allocator);
        self.sections.deinit(self.allocator);
        for (self.strings.items) |*entry| entry.deinit(self.allocator);
        self.strings.deinit(self.allocator);
    }

    fn findSectionIndex(self: *const InfDocument, name: []const u8) ?usize {
        for (self.sections.items, 0..) |*sec, idx| {
            if (std.ascii.eqlIgnoreCase(sec.name, name)) return idx;
        }
        return null;
    }

    pub fn findSection(self: *const InfDocument, name: []const u8) ?*const InfSection {
        const idx = self.findSectionIndex(name) orelse return null;
        return &self.sections.items[idx];
    }

    fn putString(self: *InfDocument, key: []const u8, value: []const u8) !void {
        for (self.strings.items) |*entry| {
            if (std.ascii.eqlIgnoreCase(entry.key, key)) {
                const new_val = try self.allocator.dupe(u8, value);
                self.allocator.free(entry.value);
                entry.value = new_val;
                return;
            }
        }
        const k_dup = try self.allocator.dupe(u8, key);
        errdefer self.allocator.free(k_dup);
        const v_dup = try self.allocator.dupe(u8, value);
        errdefer self.allocator.free(v_dup);
        try self.strings.append(self.allocator, .{ .key = k_dup, .value = v_dup });
    }

    pub fn getString(self: *const InfDocument, key: []const u8) ?[]const u8 {
        for (self.strings.items) |*entry| {
            if (std.ascii.eqlIgnoreCase(entry.key, key)) return entry.value;
        }
        return null;
    }

    fn expandMacrosDepth(self: *const InfDocument, allocator: std.mem.Allocator, input: []const u8, depth: u8) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);

        var i: usize = 0;
        while (i < input.len) {
            if (input[i] == '%') {
                if (i + 1 < input.len and input[i + 1] == '%') {
                    try out.append(allocator, '%');
                    i += 2;
                    continue;
                }

                var j: usize = i + 1;
                while (j < input.len and isMacroIdentChar(input[j])) : (j += 1) {}
                if (j > i + 1 and j < input.len and input[j] == '%') {
                    const token = input[i + 1 .. j];
                    if (resolveDirId(token)) |dir_val| {
                        try out.appendSlice(allocator, dir_val);
                        i = j + 1;
                        continue;
                    }
                    if (self.getString(token)) |str_val| {
                        if (depth > 0 and std.mem.indexOfScalar(u8, str_val, '%') != null) {
                            const nested = try self.expandMacrosDepth(allocator, str_val, depth - 1);
                            defer allocator.free(nested);
                            try out.appendSlice(allocator, nested);
                        } else {
                            try out.appendSlice(allocator, str_val);
                        }
                        i = j + 1;
                        continue;
                    }
                    // Preserve unknown %ENV% placeholders (e.g. %SystemRoot%, %USERPROFILE%).
                    try out.appendSlice(allocator, input[i .. j + 1]);
                    i = j + 1;
                    continue;
                }
            }
            try out.append(allocator, input[i]);
            i += 1;
        }

        return try out.toOwnedSlice(allocator);
    }

    pub fn expandMacros(self: *const InfDocument, allocator: std.mem.Allocator, input: []const u8) ![]u8 {
        return try self.expandMacrosDepth(allocator, input, 8);
    }

    fn evalAddRegSection(self: *const InfDocument, allocator: std.mem.Allocator, plan: *InstallPlan, section_name: []const u8) !void {
        const sec = self.findSection(section_name) orelse return;
        for (sec.lines.items) |*line| {
            if (line.key != null or line.fields.len < 2) continue;
            const root = RegRoot.parse(line.fields[0]) orelse continue;
            const subkey = try self.expandMacros(allocator, line.fields[1]);
            errdefer allocator.free(subkey);

            const value_name = if (line.fields.len >= 3)
                try self.expandMacros(allocator, line.fields[2])
            else
                try allocator.dupe(u8, "");
            errdefer allocator.free(value_name);

            const flags: u32 = if (line.fields.len >= 4)
                parseIntFlexible(line.fields[3]) orelse 0
            else
                0;

            if ((flags & FLG_ADDREG_DELVAL) != 0) {
                try plan.del_reg.append(allocator, .{
                    .root = root,
                    .subkey = subkey,
                    .value_name = value_name,
                });
                continue;
            }

            const value_type = decodeAddRegFlags(flags);
            const no_clobber = (flags & FLG_ADDREG_NOCLOBBER) != 0;

            var string_data = try allocator.dupe(u8, "");
            errdefer allocator.free(string_data);
            var dword_data: u32 = 0;
            var binary_data: []u8 = try allocator.alloc(u8, 0);
            errdefer allocator.free(binary_data);
            var multi_sz_data: [][]u8 = try allocator.alloc([]u8, 0);
            errdefer {
                for (multi_sz_data) |s| allocator.free(s);
                allocator.free(multi_sz_data);
            }

            switch (value_type) {
                .sz, .expand_sz, .noclobber => {
                    allocator.free(string_data);
                    if (line.fields.len >= 5) {
                        string_data = try self.expandMacros(allocator, line.fields[4]);
                    } else {
                        string_data = try allocator.dupe(u8, "");
                    }
                },
                .dword => {
                    if (line.fields.len >= 5) {
                        const expanded = try self.expandMacros(allocator, line.fields[4]);
                        defer allocator.free(expanded);
                        dword_data = parseIntFlexible(expanded) orelse 0;
                    }
                },
                .binary => {
                    allocator.free(binary_data);
                    var bytes: std.ArrayList(u8) = .empty;
                    errdefer bytes.deinit(allocator);
                    if (line.fields.len >= 5) {
                        for (line.fields[4..]) |hex_field| {
                            const trimmed = std.mem.trim(u8, hex_field, " \t");
                            if (trimmed.len == 0) continue;
                            const byte_val = std.fmt.parseInt(u8, trimmed, 16) catch 0;
                            try bytes.append(allocator, byte_val);
                        }
                    }
                    binary_data = try bytes.toOwnedSlice(allocator);
                },
                .multi_sz => {
                    allocator.free(multi_sz_data);
                    var items: std.ArrayList([]u8) = .empty;
                    errdefer {
                        for (items.items) |s| allocator.free(s);
                        items.deinit(allocator);
                    }
                    if (line.fields.len >= 5) {
                        for (line.fields[4..]) |mf| {
                            const expanded = try self.expandMacros(allocator, mf);
                            try items.append(allocator, expanded);
                        }
                    }
                    multi_sz_data = try items.toOwnedSlice(allocator);
                },
            }

            try plan.add_reg.append(allocator, .{
                .root = root,
                .subkey = subkey,
                .value_name = value_name,
                .flags = flags,
                .value_type = value_type,
                .no_clobber = no_clobber,
                .string_data = string_data,
                .dword_data = dword_data,
                .binary_data = binary_data,
                .multi_sz_data = multi_sz_data,
            });
        }
    }

    fn evalDelRegSection(self: *const InfDocument, allocator: std.mem.Allocator, plan: *InstallPlan, section_name: []const u8) !void {
        const sec = self.findSection(section_name) orelse return;
        for (sec.lines.items) |*line| {
            if (line.key != null or line.fields.len < 2) continue;
            const root = RegRoot.parse(line.fields[0]) orelse continue;
            const subkey = try self.expandMacros(allocator, line.fields[1]);
            errdefer allocator.free(subkey);
            const value_name: ?[]u8 = if (line.fields.len >= 3 and line.fields[2].len > 0)
                try self.expandMacros(allocator, line.fields[2])
            else
                null;
            try plan.del_reg.append(allocator, .{
                .root = root,
                .subkey = subkey,
                .value_name = value_name,
            });
        }
    }

    fn evalRegisterDllsSection(self: *const InfDocument, allocator: std.mem.Allocator, plan: *InstallPlan, section_name: []const u8) !void {
        const sec = self.findSection(section_name) orelse return;
        for (sec.lines.items) |*line| {
            if (line.key != null or line.fields.len < 3) continue;
            const dir_str = resolveDirId(line.fields[0]) orelse line.fields[0];
            const dir_path = try self.expandMacros(allocator, dir_str);
            errdefer allocator.free(dir_path);
            const subdir = try self.expandMacros(allocator, line.fields[1]);
            errdefer allocator.free(subdir);
            const filename = try self.expandMacros(allocator, line.fields[2]);
            errdefer allocator.free(filename);
            const flags: u32 = if (line.fields.len >= 4)
                parseIntFlexible(line.fields[3]) orelse 0
            else
                0;
            try plan.register_dlls.append(allocator, .{
                .dir_path = dir_path,
                .subdir = subdir,
                .filename = filename,
                .flags = flags,
            });
        }
    }

    fn evalServicesSection(self: *const InfDocument, allocator: std.mem.Allocator, plan: *InstallPlan, section_name: []const u8) !void {
        const sec = self.findSection(section_name) orelse return;
        for (sec.lines.items) |*line| {
            const key = line.key orelse continue;
            if (!std.ascii.eqlIgnoreCase(key, "AddService")) continue;
            if (line.fields.len < 3) continue;

            const svc_name = try self.expandMacros(allocator, line.fields[0]);
            errdefer allocator.free(svc_name);
            const svc_flags = parseIntFlexible(line.fields[1]) orelse 0;
            const svc_section_name = line.fields[2];

            var display_name = try allocator.dupe(u8, "");
            errdefer allocator.free(display_name);
            var description = try allocator.dupe(u8, "");
            errdefer allocator.free(description);
            var service_type: u32 = 0x10;
            var start_type: u32 = 3;
            var error_control: u32 = 1;
            var service_binary = try allocator.dupe(u8, "");
            errdefer allocator.free(service_binary);
            var load_order_group = try allocator.dupe(u8, "");
            errdefer allocator.free(load_order_group);
            var deps_list: std.ArrayList([]u8) = .empty;
            errdefer {
                for (deps_list.items) |d| allocator.free(d);
                deps_list.deinit(allocator);
            }
            var start_name = try allocator.dupe(u8, "");
            errdefer allocator.free(start_name);

            if (self.findSection(svc_section_name)) |svc_sec| {
                for (svc_sec.lines.items) |*sline| {
                    const skey = sline.key orelse continue;
                    const first_val = if (sline.fields.len > 0) sline.fields[0] else "";
                    if (std.ascii.eqlIgnoreCase(skey, "DisplayName")) {
                        allocator.free(display_name);
                        display_name = try self.expandMacros(allocator, first_val);
                    } else if (std.ascii.eqlIgnoreCase(skey, "Description")) {
                        allocator.free(description);
                        description = try self.expandMacros(allocator, first_val);
                    } else if (std.ascii.eqlIgnoreCase(skey, "ServiceType")) {
                        service_type = parseIntFlexible(first_val) orelse service_type;
                    } else if (std.ascii.eqlIgnoreCase(skey, "StartType")) {
                        start_type = parseIntFlexible(first_val) orelse start_type;
                    } else if (std.ascii.eqlIgnoreCase(skey, "ErrorControl")) {
                        error_control = parseIntFlexible(first_val) orelse error_control;
                    } else if (std.ascii.eqlIgnoreCase(skey, "ServiceBinary")) {
                        allocator.free(service_binary);
                        service_binary = try self.expandMacros(allocator, first_val);
                    } else if (std.ascii.eqlIgnoreCase(skey, "LoadOrderGroup")) {
                        allocator.free(load_order_group);
                        load_order_group = try self.expandMacros(allocator, first_val);
                    } else if (std.ascii.eqlIgnoreCase(skey, "Dependencies")) {
                        for (sline.fields) |dep| {
                            if (dep.len > 0) {
                                try deps_list.append(allocator, try self.expandMacros(allocator, dep));
                            }
                        }
                    } else if (std.ascii.eqlIgnoreCase(skey, "StartName")) {
                        allocator.free(start_name);
                        start_name = try self.expandMacros(allocator, first_val);
                    }
                }
            }

            const dependencies = try deps_list.toOwnedSlice(allocator);
            try plan.services.append(allocator, .{
                .name = svc_name,
                .flags = svc_flags,
                .display_name = display_name,
                .description = description,
                .service_type = service_type,
                .start_type = start_type,
                .error_control = error_control,
                .service_binary = service_binary,
                .load_order_group = load_order_group,
                .dependencies = dependencies,
                .start_name = start_name,
            });
        }
    }

    pub fn compileInstallPlan(self: *const InfDocument, allocator: std.mem.Allocator, arch: Arch) !InstallPlan {
        var plan = InstallPlan{ .arch = arch };
        errdefer plan.deinit(allocator);

        const install_sec = self.findSection(arch.installSection()) orelse self.findSection("DefaultInstall");
        if (install_sec) |sec| {
            for (sec.lines.items) |*line| {
                const directive = line.key orelse continue;
                if (std.ascii.eqlIgnoreCase(directive, "AddReg")) {
                    for (line.fields) |target| {
                        if (target.len > 0) try self.evalAddRegSection(allocator, &plan, target);
                    }
                } else if (std.ascii.eqlIgnoreCase(directive, "DelReg")) {
                    for (line.fields) |target| {
                        if (target.len > 0) try self.evalDelRegSection(allocator, &plan, target);
                    }
                } else if (std.ascii.eqlIgnoreCase(directive, "RegisterDlls")) {
                    for (line.fields) |target| {
                        if (target.len > 0) try self.evalRegisterDllsSection(allocator, &plan, target);
                    }
                }
            }
        }

        const svc_sec_name = if (self.findSection(arch.servicesSection()) != null)
            arch.servicesSection()
        else
            "DefaultInstall.Services";
        try self.evalServicesSection(allocator, &plan, svc_sec_name);

        return plan;
    }
};

fn appendEscapedRegString(allocator: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    try out.append(allocator, '"');
    for (text) |ch| {
        if (ch == '\\' or ch == '"') {
            try out.append(allocator, '\\');
        }
        try out.append(allocator, ch);
    }
    try out.append(allocator, '"');
}

fn appendHexByte(allocator: std.mem.Allocator, out: *std.ArrayList(u8), byte: u8, need_comma: bool) !void {
    if (need_comma) try out.append(allocator, ',');
    const hex_chars = "0123456789abcdef";
    try out.append(allocator, hex_chars[(byte >> 4) & 0x0F]);
    try out.append(allocator, hex_chars[byte & 0x0F]);
}

fn appendUtf16LeHex(allocator: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8, need_leading_comma: bool) !bool {
    var wrote_any = need_leading_comma;
    var view = std.unicode.Utf8View.initUnchecked(text);
    var it = view.iterator();
    while (it.nextCodepoint()) |cp| {
        if (cp <= 0xFFFF) {
            const code_unit: u16 = @intCast(cp);
            try appendHexByte(allocator, out, @intCast(code_unit & 0xFF), wrote_any);
            try appendHexByte(allocator, out, @intCast((code_unit >> 8) & 0xFF), true);
            wrote_any = true;
        } else {
            const adj = cp - 0x10000;
            const high: u16 = @intCast(0xD800 + (adj >> 10));
            const low: u16 = @intCast(0xDC00 + (adj & 0x3FF));
            try appendHexByte(allocator, out, @intCast(high & 0xFF), wrote_any);
            try appendHexByte(allocator, out, @intCast((high >> 8) & 0xFF), true);
            try appendHexByte(allocator, out, @intCast(low & 0xFF), true);
            try appendHexByte(allocator, out, @intCast((low >> 8) & 0xFF), true);
            wrote_any = true;
        }
    }
    // Trailing UTF-16LE NUL terminator.
    try appendHexByte(allocator, out, 0x00, wrote_any);
    try appendHexByte(allocator, out, 0x00, true);
    return true;
}

fn appendRegValueName(allocator: std.mem.Allocator, out: *std.ArrayList(u8), value_name: []const u8) !void {
    if (value_name.len == 0) {
        try out.append(allocator, '@');
    } else {
        try appendEscapedRegString(allocator, out, value_name);
    }
}

const KeyGroup = struct {
    full_path: []u8,
    lines: std.ArrayList([]u8) = .empty,

    fn deinit(self: *KeyGroup, allocator: std.mem.Allocator) void {
        allocator.free(self.full_path);
        for (self.lines.items) |l| allocator.free(l);
        self.lines.deinit(allocator);
    }
};

fn findOrCreateKeyGroup(
    allocator: std.mem.Allocator,
    groups: *std.ArrayList(KeyGroup),
    full_path: []const u8,
) !*KeyGroup {
    for (groups.items) |*g| {
        if (std.ascii.eqlIgnoreCase(g.full_path, full_path)) return g;
    }
    const path_dup = try allocator.dupe(u8, full_path);
    errdefer allocator.free(path_dup);
    try groups.append(allocator, .{ .full_path = path_dup });
    return &groups.items[groups.items.len - 1];
}

pub fn emitRegFile(allocator: std.mem.Allocator, plan: *const InstallPlan) ![]u8 {
    var groups: std.ArrayList(KeyGroup) = .empty;
    defer {
        for (groups.items) |*g| g.deinit(allocator);
        groups.deinit(allocator);
    }

    var key_deletions: std.ArrayList([]u8) = .empty;
    defer {
        for (key_deletions.items) |d| allocator.free(d);
        key_deletions.deinit(allocator);
    }

    // 1. Collect AddReg entries grouped by registry key path.
    for (plan.add_reg.items) |*entry| {
        const full_path = if (entry.subkey.len > 0)
            try std.fmt.allocPrint(allocator, "{s}\\{s}", .{ entry.root.toFullRegPath(), entry.subkey })
        else
            try allocator.dupe(u8, entry.root.toFullRegPath());
        defer allocator.free(full_path);

        const group = try findOrCreateKeyGroup(allocator, &groups, full_path);

        var line_buf: std.ArrayList(u8) = .empty;
        errdefer line_buf.deinit(allocator);

        try appendRegValueName(allocator, &line_buf, entry.value_name);
        try line_buf.append(allocator, '=');

        switch (entry.value_type) {
            .sz, .noclobber => {
                try appendEscapedRegString(allocator, &line_buf, entry.string_data);
            },
            .dword => {
                const dw_str = try std.fmt.allocPrint(allocator, "dword:{x:0>8}", .{entry.dword_data});
                defer allocator.free(dw_str);
                try line_buf.appendSlice(allocator, dw_str);
            },
            .binary => {
                try line_buf.appendSlice(allocator, "hex:");
                for (entry.binary_data, 0..) |b, idx| {
                    try appendHexByte(allocator, &line_buf, b, idx > 0);
                }
            },
            .expand_sz => {
                try line_buf.appendSlice(allocator, "hex(2):");
                _ = try appendUtf16LeHex(allocator, &line_buf, entry.string_data, false);
            },
            .multi_sz => {
                try line_buf.appendSlice(allocator, "hex(7):");
                var wrote = false;
                for (entry.multi_sz_data) |item| {
                    wrote = try appendUtf16LeHex(allocator, &line_buf, item, wrote);
                }
                // Final terminating UTF-16LE NUL for REG_MULTI_SZ.
                try appendHexByte(allocator, &line_buf, 0x00, wrote);
                try appendHexByte(allocator, &line_buf, 0x00, true);
            },
        }

        try group.lines.append(allocator, try line_buf.toOwnedSlice(allocator));
    }

    // 2. Collect DelReg entries.
    for (plan.del_reg.items) |*entry| {
        const full_path = if (entry.subkey.len > 0)
            try std.fmt.allocPrint(allocator, "{s}\\{s}", .{ entry.root.toFullRegPath(), entry.subkey })
        else
            try allocator.dupe(u8, entry.root.toFullRegPath());
        defer allocator.free(full_path);

        if (entry.value_name) |vn| {
            const group = try findOrCreateKeyGroup(allocator, &groups, full_path);
            var line_buf: std.ArrayList(u8) = .empty;
            errdefer line_buf.deinit(allocator);
            try appendRegValueName(allocator, &line_buf, vn);
            try line_buf.appendSlice(allocator, "=-");
            try group.lines.append(allocator, try line_buf.toOwnedSlice(allocator));
        } else {
            try key_deletions.append(allocator, try allocator.dupe(u8, full_path));
        }
    }

    // 3. Emit Service definitions into HKLM\System\CurrentControlSet\Services\<Name>.
    for (plan.services.items) |*svc| {
        const full_path = try std.fmt.allocPrint(allocator, "HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Services\\{s}", .{svc.name});
        defer allocator.free(full_path);
        const group = try findOrCreateKeyGroup(allocator, &groups, full_path);

        if (svc.display_name.len > 0) {
            var lb: std.ArrayList(u8) = .empty;
            errdefer lb.deinit(allocator);
            try lb.appendSlice(allocator, "\"DisplayName\"=");
            try appendEscapedRegString(allocator, &lb, svc.display_name);
            try group.lines.append(allocator, try lb.toOwnedSlice(allocator));
        }
        if (svc.description.len > 0) {
            var lb: std.ArrayList(u8) = .empty;
            errdefer lb.deinit(allocator);
            try lb.appendSlice(allocator, "\"Description\"=");
            try appendEscapedRegString(allocator, &lb, svc.description);
            try group.lines.append(allocator, try lb.toOwnedSlice(allocator));
        }
        if (svc.service_binary.len > 0) {
            var lb: std.ArrayList(u8) = .empty;
            errdefer lb.deinit(allocator);
            try lb.appendSlice(allocator, "\"ImagePath\"=hex(2):");
            _ = try appendUtf16LeHex(allocator, &lb, svc.service_binary, false);
            try group.lines.append(allocator, try lb.toOwnedSlice(allocator));
        }
        try group.lines.append(allocator, try std.fmt.allocPrint(allocator, "\"Type\"=dword:{x:0>8}", .{svc.service_type}));
        try group.lines.append(allocator, try std.fmt.allocPrint(allocator, "\"Start\"=dword:{x:0>8}", .{svc.start_type}));
        try group.lines.append(allocator, try std.fmt.allocPrint(allocator, "\"ErrorControl\"=dword:{x:0>8}", .{svc.error_control}));

        if (svc.load_order_group.len > 0) {
            var lb: std.ArrayList(u8) = .empty;
            errdefer lb.deinit(allocator);
            try lb.appendSlice(allocator, "\"Group\"=");
            try appendEscapedRegString(allocator, &lb, svc.load_order_group);
            try group.lines.append(allocator, try lb.toOwnedSlice(allocator));
        }
        if (svc.dependencies.len > 0) {
            var lb: std.ArrayList(u8) = .empty;
            errdefer lb.deinit(allocator);
            try lb.appendSlice(allocator, "\"DependOnService\"=hex(7):");
            var wrote = false;
            for (svc.dependencies) |dep| {
                wrote = try appendUtf16LeHex(allocator, &lb, dep, wrote);
            }
            try appendHexByte(allocator, &lb, 0x00, wrote);
            try appendHexByte(allocator, &lb, 0x00, true);
            try group.lines.append(allocator, try lb.toOwnedSlice(allocator));
        }
        if (svc.start_name.len > 0) {
            var lb: std.ArrayList(u8) = .empty;
            errdefer lb.deinit(allocator);
            try lb.appendSlice(allocator, "\"ObjectName\"=");
            try appendEscapedRegString(allocator, &lb, svc.start_name);
            try group.lines.append(allocator, try lb.toOwnedSlice(allocator));
        }
    }

    // 4. Serialize final Windows Registry Editor Version 5.00 text.
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator, "Windows Registry Editor Version 5.00\n\n");

    for (key_deletions.items) |del_path| {
        try out.appendSlice(allocator, "[-");
        try out.appendSlice(allocator, del_path);
        try out.appendSlice(allocator, "]\n\n");
    }

    for (groups.items) |*group| {
        try out.append(allocator, '[');
        try out.appendSlice(allocator, group.full_path);
        try out.appendSlice(allocator, "]\n");
        for (group.lines.items) |line| {
            try out.appendSlice(allocator, line);
            try out.append(allocator, '\n');
        }
        try out.append(allocator, '\n');
    }

    return try out.toOwnedSlice(allocator);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "decodeAddRegFlags decodes all standard Windows SetupAPI registry types" {
    try std.testing.expectEqual(RegValueType.sz, decodeAddRegFlags(0x00000000));
    try std.testing.expectEqual(RegValueType.binary, decodeAddRegFlags(0x00000001));
    try std.testing.expectEqual(RegValueType.noclobber, decodeAddRegFlags(0x00000002));
    try std.testing.expectEqual(RegValueType.multi_sz, decodeAddRegFlags(0x00010000));
    try std.testing.expectEqual(RegValueType.dword, decodeAddRegFlags(0x00010001));
    try std.testing.expectEqual(RegValueType.expand_sz, decodeAddRegFlags(0x00020000));
}

test "DEFAULT_VODKA_INF parses cleanly and expands Strings and DIRIDs" {
    const allocator = std.testing.allocator;
    var doc = try InfDocument.parse(allocator, DEFAULT_VODKA_INF);
    defer doc.deinit();

    // Verify [Version] and [Strings] sections
    const ver = doc.findSection("Version") orelse return error.MissingVersionSection;
    try std.testing.expect(ver.lines.items.len >= 3);
    try std.testing.expectEqualStrings("Vodka Compatibility Runtime", doc.getString("ProductName").?);
    try std.testing.expectEqualStrings("buntatoes", doc.getString("Provider").?);

    // Verify DIRID and %String% expansion, plus preservation of runtime %ENV% tokens
    const expanded_sys = try doc.expandMacros(allocator, "%11%\\vodka-dbg.exe --auto %ld %ld");
    defer allocator.free(expanded_sys);
    try std.testing.expectEqualStrings("C:\\windows\\system32\\vodka-dbg.exe --auto %ld %ld", expanded_sys);

    const expanded_wow = try doc.expandMacros(allocator, "%16425%;%16426%;%16422%;%ProductName%");
    defer allocator.free(expanded_wow);
    try std.testing.expectEqualStrings(
        "C:\\windows\\syswow64;C:\\Program Files (x86);C:\\Program Files;Vodka Compatibility Runtime",
        expanded_wow,
    );

    const preserved_env = try doc.expandMacros(allocator, "%SystemRoot%\\system32;%USERPROFILE%\\Desktop");
    defer allocator.free(preserved_env);
    try std.testing.expectEqualStrings("%SystemRoot%\\system32;%USERPROFILE%\\Desktop", preserved_env);

    const escaped_pct = try doc.expandMacros(allocator, "100%% %12%\\ndis.sys");
    defer allocator.free(escaped_pct);
    try std.testing.expectEqualStrings("100% C:\\windows\\system32\\drivers\\ndis.sys", escaped_pct);
}

test "DEFAULT_VODKA_INF compiles complete InstallPlan across ntamd64, ntx86, and ntarm64" {
    const allocator = std.testing.allocator;
    var doc = try InfDocument.parse(allocator, DEFAULT_VODKA_INF);
    defer doc.deinit();

    const archs = [_]Arch{ .ntamd64, .ntx86, .ntarm64 };
    for (archs) |arch| {
        var plan = try doc.compileInstallPlan(allocator, arch);
        defer plan.deinit(allocator);

        // Must produce rich registry entries, all 19 core services, and all 16 core DLL registrations
        try std.testing.expect(plan.add_reg.items.len >= 150);
        try std.testing.expectEqual(@as(usize, 19), plan.services.items.len);
        try std.testing.expectEqual(@as(usize, 16), plan.register_dlls.items.len);

        // Verify architecture-specific VC++ runtime and PROCESSOR_ARCHITECTURE entries
        var found_vc = false;
        var found_arch_env = false;
        var found_protonxr = false;
        var found_vulkan_icd = false;
        const expected_vc_subkey = switch (arch) {
            .ntamd64 => "Software\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\x64",
            .ntx86 => "Software\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\x86",
            .ntarm64 => "Software\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\arm64",
        };
        const expected_arch_str = switch (arch) {
            .ntamd64 => "AMD64",
            .ntx86 => "x86",
            .ntarm64 => "ARM64",
        };

        for (plan.add_reg.items) |*e| {
            if (std.ascii.eqlIgnoreCase(e.subkey, expected_vc_subkey) and
                std.ascii.eqlIgnoreCase(e.value_name, "Installed"))
            {
                try std.testing.expectEqual(RegValueType.dword, e.value_type);
                try std.testing.expectEqual(@as(u32, 1), e.dword_data);
                found_vc = true;
            }
            if (std.ascii.eqlIgnoreCase(e.subkey, "System\\CurrentControlSet\\Control\\Session Manager\\Environment") and
                std.ascii.eqlIgnoreCase(e.value_name, "PROCESSOR_ARCHITECTURE") and
                std.mem.eql(u8, e.string_data, expected_arch_str))
            {
                found_arch_env = true;
            }
            if (std.ascii.eqlIgnoreCase(e.subkey, "Software\\Vodka\\ProtonXR") and
                std.ascii.eqlIgnoreCase(e.value_name, "VulkanVersion"))
            {
                try std.testing.expectEqualStrings("1.4", e.string_data);
                found_protonxr = true;
            }
            if (std.ascii.eqlIgnoreCase(e.subkey, "Software\\Khronos\\Vulkan\\Drivers") and
                std.mem.eql(u8, e.value_name, "C:\\windows\\system32\\vodka_vulkan_icd.json"))
            {
                found_vulkan_icd = true;
            }
        }
        try std.testing.expect(found_vc);
        try std.testing.expect(found_arch_env);
        try std.testing.expect(found_protonxr);
        try std.testing.expect(found_vulkan_icd);

        // Verify RpcSs service binary was expanded via %11%
        var found_rpcss = false;
        for (plan.services.items) |*svc| {
            if (std.mem.eql(u8, svc.name, "RpcSs")) {
                try std.testing.expectEqualStrings("C:\\windows\\system32\\rpcss.exe", svc.service_binary);
                try std.testing.expectEqual(@as(u32, 0x20), svc.service_type);
                try std.testing.expectEqual(@as(u32, 2), svc.start_type);
                found_rpcss = true;
            }
        }
        try std.testing.expect(found_rpcss);

        // Verify RegisterDlls entries expanded %11% -> C:\windows\system32
        var found_vulkan_dll = false;
        for (plan.register_dlls.items) |*rd| {
            if (std.mem.eql(u8, rd.filename, "vulkan-1.dll")) {
                try std.testing.expectEqualStrings("C:\\windows\\system32", rd.dir_path);
                try std.testing.expectEqual(@as(u32, 1), rd.flags);
                found_vulkan_dll = true;
            }
        }
        try std.testing.expect(found_vulkan_dll);
    }
}

test "emitRegFile serializes valid Windows Registry Editor Version 5.00 text" {
    const allocator = std.testing.allocator;
    var doc = try InfDocument.parse(allocator, DEFAULT_VODKA_INF);
    defer doc.deinit();

    var plan = try doc.compileInstallPlan(allocator, .ntamd64);
    defer plan.deinit(allocator);

    const reg_text = try emitRegFile(allocator, &plan);
    defer allocator.free(reg_text);

    try std.testing.expect(std.mem.startsWith(u8, reg_text, "Windows Registry Editor Version 5.00\n\n"));
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "[HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows NT\\CurrentVersion]\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "\"ProductName\"=\"Windows 10 Pro\"\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "\"CurrentMajorVersionNumber\"=dword:0000000a\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "\"CurrentBuildNumber\"=\"19045\"\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "[HKEY_LOCAL_MACHINE\\Software\\Vodka\\ProtonXR]\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "[HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Services\\RpcSs]\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "[HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Services\\MountMgr]\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "[HKEY_CLASSES_ROOT\\.exe]\n@=\"exefile\"\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "hex(2):") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "hex(7):") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "\"InstalledVersion\"=hex:00,00,00,09,00,00,00,00\n") != null);
}

test "DelReg and FLG_ADDREG_DELVAL emit registry key and value deletions" {
    const allocator = std.testing.allocator;
    const sample_inf =
        \\[Version]
        \\Signature="$CHICAGO$"
        \\
        \\[DefaultInstall.ntamd64]
        \\AddReg=TestAdd
        \\DelReg=TestDel
        \\
        \\[TestAdd]
        \\HKCU,"Software\Vodka\Test","Keep",0,"ok"
        \\HKCU,"Software\Vodka\Test","RemoveMe",0x00000004
        \\
        \\[TestDel]
        \\HKCU,"Software\Vodka\ObsoleteKey"
        \\HKCU,"Software\Vodka\Test","OldValue"
    ;

    var doc = try InfDocument.parse(allocator, sample_inf);
    defer doc.deinit();

    var plan = try doc.compileInstallPlan(allocator, .ntamd64);
    defer plan.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 1), plan.add_reg.items.len);
    try std.testing.expectEqual(@as(usize, 3), plan.del_reg.items.len);

    const reg_text = try emitRegFile(allocator, &plan);
    defer allocator.free(reg_text);

    try std.testing.expect(std.mem.indexOf(u8, reg_text, "[-HKEY_CURRENT_USER\\Software\\Vodka\\ObsoleteKey]\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "\"RemoveMe\"=-\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "\"OldValue\"=-\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, reg_text, "\"Keep\"=\"ok\"\n") != null);
}
