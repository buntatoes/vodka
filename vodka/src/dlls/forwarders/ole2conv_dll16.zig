// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win16 OLE2 Storage Converter (ole2conv.dll16) for Vodka.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const OLE2_CONV_VERSION: u32 = 0x00020003; // OLE 2.03

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn Ole2ConvVersion() callconv(abi.win_cc) u32 {
    return OLE2_CONV_VERSION;
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return fwd.canUnloadNow();
}

test "ole2conv_dll16 version and unload semantics" {
    try std.testing.expectEqual(OLE2_CONV_VERSION, Ole2ConvVersion());
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
