// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch srvsvc.dll (Server Service API).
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

pub export fn ServiceMain(_: u32, _: ?[*]?[*:0]u16) callconv(win_cc) void {}

pub export fn NetServerGetInfo(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netServerGetInfo(level, buf_out);
}

pub export fn NetShareEnum(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    return net.netShareEnum(level, buf_out, entries_read, total_entries);
}

pub export fn NetShareGetInfo(_: ?[*:0]const u16, _: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netShareEnum(level, buf_out, null, null);
}
