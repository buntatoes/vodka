// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE evr.dll (x86_64, i386, aarch64).
// From-scratch Enhanced Video Renderer (EVR) renderer/presenter/mixer/DX surface buffer APIs.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn MFCreateVideoRenderer(_: ?*const abi.Guid, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_sink orelse return gfx.E_POINTER;
    const obj = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn MFCreateVideoRendererActivate(hwnd_video: usize, pp_activate: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_activate orelse return gfx.E_POINTER;
    const obj = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    obj.hwnd = hwnd_video;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn MFCreateVideoPresenter(owner: ?*anyopaque, _: ?*const abi.Guid, _: ?*const abi.Guid, pp_pres: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_pres orelse return gfx.E_POINTER;
    const obj = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    obj.extra_ptr = owner;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn MFCreateVideoMixer(owner: ?*anyopaque, _: ?*const abi.Guid, _: ?*const abi.Guid, pp_mixer: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_mixer orelse return gfx.E_POINTER;
    const obj = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    obj.extra_ptr = owner;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn MFCreateVideoSampleFromSurface(surf: ?*anyopaque, pp_sample: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_sample orelse return gfx.E_POINTER;
    const obj = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    obj.extra_ptr = surf;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn MFCreateDXSurfaceBuffer(_: ?*const abi.Guid, surf: ?*anyopaque, bottom_up: i32, pp_buf: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_buf orelse return gfx.E_POINTER;
    const obj = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    obj.extra_ptr = surf;
    obj.flags = if (bottom_up != 0) 1 else 0;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn EVRInitServices(_: ?*anyopaque) callconv(win_cc) i32 {
    return gfx.S_OK;
}

pub export fn DllGetClassObject(_: ?*const abi.Guid, _: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return abi.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return gfx.S_FALSE;
}

test "Vodka PE evr renderer, presenter, mixer, and DX surface buffer" {
    var r: ?*anyopaque = null;
    var p: ?*anyopaque = null;
    var m: ?*anyopaque = null;
    var b: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, MFCreateVideoRenderer(null, &r));
    defer _ = gfx.comRelease(r.?);
    try std.testing.expectEqual(gfx.S_OK, MFCreateVideoPresenter(null, null, null, &p));
    defer _ = gfx.comRelease(p.?);
    try std.testing.expectEqual(gfx.S_OK, MFCreateVideoMixer(null, null, null, &m));
    defer _ = gfx.comRelease(m.?);
    try std.testing.expectEqual(gfx.S_OK, MFCreateDXSurfaceBuffer(null, null, 0, &b));
    defer _ = gfx.comRelease(b.?);
    try std.testing.expectEqual(gfx.S_OK, EVRInitServices(r));
}
