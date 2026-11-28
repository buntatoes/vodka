// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Mailslot datagram message queue engine: max message size enforcement,
// FIFO datagram queue, non-destructive peek, exact-frame read, and named mailslot registry.
// Mary's letter waited in a FIFO datagram queue — read once, never lost.

const std = @import("std");
const obj_mod = @import("object.zig");

pub const MAILSLOT_NO_MESSAGE: u32 = std.math.maxInt(u32);

pub const MailslotError = error{
    MailslotNotFound,
    MailslotExists,
    MessageTooLarge,
    BufferTooSmall,
    QueueEmpty,
    OutOfMemory,
};

pub const MailslotInfo = struct {
    max_message_size: u32, // 0 = unlimited
    next_message_size: u32, // MAILSLOT_NO_MESSAGE when empty
    message_count: u32,
    read_timeout_ticks: i64,
};

pub const Mailslot = struct {
    allocator: std.mem.Allocator,
    name: []u16,
    max_message_size: u32, // 0 means no upper limit
    read_timeout_ticks: i64,
    queue: std.ArrayList([]u8) = .empty,

    pub fn init(
        allocator: std.mem.Allocator,
        name: []const u16,
        max_message_size: u32,
        read_timeout_ticks: i64,
    ) !*Mailslot {
        const dup = try allocator.dupe(u16, name);
        errdefer allocator.free(dup);

        const ms = try allocator.create(Mailslot);
        ms.* = .{
            .allocator = allocator,
            .name = dup,
            .max_message_size = max_message_size,
            .read_timeout_ticks = read_timeout_ticks,
        };
        return ms;
    }

    pub fn deinit(self: *Mailslot) void {
        for (self.queue.items) |msg| self.allocator.free(msg);
        self.queue.deinit(self.allocator);
        self.allocator.free(self.name);
        self.allocator.destroy(self);
    }

    pub fn getInfo(self: *const Mailslot) MailslotInfo {
        return .{
            .max_message_size = self.max_message_size,
            .next_message_size = if (self.queue.items.len > 0)
                @intCast(self.queue.items[0].len)
            else
                MAILSLOT_NO_MESSAGE,
            .message_count = @intCast(self.queue.items.len),
            .read_timeout_ticks = self.read_timeout_ticks,
        };
    }

    pub fn writeMessage(self: *Mailslot, payload: []const u8) MailslotError!void {
        if (self.max_message_size != 0 and payload.len > self.max_message_size) {
            return error.MessageTooLarge;
        }
        const copy = try self.allocator.dupe(u8, payload);
        errdefer self.allocator.free(copy);
        try self.queue.append(self.allocator, copy);
    }

    pub fn peekMessage(self: *const Mailslot) ?[]const u8 {
        if (self.queue.items.len == 0) return null;
        return self.queue.items[0];
    }

    pub fn readMessage(self: *Mailslot, dst: []u8) MailslotError!usize {
        if (self.queue.items.len == 0) return error.QueueEmpty;
        const msg = self.queue.items[0];
        if (dst.len < msg.len) return error.BufferTooSmall;
        @memcpy(dst[0..msg.len], msg);
        const len = msg.len;
        self.allocator.free(msg);
        _ = self.queue.orderedRemove(0);
        return len;
    }
};

pub const MailslotManager = struct {
    allocator: std.mem.Allocator,
    slots: std.ArrayList(*Mailslot) = .empty,

    pub fn init(allocator: std.mem.Allocator) MailslotManager {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *MailslotManager) void {
        for (self.slots.items) |s| s.deinit();
        self.slots.deinit(self.allocator);
    }

    pub fn find(self: *const MailslotManager, name: []const u16) ?*Mailslot {
        for (self.slots.items) |s| {
            if (obj_mod.utf16Eql(s.name, name, true)) return s;
        }
        return null;
    }

    pub fn create(
        self: *MailslotManager,
        name: []const u16,
        max_message_size: u32,
        read_timeout_ticks: i64,
    ) MailslotError!*Mailslot {
        if (self.find(name) != null) return error.MailslotExists;
        const ms = try Mailslot.init(self.allocator, name, max_message_size, read_timeout_ticks);
        errdefer ms.deinit();
        try self.slots.append(self.allocator, ms);
        return ms;
    }

    pub fn destroy(self: *MailslotManager, ms: *Mailslot) bool {
        for (self.slots.items, 0..) |s, idx| {
            if (s == ms) {
                _ = self.slots.swapRemove(idx);
                s.deinit();
                return true;
            }
        }
        return false;
    }
};

test "Mailslot FIFO datagram queue, max size enforcement, peek, and read" {
    const allocator = std.testing.allocator;
    var mgr = MailslotManager.init(allocator);
    defer mgr.deinit();

    const name = try obj_mod.utf8ToUtf16Alloc(allocator, "\\\\.\\mailslot\\vodka_bus");
    defer allocator.free(name);

    const ms = try mgr.create(name, 16, -10_000_000);
    try std.testing.expectEqual(MAILSLOT_NO_MESSAGE, ms.getInfo().next_message_size);

    try ms.writeMessage("alpha");
    try ms.writeMessage("0123456789abcdef");
    try std.testing.expectError(error.MessageTooLarge, ms.writeMessage("0123456789abcdefX"));

    const info = ms.getInfo();
    try std.testing.expectEqual(@as(u32, 2), info.message_count);
    try std.testing.expectEqual(@as(u32, 5), info.next_message_size);
    try std.testing.expectEqualStrings("alpha", ms.peekMessage().?);

    var small: [3]u8 = undefined;
    try std.testing.expectError(error.BufferTooSmall, ms.readMessage(&small));

    var buf: [32]u8 = undefined;
    const n1 = try ms.readMessage(&buf);
    try std.testing.expectEqualStrings("alpha", buf[0..n1]);
    const n2 = try ms.readMessage(&buf);
    try std.testing.expectEqualStrings("0123456789abcdef", buf[0..n2]);
    try std.testing.expectError(error.QueueEmpty, ms.readMessage(&buf));
}
