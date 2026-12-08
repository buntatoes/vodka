// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch mprapi.dll (Multi-Protocol Router Administration API).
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

pub export fn MprAdminIsServiceRunning(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return 0;
}

pub export fn MprAdminGetErrorString(_: u32, out_str: ?*?[*:0]u16) callconv(win_cc) u32 {
    if (out_str) |p| p.* = null;
    return net.ERROR_NOT_FOUND;
}

pub export fn MprConfigServerConnect(_: ?[*:0]const u16, handle_out: ?*usize) callconv(win_cc) u32 {
    const out = handle_out orelse return net.ERROR_INVALID_PARAMETER;
    out.* = 0x4E01;
    return net.ERROR_SUCCESS;
}

pub export fn MprConfigServerDisconnect(_: usize) callconv(win_cc) void {}
