// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch sensapi.dll (System Event Notification Service Connectivity API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const QocInfo = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwInSpeed: u32,
    dwOutSpeed: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn IsNetworkAlive(flags: ?*u32) callconv(win_cc) i32 {
    if (flags) |f| f.* = 0x00000001; // NETWORK_ALIVE_LAN
    return 1;
}

pub export fn IsDestinationReachableA(dest: ?[*:0]const u8, qoc: ?*QocInfo) callconv(win_cc) i32 {
    if (dest == null) return 0;
    if (qoc) |q| {
        q.dwFlags = 1;
        q.dwInSpeed = 100_000_000;
        q.dwOutSpeed = 100_000_000;
    }
    return 1;
}

pub export fn IsDestinationReachableW(dest: ?[*:0]const u16, qoc: ?*QocInfo) callconv(win_cc) i32 {
    if (dest == null) return 0;
    if (qoc) |q| {
        q.dwFlags = 1;
        q.dwInSpeed = 100_000_000;
        q.dwOutSpeed = 100_000_000;
    }
    return 1;
}
