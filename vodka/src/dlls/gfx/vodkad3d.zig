// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vodkad3d.dll (x86_64, i386, aarch64).
// From-scratch unified Vulkan/Direct3D adapter & format translation backend.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn VodkaD3DCreate(flags: u32) callconv(win_cc) ?*anyopaque {
    return gfx.createD3D9Object(32 | flags, true);
}

pub export fn VodkaD3DGetAdapterCount(_: ?*anyopaque) callconv(win_cc) u32 {
    return 1;
}

pub export fn VodkaD3DGetAdapterIdentifier(
    _: ?*anyopaque,
    adapter: u32,
    _: u32,
    p_ident: ?*gfx.D3DAdapterIdentifier9,
) callconv(win_cc) i32 {
    if (adapter != 0) return gfx.D3DERR_INVALIDCALL;
    const ident = p_ident orelse return gfx.E_INVALIDARG;
    gfx.fillD3DAdapterIdentifier9(ident);
    return gfx.S_OK;
}

pub export fn VodkaD3DGetDeviceCaps(
    _: ?*anyopaque,
    adapter: u32,
    dev_type: u32,
    p_caps: ?*gfx.D3DCaps9,
) callconv(win_cc) i32 {
    if (adapter != 0) return gfx.D3DERR_INVALIDCALL;
    const caps = p_caps orelse return gfx.E_INVALIDARG;
    gfx.fillD3DCaps9(caps, dev_type);
    return gfx.S_OK;
}

pub export fn VodkaD3DCreateDevice(
    ctx: ?*anyopaque,
    adapter: u32,
    _: u32,
    hwnd: usize,
    flags: u32,
    pp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (adapter != 0) return gfx.D3DERR_INVALIDCALL;
    const out = pp_dev orelse return gfx.E_INVALIDARG;
    const dev = gfx.allocComObject(.d3d9_device, &gfx.g_d3d9_device_vtbl) orelse return gfx.E_OUTOFMEMORY;
    dev.hwnd = hwnd;
    dev.flags = flags;
    dev.extra_ptr = ctx;
    out.* = dev;
    return gfx.S_OK;
}

pub export fn VodkaD3DCheckDeviceFormat(
    _: ?*anyopaque,
    adapter: u32,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    check_format: u32,
) callconv(win_cc) i32 {
    if (adapter != 0) return gfx.D3DERR_INVALIDCALL;
    if (gfx.lookupFormat(check_format) != null or check_format == 21 or check_format == 22) {
        return gfx.S_OK;
    }
    return gfx.D3DERR_NOTAVAILABLE;
}

pub export fn VodkaD3DFormatToVkFormat(dxgi_fmt: u32) callconv(win_cc) u32 {
    return gfx.dxgiFormatToVkFormat(dxgi_fmt);
}

pub export fn VodkaD3DFormatBytesPerPixel(dxgi_fmt: u32) callconv(win_cc) u32 {
    return gfx.dxgiFormatBytesPerPixel(dxgi_fmt);
}

test "Vodka PE vodkad3d adapter, caps, device, and VkFormat lookup" {
    const inst = VodkaD3DCreate(0);
    try std.testing.expect(inst != null);
    defer _ = gfx.comRelease(inst.?);

    try std.testing.expectEqual(@as(u32, 1), VodkaD3DGetAdapterCount(inst));
    var ident: gfx.D3DAdapterIdentifier9 = undefined;
    try std.testing.expectEqual(gfx.S_OK, VodkaD3DGetAdapterIdentifier(inst, 0, 0, &ident));
    try std.testing.expectEqual(@as(u32, 0x1002), ident.VendorId);

    var caps: gfx.D3DCaps9 = undefined;
    try std.testing.expectEqual(gfx.S_OK, VodkaD3DGetDeviceCaps(inst, 0, 1, &caps));
    try std.testing.expectEqual(@as(u32, 16384), caps.MaxTextureWidth);

    var dev: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, VodkaD3DCreateDevice(inst, 0, 1, 0, 0, &dev));
    defer _ = gfx.comRelease(dev.?);

    try std.testing.expectEqual(gfx.VK_FORMAT_BC7_UNORM_BLOCK, VodkaD3DFormatToVkFormat(gfx.DXGI_FORMAT_BC7_UNORM));
    try std.testing.expectEqual(@as(u32, 4), VodkaD3DFormatBytesPerPixel(gfx.DXGI_FORMAT_R8G8B8A8_UNORM));
}
