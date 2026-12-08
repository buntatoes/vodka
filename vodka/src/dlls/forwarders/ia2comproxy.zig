// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch IAccessible2 COM Proxy/Stub (ia2comproxy.dll) for Vodka.
// Exposes IPSFactoryBuffer for IAccessible2 interfaces.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const IID_IPSFactoryBuffer = abi.Guid{
    .data1 = 0xD5F569D0,
    .data2 = 0x593B,
    .data3 = 0x101A,
    .data4 = .{ 0xB5, 0x69, 0x08, 0x00, 0x2B, 0x2D, 0xBE, 0x6B },
};

pub const IID_IAccessible2 = abi.Guid{
    .data1 = 0xE89F726E,
    .data2 = 0xC4F4,
    .data3 = 0x4C19,
    .data4 = .{ 0xBB, 0x19, 0xB6, 0x47, 0xD7, 0xFA, 0x84, 0x78 },
};

pub const IID_IAccessibleText = abi.Guid{
    .data1 = 0x24FD2FFB,
    .data2 = 0x314A,
    .data3 = 0x420A,
    .data4 = .{ 0xB3, 0x22, 0x74, 0xF4, 0xE2, 0x4A, 0xE5, 0x63 },
};

pub const IPSFactoryBufferVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    CreateProxy: *const fn (*anyopaque, ?*anyopaque, ?*const abi.Guid, *?*anyopaque, *?*anyopaque) callconv(abi.win_cc) i32,
    CreateStub: *const fn (*anyopaque, ?*const abi.Guid, ?*anyopaque, *?*anyopaque) callconv(abi.win_cc) i32,
};

fn psQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IPSFactoryBuffer)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn psCreateProxy(_: *anyopaque, _: ?*anyopaque, _: ?*const abi.Guid, ppProxy: *?*anyopaque, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppProxy.* = null;
    ppv.* = null;
    return abi.E_NOTIMPL;
}

fn psCreateStub(_: *anyopaque, _: ?*const abi.Guid, _: ?*anyopaque, ppStub: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppStub.* = null;
    return abi.E_NOTIMPL;
}

const g_ps_vtbl = IPSFactoryBufferVtbl{
    .QueryInterface = psQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateProxy = psCreateProxy,
    .CreateStub = psCreateStub,
};

var g_ps_factory = com.ComObject{ .lpVtbl = &g_ps_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{ .clsid = IID_IAccessible2, .iid = IID_IPSFactoryBuffer, .instance = &g_ps_factory },
    .{ .clsid = IID_IAccessibleText, .iid = IID_IPSFactoryBuffer, .instance = &g_ps_factory },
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

test "ia2comproxy IPSFactoryBuffer lookup and self-registration" {
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&IID_IAccessible2, &IID_IPSFactoryBuffer, &out));
    try std.testing.expect(out != null);

    const obj: *com.ComObject = @ptrCast(@alignCast(out.?));
    const vtbl: *const IPSFactoryBufferVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var proxy: ?*anyopaque = null;
    var iface: ?*anyopaque = null;
    try std.testing.expectEqual(abi.E_NOTIMPL, vtbl.CreateProxy(out.?, null, &IID_IAccessible2, &proxy, &iface));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
}
