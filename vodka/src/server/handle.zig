// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT per-process handle table.
// Implements NT's exact handle numbering (multiples of 4 starting at 0x0004),
// access rights validation, inheritance, close protection, and global handle encoding.

const std = @import("std");
const obj_mod = @import("object.zig");
const Object = obj_mod.Object;
const ObjectType = obj_mod.ObjectType;

pub const Handle = u32;

pub const HANDLE_FLAG_INHERIT: u32 = 0x00000001;
pub const HANDLE_FLAG_PROTECT_FROM_CLOSE: u32 = 0x00000002;

pub const DUPLICATE_CLOSE_SOURCE: u32 = 0x00000001;
pub const DUPLICATE_SAME_ACCESS: u32 = 0x00000002;

const RESERVED_SHIFT: u5 = 26;
const RESERVED_INHERIT: u32 = HANDLE_FLAG_INHERIT << RESERVED_SHIFT;
const RESERVED_CLOSE_PROTECT: u32 = HANDLE_FLAG_PROTECT_FROM_CLOSE << RESERVED_SHIFT;
const RESERVED_ALL: u32 = RESERVED_INHERIT | RESERVED_CLOSE_PROTECT;

pub const MAX_HANDLE_ENTRIES: usize = 0x00ffffff;
pub const HANDLE_OBFUSCATOR: u32 = 0x544a4def;

pub inline fn indexToHandle(index: usize) Handle {
    return @intCast((index + 1) << 2);
}

pub inline fn handleToIndex(handle: Handle) ?usize {
    if (handle == 0 or (handle & 3) != 0) return null;
    return @intCast((handle >> 2) - 1);
}

pub inline fn handleLocalToGlobal(handle: Handle) Handle {
    if (handle == 0) return 0;
    return handle ^ HANDLE_OBFUSCATOR;
}

pub inline fn handleGlobalToLocal(handle: Handle) Handle {
    return handle ^ HANDLE_OBFUSCATOR;
}

pub inline fn handleIsGlobal(handle: Handle) bool {
    return (handle ^ HANDLE_OBFUSCATOR) <= (MAX_HANDLE_ENTRIES << 2);
}

pub const Entry = struct {
    ptr: ?*Object = null,
    access: u32 = 0,
};

pub const HandleError = error{
    InvalidHandle,
    AccessDenied,
    TypeMismatch,
    NotClosable,
    TableFull,
    OutOfMemory,
};

