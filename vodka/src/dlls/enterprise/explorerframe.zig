// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE explorerframe.dll (x86_64, i386, aarch64).
// From-scratch Shell ExplorerBrowser / NamespaceTreeControl COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

const CLSID_NamespaceTreeControl = ec.Guid{
    .data1 = 0xAE054212,
    .data2 = 0x3535,
    .data3 = 0x4430,
    .data4 = .{ 0x83, 0xED, 0xD5, 0x01, 0xAA, 0x66, 0x80, 0xE6 },
};
const CLSID_ExplorerBrowser = ec.Guid{
    .data1 = 0x71F96385,
    .data2 = 0xDDD6,
    .data3 = 0x48D3,
    .data4 = .{ 0xA0, 0xC1, 0xAE, 0x06, 0xE8, 0xB0, 0x55, 0xFB },
};

pub const DLLVERSIONINFO = extern struct {
    cbSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformID: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const ec.Guid, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = CLSID_NamespaceTreeControl, .iid = ec.IID_IUnknown, .instance = &ec.GenericComFactory.instance },
        .{ .clsid = CLSID_ExplorerBrowser, .iid = ec.IID_IUnknown, .instance = &ec.GenericComFactory.instance },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllGetVersion(info: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const p = info orelse return ec.E_INVALIDARG;
    if (p.cbSize < @sizeOf(DLLVERSIONINFO)) return ec.E_INVALIDARG;
    p.dwMajorVersion = 6;
    p.dwMinorVersion = 1;
    p.dwBuildNumber = 7601;
    p.dwPlatformID = 2;
    return ec.S_OK;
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
