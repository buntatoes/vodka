// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3d10core.dll (x86_64, i386, aarch64).
// From-scratch Direct3D 10 core device layer creation.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn D3D10CoreCreateDevice(
    _: ?*anyopaque,
    _: ?*anyopaque,
    flags: u32,
    feature_level: u32,
    pp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_dev orelse return gfx.E_INVALIDARG;
    const fl = if (feature_level != 0) feature_level else gfx.D3D_FEATURE_LEVEL_10_1;
    const dev = gfx.createD3D10DeviceObject(flags, fl) orelse return gfx.E_OUTOFMEMORY;
    out.* = dev;
    return gfx.S_OK;
}

pub export fn D3D10CoreRegisterLayers() callconv(win_cc) i32 {
    return gfx.S_OK;
}

pub export fn D3D10CoreGetVersion() callconv(win_cc) u32 {
    return 0x000A0001;
}

test "Vodka PE d3d10core D3D10CoreCreateDevice" {
    var dev: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, D3D10CoreCreateDevice(null, null, 0, gfx.D3D_FEATURE_LEVEL_10_1, &dev));
    defer _ = gfx.comRelease(dev.?);
    try std.testing.expectEqual(gfx.S_OK, D3D10CoreRegisterLayers());
}
