// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE connect.dll (x86_64, i386, aarch64).
// From-scratch Network Connectivity Wizard & Internet Status API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn DllGetClassObject(_: ?*const sc.Guid, _: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return sc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn IsInternetConnected() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn IsInternetConnectedGUID(_: ?*const sc.Guid) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn HrIsInternetConnected() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn GetInternetConnected(_: ?*anyopaque) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn GetNetworkConnected(_: ?*anyopaque) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn GetVPNConnected(_: ?*anyopaque) callconv(win_cc) i32 {
    return sc.S_FALSE;
}
