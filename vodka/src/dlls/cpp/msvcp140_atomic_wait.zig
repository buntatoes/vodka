// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcp140_atomic_wait.dll — MSVC C++20 atomic wait/notify,
// shared_mutex instance pools, parallel algorithms threadpool, and chrono TZDB.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 1420;
}

// ============================================================================
// C++20 Atomic Wait & Notify
// ============================================================================

pub export fn __std_atomic_wait_direct(
    storage: ?*const anyopaque,
    comparand: ?*const anyopaque,
    size: usize,
    remaining_timeout: u32,
) callconv(.c) c_int {
    return core.atomicWaitDirect(storage, comparand, size, remaining_timeout);
}

pub export fn __std_atomic_wait_indirect(
    storage: ?*const anyopaque,
    comparand: ?*const anyopaque,
    size: usize,
    context: ?*anyopaque,
    cmp_fn: ?core.AtomicWaitCompareFn,
    remaining_timeout: u32,
) callconv(.c) c_int {
    return core.atomicWaitIndirect(storage, comparand, size, context, cmp_fn, remaining_timeout);
}

pub export fn __std_atomic_notify_one_direct(storage: ?*const anyopaque) callconv(.c) void {
    core.atomicNotifyOneDirect(storage);
}

pub export fn __std_atomic_notify_all_direct(storage: ?*const anyopaque) callconv(.c) void {
    core.atomicNotifyAllDirect(storage);
}

pub export fn __std_atomic_notify_one_indirect(storage: ?*const anyopaque) callconv(.c) void {
    core.atomicNotifyOneIndirect(storage);
}

pub export fn __std_atomic_notify_all_indirect(storage: ?*const anyopaque) callconv(.c) void {
    core.atomicNotifyAllIndirect(storage);
}

pub export fn __std_atomic_wait_get_deadline(timeout: u64) callconv(.c) u64 {
    return core.atomicWaitGetDeadline(timeout);
}

pub export fn __std_atomic_wait_get_remaining_timeout(deadline: u64) callconv(.c) u32 {
    return core.atomicWaitGetRemainingTimeout(deadline);
}

pub export fn __std_atomic_set_api_level(requested_api_level: u32) callconv(.c) u32 {
    return core.atomicSetApiLevel(requested_api_level);
}

// ============================================================================
// Shared Mutex Pool & Parallel Algorithms Threadpool
// ============================================================================

pub export fn __std_acquire_shared_mutex_for_instance(id: usize) callconv(.c) ?*anyopaque {
    return core.acquireSharedMutexForInstance(id);
}

pub export fn __std_release_shared_mutex_for_instance(id: usize) callconv(.c) void {
    core.releaseSharedMutexForInstance(id);
}

pub export fn __std_parallel_algorithms_hw_threads() callconv(.c) u32 {
    return core.parallelAlgorithmsHwThreads();
}

pub export fn __std_create_threadpool_work(
    callback: ?core.ThreadpoolWorkCallback,
    context: ?*anyopaque,
    env: ?*anyopaque,
) callconv(.c) ?*anyopaque {
    return core.createThreadpoolWork(callback, context, env);
}

pub export fn __std_submit_threadpool_work(work: ?*anyopaque) callconv(.c) void {
    core.submitThreadpoolWork(work);
}

pub export fn __std_bulk_submit_threadpool_work(work: ?*anyopaque, submissions: usize) callconv(.c) void {
    core.bulkSubmitThreadpoolWork(work, submissions);
}

pub export fn __std_wait_for_threadpool_work_callbacks(work: ?*anyopaque, cancel_pending: c_int) callconv(.c) void {
    core.waitForThreadpoolWorkCallbacks(work, cancel_pending);
}

pub export fn __std_close_threadpool_work(work: ?*anyopaque) callconv(.c) void {
    core.closeThreadpoolWork(work);
}

// ============================================================================
// C++20 <chrono> TZDB
// ============================================================================

pub export fn __std_tzdb_get_time_zones() callconv(.c) ?*core.TzdbTimeZonesInfo {
    return core.tzdbGetTimeZones();
}

pub export fn __std_tzdb_delete_time_zones(info: ?*core.TzdbTimeZonesInfo) callconv(.c) void {
    core.tzdbDeleteTimeZones(info);
}

pub export fn __std_tzdb_get_current_zone() callconv(.c) ?*core.TzdbCurrentZoneInfo {
    return core.tzdbGetCurrentZone();
}

pub export fn __std_tzdb_delete_current_zone(info: ?*core.TzdbCurrentZoneInfo) callconv(.c) void {
    core.tzdbDeleteCurrentZone(info);
}

// ============================================================================
// Tests
// ============================================================================

fn testWorkCb(_: ?*anyopaque, ctx: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {
    const acc: *u32 = @ptrCast(@alignCast(ctx orelse return));
    acc.* += 3;
}

test "msvcp140_atomic_wait exports" {
    try std.testing.expectEqual(@as(u32, 1420), VodkaGetStlVersion());
    try std.testing.expectEqual(@as(u32, 8), __std_parallel_algorithms_hw_threads());

    var atom: u32 = 10;
    var cmp: u32 = 20;
    try std.testing.expectEqual(@as(c_int, 1), __std_atomic_wait_direct(&atom, &cmp, @sizeOf(u32), 100));
    __std_atomic_notify_one_direct(&atom);
    __std_atomic_notify_all_indirect(&atom);

    const sm = __std_acquire_shared_mutex_for_instance(0x1234);
    try std.testing.expect(sm != null);
    __std_release_shared_mutex_for_instance(0x1234);

    var total: u32 = 0;
    const work = __std_create_threadpool_work(testWorkCb, &total, null);
    try std.testing.expect(work != null);
    __std_bulk_submit_threadpool_work(work, 4);
    __std_wait_for_threadpool_work_callbacks(work, 0);
    __std_close_threadpool_work(work);
    try std.testing.expectEqual(@as(u32, 12), total);

    const tz = __std_tzdb_get_time_zones().?;
    try std.testing.expectEqual(@as(i32, 0), tz.err);
    __std_tzdb_delete_time_zones(tz);
    const cur = __std_tzdb_get_current_zone().?;
    try std.testing.expectEqualStrings("UTC", std.mem.span(cur.tz_name.?));
    __std_tzdb_delete_current_zone(cur);
}
