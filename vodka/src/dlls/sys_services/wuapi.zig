// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wuapi.dll (x86_64, i386, aarch64).
// From-scratch Windows Update Agent (WUA) COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

const CLSID_UpdateSession = sc.Guid{
    .data1 = 0x4CB43D7F,
    .data2 = 0x7EEE,
    .data3 = 0x4906,
    .data4 = .{ 0x86, 0x98, 0x60, 0xDA, 0x1C, 0x38, 0xF2, 0xFE },
};
const CLSID_AutomaticUpdates = sc.Guid{
    .data1 = 0xBFE18E9C,
    .data2 = 0x6D87,
    .data3 = 0x4450,
    .data4 = .{ 0xB3, 0x7C, 0xE0, 0x2F, 0x0B, 0x37, 0x38, 0x03 },
};
const CLSID_SystemInformation = sc.Guid{
    .data1 = 0xC01B9BA0,
    .data2 = 0xBEA7,
    .data3 = 0x41BA,
    .data4 = .{ 0xB6, 0x04, 0xD0, 0xA3, 0x6F, 0x46, 0x91, 0x33 },
};
const IID_IUpdateSession = sc.Guid{
    .data1 = 0x816858A4,
    .data2 = 0x260D,
    .data3 = 0x4260,
    .data4 = .{ 0x93, 0x3A, 0x25, 0x85, 0xF1, 0xAB, 0xC7, 0x1B },
};

const WuServer = sc.makeSimpleComObject(IID_IUpdateSession);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const sc.Guid, riid: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = CLSID_UpdateSession, .iid = IID_IUpdateSession, .instance = &WuServer.Factory.instance },
        .{ .clsid = CLSID_AutomaticUpdates, .iid = IID_IUpdateSession, .instance = &WuServer.Factory.instance },
        .{ .clsid = CLSID_SystemInformation, .iid = IID_IUpdateSession, .instance = &WuServer.Factory.instance },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return sc.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return sc.S_OK;
}
