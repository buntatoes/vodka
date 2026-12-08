// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE olethk32.dll (OLE 16/32 Thunk Proxy).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_OleThkProxy = abi.Guid{
    .data1 = 0x00000320,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

var g_lock_count = std.atomic.Value(i32).init(0);

fn thkLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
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
    .CreateInstance = com.noopCreateInstance,
    .LockServer = thkLockServer,
};

var g_factory_obj = com.ComObject{ .lpVtbl = &g_factory_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{
        .clsid = CLSID_OleThkProxy,
        .iid = abi.IID_IClassFactory,
        .instance = &g_factory_obj,
    },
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

test "olethk32 DllGetClassObject and server lock lifecycle" {
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_OleThkProxy, &abi.IID_IClassFactory, &out));
    try std.testing.expect(out != null);

    const obj: *com.ComObject = @ptrCast(@alignCast(out.?));
    const vtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, vtbl.LockServer(out.?, 1));
    try std.testing.expectEqual(abi.S_FALSE, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, vtbl.LockServer(out.?, 0));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());

    try std.testing.expectEqual(abi.CLASS_E_CLASSNOTAVAILABLE, DllGetClassObject(&abi.IID_IDispatch, &abi.IID_IClassFactory, &out));
}
