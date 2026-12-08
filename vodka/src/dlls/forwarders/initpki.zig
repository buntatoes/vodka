// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE initpki.dll — PKI certificate store & notification initialization.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

var g_pki_initialized: bool = false;
var g_pki_init_count: u32 = 0;
var g_notify_epoch: u32 = 0;

pub export fn InitializePKI() callconv(abi.win_cc) i32 {
    g_pki_initialized = true;
    g_pki_init_count += 1;
    return abi.S_OK;
}

pub export fn InitializeChangeNotify() callconv(abi.win_cc) abi.DllBool {
    g_notify_epoch += 1;
    return abi.dllTrue();
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    _ = InitializePKI();
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    g_pki_initialized = false;
    return fwd.selfRegisterOk();
}

test "initpki initialization and change notify epoch tracking" {
    const before_init = g_pki_init_count;
    const before_epoch = g_notify_epoch;

    try std.testing.expectEqual(abi.S_OK, InitializePKI());
    try std.testing.expect(g_pki_initialized);
    try std.testing.expectEqual(before_init + 1, g_pki_init_count);

    try std.testing.expectEqual(abi.dllTrue(), InitializeChangeNotify());
    try std.testing.expectEqual(before_epoch + 1, g_notify_epoch);

    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
    try std.testing.expect(!g_pki_initialized);
}
