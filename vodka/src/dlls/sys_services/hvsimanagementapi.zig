// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE hvsimanagementapi.dll (x86_64, i386, aarch64).
// From-scratch Windows Defender Application Guard (HVSI) WinRT/COM API.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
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

pub export fn DllGetActivationFactory(_: ?*anyopaque, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_factory orelse return sc.E_POINTER;
    out.* = null;
    return sc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllGetClassObject(_: ?*const sc.Guid, _: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return sc.CLASS_E_CLASSNOTAVAILABLE;
}
