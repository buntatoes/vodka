// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE windows.networking.connectivity.dll (x86_64, i386, aarch64).
// From-scratch WinRT Windows.Networking.Connectivity activation server.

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
    const prefixes = [_][]const u8{"Windows.Networking.Connectivity"};
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 { return core.S_OK; }
pub export fn DllUnregisterServer() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetHostNameMediaStreamingMode(_: i32) callconv(win_cc) i32 { return core.S_OK; }
pub export fn FixDisabledComponentsForTeredo() callconv(win_cc) i32 { return core.S_OK; }
pub export fn RefreshTeredoClientState() callconv(win_cc) i32 { return core.S_OK; }
pub export fn TeredoExtAcquireTeredoConsumerHandle(h: ?*?*anyopaque) callconv(win_cc) i32 {
    if (h) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn TeredoExtReleaseTeredoConsumerHandle(_: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
