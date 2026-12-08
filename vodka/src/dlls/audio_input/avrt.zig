// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE avrt.dll (x86_64, i386, aarch64).
// From-scratch Multimedia Class Scheduler Service (MMCSS) thread priority APIs.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_group_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn AvSetMmThreadCharacteristicsA(_: ?[*:0]const u8, task_index: ?*u32) callconv(win_cc) usize {
    return core.avrtRegisterTask(task_index);
}

pub export fn AvSetMmThreadCharacteristicsW(_: ?[*:0]const u16, task_index: ?*u32) callconv(win_cc) usize {
    return core.avrtRegisterTask(task_index);
}

pub export fn AvSetMmMaxThreadCharacteristicsA(_: ?[*:0]const u8, _: ?[*:0]const u8, task_index: ?*u32) callconv(win_cc) usize {
    return core.avrtRegisterTask(task_index);
}

pub export fn AvSetMmMaxThreadCharacteristicsW(_: ?[*:0]const u16, _: ?[*:0]const u16, task_index: ?*u32) callconv(win_cc) usize {
    return core.avrtRegisterTask(task_index);
}

pub export fn AvRevertMmThreadCharacteristics(avrt_handle: usize) callconv(win_cc) i32 {
    return core.avrtRevertTask(avrt_handle);
}

pub export fn AvSetMmThreadPriority(avrt_handle: usize, priority: i32) callconv(win_cc) i32 {
    return core.avrtSetPriority(avrt_handle, priority);
}

pub export fn AvQuerySystemResponsiveness(avrt_handle: usize, responsiveness: ?*u32) callconv(win_cc) i32 {
    if (avrt_handle == 0) return 0;
    const out = responsiveness orelse return 0;
    out.* = 20;
    return 1;
}

pub export fn AvRtCreateThreadOrderingGroup(context: ?*usize, _: ?*const i64, _: ?*core.Guid, _: ?*const i64) callconv(win_cc) i32 {
    const out = context orelse return 0;
    out.* = 0xA8000000 + g_group_id.fetchAdd(1, .acq_rel);
    return 1;
}

pub export fn AvRtCreateThreadOrderingGroupExA(context: ?*usize, p: ?*const i64, g: ?*core.Guid, t: ?*const i64, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return AvRtCreateThreadOrderingGroup(context, p, g, t);
}

pub export fn AvRtCreateThreadOrderingGroupExW(context: ?*usize, p: ?*const i64, g: ?*core.Guid, t: ?*const i64, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return AvRtCreateThreadOrderingGroup(context, p, g, t);
}

pub export fn AvRtJoinThreadOrderingGroup(context: ?*usize, _: ?*const core.Guid, _: i32) callconv(win_cc) i32 {
    const out = context orelse return 0;
    out.* = 0xA8000000 + g_group_id.fetchAdd(1, .acq_rel);
    return 1;
}

pub export fn AvRtWaitOnThreadOrderingGroup(context: usize) callconv(win_cc) i32 {
    return if (context != 0) 1 else 0;
}

pub export fn AvRtLeaveThreadOrderingGroup(context: usize) callconv(win_cc) i32 {
    return if (context != 0) 1 else 0;
}

pub export fn AvRtDeleteThreadOrderingGroup(context: usize) callconv(win_cc) i32 {
    return if (context != 0) 1 else 0;
}

test "Vodka PE avrt thread characteristics and priority lifecycle" {
    var task_idx: u32 = 0;
    const h = AvSetMmThreadCharacteristicsA("Pro Audio", &task_idx);
    try std.testing.expect(h != 0);
    try std.testing.expect(task_idx != 0);
    try std.testing.expectEqual(@as(i32, 1), AvSetMmThreadPriority(h, 2));
    var resp: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), AvQuerySystemResponsiveness(h, &resp));
    try std.testing.expectEqual(@as(u32, 20), resp);
    try std.testing.expectEqual(@as(i32, 1), AvRevertMmThreadCharacteristics(h));
}
