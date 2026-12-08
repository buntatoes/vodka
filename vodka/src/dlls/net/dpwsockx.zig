// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch dpwsockx.dll (DirectPlay WinSock Service Provider).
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

pub export fn SPInit(init_data: ?*anyopaque) callconv(win_cc) i32 {
    if (init_data == null) return net.E_INVALIDARG;
    return net.S_OK;
}

pub export fn DPWS_GetEnumPort() callconv(win_cc) u16 {
    return 47624;
}

pub export fn DPWS_BuildIPMessageHeader(_: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return net.S_OK;
}
