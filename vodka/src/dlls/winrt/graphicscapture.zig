// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE graphicscapture.dll (x86_64, i386, aarch64).
// From-scratch Windows.Graphics.Capture WinRT activation & DXGI capture interop.

const std = @import("std");
const builtin = @import("builtin");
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

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{
        "Windows.Graphics.Capture",
        "Windows.Graphics.DirectX",
    };
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn CreateDirect3D11DeviceFromDXGIDevice(dxgi_device: ?*anyopaque, graphics_device: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createDirect3D11DeviceFromDXGIDevice(dxgi_device, graphics_device);
}

pub export fn CreateCaptureItemForWindow(hwnd: usize, riid: ?*const core.Guid, result: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createCaptureItemForWindow(hwnd, riid, result);
}

test "graphicscapture interop creates Direct3D11 wrapper and capture item" {
    var dummy_dxgi: u32 = 0x12345678;
    var d3d_dev: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateDirect3D11DeviceFromDXGIDevice(&dummy_dxgi, &d3d_dev));
    try std.testing.expect(d3d_dev != null);

    var item: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateCaptureItemForWindow(0xCAFE, &core.IID_IInspectable, &item));
    try std.testing.expect(item != null);
}
