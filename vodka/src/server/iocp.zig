// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT I/O Completion Port (IOCP): FIFO completion packet queue
// ({key, apc, status, information}), concurrency limit tracking,
// active worker accounting, dequeue, post, and batch drain.
// Clem! Grakata! Completion packets queued faster than max-fire-rate Twin Grakatas.

const std = @import("std");
const ntstatus = @import("ntstatus.zig");

pub const CompletionPacket = struct {
    key: usize = 0,
    apc: usize = 0, // OVERLAPPED* / ApcContext
    status: ntstatus.Status = ntstatus.STATUS_SUCCESS,
    information: usize = 0, // bytes transferred
};

pub const IoCompletionPort = struct {
    allocator: std.mem.Allocator,
    max_concurrency: u32,
    active_threads: u32 = 0,
    waiting_threads: u32 = 0,
    closed: bool = false,
    queue: std.ArrayList(CompletionPacket) = .empty,
    head: usize = 0,

    pub fn init(allocator: std.mem.Allocator, max_concurrency: u32) IoCompletionPort {
        return .{
            .allocator = allocator,
            .max_concurrency = if (max_concurrency == 0) 1 else max_concurrency,
        };
    }

    pub fn deinit(self: *IoCompletionPort) void {
        self.queue.deinit(self.allocator);
    }

    pub fn pendingCount(self: *const IoCompletionPort) usize {
        return self.queue.items.len - self.head;
    }

    pub fn isSignaled(self: *const IoCompletionPort) bool {
        return self.pendingCount() > 0 or self.closed;
    }

    pub fn canReleaseWaiter(self: *const IoCompletionPort) bool {
        if (self.closed) return true;
        if (self.pendingCount() == 0) return false;
        return self.active_threads < self.max_concurrency;
    }

    pub fn post(self: *IoCompletionPort, packet: CompletionPacket) !void {
        if (self.closed) return error.PortClosed;
        try self.queue.append(self.allocator, packet);
    }

    pub fn postStatus(
        self: *IoCompletionPort,
        key: usize,
        apc: usize,
        status: ntstatus.Status,
        information: usize,
    ) !void {
        try self.post(.{
            .key = key,
            .apc = apc,
            .status = status,
            .information = information,
        });
    }

    /// Pop the oldest completion packet in FIFO order (returns null if empty or throttled by concurrency).
    pub fn dequeue(self: *IoCompletionPort, enforce_concurrency: bool) ?CompletionPacket {
        if (self.pendingCount() == 0) return null;
        if (enforce_concurrency and self.active_threads >= self.max_concurrency) return null;

        const pkt = self.queue.items[self.head];
        self.head += 1;
        if (enforce_concurrency) self.active_threads += 1;

        // Compact backing storage when head crosses halfway to avoid unbounded growth
        if (self.head >= 64 and self.head * 2 >= self.queue.items.len) {
            const rem = self.queue.items.len - self.head;
            std.mem.copyForwards(CompletionPacket, self.queue.items[0..rem], self.queue.items[self.head..]);
            self.queue.items.len = rem;
            self.head = 0;
        }
        return pkt;
    }

    /// Notify port that a worker thread finished processing a packet and is re-entering wait.
    pub fn releaseActiveThread(self: *IoCompletionPort) void {
        if (self.active_threads > 0) self.active_threads -= 1;
    }

    /// Batch-dequeue up to `out.len` packets (GetQueuedCompletionStatusEx semantics).
    pub fn drain(self: *IoCompletionPort, out: []CompletionPacket) usize {
        var count: usize = 0;
        while (count < out.len) {
            const pkt = self.dequeue(false) orelse break;
            out[count] = pkt;
            count += 1;
        }
        return count;
    }

    /// Discard all queued packets and mark port closed.
    pub fn close(self: *IoCompletionPort) void {
        self.closed = true;
        self.queue.clearRetainingCapacity();
        self.head = 0;
    }
};

test "IoCompletionPort FIFO ordering, concurrency throttling, and batch drain" {
    const allocator = std.testing.allocator;
    var iocp = IoCompletionPort.init(allocator, 2);
    defer iocp.deinit();

    try std.testing.expect(!iocp.isSignaled());

    try iocp.postStatus(0x100, 0xAAAA, ntstatus.STATUS_SUCCESS, 512);
    try iocp.postStatus(0x200, 0xBBBB, ntstatus.STATUS_SUCCESS, 1024);
    try iocp.postStatus(0x300, 0xCCCC, ntstatus.STATUS_PENDING, 0);
    try std.testing.expectEqual(@as(usize, 3), iocp.pendingCount());
    try std.testing.expect(iocp.canReleaseWaiter());

    const p1 = iocp.dequeue(true).?;
    try std.testing.expectEqual(@as(usize, 0x100), p1.key);
    try std.testing.expectEqual(@as(usize, 512), p1.information);

    const p2 = iocp.dequeue(true).?;
    try std.testing.expectEqual(@as(usize, 0x200), p2.key);

    // Concurrency limit (2) reached: third dequeue is throttled until a worker releases
    try std.testing.expect(!iocp.canReleaseWaiter());
    try std.testing.expect(iocp.dequeue(true) == null);

    iocp.releaseActiveThread();
    try std.testing.expect(iocp.canReleaseWaiter());
    const p3 = iocp.dequeue(true).?;
    try std.testing.expectEqual(@as(usize, 0x300), p3.key);
    try std.testing.expectEqual(ntstatus.STATUS_PENDING, p3.status);

    // Batch drain test
    for (0..10) |i| {
        try iocp.postStatus(i, i * 16, ntstatus.STATUS_SUCCESS, i * 64);
    }
    var batch: [4]CompletionPacket = undefined;
    try std.testing.expectEqual(@as(usize, 4), iocp.drain(&batch));
    try std.testing.expectEqual(@as(usize, 0), batch[0].key);
    try std.testing.expectEqual(@as(usize, 3), batch[3].key);
    try std.testing.expectEqual(@as(usize, 6), iocp.pendingCount());

    iocp.close();
    try std.testing.expectError(error.PortClosed, iocp.postStatus(1, 0, 0, 0));
}
