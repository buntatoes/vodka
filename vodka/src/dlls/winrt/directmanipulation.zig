// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE directmanipulation.dll (x86_64, i386, aarch64).
// From-scratch DirectManipulation COM and WinRT server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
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

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = core.CLSID_DirectManipulationManager,
        .iid = core.IID_IUnknown,
        .instance = &com_base.g_empty_factory,
    }};
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{"Windows.UI.Input"};
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn InitializeDManipHook() callconv(win_cc) i32 {
    return core.S_OK;
}
