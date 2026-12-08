// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch dhcpcsvc.dll (DHCP Client Service API).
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

pub export fn DhcpCApiInitialize(version: ?*u32) callconv(win_cc) u32 {
    if (version) |v| v.* = 2;
    return net.ERROR_SUCCESS;
}

pub export fn DhcpCApiCleanup() callconv(win_cc) void {}

pub export fn DhcpRequestParams(
    _: u32,
    _: ?*anyopaque,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?[*]u8,
    buf_size: ?*u32,
    _: ?[*:0]const u16,
) callconv(win_cc) u32 {
    if (buf_size) |b| b.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn DhcpUndoRequestParams(_: u32, _: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn DhcpRegisterParamChange(_: u32, _: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: ?*anyopaque, handle: ?*usize) callconv(win_cc) u32 {
    if (handle) |h| h.* = 0xDC01;
    return net.ERROR_SUCCESS;
}

pub export fn DhcpDeRegisterParamChange(_: u32, _: ?*anyopaque, _: usize) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}
