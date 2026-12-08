// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch qwave.dll (Quality Windows Audio/Video Experience QoS API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

var g_qos_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn QOSCreateHandle(_: ?*const anyopaque, handle_out: ?*usize) callconv(win_cc) i32 {
    const out = handle_out orelse return 0;
    out.* = 0x9100 + g_qos_id.fetchAdd(1, .monotonic);
    return 1;
}

pub export fn QOSCloseHandle(h: usize) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn QOSAddSocketToFlow(h: usize, _: net.SOCKET, _: ?*const net.SockAddr, _: u32, _: u32, flow_id: ?*u32) callconv(win_cc) i32 {
    if (h == 0) return 0;
    if (flow_id) |f| {
        if (f.* == 0) f.* = g_qos_id.fetchAdd(1, .monotonic);
    }
    return 1;
}

pub export fn QOSRemoveSocketFromFlow(h: usize, _: net.SOCKET, _: u32, _: u32) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn QOSSetFlow(h: usize, _: u32, _: u32, _: u32, _: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn QOSQueryFlow(h: usize, _: u32, _: u32, buf_size: ?*u32, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (h == 0) return 0;
    if (buf_size) |b| b.* = 0;
    return 1;
}
