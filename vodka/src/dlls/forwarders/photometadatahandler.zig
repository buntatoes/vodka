// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE photometadatahandler.dll (WIC Photo Metadata Handler).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_PhotoMetadataHandler = abi.Guid{
    .data1 = 0xA38B883C,
    .data2 = 0x1682,
    .data3 = 0x497E,
    .data4 = .{ 0x97, 0xB0, 0x0A, 0x3A, 0x9E, 0x80, 0x16, 0x82 },
};

pub const CLSID_PhotoThumbnailProvider = abi.Guid{
    .data1 = 0xC7657C4A,
    .data2 = 0x9F68,
    .data3 = 0x40FA,
    .data4 = .{ 0xA4, 0xDF, 0x96, 0xBC, 0x08, 0xEB, 0x35, 0x51 },
};

pub const IID_IPropertyStore = abi.Guid{
    .data1 = 0x886D8EEB,
    .data2 = 0x8CF2,
    .data3 = 0x4446,
    .data4 = .{ 0x8D, 0x02, 0xCD, 0xBA, 0x1D, 0xBD, 0xCF, 0x99 },
};

pub const IPropertyStoreVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    GetCount: *const fn (*anyopaque, ?*u32) callconv(abi.win_cc) i32,
    GetAt: *const fn (*anyopaque, u32, ?*anyopaque) callconv(abi.win_cc) i32,
    GetValue: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque) callconv(abi.win_cc) i32,
    SetValue: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque) callconv(abi.win_cc) i32,
    Commit: *const fn (*anyopaque) callconv(abi.win_cc) i32,
};

var g_lock_count = std.atomic.Value(i32).init(0);

fn psQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IPropertyStore)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn psGetCount(_: *anyopaque, cProps: ?*u32) callconv(abi.win_cc) i32 {
    const out = cProps orelse return abi.E_POINTER;
    out.* = 0;
    return abi.S_OK;
}

fn psGetAt(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) i32 {
    return abi.E_INVALIDARG;
}

fn psGetValue(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque) callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

fn psSetValue(_: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque) callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

fn psCommit(_: *anyopaque) callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

const g_propstore_vtbl = IPropertyStoreVtbl{
    .QueryInterface = psQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .GetCount = psGetCount,
    .GetAt = psGetAt,
    .GetValue = psGetValue,
    .SetValue = psSetValue,
    .Commit = psCommit,
};

var g_propstore_obj = com.ComObject{ .lpVtbl = &g_propstore_vtbl };

fn photoCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return psQueryInterface(&g_propstore_obj, riid, ppv);
}

fn photoLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
    if (lock != 0) {
        _ = g_lock_count.fetchAdd(1, .acq_rel);
    } else if (g_lock_count.load(.acquire) > 0) {
        _ = g_lock_count.fetchSub(1, .acq_rel);
    }
    return abi.S_OK;
}

const g_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = photoCreateInstance,
    .LockServer = photoLockServer,
};

var g_factory_obj = com.ComObject{ .lpVtbl = &g_factory_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{ .clsid = CLSID_PhotoMetadataHandler, .iid = abi.IID_IClassFactory, .instance = &g_factory_obj },
    .{ .clsid = CLSID_PhotoThumbnailProvider, .iid = abi.IID_IClassFactory, .instance = &g_factory_obj },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return com.defaultGetClassObject(&g_servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return if (g_lock_count.load(.acquire) == 0) fwd.canUnloadNow() else abi.S_FALSE;
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "photometadatahandler creates IPropertyStore via class factory" {
    var fptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_PhotoMetadataHandler, &abi.IID_IClassFactory, &fptr));
    const fobj: *com.ComObject = @ptrCast(@alignCast(fptr.?));
    const fvtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(fobj.lpVtbl));

    var ps_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fvtbl.CreateInstance(fptr.?, null, &IID_IPropertyStore, &ps_ptr));
    const psobj: *com.ComObject = @ptrCast(@alignCast(ps_ptr.?));
    const psvtbl: *const IPropertyStoreVtbl = @ptrCast(@alignCast(psobj.lpVtbl));

    var prop_count: u32 = 99;
    try std.testing.expectEqual(abi.S_OK, psvtbl.GetCount(ps_ptr.?, &prop_count));
    try std.testing.expectEqual(@as(u32, 0), prop_count);
    try std.testing.expectEqual(abi.S_OK, psvtbl.Commit(ps_ptr.?));
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
}
