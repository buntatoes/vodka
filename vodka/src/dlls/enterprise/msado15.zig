// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msado15.dll (x86_64, i386, aarch64).
// From-scratch ActiveX Data Objects (ADO) COM server (Connection, Command, Recordset, Stream).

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
        .{ .clsid = ec.CLSID_ADOConnection, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
        .{ .clsid = ec.CLSID_ADOCommand, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
        .{ .clsid = ec.CLSID_ADORecordset, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
        .{ .clsid = ec.CLSID_ADOStream, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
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

test "msado15 DllGetClassObject returns ADO Connection & Recordset factories" {
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, DllGetClassObject(&ec.CLSID_ADOConnection, &ec.IID_IClassFactory, &out));
    try std.testing.expect(out != null);
    out = null;
    try std.testing.expectEqual(ec.S_OK, DllGetClassObject(&ec.CLSID_ADORecordset, &ec.IID_IClassFactory, &out));
    try std.testing.expect(out != null);
}
