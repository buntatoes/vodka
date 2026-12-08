// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ddraw.dll (x86_64, i386, aarch64).
// From-scratch DirectDraw 1..7 creation, device enumeration, clipper, thread lock, and COM class factory.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const com = common.com_base;
const utf16 = common.utf16;
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

var g_dd_lock = gfx.SpinLock{};

const CLSID_DirectDraw = abi.Guid{ .data1 = 0xD7B70EE0, .data2 = 0x4340, .data3 = 0x11CF, .data4 = .{ 0xB0, 0x63, 0x00, 0x20, 0xAF, 0xC2, 0xCD, 0x35 } };
const CLSID_DirectDraw7 = abi.Guid{ .data1 = 0x3C305196, .data2 = 0x50DB, .data3 = 0x11D3, .data4 = .{ 0x9C, 0xFE, 0x00, 0xC0, 0x4F, 0xD9, 0x30, 0xC5 } };
const CLSID_DirectDrawClipper = abi.Guid{ .data1 = 0x593817A0, .data2 = 0x7DB3, .data3 = 0x11CF, .data4 = .{ 0xA2, 0xDE, 0x00, 0xAA, 0x00, 0xB9, 0x33, 0x56 } };

fn ddFactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const obj = gfx.createDDrawObject() orelse return gfx.E_OUTOFMEMORY;
    ppv.* = obj;
    return gfx.S_OK;
}

const g_dd_cf_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = ddFactoryCreateInstance,
    .LockServer = com.staticLockServer,
};

var g_dd_cf = com.ComObject{ .lpVtbl = &g_dd_cf_vtbl };

pub const DDEnumCallbackA = *const fn (?*abi.Guid, [*:0]const u8, [*:0]const u8, ?*anyopaque) callconv(win_cc) i32;
pub const DDEnumCallbackW = *const fn (?*abi.Guid, [*:0]const u16, [*:0]const u16, ?*anyopaque) callconv(win_cc) i32;
pub const DDEnumCallbackExA = *const fn (?*abi.Guid, [*:0]const u8, [*:0]const u8, ?*anyopaque, usize) callconv(win_cc) i32;
pub const DDEnumCallbackExW = *const fn (?*abi.Guid, [*:0]const u16, [*:0]const u16, ?*anyopaque, usize) callconv(win_cc) i32;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn DirectDrawCreate(_: ?*const abi.Guid, lplp_dd: ?*?*anyopaque, outer: ?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_dd orelse return gfx.DDERR_INVALIDPARAMS;
    const dd = gfx.createDDrawObject() orelse return gfx.E_OUTOFMEMORY;
    out.* = dd;
    return gfx.S_OK;
}

pub export fn DirectDrawCreateEx(
    _: ?*const abi.Guid,
    lplp_dd: ?*?*anyopaque,
    _: ?*const abi.Guid,
    outer: ?*anyopaque,
) callconv(win_cc) i32 {
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_dd orelse return gfx.DDERR_INVALIDPARAMS;
    const dd = gfx.createDDrawObject() orelse return gfx.E_OUTOFMEMORY;
    out.* = dd;
    return gfx.S_OK;
}

pub export fn DirectDrawEnumerateA(cb_opt: ?DDEnumCallbackA, ctx: ?*anyopaque) callconv(win_cc) i32 {
    const cb = cb_opt orelse return gfx.DDERR_INVALIDPARAMS;
    _ = cb(null, "Primary Display Driver (Vodka)", "display", ctx);
    return gfx.S_OK;
}

pub export fn DirectDrawEnumerateW(cb_opt: ?DDEnumCallbackW, ctx: ?*anyopaque) callconv(win_cc) i32 {
    const cb = cb_opt orelse return gfx.DDERR_INVALIDPARAMS;
    var desc_w: [64]u16 = @splat(0);
    var name_w: [32]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("Primary Display Driver (Vodka)", &desc_w);
    _ = utf16.asciiToUtf16Buf("display", &name_w);
    _ = cb(null, @ptrCast(&desc_w), @ptrCast(&name_w), ctx);
    return gfx.S_OK;
}

