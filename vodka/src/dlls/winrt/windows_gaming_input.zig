// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE windows.gaming.input.dll (x86_64, i386, aarch64).
// From-scratch WinRT Windows.Gaming.Input activation server (Gamepad, RawGameController, etc.).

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
    const prefixes = [_][]const u8{"Windows.Gaming.Input"};
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

test "windows_gaming_input activates Windows.Gaming.Input.Gamepad and rejects unrelated" {
    var hs: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.windowsCreateStringAscii("Windows.Gaming.Input.Gamepad", &hs));
    defer _ = core.windowsDeleteString(hs);

    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetActivationFactory(hs, &fac_ptr));
    try std.testing.expect(fac_ptr != null);

    const fac: *core.WinRtObject = @ptrCast(@alignCast(fac_ptr.?));
    const vtbl: *const core.IActivationFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));
    var inst_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, vtbl.ActivateInstance(fac, &inst_ptr));
    try std.testing.expect(inst_ptr != null);

    const inst: *core.WinRtObject = @ptrCast(@alignCast(inst_ptr.?));
    const ivtbl: *const core.IInspectableVtbl = @ptrCast(@alignCast(inst.lpVtbl));
    _ = ivtbl.Release(inst);
    _ = vtbl.Release(fac);

    var bad_hs: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.windowsCreateStringAscii("Windows.Storage.StorageFile", &bad_hs));
    defer _ = core.windowsDeleteString(bad_hs);
    var bad_fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.CLASS_E_CLASSNOTAVAILABLE, DllGetActivationFactory(bad_hs, &bad_fac));
}
