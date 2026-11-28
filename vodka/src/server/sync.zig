// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT synchronization primitives (Event, Semaphore, Mutex) and Linux /dev/ntsync
// kernel synchronization bridge.

const std = @import("std");
const ntstatus = @import("ntstatus.zig");

const O_RDWR: c_int = 2;
const O_CLOEXEC: c_int = 0o2000000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn ioctl(fd: c_int, request: c_ulong, ...) c_int;

// Linux drivers/misc/ntsync.c ioctl definitions (include/uapi/linux/ntsync.h)
const NTSYNC_IOC_CREATE_SEM: c_ulong = 0x40084e80;
const NTSYNC_IOC_CREATE_MUTEX: c_ulong = 0x40084e84;
const NTSYNC_IOC_CREATE_EVENT: c_ulong = 0x40084e87;

pub const NtsyncSemArgs = extern struct {
    count: u32,
    max: u32,
};

pub const NtsyncMutexArgs = extern struct {
    owner: u32,
    count: u32,
};

pub const NtsyncEventArgs = extern struct {
    manual: u32,
    signaled: u32,
};

pub const NtsyncDevice = struct {
    fd: c_int = -1,

    pub fn tryOpen() NtsyncDevice {
        const fd = open("/dev/ntsync", O_RDWR | O_CLOEXEC);
        return .{ .fd = fd };
    }

    pub fn isAvailable(self: NtsyncDevice) bool {
        return self.fd >= 0;
    }

    pub fn deinit(self: *NtsyncDevice) void {
        if (self.fd >= 0) {
            _ = close(self.fd);
            self.fd = -1;
        }
    }

    pub fn createEventFd(self: NtsyncDevice, manual_reset: bool, signaled: bool) ?c_int {
        if (self.fd < 0) return null;
        var args = NtsyncEventArgs{
            .manual = if (manual_reset) 1 else 0,
            .signaled = if (signaled) 1 else 0,
        };
        const res = ioctl(self.fd, NTSYNC_IOC_CREATE_EVENT, &args);
        return if (res >= 0) res else null;
    }

    pub fn createSemaphoreFd(self: NtsyncDevice, count: u32, max: u32) ?c_int {
        if (self.fd < 0) return null;
        var args = NtsyncSemArgs{ .count = count, .max = max };
        const res = ioctl(self.fd, NTSYNC_IOC_CREATE_SEM, &args);
        return if (res >= 0) res else null;
    }

    pub fn createMutexFd(self: NtsyncDevice, owner: u32, count: u32) ?c_int {
        if (self.fd < 0) return null;
        var args = NtsyncMutexArgs{ .owner = owner, .count = count };
        const res = ioctl(self.fd, NTSYNC_IOC_CREATE_MUTEX, &args);
        return if (res >= 0) res else null;
    }
};

pub const Event = struct {
    manual_reset: bool,
    signaled: bool,

    pub fn set(self: *Event) bool {
        const prev = self.signaled;
        self.signaled = true;
        return prev;
    }

    pub fn reset(self: *Event) bool {
        const prev = self.signaled;
        self.signaled = false;
        return prev;
    }

    pub fn isSignaled(self: *const Event) bool {
        return self.signaled;
    }

    pub fn satisfy(self: *Event) void {
        if (!self.manual_reset) self.signaled = false;
    }
};

pub const Semaphore = struct {
    count: u32,
    max: u32,

    pub fn isSignaled(self: *const Semaphore) bool {
        return self.count > 0;
    }

    pub fn satisfy(self: *Semaphore) void {
        std.debug.assert(self.count > 0);
        self.count -= 1;
    }

    pub fn release(self: *Semaphore, add_count: u32) !u32 {
        const prev = self.count;
        if (add_count == 0 or add_count > self.max - self.count) {
            return error.LimitExceeded;
        }
        self.count += add_count;
        return prev;
    }
};

pub const Mutex = struct {
    owner_tid: u32 = 0,
    count: u32 = 0,
    abandoned: bool = false,

    pub fn isSignaledFor(self: *const Mutex, tid: u32) bool {
        return self.count == 0 or self.owner_tid == tid;
    }

    pub fn acquire(self: *Mutex, tid: u32) ntstatus.Status {
        const was_abandoned = self.abandoned;
        self.owner_tid = tid;
        self.count += 1;
        self.abandoned = false;
        return if (was_abandoned) ntstatus.STATUS_ABANDONED_WAIT_0 else ntstatus.STATUS_SUCCESS;
    }

    pub fn release(self: *Mutex, tid: u32) !u32 {
        if (self.count == 0 or self.owner_tid != tid) return error.NotOwned;
        const prev = self.count;
        self.count -= 1;
        if (self.count == 0) self.owner_tid = 0;
        return prev;
    }

    pub fn abandon(self: *Mutex) void {
        self.owner_tid = 0;
        self.count = 0;
        self.abandoned = true;
    }
};

test "NT Event, Semaphore, and Mutex semantics" {
    var ev = Event{ .manual_reset = false, .signaled = false };
    try std.testing.expect(!ev.isSignaled());
    try std.testing.expect(!ev.set());
    try std.testing.expect(ev.isSignaled());
    ev.satisfy();
    try std.testing.expect(!ev.isSignaled());

    var sem = Semaphore{ .count = 1, .max = 3 };
    sem.satisfy();
    try std.testing.expect(!sem.isSignaled());
    try std.testing.expectEqual(@as(u32, 0), try sem.release(2));
    try std.testing.expectError(error.LimitExceeded, sem.release(2));

    var mtx = Mutex{};
    try std.testing.expect(mtx.isSignaledFor(10));
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, mtx.acquire(10));
    try std.testing.expect(mtx.isSignaledFor(10));
    try std.testing.expect(!mtx.isSignaledFor(20));
    try std.testing.expectError(error.NotOwned, mtx.release(20));
    try std.testing.expectEqual(@as(u32, 1), try mtx.release(10));
    try std.testing.expect(mtx.isSignaledFor(20));

    _ = mtx.acquire(10);
    mtx.abandon();
    try std.testing.expectEqual(ntstatus.STATUS_ABANDONED_WAIT_0, mtx.acquire(20));
}
