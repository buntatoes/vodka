// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wmiutils.dll (x86_64, i386, aarch64).
// From-scratch WMI Path & StatusCodeText COM utilities.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const cc.Guid, riid: ?*const cc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{
            .clsid = cc.CLSID_WbemStatusCodeText,
            .iid = @import("vodka_dll_common").pe_abi.IID_IUnknown,
            .instance = &com_base.g_empty_factory,
        },
        .{
            .clsid = cc.CLSID_WbemDefPath,
            .iid = @import("vodka_dll_common").pe_abi.IID_IUnknown,
            .instance = &com_base.g_empty_factory,
        },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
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
