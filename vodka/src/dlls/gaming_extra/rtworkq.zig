// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE rtworkq.dll (x86_64, i386, aarch64).
// From-scratch Real-Time Work Queue (RTWorkQ) platform, work queues,
// MMCSS registration, and IRtwqAsyncResult callback dispatcher.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn RtwqStartup() callconv(win_cc) i32 {
    return core.rtwqStartupImpl();
}

pub export fn RtwqShutdown() callconv(win_cc) i32 {
    return core.rtwqShutdownImpl();
}

pub export fn RtwqLockPlatform() callconv(win_cc) i32 {
    return core.rtwqLockPlatformImpl();
}

pub export fn RtwqUnlockPlatform() callconv(win_cc) i32 {
    return core.rtwqUnlockPlatformImpl();
}

pub export fn RtwqGetPlatform(out_platform: ?*u32) callconv(win_cc) i32 {
    if (out_platform) |p| p.* = 1;
    return core.S_OK;
}

pub export fn RtwqAllocateWorkQueue(queue_type: u32, out_id: ?*u32) callconv(win_cc) i32 {
    return core.rtwqAllocateWorkQueueImpl(queue_type, out_id);
}

pub export fn RtwqAllocateSerialWorkQueue(target_queue: u32, out_id: ?*u32) callconv(win_cc) i32 {
    return core.rtwqAllocateSerialWorkQueueImpl(target_queue, out_id);
}

pub export fn RtwqLockSharedWorkQueue(
    usage_class: ?[*:0]const u16,
    base_priority: i32,
    task_id: ?*u32,
    out_id: ?*u32,
) callconv(win_cc) i32 {
    return core.rtwqLockSharedWorkQueueImpl(usage_class, base_priority, task_id, out_id);
}

pub export fn RtwqLockWorkQueue(queue_id: u32) callconv(win_cc) i32 {
    return core.rtwqLockWorkQueueImpl(queue_id);
}

pub export fn RtwqUnlockWorkQueue(queue_id: u32) callconv(win_cc) i32 {
    return core.rtwqUnlockWorkQueueImpl(queue_id);
}

pub export fn RtwqCreateAsyncResult(
    app_object: ?*anyopaque,
    callback: ?*anyopaque,
    state: ?*anyopaque,
    out_result: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.rtwqCreateAsyncResultImpl(app_object, callback, state, out_result);
}

pub export fn RtwqInvokeCallback(result_ptr: ?*anyopaque) callconv(win_cc) i32 {
    return core.rtwqInvokeCallbackImpl(result_ptr);
}

pub export fn RtwqPutWorkItem(queue_id: u32, priority: i32, result_ptr: ?*anyopaque) callconv(win_cc) i32 {
    return core.rtwqPutWorkItemImpl(queue_id, priority, result_ptr);
}

pub export fn RtwqScheduleWorkItem(result_ptr: ?*anyopaque, timeout_ms: i64, out_key: ?*u64) callconv(win_cc) i32 {
    return core.rtwqScheduleWorkItemImpl(result_ptr, timeout_ms, out_key);
}

pub export fn RtwqCancelWorkItem(_: u64) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqPutWaitingWorkItem(_: usize, _: i32, result_ptr: ?*anyopaque, out_key: ?*u64) callconv(win_cc) i32 {
    return core.rtwqScheduleWorkItemImpl(result_ptr, 0, out_key);
}

pub export fn RtwqPutMultipleWaitingWorkItem(_: u32, _: ?*const usize, _: i32, result_ptr: ?*anyopaque, out_key: ?*u64) callconv(win_cc) i32 {
    return core.rtwqScheduleWorkItemImpl(result_ptr, 0, out_key);
}

pub export fn RtwqCancelMultipleWaitingWorkItem(_: u64) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqAddPeriodicCallback(_: ?*anyopaque, _: ?*anyopaque, out_key: ?*u32) callconv(win_cc) i32 {
    if (out_key) |k| k.* = core.rtwqNextPeriodicKey();
    return core.S_OK;
}

