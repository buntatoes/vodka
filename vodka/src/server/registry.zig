// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Registry engine: hierarchical case-insensitive key/value store with
// text .reg hive loading and serialization.

const std = @import("std");
const obj_mod = @import("object.zig");

pub const RegType = enum(u32) {
    none = 0,
    sz = 1,
    expand_sz = 2,
    binary = 3,
    dword = 4,
    dword_big_endian = 5,
    link = 6,
    multi_sz = 7,
    qword = 11,
    _,
};

pub const RegValue = struct {
    name: []u16,
    reg_type: RegType,
    data: []u8,

    pub fn deinit(self: *RegValue, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.data);
    }
};

pub const RegKey = struct {
    allocator: std.mem.Allocator,
    name: []u16,
    subkeys: std.ArrayList(*RegKey) = .empty,
    values: std.ArrayList(RegValue) = .empty,
    dirty: bool = false,
    is_volatile: bool = false,

    pub fn create(allocator: std.mem.Allocator, name_utf8: []const u8) !*RegKey {
        const key = try allocator.create(RegKey);
        errdefer allocator.destroy(key);
        key.* = .{
            .allocator = allocator,
            .name = try obj_mod.utf8ToUtf16Alloc(allocator, name_utf8),
        };
        return key;
    }

    pub fn destroy(self: *RegKey) void {
        for (self.subkeys.items) |child| child.destroy();
        self.subkeys.deinit(self.allocator);
        for (self.values.items) |*v| v.deinit(self.allocator);
        self.values.deinit(self.allocator);
        self.allocator.free(self.name);
        self.allocator.destroy(self);
    }

    pub fn findSubkey(self: *const RegKey, name: []const u16) ?*RegKey {
        for (self.subkeys.items) |child| {
            if (obj_mod.utf16Eql(child.name, name, true)) return child;
        }
        return null;
    }

    pub fn openOrCreatePath(self: *RegKey, path_utf8: []const u8) !*RegKey {
        var cur = self;
        var it = std.mem.tokenizeScalar(u8, path_utf8, '\\');
        while (it.next()) |seg| {
            const seg16 = try obj_mod.utf8ToUtf16Alloc(self.allocator, seg);
            defer self.allocator.free(seg16);

            if (cur.findSubkey(seg16)) |existing| {
                cur = existing;
            } else {
                const child = try RegKey.create(self.allocator, seg);
                errdefer child.destroy();
                try cur.subkeys.append(self.allocator, child);
                cur.dirty = true;
                cur = child;
            }
        }
        return cur;
    }

    pub fn openPath(self: *const RegKey, path_utf8: []const u8) !?*RegKey {
        var cur: *const RegKey = self;
        var it = std.mem.tokenizeScalar(u8, path_utf8, '\\');
        while (it.next()) |seg| {
            const seg16 = try obj_mod.utf8ToUtf16Alloc(self.allocator, seg);
            defer self.allocator.free(seg16);
            cur = cur.findSubkey(seg16) orelse return null;
        }
        return @constCast(cur);
    }

    pub fn setValue(self: *RegKey, name_utf8: []const u8, reg_type: RegType, data: []const u8) !void {
        const name16 = try obj_mod.utf8ToUtf16Alloc(self.allocator, name_utf8);
        errdefer self.allocator.free(name16);
        const dup_data = try self.allocator.dupe(u8, data);
        errdefer self.allocator.free(dup_data);

        for (self.values.items) |*v| {
            if (obj_mod.utf16Eql(v.name, name16, true)) {
                self.allocator.free(name16);
                self.allocator.free(v.data);
                v.reg_type = reg_type;
                v.data = dup_data;
                self.dirty = true;
                return;
            }
        }

        try self.values.append(self.allocator, .{
            .name = name16,
            .reg_type = reg_type,
            .data = dup_data,
        });
        self.dirty = true;
    }

    pub fn getValue(self: *const RegKey, name_utf8: []const u8) !?*const RegValue {
        const name16 = try obj_mod.utf8ToUtf16Alloc(self.allocator, name_utf8);
        defer self.allocator.free(name16);
        for (self.values.items) |*v| {
            if (obj_mod.utf16Eql(v.name, name16, true)) return v;
        }
        return null;
    }

    pub fn deleteValue(self: *RegKey, name_utf8: []const u8) !bool {
        const name16 = try obj_mod.utf8ToUtf16Alloc(self.allocator, name_utf8);
        defer self.allocator.free(name16);
        for (self.values.items, 0..) |*v, idx| {
            if (obj_mod.utf16Eql(v.name, name16, true)) {
                v.deinit(self.allocator);
                _ = self.values.swapRemove(idx);
                self.dirty = true;
                return true;
            }
        }
        return false;
    }
};

