// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Shared from-scratch COM IUnknown / IClassFactory / DllGetClassObject helpers
// for Vodka native Windows PE DLLs.

const std = @import("std");
const abi = @import("pe_abi.zig");

pub const IUnknownVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
};

pub const IClassFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    CreateInstance: *const fn (*anyopaque, ?*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    LockServer: *const fn (*anyopaque, i32) callconv(abi.win_cc) i32,
};

pub const ComObject = extern struct {
    lpVtbl: *const anyopaque,
};

pub const SimpleComServer = struct {
    clsid: abi.Guid,
    iid: abi.Guid,
    instance: *ComObject,
};

pub fn staticQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(abi.IID_IClassFactory)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

pub fn staticAddRef(_: *anyopaque) callconv(abi.win_cc) u32 {
    return 1;
}

pub fn staticRelease(_: *anyopaque) callconv(abi.win_cc) u32 {
    return 1;
}

// Small Heath foundry rules: keep the server locked while Shelby Company Ltd. holds a ref.
pub fn staticLockServer(_: *anyopaque, _: i32) callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

pub fn noopCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return abi.E_NOINTERFACE;
}

pub const g_empty_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = staticQueryInterface,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .CreateInstance = noopCreateInstance,
    .LockServer = staticLockServer,
};

pub var g_empty_factory = ComObject{ .lpVtbl = &g_empty_factory_vtbl };

pub fn defaultGetClassObject(
    servers: []const SimpleComServer,
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) i32 {
    const out = ppv orelse return abi.E_POINTER;
    out.* = null;
    const clsid = rclsid orelse return abi.E_INVALIDARG;
    const iid = riid orelse return abi.E_INVALIDARG;

    for (servers) |srv| {
        if (clsid.eql(srv.clsid)) {
            if (iid.eql(abi.IID_IUnknown) or iid.eql(abi.IID_IClassFactory) or iid.eql(srv.iid)) {
                out.* = srv.instance;
                return abi.S_OK;
            }
            return abi.E_NOINTERFACE;
        }
    }
    return abi.CLASS_E_CLASSNOTAVAILABLE;
}

test "com_base IClassFactory QueryInterface and defaultGetClassObject" {
    var ppv: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, staticQueryInterface(&g_empty_factory, &abi.IID_IClassFactory, &ppv));
    try std.testing.expect(ppv != null);

    const test_clsid = abi.Guid{
        .data1 = 0x11223344,
        .data2 = 0x5566,
        .data3 = 0x7788,
        .data4 = .{ 1, 2, 3, 4, 5, 6, 7, 8 },
    };
    const servers = [_]SimpleComServer{.{
        .clsid = test_clsid,
        .iid = abi.IID_IUnknown,
        .instance = &g_empty_factory,
    }};
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, defaultGetClassObject(&servers, &test_clsid, &abi.IID_IClassFactory, &out));
    try std.testing.expect(out != null);
    try std.testing.expectEqual(abi.CLASS_E_CLASSNOTAVAILABLE, defaultGetClassObject(&servers, &abi.IID_IDispatch, &abi.IID_IClassFactory, &out));
}
