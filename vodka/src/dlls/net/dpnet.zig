// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch dpnet.dll (DirectPlay 8 Networking COM API).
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

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DllGetClassObject(rclsid: ?*const net.Guid, riid: ?*const net.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return net.standardDllGetClassObject(rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DirectPlay8Create(iid: ?*const net.Guid, ppv: ?*?*anyopaque, outer: ?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return net.E_POINTER;
    if (outer != null) return net.CLASS_E_NOAGGREGATION;
    if (iid == null) return net.E_INVALIDARG;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}
