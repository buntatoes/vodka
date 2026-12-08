// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cryptowinrt.dll (x86_64, i386, aarch64).
// From-scratch WinRT Windows.Security.Cryptography activation server.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{
        "Windows.Security.Cryptography",
    };
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

test "cryptowinrt activates Windows.Security.Cryptography.CryptographicBuffer" {
    var hs: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.windowsCreateStringAscii("Windows.Security.Cryptography.CryptographicBuffer", &hs));
    defer _ = core.windowsDeleteString(hs);
    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetActivationFactory(hs, &fac));
    try std.testing.expect(fac != null);
}
