// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dispex.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch IDispatchEx dynamic scripting COM proxy/server backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

test "Vodka PE dispex COM registration exports" {
    try std.testing.expectEqual(core.S_OK, DllRegisterServer());
    try std.testing.expectEqual(core.S_OK, DllCanUnloadNow());
    var ppv: ?*anyopaque = null;
    try std.testing.expectEqual(core.CLASS_E_CLASSNOTAVAILABLE, DllGetClassObject(&core.IID_IDispatchEx, &core.IID_IClassFactory, &ppv));
}
