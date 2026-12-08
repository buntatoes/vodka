// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE wuaueng.dll (Windows Update AutoUpdate Engine).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_UpdateSession = abi.Guid{
    .data1 = 0x4CB43D7F,
    .data2 = 0x7EEE,
    .data3 = 0x4906,
    .data4 = .{ 0x86, 0x98, 0x60, 0xDA, 0x1C, 0x38, 0xF2, 0xFE },
};

pub const CLSID_AutomaticUpdates = abi.Guid{
    .data1 = 0xBFE18E9C,
    .data2 = 0x6D87,
    .data3 = 0x4450,
    .data4 = .{ 0xB3, 0x7C, 0xE0, 0x2F, 0x0B, 0x37, 0x38, 0x03 },
};

var g_lock_count = std.atomic.Value(i32).init(0);
var g_service_runs = std.atomic.Value(u32).init(0);
var g_shutdown_checks = std.atomic.Value(u32).init(0);

fn wuObjQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(abi.IID_IDispatch)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

const g_wu_obj_vtbl = com.IUnknownVtbl{
    .QueryInterface = wuObjQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
};

var g_wu_obj = com.ComObject{ .lpVtbl = &g_wu_obj_vtbl };

fn wuCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return wuObjQueryInterface(&g_wu_obj, riid, ppv);
}

fn wuLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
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
    .CreateInstance = wuCreateInstance,
    .LockServer = wuLockServer,
};

var g_factory_obj = com.ComObject{ .lpVtbl = &g_factory_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{ .clsid = CLSID_UpdateSession, .iid = abi.IID_IClassFactory, .instance = &g_factory_obj },
    .{ .clsid = CLSID_AutomaticUpdates, .iid = abi.IID_IClassFactory, .instance = &g_factory_obj },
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

pub export fn ServiceMain(_: u32, _: ?[*]?[*:0]u16) callconv(abi.win_cc) void {
    _ = g_service_runs.fetchAdd(1, .acq_rel);
}

pub export fn WUAutoUpdateAtShutdown(_: ?*anyopaque, _: u32) callconv(abi.win_cc) i32 {
    _ = g_shutdown_checks.fetchAdd(1, .acq_rel);
    return abi.S_OK;
}

test "wuaueng serves COM update classes, ServiceMain, and WUAutoUpdateAtShutdown" {
    var fptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_UpdateSession, &abi.IID_IClassFactory, &fptr));
    try std.testing.expect(fptr != null);

    const fobj: *com.ComObject = @ptrCast(@alignCast(fptr.?));
    const fvtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(fobj.lpVtbl));
    var obj_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fvtbl.CreateInstance(fptr.?, null, &abi.IID_IUnknown, &obj_ptr));
    try std.testing.expect(obj_ptr != null);

    ServiceMain(0, null);
    try std.testing.expectEqual(@as(u32, 1), g_service_runs.load(.acquire));
    try std.testing.expectEqual(abi.S_OK, WUAutoUpdateAtShutdown(null, 0));
    try std.testing.expectEqual(@as(u32, 1), g_shutdown_checks.load(.acquire));

    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
