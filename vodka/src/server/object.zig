// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT kernel object manager: reference-counted kernel objects, object types,
// and case-insensitive UTF-16LE object directories/namespaces.

const std = @import("std");

pub const ObjectType = enum(u8) {
    directory,
    event,
    mutex,
    semaphore,
    timer,
    key,
    process,
    thread,
    file,
    section,
    token,
    completion,
};

pub const Object = struct {
    allocator: std.mem.Allocator,
    kind: ObjectType,
    refcount: u32 = 1,
    handle_count: u32 = 0,
    permanent: bool = false,
    name: ?[]u16 = null,
    payload: ?*anyopaque = null,
    destroy_fn: ?*const fn (*Object) void = null,

    pub fn create(
        allocator: std.mem.Allocator,
        kind: ObjectType,
        payload: ?*anyopaque,
        destroy_fn: ?*const fn (*Object) void,
    ) !*Object {
        const obj = try allocator.create(Object);
        obj.* = .{
            .allocator = allocator,
            .kind = kind,
            .payload = payload,
            .destroy_fn = destroy_fn,
        };
        return obj;
    }

    pub fn grab(self: *Object) *Object {
        self.refcount += 1;
        return self;
    }

    pub fn release(self: *Object) void {
        std.debug.assert(self.refcount > 0);
        self.refcount -= 1;
        if (self.refcount == 0) {
            if (self.destroy_fn) |dfn| dfn(self);
            if (self.name) |n| self.allocator.free(n);
            self.allocator.destroy(self);
        }
    }
};

pub fn asciiLowerU16(ch: u16) u16 {
    if (ch >= 'A' and ch <= 'Z') return ch + ('a' - 'A');
    return ch;
}

pub fn utf16Eql(a: []const u16, b: []const u16, case_insensitive: bool) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (case_insensitive) asciiLowerU16(ca) else ca;
        const lb = if (case_insensitive) asciiLowerU16(cb) else cb;
        if (la != lb) return false;
    }
    return true;
}

pub fn utf8ToUtf16Alloc(allocator: std.mem.Allocator, utf8: []const u8) ![]u16 {
    var out: std.ArrayList(u16) = .empty;
    defer out.deinit(allocator);
    var view = try std.unicode.Utf8View.init(utf8);
    var it = view.iterator();
    while (it.nextCodepoint()) |cp| {
        if (cp <= 0xffff) {
            try out.append(allocator, @intCast(cp));
        } else {
            const adj = cp - 0x10000;
            try out.append(allocator, @intCast(0xd800 | (adj >> 10)));
            try out.append(allocator, @intCast(0xdc00 | (adj & 0x3ff)));
        }
    }
    return try out.toOwnedSlice(allocator);
}

/// Named NT object namespace (e.g. \BaseNamedObjects, \Sessions\1\BaseNamedObjects).
pub const Namespace = struct {
    allocator: std.mem.Allocator,
    entries: std.ArrayList(*Object) = .empty,

    pub fn init(allocator: std.mem.Allocator) Namespace {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *Namespace) void {
        for (self.entries.items) |obj| {
            obj.release();
        }
        self.entries.deinit(self.allocator);
    }

    pub fn lookup(self: *const Namespace, name: []const u16, case_insensitive: bool) ?*Object {
        for (self.entries.items) |obj| {
            if (obj.name) |n| {
                if (utf16Eql(n, name, case_insensitive)) return obj;
            }
        }
        return null;
    }

    pub fn link(self: *Namespace, obj: *Object, name: []const u16, case_insensitive: bool) !void {
        if (self.lookup(name, case_insensitive) != null) return error.NameCollision;
        const dup = try self.allocator.dupe(u16, name);
        errdefer self.allocator.free(dup);
        if (obj.name) |old| obj.allocator.free(old);
        obj.name = dup;
        try self.entries.append(self.allocator, obj.grab());
    }

    pub fn unlink(self: *Namespace, obj: *Object) bool {
        for (self.entries.items, 0..) |entry, idx| {
            if (entry == obj) {
                _ = self.entries.swapRemove(idx);
                entry.release();
                return true;
            }
        }
        return false;
    }
};

test "Object refcounting and Namespace case-insensitive lookup" {
    const allocator = std.testing.allocator;
    var ns = Namespace.init(allocator);
    defer ns.deinit();

    const obj = try Object.create(allocator, .event, null, null);
    defer obj.release();

    const name1 = try utf8ToUtf16Alloc(allocator, "Global\\VodkaSyncEvent");
    defer allocator.free(name1);
    const name2 = try utf8ToUtf16Alloc(allocator, "global\\vodkasyncevent");
    defer allocator.free(name2);

    try ns.link(obj, name1, true);
    try std.testing.expectEqual(@as(u32, 2), obj.refcount);
    try std.testing.expectEqual(obj, ns.lookup(name2, true).?);
    try std.testing.expect(ns.lookup(name2, false) == null);
    try std.testing.expectError(error.NameCollision, ns.link(obj, name2, true));

    try std.testing.expect(ns.unlink(obj));
    try std.testing.expectEqual(@as(u32, 1), obj.refcount);
    try std.testing.expect(ns.lookup(name1, true) == null);
}
