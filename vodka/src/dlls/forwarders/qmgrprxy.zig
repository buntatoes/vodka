// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch BITS Queue Manager COM Proxy/Stub (qmgrprxy.dll) for Vodka.
// Exposes IPSFactoryBuffer for Background Intelligent Transfer Service interfaces.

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

pub const IID_IBackgroundCopyManager = abi.Guid{
    .data1 = 0x5CE34C0D,
    .data2 = 0x0DC9,
    .data3 = 0x4C1F,
    .data4 = .{ 0x89, 0x7C, 0xDA, 0xA1, 0xB7, 0x8C, 0xEE, 0x7C },
};

pub const IID_IBackgroundCopyJob = abi.Guid{
    .data1 = 0x37668D37,
    .data2 = 0x507E,
    .data3 = 0x4160,
    .data4 = .{ 0x93, 0x16, 0x26, 0x30, 0x6D, 0x15, 0x0B, 0x12 },
};

pub const IID_IBackgroundCopyFile = abi.Guid{
    .data1 = 0x01B7BD23,
    .data2 = 0xFB88,
    .data3 = 0x4A77,
    .data4 = .{ 0x84, 0x90, 0x58, 0x91, 0xD3, 0xE4, 0x65, 0x3A },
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
    .{ .clsid = IID_IBackgroundCopyManager, .iid = IID_IPSFactoryBuffer, .instance = &g_ps_factory },
    .{ .clsid = IID_IBackgroundCopyJob, .iid = IID_IPSFactoryBuffer, .instance = &g_ps_factory },
    .{ .clsid = IID_IBackgroundCopyFile, .iid = IID_IPSFactoryBuffer, .instance = &g_ps_factory },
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

test "qmgrprxy BITS IPSFactoryBuffer lookup and self-registration" {
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&IID_IBackgroundCopyManager, &IID_IPSFactoryBuffer, &out));
    try std.testing.expect(out != null);
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&IID_IBackgroundCopyJob, &IID_IPSFactoryBuffer, &out));
    try std.testing.expectEqual(abi.CLASS_E_CLASSNOTAVAILABLE, DllGetClassObject(&abi.IID_IDispatch, &IID_IPSFactoryBuffer, &out));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
}
