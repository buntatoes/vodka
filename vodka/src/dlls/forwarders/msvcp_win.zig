// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE msvcp_win.dll (Windows C++ STL Runtime).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const _Thrd_success: i32 = 0;
pub const _Thrd_nomem: i32 = 1;
pub const _Thrd_error: i32 = 4;

pub const _Mtx_recursive: i32 = 0x100;

pub const xtime = extern struct {
    sec: i64,
    nsec: i32,
};

const MAX_SLOTS = 64;

const MtxSlot = struct {
    used: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    locked: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    flags: i32 = 0,
    depth: u32 = 0,
};

const CndSlot = struct {
    used: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
};

var g_mutexes: [MAX_SLOTS]MtxSlot = @splat(.{});
var g_conds: [MAX_SLOTS]CndSlot = @splat(.{});
var g_perf_ticks = std.atomic.Value(usize).init(20_000_000);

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

fn findCnd(cnd: ?*?*anyopaque) ?*CndSlot {
    const holder = cnd orelse return null;
    const ptr = holder.* orelse return null;
    const addr = @intFromPtr(ptr);
    const base = @intFromPtr(&g_conds[0]);
    const end = base + @sizeOf(@TypeOf(g_conds));
    if (addr < base or addr >= end) return null;
    if ((addr - base) % @sizeOf(CndSlot) != 0) return null;
    const slot: *CndSlot = @ptrCast(@alignCast(ptr));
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

pub export fn _Cnd_init(cnd: ?*?*anyopaque) callconv(.c) i32 {
    const out = cnd orelse return _Thrd_error;
    out.* = null;
    for (&g_conds) |*slot| {
        if (slot.used.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.seq.store(0, .release);
            out.* = slot;
            return _Thrd_success;
        }
    }
    return _Thrd_nomem;
}

pub export fn _Cnd_signal(cnd: ?*?*anyopaque) callconv(.c) i32 {
    const slot = findCnd(cnd) orelse return _Thrd_error;
    _ = slot.seq.fetchAdd(1, .acq_rel);
    return _Thrd_success;
}

pub export fn _Cnd_broadcast(cnd: ?*?*anyopaque) callconv(.c) i32 {
    const slot = findCnd(cnd) orelse return _Thrd_error;
    _ = slot.seq.fetchAdd(1, .acq_rel);
    return _Thrd_success;
}

pub export fn _Cnd_destroy(cnd: ?*?*anyopaque) callconv(.c) void {
    const slot = findCnd(cnd) orelse return;
    slot.used.store(0, .release);
    cnd.?.* = null;
}

pub export fn _Query_perf_counter() callconv(.c) i64 {
    const v = g_perf_ticks.fetchAdd(100, .acq_rel);
    return @intCast(v);
}

pub export fn _Query_perf_frequency() callconv(.c) i64 {
    return 10_000_000;
}

test "msvcp_win mutex and condition variable lifecycle" {
    var mtx: ?*anyopaque = null;
    var cnd: ?*anyopaque = null;
    try std.testing.expectEqual(_Thrd_success, _Mtx_init(&mtx, 1));
    try std.testing.expectEqual(_Thrd_success, _Cnd_init(&cnd));

    try std.testing.expectEqual(_Thrd_success, _Mtx_lock(&mtx));
    try std.testing.expectEqual(_Thrd_success, _Cnd_signal(&cnd));
    try std.testing.expectEqual(_Thrd_success, _Cnd_broadcast(&cnd));
    try std.testing.expectEqual(_Thrd_success, _Mtx_unlock(&mtx));

    _Cnd_destroy(&cnd);
    _Mtx_destroy(&mtx);
    try std.testing.expect(cnd == null);
    try std.testing.expect(mtx == null);
    try std.testing.expectEqual(_Thrd_error, _Cnd_signal(&cnd));

    const a = _Query_perf_counter();
    const b = _Query_perf_counter();
    try std.testing.expect(b > a);
    try std.testing.expectEqual(@as(i64, 10_000_000), _Query_perf_frequency());
}