pub export fn RtwqRemovePeriodicCallback(_: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqBeginRegisterWorkQueueWithMMCSS(
    queue_id: u32,
    usage_class: ?[*:0]const u16,
    task_id: u32,
    priority: i32,
    cb: ?*anyopaque,
    state: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.rtwqRegisterWorkQueueMMCSSImpl(queue_id, usage_class, task_id, priority, cb, state);
}

pub export fn RtwqEndRegisterWorkQueueWithMMCSS(result_ptr: ?*anyopaque, out_task_id: ?*u32) callconv(win_cc) i32 {
    if (result_ptr == null) return core.E_INVALIDARG;
    if (out_task_id) |p| p.* = 1;
    return core.S_OK;
}

pub export fn RtwqBeginUnregisterWorkQueueWithMMCSS(queue_id: u32, cb: ?*anyopaque, state: ?*anyopaque) callconv(win_cc) i32 {
    return core.rtwqRegisterWorkQueueMMCSSImpl(queue_id, null, 0, 0, cb, state);
}

pub export fn RtwqEndUnregisterWorkQueueWithMMCSS(result_ptr: ?*anyopaque) callconv(win_cc) i32 {
    return if (result_ptr != null) core.S_OK else core.E_INVALIDARG;
}

pub export fn RtwqGetWorkQueueMMCSSClass(queue_id: u32, buf: ?[*]u16, cch_in_out: ?*u32) callconv(win_cc) i32 {
    return core.rtwqGetWorkQueueMMCSSClassImpl(queue_id, buf, cch_in_out);
}

pub export fn RtwqGetWorkQueueMMCSSTaskId(queue_id: u32, out_id: ?*u32) callconv(win_cc) i32 {
    return core.rtwqGetWorkQueueMMCSSTaskIdImpl(queue_id, out_id);
}

pub export fn RtwqGetWorkQueueMMCSSPriority(queue_id: u32, out_prio: ?*i32) callconv(win_cc) i32 {
    return core.rtwqGetWorkQueueMMCSSPriorityImpl(queue_id, out_prio);
}

pub export fn RtwqRegisterPlatformWithMMCSS(_: ?[*:0]const u16, task_id: ?*u32, _: i32) callconv(win_cc) i32 {
    if (task_id) |p| {
        if (p.* == 0) p.* = 1;
    }
    return core.S_OK;
}

pub export fn RtwqUnregisterPlatformFromMMCSS() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqRegisterPlatformEvents(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqUnregisterPlatformEvents(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqJoinWorkQueue(_: u32, _: usize, out_cookie: ?*usize) callconv(win_cc) i32 {
    if (out_cookie) |c| c.* = 1;
    return core.S_OK;
}

pub export fn RtwqUnjoinWorkQueue(_: u32, _: usize) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqSetDeadline(_: u32, _: i64, out_handle: ?*usize) callconv(win_cc) i32 {
    if (out_handle) |h| h.* = core.rtwqNextDeadlineId();
    return core.S_OK;
}

pub export fn RtwqSetDeadline2(_: u32, _: i64, _: i64, out_handle: ?*usize) callconv(win_cc) i32 {
    if (out_handle) |h| h.* = core.rtwqNextDeadlineId();
    return core.S_OK;
}

pub export fn RtwqCancelDeadline(_: usize) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RtwqSetLongRunning(_: u32, _: i32) callconv(win_cc) i32 {
    return core.S_OK;
}

test "rtworkq startup, serial queue, MMCSS class, and async work item" {
    try std.testing.expectEqual(core.S_OK, RtwqStartup());
    defer _ = RtwqShutdown();

    var qid: u32 = 0;
    try std.testing.expectEqual(core.S_OK, RtwqAllocateWorkQueue(0, &qid));
    var serial_qid: u32 = 0;
    try std.testing.expectEqual(core.S_OK, RtwqAllocateSerialWorkQueue(qid, &serial_qid));
    try std.testing.expect(serial_qid != qid);

    var cls_w = [_]u16{ 'A', 'u', 'd', 'i', 'o', 0 };
    var task_id: u32 = 0;
    var shared_qid: u32 = 0;
    try std.testing.expectEqual(core.S_OK, RtwqLockSharedWorkQueue(@ptrCast(&cls_w), 2, &task_id, &shared_qid));

    var out_cls: [16]u16 = undefined;
    var cch: u32 = 16;
    try std.testing.expectEqual(core.S_OK, RtwqGetWorkQueueMMCSSClass(shared_qid, &out_cls, &cch));
    try std.testing.expectEqual(@as(u32, 6), cch);

    var ar: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, RtwqCreateAsyncResult(null, null, null, &ar));
    try std.testing.expectEqual(core.S_OK, RtwqPutWorkItem(serial_qid, 0, ar));
    _ = core.comRelease(ar.?);

    try std.testing.expectEqual(core.S_OK, RtwqUnlockWorkQueue(shared_qid));
    try std.testing.expectEqual(core.S_OK, RtwqUnlockWorkQueue(serial_qid));
    try std.testing.expectEqual(core.S_OK, RtwqUnlockWorkQueue(qid));
}
