// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch jsproxy.dll (JScript Auto-Proxy Configuration API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

var g_direct_str = "DIRECT".*;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn InternetInitializeAutoProxyDll(_: u32, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*anyopaque, _: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn InternetDeInitializeAutoProxyDll(_: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn InternetGetProxyInfo(_: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: u32, out_proxy: ?*?[*:0]u8, out_len: ?*u32) callconv(win_cc) i32 {
    if (out_proxy) |p| p.* = @ptrCast(&g_direct_str);
    if (out_len) |l| l.* = 7;
    return 1;
}
