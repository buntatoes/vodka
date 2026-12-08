// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE amdxc64.dll (x86_64, i386, aarch64).
// From-scratch AMD Direct3D driver extension interface provider.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_module_handle: ?*anyopaque = null;

pub export fn DllMain(hinst: ?*anyopaque, reason: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (reason == 1) g_module_handle = hinst;
    return core.dllTrue();
}

pub export fn AmdExtD3DCreateInterface(outer: ?*anyopaque, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(.c) i32 {
    const out = ppv orelse return core.E_POINTER;
    if (outer == null or riid == null) {
        out.* = null;
        return core.E_INVALIDARG;
    }
    out.* = &core.g_amd_ext_factory;
    return core.S_OK;
}

pub export fn AmdGetDxcModuleHandle() callconv(win_cc) ?*anyopaque {
    return g_module_handle;
}

pub export fn GetSettingsBlobsAll(_: ?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

pub export fn OpenAdapter12(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

pub export fn OpenShimInterface(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

test "amdxc64 AmdExtD3DCreateInterface returns from-scratch factory" {
    var dummy: u32 = 0;
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, AmdExtD3DCreateInterface(&dummy, &core.IID_IUnknown, &out));
    try std.testing.expect(out != null);
}
