// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dxgi.dll (x86_64, i386, aarch64).
// Exposes CreateDXGIFactory / 1 / 2, DXGIGetDebugInterface / 1, and
// DXGIDeclareAdapterRemovalSupport backed by gfx/gfx_core.zig full COM vtables.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const gfx = @import("gfx/gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub const DXGI_ERROR_NOT_FOUND = gfx.DXGI_ERROR_NOT_FOUND;
pub const DxgiAdapterDesc1 = gfx.DxgiAdapterDesc1;
pub const AdapterVtbl = gfx.IDXGIAdapter2Vtbl;
pub const FactoryVtbl = gfx.IDXGIFactory2Vtbl;
pub const ComObject = gfx.ComObject;

// IDXGIDebug1 COM vtable
pub const IDXGIDebug1Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    ReportLiveObjects: *const fn (*anyopaque, abi.Guid, u32) callconv(win_cc) i32,
    EnableLeakTrackingForThread: *const fn (*anyopaque) callconv(win_cc) void,
    DisableLeakTrackingForThread: *const fn (*anyopaque) callconv(win_cc) void,
    IsLeakTrackingEnabledForThread: *const fn (*anyopaque) callconv(win_cc) i32,
};

fn dbgReportLive(_: *anyopaque, _: abi.Guid, _: u32) callconv(win_cc) i32 {
    return gfx.S_OK;
}
fn dbgEnableLeak(self: *anyopaque) callconv(win_cc) void {
    gfx.headerFromPtr(self).flags = 1;
}
fn dbgDisableLeak(self: *anyopaque) callconv(win_cc) void {
    gfx.headerFromPtr(self).flags = 0;
}
fn dbgIsLeak(self: *anyopaque) callconv(win_cc) i32 {
    return @intCast(gfx.headerFromPtr(self).flags);
}

const g_dxgi_debug_vtbl = IDXGIDebug1Vtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .ReportLiveObjects = dbgReportLive,
    .EnableLeakTrackingForThread = dbgEnableLeak,
    .DisableLeakTrackingForThread = dbgDisableLeak,
    .IsLeakTrackingEnabledForThread = dbgIsLeak,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn CreateDXGIFactory(_: ?*const anyopaque, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_factory orelse return gfx.E_INVALIDARG;
    const fac = gfx.createDxgiFactoryObject() orelse return gfx.E_OUTOFMEMORY;
    out.* = fac;
    return gfx.S_OK;
}

pub export fn CreateDXGIFactory1(riid: ?*const anyopaque, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    return CreateDXGIFactory(riid, pp_factory);
}

pub export fn CreateDXGIFactory2(_: u32, riid: ?*const anyopaque, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    return CreateDXGIFactory(riid, pp_factory);
}

pub export fn DXGIGetDebugInterface(_: ?*const anyopaque, pp_debug: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_debug orelse return gfx.E_INVALIDARG;
    const dbg = gfx.allocComObject(.dxgi_factory, &g_dxgi_debug_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = dbg;
    return gfx.S_OK;
}

pub export fn DXGIGetDebugInterface1(_: u32, riid: ?*const anyopaque, pp_debug: ?*?*anyopaque) callconv(win_cc) i32 {
    return DXGIGetDebugInterface(riid, pp_debug);
}

pub export fn DXGIDeclareAdapterRemovalSupport() callconv(win_cc) i32 {
    return gfx.S_OK;
}

test "Vodka PE dxgi CreateDXGIFactory1 and EnumAdapters1 COM vtable" {
    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), CreateDXGIFactory1(null, &fac_ptr));
    defer _ = gfx.comRelease(fac_ptr.?);
    const fac: *ComObject = @ptrCast(@alignCast(fac_ptr.?));
    const fvtbl: *const FactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var adp_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), fvtbl.EnumAdapters1(fac_ptr.?, 0, &adp_ptr));
    defer _ = gfx.comRelease(adp_ptr.?);
    const adp: *ComObject = @ptrCast(@alignCast(adp_ptr.?));
    const avtbl: *const AdapterVtbl = @ptrCast(@alignCast(adp.lpVtbl));

    var desc: DxgiAdapterDesc1 = undefined;
    try std.testing.expectEqual(@as(i32, 0), avtbl.GetDesc1(adp_ptr.?, &desc));
    try std.testing.expectEqual(@as(u32, 0x1002), desc.VendorId);

    // Verify SwapChain1 + DXGIGetDebugInterface1 + AdapterRemovalSupport
    var sc_desc = std.mem.zeroes(gfx.DxgiSwapChainDesc1);
    sc_desc.Width = 1280;
    sc_desc.Height = 720;
    sc_desc.Format = gfx.DXGI_FORMAT_R8G8B8A8_UNORM;
    sc_desc.BufferCount = 2;
    var sc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, fvtbl.CreateSwapChainForHwnd(fac_ptr.?, null, 0x100, &sc_desc, null, null, &sc_ptr));
    defer _ = gfx.comRelease(sc_ptr.?);
    const scvtbl: *const gfx.IDXGISwapChain1Vtbl = @ptrCast(@alignCast(gfx.headerFromPtr(sc_ptr.?).lpVtbl));
    try std.testing.expectEqual(gfx.S_OK, scvtbl.Present(sc_ptr.?, 1, 0));
    var presents: u32 = 0;
    try std.testing.expectEqual(gfx.S_OK, scvtbl.GetLastPresentCount(sc_ptr.?, &presents));
    try std.testing.expectEqual(@as(u32, 1), presents);

    var dbg: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, DXGIGetDebugInterface1(0, null, &dbg));
    defer _ = gfx.comRelease(dbg.?);
    try std.testing.expectEqual(gfx.S_OK, DXGIDeclareAdapterRemovalSupport());
}
