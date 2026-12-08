// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3d11.dll (x86_64, i386, aarch64).
// Exposes D3D11CreateDevice, D3D11CreateDeviceAndSwapChain, D3D11CoreCreateDevice,
// D3D11CoreRegisterLayers, and D3D11On12CreateDevice backed by gfx/gfx_core.zig COM vtables.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx/gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

fn pickFeatureLevel(fls: ?[*]const u32, nfls: u32) u32 {
    if (fls == null or nfls == 0) return gfx.D3D_FEATURE_LEVEL_11_1;
    const arr = fls.?;
    for (0..nfls) |i| {
        const fl = arr[i];
        if (fl <= gfx.D3D_FEATURE_LEVEL_11_1 and fl >= gfx.D3D_FEATURE_LEVEL_9_1) {
            return fl;
        }
    }
    return gfx.D3D_FEATURE_LEVEL_11_1;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn D3D11CreateDevice(
    _: ?*anyopaque,
    _: u32,
    _: usize,
    flags: u32,
    fls: ?[*]const u32,
    nfls: u32,
    _: u32,
    pp_dev: ?*?*anyopaque,
    p_fl: ?*u32,
    pp_ctx: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const chosen_fl = pickFeatureLevel(fls, nfls);
    const pair = gfx.createD3D11DeviceAndContext(flags, chosen_fl) orelse return gfx.E_OUTOFMEMORY;
    if (p_fl) |fl| fl.* = chosen_fl;
    if (pp_dev) |d| {
        d.* = pair.dev;
    } else {
        _ = gfx.comRelease(pair.dev);
    }
    if (pp_ctx) |c| {
        c.* = pair.ctx;
    } else {
        _ = gfx.comRelease(pair.ctx);
    }
    return gfx.S_OK;
}

pub export fn D3D11CreateDeviceAndSwapChain(
    adp: ?*anyopaque,
    drv: u32,
    sw: usize,
    flags: u32,
    fls: ?[*]const u32,
    nfls: u32,
    sdk: u32,
    p_sc_desc: ?*const gfx.DxgiSwapChainDesc,
    pp_sc: ?*?*anyopaque,
    pp_dev: ?*?*anyopaque,
    p_fl: ?*u32,
    pp_ctx: ?*?*anyopaque,
) callconv(win_cc) i32 {
    var dev_ptr: ?*anyopaque = null;
    const hr = D3D11CreateDevice(adp, drv, sw, flags, fls, nfls, sdk, &dev_ptr, p_fl, pp_ctx);
    if (hr != gfx.S_OK) return hr;
    if (pp_sc) |s| {
        const w = if (p_sc_desc) |d| d.BufferDesc.Width else 1280;
        const h = if (p_sc_desc) |d| d.BufferDesc.Height else 720;
        const fmt = if (p_sc_desc) |d| d.BufferDesc.Format else gfx.DXGI_FORMAT_R8G8B8A8_UNORM;
        const cnt = if (p_sc_desc) |d| d.BufferCount else 2;
        const hwnd = if (p_sc_desc) |d| d.OutputWindow else 0;
        s.* = gfx.createSwapChainObject(dev_ptr, w, h, fmt, cnt, hwnd) orelse return gfx.E_OUTOFMEMORY;
    }
    if (pp_dev) |d| {
        d.* = dev_ptr;
    } else if (dev_ptr) |d| {
        _ = gfx.comRelease(d);
    }
    return gfx.S_OK;
}

pub export fn D3D11CoreCreateDevice(
    _: ?*anyopaque,
    _: ?*anyopaque,
    flags: u32,
    fls: ?[*]const u32,
    nfls: u32,
    pp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return D3D11CreateDevice(null, 0, 0, flags, fls, nfls, 7, pp_dev, null, null);
}

pub export fn D3D11CoreRegisterLayers(_: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return gfx.S_OK;
}

pub export fn D3D11On12CreateDevice(
    _: ?*anyopaque,
    flags: u32,
    fls: ?[*]const u32,
    nfls: u32,
    _: ?[*]const ?*anyopaque,
    _: u32,
    _: u32,
    pp_dev: ?*?*anyopaque,
    pp_ctx: ?*?*anyopaque,
    p_chosen_fl: ?*u32,
) callconv(win_cc) i32 {
    return D3D11CreateDevice(null, 0, 0, flags, fls, nfls, 7, pp_dev, p_chosen_fl, pp_ctx);
}

test "Vodka PE d3d11 D3D11CreateDevice returns feature level 11_1" {
    var dev: ?*anyopaque = null;
    var ctx: ?*anyopaque = null;
    var fl: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), D3D11CreateDevice(null, 1, 0, 0, null, 0, 7, &dev, &fl, &ctx));
    defer _ = gfx.comRelease(ctx.?);
    defer _ = gfx.comRelease(dev.?);
    try std.testing.expectEqual(@as(u32, 0xB100), fl);

    const dvtbl: *const gfx.ID3D11DeviceVtbl = @ptrCast(@alignCast(gfx.headerFromPtr(dev.?).lpVtbl));
    try std.testing.expectEqual(@as(u32, 0xB100), dvtbl.GetFeatureLevel(dev.?));

    var sc: ?*anyopaque = null;
    var dev2: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, D3D11CreateDeviceAndSwapChain(null, 1, 0, 0, null, 0, 7, null, &sc, &dev2, null, null));
    defer _ = gfx.comRelease(sc.?);
    defer _ = gfx.comRelease(dev2.?);
}
