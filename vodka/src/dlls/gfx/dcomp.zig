// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dcomp.dll (x86_64, i386, aarch64).
// From-scratch DirectComposition device, target, visual, and surface handle APIs.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

var g_next_surface_handle: std.atomic.Value(u32) = std.atomic.Value(u32).init(0xDC0001);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn DCompositionCreateDevice(
    dxgi_dev: ?*anyopaque,
    _: ?*const anyopaque,
    pp_dcomp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_dcomp_dev orelse return gfx.E_POINTER;
    const dev = gfx.createDCompDeviceObject(dxgi_dev) orelse return gfx.E_OUTOFMEMORY;
    out.* = dev;
    return gfx.S_OK;
}

pub export fn DCompositionCreateDevice2(
    rendering_dev: ?*anyopaque,
    iid: ?*const anyopaque,
    pp_dcomp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return DCompositionCreateDevice(rendering_dev, iid, pp_dcomp_dev);
}

pub export fn DCompositionCreateDevice3(
    rendering_dev: ?*anyopaque,
    iid: ?*const anyopaque,
    pp_dcomp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return DCompositionCreateDevice(rendering_dev, iid, pp_dcomp_dev);
}

pub export fn DCompositionCreateSurfaceHandle(
    desired_access: u32,
    _: ?*const anyopaque,
    surface_handle: ?*usize,
) callconv(win_cc) i32 {
    _ = desired_access;
    const out = surface_handle orelse return gfx.E_INVALIDARG;
    out.* = @as(usize, g_next_surface_handle.fetchAdd(1, .acq_rel));
    return gfx.S_OK;
}

test "Vodka PE dcomp device, visual, target, and surface handle" {
    var dev: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, DCompositionCreateDevice3(null, null, &dev));
    defer _ = gfx.comRelease(dev.?);

    const vtbl: *const gfx.IDCompositionDeviceVtbl = @ptrCast(@alignCast(gfx.headerFromPtr(dev.?).lpVtbl));
    var target: ?*anyopaque = null;
    var visual: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, vtbl.CreateTargetForHwnd(dev.?, 0x1234, 1, &target));
    defer _ = gfx.comRelease(target.?);
    try std.testing.expectEqual(gfx.S_OK, vtbl.CreateVisual(dev.?, &visual));
    defer _ = gfx.comRelease(visual.?);
    const tvtbl: *const gfx.IDCompositionTargetVtbl = @ptrCast(@alignCast(gfx.headerFromPtr(target.?).lpVtbl));
    try std.testing.expectEqual(gfx.S_OK, tvtbl.SetRoot(target.?, visual));
    try std.testing.expectEqual(gfx.S_OK, vtbl.Commit(dev.?));

    var h: usize = 0;
    try std.testing.expectEqual(gfx.S_OK, DCompositionCreateSurfaceHandle(1, null, &h));
    try std.testing.expect(h != 0);
}
