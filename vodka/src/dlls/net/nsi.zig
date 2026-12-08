// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch nsi.dll (Network Store Interface User-Mode API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn NsiGetParameter(_: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: u32, out_buf: ?[*]u8, out_len: u32, _: u32) callconv(win_cc) u32 {
    if (out_buf != null and out_len > 0) @memset(out_buf.?[0..out_len], 0);
    return net.ERROR_SUCCESS;
}

pub export fn NsiGetParameterEx(_: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn NsiGetAllParameters(_: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, rw: ?[*]u8, rw_len: u32, dyn: ?[*]u8, dyn_len: u32, stat: ?[*]u8, stat_len: u32) callconv(win_cc) u32 {
    if (rw != null and rw_len > 0) @memset(rw.?[0..rw_len], 0);
    if (dyn != null and dyn_len > 0) @memset(dyn.?[0..dyn_len], 0);
    if (stat != null and stat_len > 0) @memset(stat.?[0..stat_len], 0);
    return net.ERROR_SUCCESS;
}

pub export fn NsiGetAllParametersEx(_: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn NsiAllocateAndGetTable(
    _: u32,
    _: ?*const anyopaque,
    _: u32,
    keys_out: ?*?*anyopaque,
    _: u32,
    rw_out: ?*?*anyopaque,
    _: u32,
    dyn_out: ?*?*anyopaque,
    _: u32,
    stat_out: ?*?*anyopaque,
    _: u32,
    count_out: ?*u32,
    _: u8,
) callconv(win_cc) u32 {
    if (keys_out) |p| p.* = null;
    if (rw_out) |p| p.* = null;
    if (dyn_out) |p| p.* = null;
    if (stat_out) |p| p.* = null;
    if (count_out) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NsiFreeTable(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}

pub export fn NsiEnumerateObjectsAllParameters(_: u32, _: u32, _: ?*const anyopaque, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, count: ?*u32) callconv(win_cc) u32 {
    if (count) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NsiEnumerateObjectsAllParametersEx(_: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn NsiRequestChangeNotification(_: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: ?*anyopaque, handle: ?*usize) callconv(win_cc) u32 {
    if (handle) |h| h.* = 0x9501;
    return net.ERROR_SUCCESS;
}

pub export fn NsiRequestChangeNotificationEx(_: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn NsiCancelChangeNotification(_: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}
