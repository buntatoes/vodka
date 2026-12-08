// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win16 OLE2 Thunk Layer (ole2thk.dll16) for Vodka.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

var g_initialized: bool = false;
var g_init_version: u32 = 0;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn Ole2ThkInit(dwVersion: u32) callconv(abi.win_cc) i32 {
    g_initialized = true;
    g_init_version = dwVersion;
    return abi.S_OK;
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

test "ole2thk_dll16 initialization and unload" {
    try std.testing.expectEqual(abi.S_OK, Ole2ThkInit(0x00020003));
    try std.testing.expect(g_initialized);
    try std.testing.expectEqual(@as(u32, 0x00020003), g_init_version);
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
