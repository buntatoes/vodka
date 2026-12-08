// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cdosys.dll (x86_64, i386, aarch64).
// From-scratch Collaboration Data Objects (CDO) Messaging COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

const CLSID_CDOMessage = ec.Guid{
    .data1 = 0xCD000001,
    .data2 = 0x8B95,
    .data3 = 0x11D1,
    .data4 = .{ 0x82, 0xDB, 0x00, 0xC0, 0x4F, 0xB1, 0x62, 0x5D },
};
const CLSID_CDOConfiguration = ec.Guid{
    .data1 = 0xCD000002,
    .data2 = 0x8B95,
    .data3 = 0x11D1,
    .data4 = .{ 0x82, 0xDB, 0x00, 0xC0, 0x4F, 0xB1, 0x62, 0x5D },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const ec.Guid, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = CLSID_CDOMessage, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
        .{ .clsid = CLSID_CDOConfiguration, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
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
