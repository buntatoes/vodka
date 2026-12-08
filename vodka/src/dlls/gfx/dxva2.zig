// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dxva2.dll (x86_64, i386, aarch64).
// From-scratch DirectX Video Acceleration 2 device manager, video service, and DDC/CI physical monitor APIs.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const utf16 = common.utf16;
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub const PhysicalMonitor = extern struct {
    hPhysicalMonitor: usize,
    szPhysicalMonitorDescription: [128]u16,
};

var g_brightness: std.atomic.Value(u32) = std.atomic.Value(u32).init(80);
var g_contrast: std.atomic.Value(u32) = std.atomic.Value(u32).init(50);
var g_reset_token: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub const IDirect3DDeviceManager9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    ResetDevice: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    OpenDeviceHandle: *const fn (*anyopaque, *usize) callconv(win_cc) i32,
    CloseDeviceHandle: *const fn (*anyopaque, usize) callconv(win_cc) i32,
    TestDevice: *const fn (*anyopaque, usize) callconv(win_cc) i32,
    LockDevice: *const fn (*anyopaque, usize, *?*anyopaque, i32) callconv(win_cc) i32,
    UnlockDevice: *const fn (*anyopaque, usize, i32) callconv(win_cc) i32,
    GetVideoService: *const fn (*anyopaque, usize, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

fn dmResetDevice(self: *anyopaque, dev: ?*anyopaque, token: u32) callconv(win_cc) i32 {
    const hdr = gfx.headerFromPtr(self);
    if (token != hdr.misc0) return gfx.E_INVALIDARG;
    hdr.extra_ptr = dev;
    return gfx.S_OK;
}
fn dmOpenHandle(_: *anyopaque, h: *usize) callconv(win_cc) i32 {
    h.* = 0xD2A90001;
    return gfx.S_OK;
}
fn dmCloseHandle(_: *anyopaque, _: usize) callconv(win_cc) i32 {
    return gfx.S_OK;
}
fn dmTestDevice(_: *anyopaque, _: usize) callconv(win_cc) i32 {
    return gfx.S_OK;
}
fn dmLockDevice(self: *anyopaque, _: usize, pp_dev: *?*anyopaque, _: i32) callconv(win_cc) i32 {
    const hdr = gfx.headerFromPtr(self);
    pp_dev.* = hdr.extra_ptr;
    return gfx.S_OK;
}
fn dmUnlockDevice(_: *anyopaque, _: usize, _: i32) callconv(win_cc) i32 {
    return gfx.S_OK;
}
fn dmGetVideoService(self: *anyopaque, _: usize, _: ?*const anyopaque, pp_svc: *?*anyopaque) callconv(win_cc) i32 {
    const svc = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    svc.extra_ptr = gfx.headerFromPtr(self).extra_ptr;
    pp_svc.* = svc;
    return gfx.S_OK;
}

const g_dm_vtbl = IDirect3DDeviceManager9Vtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .ResetDevice = dmResetDevice,
    .OpenDeviceHandle = dmOpenHandle,
    .CloseDeviceHandle = dmCloseHandle,
    .TestDevice = dmTestDevice,
    .LockDevice = dmLockDevice,
    .UnlockDevice = dmUnlockDevice,
    .GetVideoService = dmGetVideoService,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn DXVA2CreateDirect3DDeviceManager9(p_reset_token: ?*u32, pp_dev_mgr: ?*?*anyopaque) callconv(win_cc) i32 {
    const tok_out = p_reset_token orelse return gfx.E_INVALIDARG;
    const mgr_out = pp_dev_mgr orelse return gfx.E_INVALIDARG;
    const obj = gfx.allocComObject(.d3d9_resource, &g_dm_vtbl) orelse return gfx.E_OUTOFMEMORY;
    const tok = g_reset_token.fetchAdd(1, .acq_rel);
    obj.misc0 = tok;
    tok_out.* = tok;
    mgr_out.* = obj;
    return gfx.S_OK;
}

pub export fn DXVA2CreateVideoService(dev: ?*anyopaque, _: ?*const anyopaque, pp_svc: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_svc orelse return gfx.E_INVALIDARG;
    const svc = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    svc.extra_ptr = dev;
    out.* = svc;
    return gfx.S_OK;
}

pub export fn GetNumberOfPhysicalMonitorsFromHMONITOR(_: usize, p_num: ?*u32) callconv(win_cc) i32 {
    const out = p_num orelse return 0;
    out.* = 1;
    return 1;
}

pub export fn GetPhysicalMonitorsFromHMONITOR(hmon: usize, array_size: u32, p_mons: ?[*]PhysicalMonitor) callconv(win_cc) i32 {
    const arr = p_mons orelse return 0;
    if (array_size == 0) return 0;
    arr[0] = std.mem.zeroes(PhysicalMonitor);
    arr[0].hPhysicalMonitor = if (hmon != 0) hmon else 0x00010001;
    _ = utf16.asciiToUtf16Buf("Vodka Virtual Display Monitor", &arr[0].szPhysicalMonitorDescription);
    return 1;
}

pub export fn DestroyPhysicalMonitor(_: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn DestroyPhysicalMonitors(_: u32, _: ?[*]PhysicalMonitor) callconv(win_cc) i32 {
    return 1;
}

pub export fn GetMonitorBrightness(_: usize, p_min: ?*u32, p_cur: ?*u32, p_max: ?*u32) callconv(win_cc) i32 {
    if (p_min) |v| v.* = 0;
    if (p_cur) |v| v.* = g_brightness.load(.acquire);
    if (p_max) |v| v.* = 100;
    return 1;
}

pub export fn SetMonitorBrightness(_: usize, new_val: u32) callconv(win_cc) i32 {
    if (new_val > 100) return 0;
    g_brightness.store(new_val, .release);
    return 1;
}

pub export fn GetMonitorContrast(_: usize, p_min: ?*u32, p_cur: ?*u32, p_max: ?*u32) callconv(win_cc) i32 {
    if (p_min) |v| v.* = 0;
    if (p_cur) |v| v.* = g_contrast.load(.acquire);
    if (p_max) |v| v.* = 100;
    return 1;
}

pub export fn SetMonitorContrast(_: usize, new_val: u32) callconv(win_cc) i32 {
    if (new_val > 100) return 0;
    g_contrast.store(new_val, .release);
    return 1;
}

pub export fn GetMonitorCapabilities(_: usize, p_caps: ?*u32, p_ctemps: ?*u32) callconv(win_cc) i32 {
    if (p_caps) |c| c.* = 0x00000002 | 0x00000004; // BRIGHTNESS | CONTRAST
    if (p_ctemps) |t| t.* = 0;
    return 1;
}

test "Vodka PE dxva2 device manager and physical monitor brightness" {
    var tok: u32 = 0;
    var mgr: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, DXVA2CreateDirect3DDeviceManager9(&tok, &mgr));
    defer _ = gfx.comRelease(mgr.?);
    try std.testing.expect(tok != 0);

    var n: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), GetNumberOfPhysicalMonitorsFromHMONITOR(1, &n));
    try std.testing.expectEqual(@as(u32, 1), n);

    var mon: [1]PhysicalMonitor = undefined;
    try std.testing.expectEqual(@as(i32, 1), GetPhysicalMonitorsFromHMONITOR(1, 1, &mon));
    try std.testing.expectEqual(@as(i32, 1), SetMonitorBrightness(mon[0].hPhysicalMonitor, 65));
    var lo: u32 = 0;
    var cur: u32 = 0;
    var hi: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), GetMonitorBrightness(mon[0].hPhysicalMonitor, &lo, &cur, &hi));
    try std.testing.expectEqual(@as(u32, 65), cur);
    try std.testing.expectEqual(@as(i32, 1), DestroyPhysicalMonitor(mon[0].hPhysicalMonitor));
}