pub const Registry = struct {
    allocator: std.mem.Allocator,
    root: *RegKey,

    pub fn init(allocator: std.mem.Allocator) !Registry {
        const root = try RegKey.create(allocator, "");
        errdefer root.destroy();
        // Pre-populate standard NT root hives.
        _ = try root.openOrCreatePath("Machine\\Software");
        _ = try root.openOrCreatePath("Machine\\System");
        _ = try root.openOrCreatePath("User\\.Default");
        return .{
            .allocator = allocator,
            .root = root,
        };
    }

    pub fn deinit(self: *Registry) void {
        self.root.destroy();
    }

    fn utf16ToUtf8Append(allocator: std.mem.Allocator, out: *std.ArrayList(u8), s16: []const u16) !void {
        for (s16) |ch| {
            var buf: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(ch, &buf) catch 1;
            try out.appendSlice(allocator, buf[0..n]);
        }
    }

    fn serializeKeyRecursive(
        allocator: std.mem.Allocator,
        out: *std.ArrayList(u8),
        key: *const RegKey,
        prefix: []const u8,
    ) !void {
        var key_name: std.ArrayList(u8) = .empty;
        defer key_name.deinit(allocator);
        try utf16ToUtf8Append(allocator, &key_name, key.name);

        const full_path = if (prefix.len == 0)
            try allocator.dupe(u8, key_name.items)
        else if (key_name.items.len == 0)
            try allocator.dupe(u8, prefix)
        else
            try std.fmt.allocPrint(allocator, "{s}\\{s}", .{ prefix, key_name.items });
        defer allocator.free(full_path);

        if (full_path.len > 0 and key.values.items.len > 0) {
            try out.append(allocator, '[');
            try out.appendSlice(allocator, full_path);
            try out.appendSlice(allocator, "]\n");
            for (key.values.items) |v| {
                var vname: std.ArrayList(u8) = .empty;
                defer vname.deinit(allocator);
                try utf16ToUtf8Append(allocator, &vname, v.name);
                try out.append(allocator, '"');
                try out.appendSlice(allocator, vname.items);
                try out.appendSlice(allocator, "\"=");
                switch (v.reg_type) {
                    .sz, .expand_sz => {
                        try out.append(allocator, '"');
                        try out.appendSlice(allocator, v.data);
                        try out.appendSlice(allocator, "\"\n");
                    },
                    .dword => {
                        const dw = if (v.data.len >= 4) std.mem.readInt(u32, v.data[0..4], .little) else 0;
                        const line = try std.fmt.allocPrint(allocator, "dword:{x:0>8}\n", .{dw});
                        defer allocator.free(line);
                        try out.appendSlice(allocator, line);
                    },
                    else => {
                        try out.appendSlice(allocator, "hex:");
                        for (v.data, 0..) |b, bi| {
                            if (bi > 0) try out.append(allocator, ',');
                            const hx = try std.fmt.allocPrint(allocator, "{x:0>2}", .{b});
                            defer allocator.free(hx);
                            try out.appendSlice(allocator, hx);
                        }
                        try out.append(allocator, '\n');
                    },
                }
            }
            try out.append(allocator, '\n');
        }

        for (key.subkeys.items) |child| {
            try serializeKeyRecursive(allocator, out, child, full_path);
        }
    }

    pub fn serializeRegText(self: *const Registry, allocator: std.mem.Allocator) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(allocator);
        try out.appendSlice(allocator, "VODKA REGISTRY Version 2\n\n");
        try serializeKeyRecursive(allocator, &out, self.root, "");
        return try out.toOwnedSlice(allocator);
    }

    pub fn loadRegText(self: *Registry, text: []const u8) !usize {
        var cur_key: ?*RegKey = null;
        var loaded: usize = 0;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len == 0 or line[0] == ';' or std.mem.startsWith(u8, line, "VODKA REGISTRY") or std.mem.startsWith(u8, line, "REGEDIT4")) continue;

            if (line[0] == '[') {
                const close = std.mem.lastIndexOfScalar(u8, line, ']') orelse continue;
                const kpath = line[1..close];
                cur_key = try self.root.openOrCreatePath(kpath);
                continue;
            }
            if (line[0] == '"' and cur_key != null) {
                const eq = std.mem.indexOf(u8, line, "\"=") orelse continue;
                const name = line[1..eq];
                const rhs = line[eq + 2 ..];
                if (rhs.len >= 2 and rhs[0] == '"' and rhs[rhs.len - 1] == '"') {
                    try cur_key.?.setValue(name, .sz, rhs[1 .. rhs.len - 1]);
                    loaded += 1;
                } else if (std.mem.startsWith(u8, rhs, "dword:")) {
                    const dw = std.fmt.parseInt(u32, rhs[6..], 16) catch continue;
                    const bytes = std.mem.toBytes(dw);
                    try cur_key.?.setValue(name, .dword, &bytes);
                    loaded += 1;
                }
            }
        }
        return loaded;
    }
};

test "Registry hierarchical path creation, case-insensitive lookup, and value CRUD" {
    const allocator = std.testing.allocator;
    var reg = try Registry.init(allocator);
    defer reg.deinit();

    const key = try reg.root.openOrCreatePath("Machine\\Software\\Vodka\\Config");
    try key.setValue("Engine", .sz, "Zig");
    const dw = std.mem.toBytes(@as(u32, 1));
    try key.setValue("NtSync", .dword, &dw);

    const found_key = (try reg.root.openPath("machine\\software\\vodka\\config")).?;
    const val = (try found_key.getValue("engine")).?;
    try std.testing.expectEqual(RegType.sz, val.reg_type);
    try std.testing.expectEqualStrings("Zig", val.data);

    try found_key.setValue("ENGINE", .sz, "Vodka-Zig");
    const updated = (try found_key.getValue("Engine")).?;
    try std.testing.expectEqualStrings("Vodka-Zig", updated.data);

    // Round-trip .reg serialization and reload
    const serialized = try reg.serializeRegText(allocator);
    defer allocator.free(serialized);

    var reg2 = try Registry.init(allocator);
    defer reg2.deinit();
    const count = try reg2.loadRegText(serialized);
    try std.testing.expectEqual(@as(usize, 2), count);
    const k2 = (try reg2.root.openPath("Machine\\Software\\Vodka\\Config")).?;
    try std.testing.expectEqualStrings("Vodka-Zig", (try k2.getValue("Engine")).?.data);

    try std.testing.expect(try found_key.deleteValue("NtSync"));
    try std.testing.expect((try found_key.getValue("NtSync")) == null);
}
