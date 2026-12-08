// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE itircl.dll (InfoTech IR Collection).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_IITDatabase = abi.Guid{
    .data1 = 0x66673452,
    .data2 = 0x8C23,
    .data3 = 0x11D0,
    .data4 = .{ 0xA8, 0x4E, 0x00, 0xAA, 0x00, 0x6C, 0x7D, 0x01 },
};

pub const CLSID_IITWordWheel = abi.Guid{
    .data1 = 0xD73725C2,
    .data2 = 0x8C12,
    .data3 = 0x11D0,
    .data4 = .{ 0xA8, 0x4E, 0x00, 0xAA, 0x00, 0x6C, 0x7D, 0x01 },
};

pub const CLSID_IITResultSet = abi.Guid{
    .data1 = 0x4662DAA7,
    .data2 = 0xD393,
    .data3 = 0x11D0,
    .data4 = .{ 0x9A, 0x56, 0x00, 0xC0, 0x4F, 0xB6, 0x8B, 0xF7 },
};

var g_lock_count = std.atomic.Value(i32).init(0);

fn irObjQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

const g_ir_unk_vtbl = com.IUnknownVtbl{
    .QueryInterface = irObjQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
};

var g_ir_instance = com.ComObject{ .lpVtbl = &g_ir_unk_vtbl };

fn irCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return irObjQueryInterface(&g_ir_instance, riid, ppv);
}

fn irLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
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
    .CreateInstance = irCreateInstance,
    .LockServer = irLockServer,
};

var g_factory_obj = com.ComObject{ .lpVtbl = &g_factory_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{ .clsid = CLSID_IITDatabase, .iid = abi.IID_IClassFactory, .instance = &g_factory_obj },
    .{ .clsid = CLSID_IITWordWheel, .iid = abi.IID_IClassFactory, .instance = &g_factory_obj },
    .{ .clsid = CLSID_IITResultSet, .iid = abi.IID_IClassFactory, .instance = &g_factory_obj },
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

test "itircl serves InfoTech IR class factories and registration exports" {
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_IITDatabase, &abi.IID_IClassFactory, &out));
    try std.testing.expect(out != null);

    const obj: *com.ComObject = @ptrCast(@alignCast(out.?));
    const vtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var inst: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, vtbl.CreateInstance(out.?, null, &abi.IID_IUnknown, &inst));
    try std.testing.expect(inst != null);

    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_IITWordWheel, &abi.IID_IClassFactory, &out));
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
