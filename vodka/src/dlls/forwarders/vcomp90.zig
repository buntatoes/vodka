// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE vcomp90.dll (OpenMP 2.0 Runtime).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const MAX_LOCKS = 64;

const SpinLockSlot = struct {
    used: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
};

var g_locks: [MAX_LOCKS]SpinLockSlot = @splat(.{});
var g_max_threads = std.atomic.Value(i32).init(4);
var g_in_parallel = std.atomic.Value(i32).init(0);
var g_wtime_ticks = std.atomic.Value(usize).init(1_000_000);

fn allocLockSlot() ?*SpinLockSlot {
    for (&g_locks) |*slot| {
        if (slot.used.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.state.store(0, .release);
            return slot;
        }
    }
    return null;
}

fn asLockSlot(ptr: ?*anyopaque) ?*SpinLockSlot {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_locks[0]);
    const end = base + @sizeOf(@TypeOf(g_locks));
    if (addr < base or addr >= end) return null;
    if ((addr - base) % @sizeOf(SpinLockSlot) != 0) return null;
    const slot: *SpinLockSlot = @ptrCast(@alignCast(p));
    return if (slot.used.load(.acquire) != 0) slot else null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn omp_get_num_threads() callconv(.c) i32 {
    return if (g_in_parallel.load(.acquire) != 0) g_max_threads.load(.acquire) else 1;
}

pub export fn omp_get_max_threads() callconv(.c) i32 {
    return g_max_threads.load(.acquire);
}

pub export fn omp_get_thread_num() callconv(.c) i32 {
    return 0;
}

pub export fn omp_get_num_procs() callconv(.c) i32 {
    return 4;
}

pub export fn omp_in_parallel() callconv(.c) i32 {
    return g_in_parallel.load(.acquire);
}

pub export fn omp_set_num_threads(num_threads: i32) callconv(.c) void {
    if (num_threads >= 1) {
        g_max_threads.store(num_threads, .release);
    }
}

pub export fn omp_init_lock(lock: ?*?*anyopaque) callconv(.c) void {
    const out = lock orelse return;
    out.* = allocLockSlot();
}

pub export fn omp_destroy_lock(lock: ?*?*anyopaque) callconv(.c) void {
    const holder = lock orelse return;
    const slot = asLockSlot(holder.*) orelse return;
    slot.state.store(0, .release);
    slot.used.store(0, .release);
    holder.* = null;
}

pub export fn omp_set_lock(lock: ?*?*anyopaque) callconv(.c) void {
    const holder = lock orelse return;
    const slot = asLockSlot(holder.*) orelse return;
    while (slot.state.cmpxchgWeak(0, 1, .acq_rel, .acquire) != null) {
        std.atomic.spinLoopHint();
    }
}

pub export fn omp_unset_lock(lock: ?*?*anyopaque) callconv(.c) void {
    const holder = lock orelse return;
    const slot = asLockSlot(holder.*) orelse return;
    slot.state.store(0, .release);
}

pub export fn omp_test_lock(lock: ?*?*anyopaque) callconv(.c) i32 {
    const holder = lock orelse return 0;
    const slot = asLockSlot(holder.*) orelse return 0;
    return if (slot.state.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) 1 else 0;
}

pub export fn omp_get_wtime() callconv(.c) f64 {
    const ticks = g_wtime_ticks.fetchAdd(1000, .acq_rel);
    return @as(f64, @floatFromInt(ticks)) * 1e-6;
}

pub export fn omp_get_wtick() callconv(.c) f64 {
    return 1e-6;
}

pub export fn _vcomp_fork(ifval: i32, nargs: i32, wrapper: ?*const anyopaque) callconv(.c) void {
    const fn_ptr = wrapper orelse return;
    const prev = g_in_parallel.swap(if (ifval != 0) 1 else 0, .acq_rel);
    defer g_in_parallel.store(prev, .release);
    if (nargs == 0) {
        const cb: *const fn () callconv(.c) void = @ptrCast(@alignCast(fn_ptr));
        cb();
    }
}

pub export fn _vcomp_barrier() callconv(.c) void {
    std.atomic.spinLoopHint();
}

pub export fn _vcomp_enter_critsect(ppcrit: ?*?*anyopaque) callconv(.c) void {
    const holder = ppcrit orelse return;
    if (holder.* == null) {
        holder.* = allocLockSlot();
    }
    omp_set_lock(holder);
}

pub export fn _vcomp_leave_critsect(ppcrit: ?*?*anyopaque) callconv(.c) void {
    omp_unset_lock(ppcrit);
}

test "vcomp90 OpenMP thread controls, atomic spinlocks, critical sections, and fork" {
    omp_set_num_threads(8);
    try std.testing.expectEqual(@as(i32, 8), omp_get_max_threads());
    try std.testing.expectEqual(@as(i32, 1), omp_get_num_threads());
    try std.testing.expectEqual(@as(i32, 0), omp_in_parallel());

    var lock: ?*anyopaque = null;
    omp_init_lock(&lock);
    try std.testing.expect(lock != null);
    try std.testing.expectEqual(@as(i32, 1), omp_test_lock(&lock));
    try std.testing.expectEqual(@as(i32, 0), omp_test_lock(&lock));
    omp_unset_lock(&lock);
    omp_set_lock(&lock);
    try std.testing.expectEqual(@as(i32, 0), omp_test_lock(&lock));
    omp_unset_lock(&lock);
    omp_destroy_lock(&lock);
    try std.testing.expect(lock == null);

    var crit: ?*anyopaque = null;
    _vcomp_enter_critsect(&crit);
    try std.testing.expect(crit != null);
    _vcomp_leave_critsect(&crit);
    omp_destroy_lock(&crit);

    const Region = struct {
        var saw_parallel: i32 = 0;
        fn body() callconv(.c) void {
            saw_parallel = omp_in_parallel();
            _vcomp_barrier();
        }
    };
    _vcomp_fork(1, 0, &Region.body);
    try std.testing.expectEqual(@as(i32, 1), Region.saw_parallel);
    try std.testing.expectEqual(@as(i32, 0), omp_in_parallel());

    const t1 = omp_get_wtime();
    const t2 = omp_get_wtime();
    try std.testing.expect(t2 > t1);
    try std.testing.expect(omp_get_wtick() > 0.0);
}
