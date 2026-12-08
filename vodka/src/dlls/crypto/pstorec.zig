// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE pstorec.dll (x86_64, i386, aarch64).
// From-scratch Protected Storage COM client (PStoreCreateInstance).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

const g_pstore_vtbl = com_base.IUnknownVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
};
var g_pstore_inst = com_base.ComObject{ .lpVtbl = &g_pstore_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn PStoreCreateInstance(pp_provider: ?*?*anyopaque, _: ?*const cc.Guid, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const out = pp_provider orelse return cc.E_POINTER;
    out.* = &g_pstore_inst;
    return cc.S_OK;
}

pub export fn DllGetClassObject(_: ?*const cc.Guid, _: ?*const cc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return cc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}
