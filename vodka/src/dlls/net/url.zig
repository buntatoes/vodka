// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch url.dll (Internet Shortcut Shell Extension API).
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

pub export fn InetIsOffline(_: u32) callconv(win_cc) i32 {
    return 0; // Online
}

pub export fn FileProtocolHandler(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn FileProtocolHandlerA(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn OpenURL(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn OpenURLA(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn TelnetProtocolHandler(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn TelnetProtocolHandlerA(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn AddMIMEFileTypesPS(_: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.S_OK;
}
