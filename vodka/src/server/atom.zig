// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Win32 Global & Local Atom Table: integer atoms (0x0001..0xBFFF),
// string atoms (0xC000..0xFFFF), reference counting, pinned atoms, and
// case-insensitive UTF-16LE lookup.
// Every name in the Shelby ledger gets a permanent, case-insensitive 16-bit atom.

const std = @import("std");
const obj_mod = @import("object.zig");

pub const Atom = u16;

pub const MIN_INT_ATOM: Atom = 0x0001;
pub const MAX_INT_ATOM: Atom = 0xBFFF;
pub const MIN_STRING_ATOM: Atom = 0xC000;
pub const MAX_STRING_ATOM: Atom = 0xFFFF;
pub const MAX_ATOM_NAME_CHARS: usize = 255;

pub const AtomError = error{
    InvalidAtom,
    AtomNotFound,
    AtomNameTooLong,
    AtomTableFull,
    BufferTooSmall,
    OutOfMemory,
};

pub const AtomEntry = struct {
    name: ?[]u16 = null,
    refcount: u32 = 0,
    pinned: bool = false,
};

pub inline fn isIntegerAtom(atom: Atom) bool {
    return atom >= MIN_INT_ATOM and atom <= MAX_INT_ATOM;
}

pub inline fn isStringAtom(atom: Atom) bool {
    return atom >= MIN_STRING_ATOM;
}

/// Parse a Win32 integer atom string of the form "#12345" (decimal, 1..49151).
pub fn parseIntegerAtomString(name: []const u16) ?Atom {
    if (name.len < 2 or name[0] != '#') return null;
    var value: u32 = 0;
    for (name[1..]) |ch| {
        if (ch < '0' or ch > '9') return null;
        value = value * 10 + (ch - '0');
        if (value > MAX_INT_ATOM) return null;
    }
    if (value < MIN_INT_ATOM) return null;
    return @intCast(value);
}

pub const AtomTable = struct {
    allocator: std.mem.Allocator,
    entries: std.ArrayList(AtomEntry) = .empty,

    pub fn init(allocator: std.mem.Allocator) AtomTable {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *AtomTable) void {
        for (self.entries.items) |entry| {
            if (entry.name) |n| self.allocator.free(n);
        }
        self.entries.deinit(self.allocator);
    }

    pub fn addAtom(self: *AtomTable, name: []const u16) AtomError!Atom {
        if (name.len == 0) return error.InvalidAtom;
        if (name.len > MAX_ATOM_NAME_CHARS) return error.AtomNameTooLong;

        if (parseIntegerAtomString(name)) |int_atom| {
            return int_atom;
        }

        // Case-insensitive lookup for an existing string atom
        var free_idx: ?usize = null;
        for (self.entries.items, 0..) |*entry, idx| {
            if (entry.name) |existing| {
                if (obj_mod.utf16Eql(existing, name, true)) {
                    if (!entry.pinned and entry.refcount < std.math.maxInt(u32)) {
                        entry.refcount += 1;
                    }
                    return @intCast(MIN_STRING_ATOM + idx);
                }
            } else if (free_idx == null) {
                free_idx = idx;
            }
        }

        const slot_idx = free_idx orelse blk: {
            const idx = self.entries.items.len;
            if (idx > (MAX_STRING_ATOM - MIN_STRING_ATOM)) return error.AtomTableFull;
            try self.entries.append(self.allocator, .{});
            break :blk idx;
        };

        const dup = try self.allocator.dupe(u16, name);
        self.entries.items[slot_idx] = .{
            .name = dup,
            .refcount = 1,
            .pinned = false,
        };
        return @intCast(MIN_STRING_ATOM + slot_idx);
    }

    pub fn addAtomUtf8(self: *AtomTable, utf8: []const u8) !Atom {
        const w = try obj_mod.utf8ToUtf16Alloc(self.allocator, utf8);
        defer self.allocator.free(w);
        return try self.addAtom(w);
    }

    pub fn findAtom(self: *const AtomTable, name: []const u16) AtomError!Atom {
        if (name.len == 0) return error.InvalidAtom;
        if (name.len > MAX_ATOM_NAME_CHARS) return error.AtomNameTooLong;

        if (parseIntegerAtomString(name)) |int_atom| {
            return int_atom;
        }

        for (self.entries.items, 0..) |entry, idx| {
            if (entry.name) |existing| {
                if (obj_mod.utf16Eql(existing, name, true)) {
                    return @intCast(MIN_STRING_ATOM + idx);
                }
            }
        }
        return error.AtomNotFound;
    }

    pub fn findAtomUtf8(self: *const AtomTable, utf8: []const u8) !Atom {
        const w = try obj_mod.utf8ToUtf16Alloc(self.allocator, utf8);
        defer self.allocator.free(w);
        return try self.findAtom(w);
    }

    pub fn pinAtom(self: *AtomTable, atom: Atom) AtomError!void {
        if (isIntegerAtom(atom)) return;
        if (!isStringAtom(atom)) return error.InvalidAtom;
        const idx: usize = atom - MIN_STRING_ATOM;
        if (idx >= self.entries.items.len or self.entries.items[idx].name == null) {
            return error.AtomNotFound;
        }
        self.entries.items[idx].pinned = true;
    }

    pub fn deleteAtom(self: *AtomTable, atom: Atom) AtomError!void {
        if (atom == 0) return error.InvalidAtom;
        if (isIntegerAtom(atom)) return; // Integer atoms are immutable no-ops

        const idx: usize = atom - MIN_STRING_ATOM;
        if (idx >= self.entries.items.len) return error.AtomNotFound;
        const entry = &self.entries.items[idx];
        const name = entry.name orelse return error.AtomNotFound;

        if (entry.pinned) return;
        if (entry.refcount > 1) {
            entry.refcount -= 1;
            return;
        }
        self.allocator.free(name);
        entry.* = .{};
    }

    pub fn getAtomName(self: *const AtomTable, atom: Atom, out: []u16) AtomError!usize {
        if (atom == 0) return error.InvalidAtom;
        if (isIntegerAtom(atom)) {
            var ascii_buf: [16]u8 = undefined;
            const formatted = std.fmt.bufPrint(&ascii_buf, "#{d}", .{atom}) catch return error.BufferTooSmall;
            if (out.len < formatted.len) return error.BufferTooSmall;
            for (formatted, 0..) |b, i| out[i] = b;
            return formatted.len;
        }

        const idx: usize = atom - MIN_STRING_ATOM;
        if (idx >= self.entries.items.len) return error.AtomNotFound;
        const name = self.entries.items[idx].name orelse return error.AtomNotFound;
        if (out.len < name.len) return error.BufferTooSmall;
        @memcpy(out[0..name.len], name);
        return name.len;
    }

    pub fn getRefCount(self: *const AtomTable, atom: Atom) ?u32 {
        if (!isStringAtom(atom)) return null;
        const idx: usize = atom - MIN_STRING_ATOM;
        if (idx >= self.entries.items.len or self.entries.items[idx].name == null) return null;
        return self.entries.items[idx].refcount;
    }

    pub fn activeStringAtomCount(self: *const AtomTable) usize {
        var count: usize = 0;
        for (self.entries.items) |e| {
            if (e.name != null) count += 1;
        }
        return count;
    }
};

