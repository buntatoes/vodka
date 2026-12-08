// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE msvcp120_app.dll (C++12 AppContainer STL Runtime).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const _Thrd_success: i32 = 0;
pub const _Thrd_nomem: i32 = 1;
pub const _Thrd_timedout: i32 = 2;
pub const _Thrd_busy: i32 = 3;
pub const _Thrd_error: i32 = 4;

pub const _Mtx_plain: i32 = 0x01;
pub const _Mtx_try: i32 = 0x02;
pub const _Mtx_timed: i32 = 0x04;
pub const _Mtx_recursive: i32 = 0x100;

pub const xtime = extern struct {
    sec: i64,
    nsec: i32,
};

const MAX_MUTEXES = 64;

const MtxSlot = struct {
    used: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    locked: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    flags: i32 = 0,
    depth: u32 = 0,
};

var g_mutexes: [MAX_MUTEXES]MtxSlot = @splat(.{});
var g_perf_ticks = std.atomic.Value(usize).init(10_000_000);
var g_last_err_count = std.atomic.Value(u32).init(0);

fn findMtx(mtx: ?*?*anyopaque) ?*MtxSlot {
    const holder = mtx orelse return null;
    const ptr = holder.* orelse return null;
    const addr = @intFromPtr(ptr);
    const base = @intFromPtr(&g_mutexes[0]);
    const end = base + @sizeOf(@TypeOf(g_mutexes));
    if (addr < base or addr >= end) return null;
    if ((addr - base) % @sizeOf(MtxSlot) != 0) return null;
    const slot: *MtxSlot = @ptrCast(@alignCast(ptr));
    return if (slot.used.load(.acquire) != 0) slot else null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn _Thrd_yield() callconv(.c) void {
    std.atomic.spinLoopHint();
}

pub export fn _Thrd_sleep(xt: ?*const xtime) callconv(.c) void {
    if (xt == null) return;
    std.atomic.spinLoopHint();
}

pub export fn _Mtx_init(mtx: ?*?*anyopaque, kind: i32) callconv(.c) i32 {
    const out = mtx orelse return _Thrd_error;
    out.* = null;
    for (&g_mutexes) |*slot| {
        if (slot.used.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.locked.store(0, .release);
            slot.flags = kind;
            slot.depth = 0;
            out.* = slot;
            return _Thrd_success;
        }
    }
    return _Thrd_nomem;
}

pub export fn _Mtx_lock(mtx: ?*?*anyopaque) callconv(.c) i32 {
    const slot = findMtx(mtx) orelse return _Thrd_error;
    if ((slot.flags & _Mtx_recursive) != 0 and slot.locked.load(.acquire) != 0) {
        slot.depth += 1;
        return _Thrd_success;
    }
    while (slot.locked.cmpxchgWeak(0, 1, .acq_rel, .acquire) != null) {
        std.atomic.spinLoopHint();
    }
    slot.depth = 1;
    return _Thrd_success;
}

pub export fn _Mtx_unlock(mtx: ?*?*anyopaque) callconv(.c) i32 {
    const slot = findMtx(mtx) orelse return _Thrd_error;
    if (slot.depth > 1) {
        slot.depth -= 1;
        return _Thrd_success;
    }
    slot.depth = 0;
    slot.locked.store(0, .release);
    return _Thrd_success;
}

pub export fn _Mtx_destroy(mtx: ?*?*anyopaque) callconv(.c) void {
    const slot = findMtx(mtx) orelse return;
    slot.locked.store(0, .release);
    slot.depth = 0;
    slot.used.store(0, .release);
    mtx.?.* = null;
}

pub export fn _Xlength_error(_: ?[*:0]const u8) callconv(.c) void {
    _ = g_last_err_count.fetchAdd(1, .acq_rel);
}

pub export fn _Xout_of_range(_: ?[*:0]const u8) callconv(.c) void {
    _ = g_last_err_count.fetchAdd(1, .acq_rel);
}

pub export fn _Query_perf_counter() callconv(.c) i64 {
    const v = g_perf_ticks.fetchAdd(100, .acq_rel);
    return @intCast(v);
}

pub export fn _Query_perf_frequency() callconv(.c) i64 {
    return 10_000_000;
}

test "msvcp120_app mutex lifecycle, QPC monotonicity, and error hooks" {
    var mtx: ?*anyopaque = null;
    try std.testing.expectEqual(_Thrd_success, _Mtx_init(&mtx, _Mtx_plain | _Mtx_recursive));
    try std.testing.expect(mtx != null);
    try std.testing.expectEqual(_Thrd_success, _Mtx_lock(&mtx));
    try std.testing.expectEqual(_Thrd_success, _Mtx_lock(&mtx));
    try std.testing.expectEqual(_Thrd_success, _Mtx_unlock(&mtx));
    try std.testing.expectEqual(_Thrd_success, _Mtx_unlock(&mtx));
    _Mtx_destroy(&mtx);
    try std.testing.expect(mtx == null);

    _Thrd_yield();
    const xt = xtime{ .sec = 0, .nsec = 100 };
    _Thrd_sleep(&xt);

    const t1 = _Query_perf_counter();
    const t2 = _Query_perf_counter();
    try std.testing.expect(t2 > t1);
    try std.testing.expectEqual(@as(i64, 10_000_000), _Query_perf_frequency());

    _Xlength_error("vector too long");
    _Xout_of_range("invalid index");
    try std.testing.expect(g_last_err_count.load(.acquire) >= 2);
}
