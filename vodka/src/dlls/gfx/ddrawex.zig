// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ddrawex.dll (x86_64, i386, aarch64).
// From-scratch IDirectDrawFactory COM class server for DirectDrawEx.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const com = common.com_base;
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub const CLSID_DirectDrawFactory = abi.Guid{
    .data1 = 0x4FD2A832,
    .data2 = 0x86C8,
    .data3 = 0x11D0,
    .data4 = .{ 0x8F, 0xCA, 0x00, 0xC0, 0x4F, 0xD9, 0x18, 0x9D },
};

pub const IID_IDirectDrawFactory = abi.Guid{
    .data1 = 0x4FD2A833,
    .data2 = 0x86C8,
    .data3 = 0x11D0,
    .data4 = .{ 0x8F, 0xCA, 0x00, 0xC0, 0x4F, 0xD9, 0x18, 0x9D },
};

pub const IDirectDrawFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateDirectDraw: *const fn (*anyopaque, ?*const abi.Guid, usize, u32, u32, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    DirectDrawEnumerate: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

fn ddfQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDirectDrawFactory)) {
        ppv.* = self;
        return gfx.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn ddfCreateDirectDraw(_: *anyopaque, _: ?*const abi.Guid, hwnd: usize, coop: u32, _: u32, outer: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const dd = gfx.createDDrawObject() orelse return gfx.E_OUTOFMEMORY;
    dd.hwnd = hwnd;
    dd.flags = coop;
    out.* = dd;
    return gfx.S_OK;
}

fn ddfEnumerate(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return gfx.S_OK;
}

const g_ddf_vtbl = IDirectDrawFactoryVtbl{
    .QueryInterface = ddfQI,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateDirectDraw = ddfCreateDirectDraw,
    .DirectDrawEnumerate = ddfEnumerate,
};

var g_ddf_obj = com.ComObject{ .lpVtbl = &g_ddf_vtbl };

fn cfCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return ddfQI(&g_ddf_obj, riid, ppv);
}

const g_cf_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = cfCreateInstance,
    .LockServer = com.staticLockServer,
};

var g_cf_obj = com.ComObject{ .lpVtbl = &g_cf_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com.SimpleComServer{
        .{ .clsid = CLSID_DirectDrawFactory, .iid = IID_IDirectDrawFactory, .instance = &g_cf_obj },
    };
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return gfx.S_FALSE;
}

test "Vodka PE ddrawex DllGetClassObject and IDirectDrawFactory::CreateDirectDraw" {
    var cf_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, DllGetClassObject(&CLSID_DirectDrawFactory, &abi.IID_IClassFactory, &cf_ptr));
    const cf: *com.ComObject = @ptrCast(@alignCast(cf_ptr.?));
    const cfvtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var ddf_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, cfvtbl.CreateInstance(cf_ptr.?, null, &IID_IDirectDrawFactory, &ddf_ptr));
    const ddf: *com.ComObject = @ptrCast(@alignCast(ddf_ptr.?));
    const ddfvtbl: *const IDirectDrawFactoryVtbl = @ptrCast(@alignCast(ddf.lpVtbl));

    var dd_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, ddfvtbl.CreateDirectDraw(ddf_ptr.?, null, 0, 8, 0, null, &dd_ptr));
    defer _ = gfx.comRelease(dd_ptr.?);
}