pub export fn DirectDrawEnumerateExA(cb_opt: ?DDEnumCallbackExA, ctx: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const cb = cb_opt orelse return gfx.DDERR_INVALIDPARAMS;
    _ = cb(null, "Primary Display Driver (Vodka)", "display", ctx, 0x00010001);
    return gfx.S_OK;
}

pub export fn DirectDrawEnumerateExW(cb_opt: ?DDEnumCallbackExW, ctx: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const cb = cb_opt orelse return gfx.DDERR_INVALIDPARAMS;
    var desc_w: [64]u16 = @splat(0);
    var name_w: [32]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("Primary Display Driver (Vodka)", &desc_w);
    _ = utf16.asciiToUtf16Buf("display", &name_w);
    _ = cb(null, @ptrCast(&desc_w), @ptrCast(&name_w), ctx, 0x00010001);
    return gfx.S_OK;
}

pub export fn DirectDrawCreateClipper(flags: u32, lplp_clip: ?*?*anyopaque, outer: ?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_clip orelse return gfx.DDERR_INVALIDPARAMS;
    const clip = gfx.createDDrawClipperObject(flags) orelse return gfx.E_OUTOFMEMORY;
    out.* = clip;
    return gfx.S_OK;
}

pub export fn AcquireDDThreadLock() callconv(win_cc) void {
    g_dd_lock.lock();
}

pub export fn ReleaseDDThreadLock() callconv(win_cc) void {
    g_dd_lock.unlock();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com.SimpleComServer{
        .{ .clsid = CLSID_DirectDraw, .iid = abi.IID_IUnknown, .instance = &g_dd_cf },
        .{ .clsid = CLSID_DirectDraw7, .iid = abi.IID_IUnknown, .instance = &g_dd_cf },
        .{ .clsid = CLSID_DirectDrawClipper, .iid = abi.IID_IUnknown, .instance = &g_dd_cf },
    };
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return gfx.S_FALSE;
}

fn testEnumCb(_: ?*abi.Guid, _: [*:0]const u8, _: [*:0]const u8, ctx: ?*anyopaque) callconv(win_cc) i32 {
    const cnt: *u32 = @ptrCast(@alignCast(ctx.?));
    cnt.* += 1;
    return 1;
}

test "Vodka PE ddraw DirectDrawCreateEx, surface Lock/Unlock, and EnumerateA" {
    var dd: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, DirectDrawCreateEx(null, &dd, null, null));
    defer _ = gfx.comRelease(dd.?);

    const vtbl: *const gfx.IDirectDraw7Vtbl = @ptrCast(@alignCast(gfx.headerFromPtr(dd.?).lpVtbl));
    var sdesc = std.mem.zeroes(gfx.DDSurfaceDesc2);
    sdesc.dwSize = @sizeOf(gfx.DDSurfaceDesc2);
    sdesc.dwWidth = 320;
    sdesc.dwHeight = 200;
    var surf: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, vtbl.CreateSurface(dd.?, &sdesc, &surf, null));
    defer _ = gfx.comRelease(surf.?);

    const svtbl: *const gfx.IDirectDrawSurface7Vtbl = @ptrCast(@alignCast(gfx.headerFromPtr(surf.?).lpVtbl));
    try std.testing.expectEqual(gfx.S_OK, svtbl.Lock(surf.?, null, &sdesc, 0, 0));
    try std.testing.expect(sdesc.lpSurface != null);
    try std.testing.expectEqual(gfx.S_OK, svtbl.Unlock(surf.?, null));

    var seen: u32 = 0;
    try std.testing.expectEqual(gfx.S_OK, DirectDrawEnumerateA(testEnumCb, &seen));
    try std.testing.expectEqual(@as(u32, 1), seen);

    AcquireDDThreadLock();
    ReleaseDDThreadLock();
}
