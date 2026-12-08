// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE sas.dll — Secure Attention Sequence (Ctrl+Alt+Del) simulation API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

var g_sas_count: u32 = 0;
var g_last_as_user: bool = false;

pub export fn SendSAS(as_user: abi.DllBool) callconv(abi.win_cc) void {
    g_sas_count += 1;
    g_last_as_user = (as_user != abi.dllFalse());
}

test "sas SendSAS records Secure Attention Sequence dispatches" {
    const before = g_sas_count;
    SendSAS(abi.dllTrue());
    try std.testing.expectEqual(before + 1, g_sas_count);
    try std.testing.expect(g_last_as_user);

    SendSAS(abi.dllFalse());
    try std.testing.expectEqual(before + 2, g_sas_count);
    try std.testing.expect(!g_last_as_user);
}