test "AtomTable integer atoms, case-insensitive string atoms, refcounting, and deletion" {
    const allocator = std.testing.allocator;
    var table = AtomTable.init(allocator);
    defer table.deinit();

    // Integer atoms
    const int_a = try table.addAtomUtf8("#32770");
    try std.testing.expectEqual(@as(Atom, 32770), int_a);
    try std.testing.expect(isIntegerAtom(int_a));
    try std.testing.expectEqual(int_a, try table.findAtomUtf8("#32770"));

    var name_buf: [64]u16 = undefined;
    const int_len = try table.getAtomName(int_a, &name_buf);
    const expected_int = try obj_mod.utf8ToUtf16Alloc(allocator, "#32770");
    defer allocator.free(expected_int);
    try std.testing.expectEqualSlices(u16, expected_int, name_buf[0..int_len]);

    // String atoms: case-insensitive deduplication & refcount
    const a1 = try table.addAtomUtf8("VodkaWindowClass");
    try std.testing.expectEqual(MIN_STRING_ATOM, a1);
    try std.testing.expectEqual(@as(u32, 1), table.getRefCount(a1).?);

    const a2 = try table.addAtomUtf8("vodkawindowclass");
    try std.testing.expectEqual(a1, a2);
    try std.testing.expectEqual(@as(u32, 2), table.getRefCount(a1).?);
    try std.testing.expectEqual(a1, try table.findAtomUtf8("VODKAWINDOWCLASS"));

    // Name retrieval preserves original casing
    const got_len = try table.getAtomName(a1, &name_buf);
    const expected_str = try obj_mod.utf8ToUtf16Alloc(allocator, "VodkaWindowClass");
    defer allocator.free(expected_str);
    try std.testing.expectEqualSlices(u16, expected_str, name_buf[0..got_len]);

    // Delete decrements refcount, frees at zero, and slot gets reused
    try table.deleteAtom(a1);
    try std.testing.expectEqual(@as(u32, 1), table.getRefCount(a1).?);
    try table.deleteAtom(a1);
    try std.testing.expectError(error.AtomNotFound, table.findAtomUtf8("VodkaWindowClass"));
    try std.testing.expectEqual(@as(usize, 0), table.activeStringAtomCount());

    const reused = try table.addAtomUtf8("Static");
    try std.testing.expectEqual(MIN_STRING_ATOM, reused);
    try table.pinAtom(reused);
    try table.deleteAtom(reused);
    try std.testing.expectEqual(reused, try table.findAtomUtf8("static"));
}
