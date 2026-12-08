// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch traffic.dll (Windows Traffic Control API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

var g_tc_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn TcRegisterClient(_: u32, _: usize, _: ?*const anyopaque, handle_out: ?*usize) callconv(win_cc) u32 {
    const out = handle_out orelse return net.ERROR_INVALID_PARAMETER;
    out.* = 0x7C00 + g_tc_id.fetchAdd(1, .monotonic);
    return net.ERROR_SUCCESS;
}

pub export fn TcDeregisterClient(h: usize) callconv(win_cc) u32 {
    return if (h != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}

pub export fn TcEnumerateInterfaces(h: usize, buf_size: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    if (buf_size) |b| b.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn TcOpenInterfaceA(_: ?[*:0]const u8, ch: usize, _: usize, if_out: ?*usize) callconv(win_cc) u32 {
    if (ch == 0) return net.ERROR_INVALID_HANDLE;
    if (if_out) |p| p.* = 0x7D01;
    return net.ERROR_SUCCESS;
}

pub export fn TcOpenInterfaceW(_: ?[*:0]const u16, ch: usize, _: usize, if_out: ?*usize) callconv(win_cc) u32 {
    if (ch == 0) return net.ERROR_INVALID_HANDLE;
    if (if_out) |p| p.* = 0x7D02;
    return net.ERROR_SUCCESS;
}

pub export fn TcCloseInterface(h: usize) callconv(win_cc) u32 {
    return if (h != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}
