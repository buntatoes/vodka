// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch XPS Services COM Server (xpssvcs.dll) for Vodka.
// Exposes XPS Object Model & Digital Signature Manager class factories.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_XpsOMObjectFactory = abi.Guid{
    .data1 = 0xE974D26D,
    .data2 = 0x3D9B,
    .data3 = 0x4D47,
    .data4 = .{ 0x88, 0xCC, 0x38, 0x72, 0xF2, 0xDC, 0x35, 0x85 },
};

pub const IID_IXpsOMObjectFactory = abi.Guid{
    .data1 = 0xF9B2A685,
    .data2 = 0xA50D,
    .data3 = 0x4FC2,
    .data4 = .{ 0x85, 0xD8, 0x53, 0xD3, 0xCD, 0x51, 0xB8, 0x8A },
};

pub const CLSID_XpsDigitalSignatureManager = abi.Guid{
    .data1 = 0xB0C43320,
    .data2 = 0x2315,
    .data3 = 0x44A2,
    .data4 = .{ 0xB7, 0x0A, 0x09, 0x43, 0xA1, 0x40, 0xA8, 0xEE },
};

pub const IID_IXpsSignatureManager = abi.Guid{
    .data1 = 0xD3E8D338,
    .data2 = 0xFDC4,
    .data3 = 0x4AFC,
    .data4 = .{ 0x80, 0xB5, 0xD5, 0x32, 0xA1, 0x78, 0x2E, 0xE1 },
};

fn serviceQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IXpsOMObjectFactory) or id.eql(IID_IXpsSignatureManager)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

const g_service_vtbl = com.IUnknownVtbl{
    .QueryInterface = serviceQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
};

var g_xps_om_instance = com.ComObject{ .lpVtbl = &g_service_vtbl };
var g_xps_sig_instance = com.ComObject{ .lpVtbl = &g_service_vtbl };

fn createOmInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const id = riid orelse return abi.E_POINTER;
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IXpsOMObjectFactory)) {
        ppv.* = @ptrCast(&g_xps_om_instance);
        return abi.S_OK;
    }
    return abi.E_NOINTERFACE;
}

fn createSigInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const id = riid orelse return abi.E_POINTER;
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IXpsSignatureManager)) {
        ppv.* = @ptrCast(&g_xps_sig_instance);
        return abi.S_OK;
    }
    return abi.E_NOINTERFACE;
}

const g_om_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = createOmInstance,
    .LockServer = com.staticLockServer,
};

const g_sig_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = createSigInstance,
    .LockServer = com.staticLockServer,
};

var g_om_factory = com.ComObject{ .lpVtbl = &g_om_factory_vtbl };
var g_sig_factory = com.ComObject{ .lpVtbl = &g_sig_factory_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{ .clsid = CLSID_XpsOMObjectFactory, .iid = IID_IXpsOMObjectFactory, .instance = &g_om_factory },
    .{ .clsid = CLSID_XpsDigitalSignatureManager, .iid = IID_IXpsSignatureManager, .instance = &g_sig_factory },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    return com.defaultGetClassObject(&g_servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return fwd.canUnloadNow();
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "xpssvcs COM factories and registration exports" {
    var factory_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_XpsOMObjectFactory, &abi.IID_IClassFactory, &factory_ptr));
    try std.testing.expect(factory_ptr != null);

    const obj: *com.ComObject = @ptrCast(@alignCast(factory_ptr.?));
    const vtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var inst: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, vtbl.CreateInstance(factory_ptr.?, null, &IID_IXpsOMObjectFactory, &inst));
    try std.testing.expect(inst != null);

    try std.testing.expectEqual(abi.CLASS_E_CLASSNOTAVAILABLE, DllGetClassObject(&abi.IID_IDispatch, &abi.IID_IClassFactory, &factory_ptr));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
}
