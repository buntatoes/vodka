// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch rasapi32.dll (Remote Access Service API).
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

pub export fn RasEnumConnectionsA(_: ?*anyopaque, lpcb: ?*u32, lpc_conns: ?*u32) callconv(win_cc) u32 {
    if (lpcb) |p| p.* = 0;
    if (lpc_conns) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasEnumConnectionsW(_: ?*anyopaque, lpcb: ?*u32, lpc_conns: ?*u32) callconv(win_cc) u32 {
    if (lpcb) |p| p.* = 0;
    if (lpc_conns) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasEnumEntriesA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*anyopaque, lpcb: ?*u32, lpc_entries: ?*u32) callconv(win_cc) u32 {
    if (lpcb) |p| p.* = 0;
    if (lpc_entries) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasEnumEntriesW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, lpcb: ?*u32, lpc_entries: ?*u32) callconv(win_cc) u32 {
    if (lpcb) |p| p.* = 0;
    if (lpc_entries) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasEnumDevicesA(_: ?*anyopaque, lpcb: ?*u32, lpc_devs: ?*u32) callconv(win_cc) u32 {
    if (lpcb) |p| p.* = 0;
    if (lpc_devs) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasEnumDevicesW(_: ?*anyopaque, lpcb: ?*u32, lpc_devs: ?*u32) callconv(win_cc) u32 {
    if (lpcb) |p| p.* = 0;
    if (lpc_devs) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasHangUpA(_: usize) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn RasHangUpW(_: usize) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn RasDialA(_: ?*anyopaque, _: ?[*:0]const u8, _: ?*anyopaque, _: u32, _: ?*const anyopaque, conn_out: ?*usize) callconv(win_cc) u32 {
    if (conn_out) |c| c.* = 0;
    return 623; // ERROR_CANNOT_FIND_PHONEBOOK_ENTRY
}

pub export fn RasDialW(_: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*const anyopaque, conn_out: ?*usize) callconv(win_cc) u32 {
    if (conn_out) |c| c.* = 0;
    return 623;
}

pub export fn RasGetConnectStatusA(_: usize, _: ?*anyopaque) callconv(win_cc) u32 {
    return 668; // ERROR_CONNECTION_UNAVAIL
}

pub export fn RasGetConnectStatusW(_: usize, _: ?*anyopaque) callconv(win_cc) u32 {
    return 668;
}

pub export fn RasGetErrorStringA(_: u32, out: ?[*]u8, cap: u32) callconv(win_cc) u32 {
    if (out != null and cap > 0) _ = net.copyAsciiToBuf("RAS operation status", out.?[0..cap]);
    return net.ERROR_SUCCESS;
}

pub export fn RasGetErrorStringW(_: u32, out: ?[*]u16, cap: u32) callconv(win_cc) u32 {
    if (out != null and cap > 0) _ = net.asciiToUtf16Buf("RAS operation status", out.?[0..cap]);
    return net.ERROR_SUCCESS;
}

pub export fn RasGetAutodialEnableA(_: u32, enabled: ?*i32) callconv(win_cc) u32 {
    if (enabled) |e| e.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasGetAutodialEnableW(_: u32, enabled: ?*i32) callconv(win_cc) u32 {
    if (enabled) |e| e.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn RasSetAutodialEnableA(_: u32, _: i32) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn RasSetAutodialEnableW(_: u32, _: i32) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn RasValidateEntryNameA(_: ?[*:0]const u8, entry: ?[*:0]const u8) callconv(win_cc) u32 {
    const e = entry orelse return net.ERROR_INVALID_NAME;
    return if (net.lenA(e) > 0) net.ERROR_SUCCESS else net.ERROR_INVALID_NAME;
}

pub export fn RasValidateEntryNameW(_: ?[*:0]const u16, entry: ?[*:0]const u16) callconv(win_cc) u32 {
    const e = entry orelse return net.ERROR_INVALID_NAME;
    return if (net.lenW(e) > 0) net.ERROR_SUCCESS else net.ERROR_INVALID_NAME;
}

pub export fn RasConnectionNotificationA(_: usize, _: usize, _: u32) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn RasConnectionNotificationW(_: usize, _: usize, _: u32) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}
