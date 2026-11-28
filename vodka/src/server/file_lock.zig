// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Byte-Range File Lock engine: shared vs exclusive byte-range
// conflict detection (NtLockFile / NtUnlockFile semantics), read/write I/O
// conflict checks, exact-range unlock, and per-process/per-handle cleanup.

const std = @import("std");

pub const LockError = error{
    LockConflict,
    RangeNotLocked,
    OutOfMemory,
};

pub const ByteRangeLock = struct {
    file_id: u64,
    owner_pid: u32,
    owner_handle: u32,
    offset: u64,
    length: u64, // 0-length lock is valid in NT and never conflicts with non-empty ranges
    exclusive: bool,

    pub fn overlaps(self: ByteRangeLock, offset: u64, length: u64) bool {
        if (self.length == 0 or length == 0) return false;
        const a_end = self.offset +| self.length;
        const b_end = offset +| length;
        return self.offset < b_end and offset < a_end;
    }
};

pub const FileLockTable = struct {
    allocator: std.mem.Allocator,
    locks: std.ArrayList(ByteRangeLock) = .empty,

    pub fn init(allocator: std.mem.Allocator) FileLockTable {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *FileLockTable) void {
        self.locks.deinit(self.allocator);
    }

    /// Acquire a shared or exclusive byte-range lock on `file_id`.
    /// Under NT semantics, even the same process/handle cannot overlap an existing exclusive lock.
    pub fn lockRange(
        self: *FileLockTable,
        file_id: u64,
        owner_pid: u32,
        owner_handle: u32,
        offset: u64,
        length: u64,
        exclusive: bool,
    ) LockError!void {
        for (self.locks.items) |existing| {
            if (existing.file_id != file_id) continue;
            if (!existing.overlaps(offset, length)) continue;
            if (existing.exclusive or exclusive) {
                return error.LockConflict;
            }
        }
        try self.locks.append(self.allocator, .{
            .file_id = file_id,
            .owner_pid = owner_pid,
            .owner_handle = owner_handle,
            .offset = offset,
            .length = length,
            .exclusive = exclusive,
        });
    }

    /// Release an exact matching byte-range lock owned by `(owner_pid, owner_handle)`.
    pub fn unlockRange(
        self: *FileLockTable,
        file_id: u64,
        owner_pid: u32,
        owner_handle: u32,
        offset: u64,
        length: u64,
    ) LockError!void {
        for (self.locks.items, 0..) |existing, idx| {
            if (existing.file_id == file_id and
                existing.owner_pid == owner_pid and
                existing.owner_handle == owner_handle and
                existing.offset == offset and
                existing.length == length)
            {
                _ = self.locks.swapRemove(idx);
                return;
            }
        }
        return error.RangeNotLocked;
    }

    /// Check whether a read or write I/O operation on `[offset, offset + length)` is allowed
    /// for `(pid, handle)`. Owners can read/write through their own exclusive locks.
    pub fn checkIoAllowed(
        self: *const FileLockTable,
        file_id: u64,
        pid: u32,
        handle: u32,
        offset: u64,
        length: u64,
        is_write: bool,
    ) bool {
        if (length == 0) return true;
        for (self.locks.items) |existing| {
            if (existing.file_id != file_id) continue;
            if (!existing.overlaps(offset, length)) continue;
            const same_owner = existing.owner_pid == pid and existing.owner_handle == handle;
            if (same_owner) {
                // In NT, a shared lock still blocks writes even from the same handle unless exclusive
                if (is_write and !existing.exclusive) return false;
                continue;
            }
            if (is_write or existing.exclusive) return false;
        }
        return true;
    }

    /// Unlock all locks held on a specific handle (called on NtClose).
    pub fn releaseHandleLocks(self: *FileLockTable, owner_pid: u32, owner_handle: u32) usize {
        var removed: usize = 0;
        var i: usize = 0;
        while (i < self.locks.items.len) {
            const l = self.locks.items[i];
            if (l.owner_pid == owner_pid and l.owner_handle == owner_handle) {
                _ = self.locks.swapRemove(i);
                removed += 1;
            } else {
                i += 1;
            }
        }
        return removed;
    }

    /// Unlock all locks owned by a terminating process.
    pub fn releaseProcessLocks(self: *FileLockTable, owner_pid: u32) usize {
        var removed: usize = 0;
        var i: usize = 0;
        while (i < self.locks.items.len) {
            if (self.locks.items[i].owner_pid == owner_pid) {
                _ = self.locks.swapRemove(i);
                removed += 1;
            } else {
                i += 1;
            }
        }
        return removed;
    }

    pub fn count(self: *const FileLockTable) usize {
        return self.locks.items.len;
    }
};

test "FileLockTable shared/exclusive overlap rules, I/O conflict checks, and process cleanup" {
    const allocator = std.testing.allocator;
    var tbl = FileLockTable.init(allocator);
    defer tbl.deinit();

    // Two processes can hold overlapping shared locks
    try tbl.lockRange(100, 4, 0x04, 0, 100, false);
    try tbl.lockRange(100, 8, 0x08, 50, 100, false);

    // Exclusive lock overlapping shared range fails
    try std.testing.expectError(error.LockConflict, tbl.lockRange(100, 12, 0x04, 75, 10, true));

    // Non-overlapping exclusive lock succeeds (adjacent boundary [150, 200))
    try tbl.lockRange(100, 12, 0x04, 150, 50, true);

    // I/O conflict checks
    try std.testing.expect(tbl.checkIoAllowed(100, 12, 0x04, 150, 50, true)); // owner can write own exclusive
    try std.testing.expect(!tbl.checkIoAllowed(100, 4, 0x04, 160, 10, false)); // other cannot read exclusive
    try std.testing.expect(tbl.checkIoAllowed(100, 12, 0x04, 10, 20, false)); // anyone can read shared
    try std.testing.expect(!tbl.checkIoAllowed(100, 4, 0x04, 10, 20, true)); // nobody can write shared

    // Exact unlock required
    try std.testing.expectError(error.RangeNotLocked, tbl.unlockRange(100, 4, 0x04, 0, 50));
    try tbl.unlockRange(100, 4, 0x04, 0, 100);

    // Process exit cleanup releases remaining locks for PID 8 and 12
    try std.testing.expectEqual(@as(usize, 1), tbl.releaseProcessLocks(8));
    try std.testing.expectEqual(@as(usize, 1), tbl.releaseHandleLocks(12, 0x04));
    try std.testing.expectEqual(@as(usize, 0), tbl.count());
}
