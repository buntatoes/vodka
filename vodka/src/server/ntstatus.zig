// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT status codes and 100-nanosecond NT timestamp clock utilities.

const std = @import("std");

pub const Status = u32;

pub const STATUS_SUCCESS: Status = 0x00000000;
pub const STATUS_ABANDONED_WAIT_0: Status = 0x00000080;
pub const STATUS_USER_APC: Status = 0x000000c0;
pub const STATUS_TIMEOUT: Status = 0x00000102;
pub const STATUS_PENDING: Status = 0x00000103;
pub const STATUS_BUFFER_OVERFLOW: Status = 0x80000005;
pub const STATUS_NO_MORE_ENTRIES: Status = 0x8000001a;
pub const STATUS_UNSUCCESSFUL: Status = 0xc0000001;
pub const STATUS_NOT_IMPLEMENTED: Status = 0xc0000002;
pub const STATUS_ACCESS_VIOLATION: Status = 0xc0000005;
pub const STATUS_INVALID_HANDLE: Status = 0xc0000008;
pub const STATUS_INVALID_PARAMETER: Status = 0xc000000d;
pub const STATUS_NO_MEMORY: Status = 0xc0000017;
pub const STATUS_ACCESS_DENIED: Status = 0xc0000022;
pub const STATUS_BUFFER_TOO_SMALL: Status = 0xc0000023;
pub const STATUS_OBJECT_TYPE_MISMATCH: Status = 0xc0000024;
pub const STATUS_OBJECT_NAME_INVALID: Status = 0xc0000033;
pub const STATUS_OBJECT_NAME_NOT_FOUND: Status = 0xc0000034;
pub const STATUS_OBJECT_NAME_COLLISION: Status = 0xc0000035;
pub const STATUS_OBJECT_PATH_INVALID: Status = 0xc0000039;
pub const STATUS_OBJECT_PATH_NOT_FOUND: Status = 0xc000003a;
pub const STATUS_SEMAPHORE_LIMIT_EXCEEDED: Status = 0xc0000047;
pub const STATUS_MUTANT_NOT_OWNED: Status = 0xc0000046;
pub const STATUS_HANDLE_NOT_CLOSABLE: Status = 0xc0000235;

/// NT ticks per second (100-nanosecond intervals).
pub const TICKS_PER_SEC: i64 = 10_000_000;

/// Offset in 100ns ticks between 1601-01-01 (Windows FILETIME epoch) and 1970-01-01 (Unix epoch).
pub const TICKS_1601_TO_1970: i64 = 116_444_736_000_000_000;

pub const TIMEOUT_INFINITE: i64 = std.math.maxInt(i64);

const CLOCK_REALTIME: c_int = 0;
const CLOCK_MONOTONIC: c_int = 1;

const Timespec = extern struct {
    tv_sec: i64,
    tv_nsec: i64,
};

extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;

/// Current wall-clock time as an NT FILETIME (100ns ticks since 1601-01-01).
pub fn currentNtTime() i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(CLOCK_REALTIME, &ts);
    return ts.tv_sec * TICKS_PER_SEC + @divTrunc(ts.tv_nsec, 100) + TICKS_1601_TO_1970;
}

/// Monotonic server clock in 100ns NT ticks.
pub fn monotonicTicks() i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * TICKS_PER_SEC + @divTrunc(ts.tv_nsec, 100);
}

/// Convert a relative (negative) or absolute (positive) NT timeout to an absolute monotonic deadline.
pub fn timeoutToDeadline(timeout: i64, now_mono: i64, now_wall: i64) i64 {
    if (timeout == TIMEOUT_INFINITE) return TIMEOUT_INFINITE;
    if (timeout <= 0) {
        return now_mono +| (-timeout);
    }
    const delta = timeout - now_wall;
    if (delta <= 0) return now_mono;
    return now_mono +| delta;
}

test "NT clock and timeout conversions" {
    const t = currentNtTime();
    try std.testing.expect(t > TICKS_1601_TO_1970);

    const m = monotonicTicks();
    try std.testing.expect(m >= 0);

    try std.testing.expectEqual(@as(i64, 1500), timeoutToDeadline(-500, 1000, 5000));
    try std.testing.expectEqual(@as(i64, 1250), timeoutToDeadline(5250, 1000, 5000));
    try std.testing.expectEqual(@as(i64, 1000), timeoutToDeadline(4000, 1000, 5000));
    try std.testing.expectEqual(TIMEOUT_INFINITE, timeoutToDeadline(TIMEOUT_INFINITE, 1000, 5000));
}