pub const HandleTable = struct {
    allocator: std.mem.Allocator,
    entries: std.ArrayList(Entry) = .empty,
    first_free: usize = 0,

    pub fn init(allocator: std.mem.Allocator) HandleTable {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *HandleTable) void {
        for (self.entries.items) |*e| {
            if (e.ptr) |obj| {
                obj.handle_count -= 1;
                obj.release();
                e.ptr = null;
            }
        }
        self.entries.deinit(self.allocator);
    }

    pub fn allocHandle(self: *HandleTable, obj: *Object, access: u32, flags: u32) HandleError!Handle {
        var idx = self.first_free;
        while (idx < self.entries.items.len and self.entries.items[idx].ptr != null) : (idx += 1) {}

        if (idx >= MAX_HANDLE_ENTRIES) return error.TableFull;

        if (idx == self.entries.items.len) {
            try self.entries.append(self.allocator, .{});
        }

        var encoded_access = access & ~RESERVED_ALL;
        if ((flags & HANDLE_FLAG_INHERIT) != 0) encoded_access |= RESERVED_INHERIT;
        if ((flags & HANDLE_FLAG_PROTECT_FROM_CLOSE) != 0) encoded_access |= RESERVED_CLOSE_PROTECT;

        obj.handle_count += 1;
        self.entries.items[idx] = .{
            .ptr = obj.grab(),
            .access = encoded_access,
        };
        self.first_free = idx + 1;
        return indexToHandle(idx);
    }

    pub fn getEntry(self: *const HandleTable, handle: Handle) ?Entry {
        const idx = handleToIndex(handle) orelse return null;
        if (idx >= self.entries.items.len) return null;
        const entry = self.entries.items[idx];
        if (entry.ptr == null) return null;
        return entry;
    }

    pub fn getObject(
        self: *const HandleTable,
        handle: Handle,
        required_access: u32,
        expected_type: ?ObjectType,
    ) HandleError!*Object {
        const entry = self.getEntry(handle) orelse return error.InvalidHandle;
        const obj = entry.ptr.?;
        if (expected_type) |et| {
            if (obj.kind != et) return error.TypeMismatch;
        }
        if ((entry.access & required_access) != required_access) {
            return error.AccessDenied;
        }
        return obj;
    }

    pub fn getHandleFlags(self: *const HandleTable, handle: Handle) HandleError!u32 {
        const entry = self.getEntry(handle) orelse return error.InvalidHandle;
        return (entry.access & RESERVED_ALL) >> RESERVED_SHIFT;
    }

    pub fn setHandleFlags(self: *HandleTable, handle: Handle, mask: u32, flags: u32) HandleError!void {
        const idx = handleToIndex(handle) orelse return error.InvalidHandle;
        if (idx >= self.entries.items.len or self.entries.items[idx].ptr == null) {
            return error.InvalidHandle;
        }
        const shifted_mask = (mask & (HANDLE_FLAG_INHERIT | HANDLE_FLAG_PROTECT_FROM_CLOSE)) << RESERVED_SHIFT;
        const shifted_flags = (flags & (HANDLE_FLAG_INHERIT | HANDLE_FLAG_PROTECT_FROM_CLOSE)) << RESERVED_SHIFT;
        self.entries.items[idx].access = (self.entries.items[idx].access & ~shifted_mask) | (shifted_flags & shifted_mask);
    }

    pub fn closeHandle(self: *HandleTable, handle: Handle) HandleError!void {
        const idx = handleToIndex(handle) orelse return error.InvalidHandle;
        if (idx >= self.entries.items.len) return error.InvalidHandle;
        const entry = &self.entries.items[idx];
        const obj = entry.ptr orelse return error.InvalidHandle;
        if ((entry.access & RESERVED_CLOSE_PROTECT) != 0) return error.NotClosable;

        entry.ptr = null;
        entry.access = 0;
        if (idx < self.first_free) self.first_free = idx;
        obj.handle_count -= 1;
        obj.release();
    }

    pub fn duplicateHandle(
        src: *HandleTable,
        handle: Handle,
        dst: *HandleTable,
        desired_access: u32,
        flags: u32,
        options: u32,
    ) HandleError!Handle {
        const entry = src.getEntry(handle) orelse return error.InvalidHandle;
        const obj = entry.ptr.?;
        const new_access = if ((options & DUPLICATE_SAME_ACCESS) != 0)
            entry.access & ~RESERVED_ALL
        else
            desired_access & ~RESERVED_ALL;

        const new_handle = try dst.allocHandle(obj, new_access, flags);
        if ((options & DUPLICATE_CLOSE_SOURCE) != 0) {
            src.closeHandle(handle) catch {};
        }
        return new_handle;
    }

    pub fn copyInheritableFrom(self: *HandleTable, parent: *const HandleTable) HandleError!void {
        for (parent.entries.items) |entry| {
            if (entry.ptr) |obj| {
                if ((entry.access & RESERVED_INHERIT) != 0) {
                    _ = try self.allocHandle(obj, entry.access & ~RESERVED_ALL, HANDLE_FLAG_INHERIT);
                }
            }
        }
    }
};

test "HandleTable NT numbering, access checks, protection, duplication, and inheritance" {
    const allocator = std.testing.allocator;
    var parent = HandleTable.init(allocator);
    defer parent.deinit();
    var child = HandleTable.init(allocator);
    defer child.deinit();

    const ev = try Object.create(allocator, .event, null, null);
    defer ev.release();

    const h1 = try parent.allocHandle(ev, 0x001f0003, HANDLE_FLAG_INHERIT);
    try std.testing.expectEqual(@as(Handle, 0x0004), h1);
    try std.testing.expectEqual(@as(u32, 2), ev.refcount);
    try std.testing.expectEqual(@as(u32, 1), ev.handle_count);

    try std.testing.expectEqual(ev, try parent.getObject(h1, 0x0002, .event));
    try std.testing.expectError(error.TypeMismatch, parent.getObject(h1, 0x0002, .mutex));
    try std.testing.expectError(error.AccessDenied, parent.getObject(h1, 0x00800000, .event));

    // Close protection
    try parent.setHandleFlags(h1, HANDLE_FLAG_PROTECT_FROM_CLOSE, HANDLE_FLAG_PROTECT_FROM_CLOSE);
    try std.testing.expectError(error.NotClosable, parent.closeHandle(h1));
    try parent.setHandleFlags(h1, HANDLE_FLAG_PROTECT_FROM_CLOSE, 0);

    // Inheritance into child
    try child.copyInheritableFrom(&parent);
    try std.testing.expectEqual(ev, try child.getObject(0x0004, 0x0002, .event));

    // Duplicate + close source
    const h2 = try parent.duplicateHandle(h1, &child, 0, 0, DUPLICATE_SAME_ACCESS | DUPLICATE_CLOSE_SOURCE);
    try std.testing.expectEqual(@as(Handle, 0x0008), h2);
    try std.testing.expectError(error.InvalidHandle, parent.getObject(h1, 0, null));

    // Global handle roundtrip
    const g = handleLocalToGlobal(h2);
    try std.testing.expect(handleIsGlobal(g));
    try std.testing.expectEqual(h2, handleGlobalToLocal(g));
}
