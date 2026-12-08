// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE rstrtmgr.dll (x86_64, i386, aarch64).
// From-scratch Restart Manager session handle pool & resource registration engine.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn RmStartSession(p_handle: ?*u32, flags: u32, str_key: ?[*]u16) callconv(win_cc) u32 {
    return sc.rmStartSession(p_handle, flags, str_key);
}

pub export fn RmJoinSession(p_handle: ?*u32, str_key: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.rmJoinSession(p_handle, str_key);
}

pub export fn RmEndSession(handle: u32) callconv(win_cc) u32 {
    return sc.rmEndSession(handle);
}

pub export fn RmRegisterResources(
    handle: u32,
    n_files: u32,
    rgs_files: ?[*]const ?[*:0]const u16,
    n_procs: u32,
    rg_procs: ?[*]const sc.RM_UNIQUE_PROCESS,
    n_svcs: u32,
    rgs_svcs: ?[*]const ?[*:0]const u16,
) callconv(win_cc) u32 {
    return sc.rmRegisterResources(handle, n_files, rgs_files, n_procs, rg_procs, n_svcs, rgs_svcs);
}

pub export fn RmGetList(
    handle: u32,
    pn_proc_info_needed: ?*u32,
    pn_proc_info: ?*u32,
    rg_affected_apps: ?[*]sc.RM_PROCESS_INFO,
    lpdw_reboot_reasons: ?*u32,
) callconv(win_cc) u32 {
    return sc.rmGetList(handle, pn_proc_info_needed, pn_proc_info, rg_affected_apps, lpdw_reboot_reasons);
}

pub export fn RmShutdown(handle: u32, action_flags: u32, status_cb: ?*const fn (u32) callconv(win_cc) void) callconv(win_cc) u32 {
    return sc.rmShutdown(handle, action_flags, status_cb);
}

pub export fn RmRestart(handle: u32, flags: u32, status_cb: ?*const fn (u32) callconv(win_cc) void) callconv(win_cc) u32 {
    return sc.rmRestart(handle, flags, status_cb);
}

pub export fn RmAddFilter(handle: u32, _: ?[*:0]const u16, _: ?*const sc.RM_UNIQUE_PROCESS, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return sc.rmModifyFilter(handle, true);
}

pub export fn RmRemoveFilter(handle: u32, _: ?[*:0]const u16, _: ?*const sc.RM_UNIQUE_PROCESS, _: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.rmModifyFilter(handle, false);
}

pub export fn RmGetFilterList(_: u32, _: ?[*]u8, _: u32, needed: ?*u32) callconv(win_cc) u32 {
    if (needed) |n| n.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn RmCancelCurrentTask(_: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

test "rstrtmgr session start, join, register, getlist, shutdown, restart & end" {
    var h: u32 = 0;
    var key: [64]u16 = @splat(0);
    try std.testing.expectEqual(sc.ERROR_SUCCESS, RmStartSession(&h, 0, &key));
    var joined: u32 = 0;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, RmJoinSession(&joined, @ptrCast(&key)));
    try std.testing.expectEqual(h, joined);

    var needed: u32 = 99;
    var count: u32 = 0;
    var reason: u32 = 99;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, RmGetList(h, &needed, &count, null, &reason));
    try std.testing.expectEqual(@as(u32, 0), needed);
    try std.testing.expectEqual(@as(u32, 0), reason);

    try std.testing.expectEqual(sc.ERROR_SUCCESS, RmShutdown(h, 0, null));
    try std.testing.expectEqual(sc.ERROR_SUCCESS, RmRestart(h, 0, null));
    try std.testing.expectEqual(sc.ERROR_SUCCESS, RmEndSession(h));
    try std.testing.expectEqual(sc.ERROR_INVALID_HANDLE, RmEndSession(h));
}
