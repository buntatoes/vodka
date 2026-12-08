// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE oledb32.dll (x86_64, i386, aarch64).
// From-scratch OLE DB Core Services COM server (CLSID_MSDAINITIALIZE -> IDataInitialize).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const ec.Guid, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = ec.CLSID_MSDAINITIALIZE, .iid = ec.IID_IDataInitialize, .instance = &ec.OleDbDataInitFactory.instance },
        .{ .clsid = ec.CLSID_DataLinks, .iid = ec.IID_IDataInitialize, .instance = &ec.OleDbDataInitFactory.instance },
        .{ .clsid = ec.CLSID_RootBinder, .iid = ec.IID_IUnknown, .instance = &ec.GenericComFactory.instance },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return ec.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

test "oledb32 IDataInitialize GetDataSource creates IDBInitialize" {
    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, DllGetClassObject(&ec.CLSID_MSDAINITIALIZE, &ec.IID_IClassFactory, &fac_ptr));
    const fac: *com_base.ComObject = @ptrCast(@alignCast(fac_ptr.?));
    const fvtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var di_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, fvtbl.CreateInstance(fac, null, &ec.IID_IDataInitialize, &di_ptr));
    const di: *com_base.ComObject = @ptrCast(@alignCast(di_ptr.?));
    const dvtbl: *const ec.IDataInitializeVtbl = @ptrCast(@alignCast(di.lpVtbl));

    var ds_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, dvtbl.GetDataSource(di, null, 1, null, &ec.IID_IDBInitialize, &ds_ptr));
    try std.testing.expect(ds_ptr != null);
    const ds: *ec.DataSourceObject = @ptrCast(@alignCast(ds_ptr.?));
    try std.testing.expectEqual(ec.S_OK, ds.lpVtbl.Initialize(ds));
    try std.testing.expectEqual(@as(u32, 1), ds.initialized);
    _ = ds.lpVtbl.Release(ds);
}
