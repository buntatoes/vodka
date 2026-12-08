// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wpc.dll (x86_64, i386, aarch64).
// From-scratch Windows Parental Controls COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

const CLSID_WindowsParentalControls = sc.Guid{
    .data1 = 0xE77CC89B,
    .data2 = 0x7401,
    .data3 = 0x4C04,
    .data4 = .{ 0x8C, 0xED, 0x14, 0x9D, 0xB3, 0x5A, 0xDD, 0x04 },
};

const IID_IWindowsParentalControls = sc.Guid{
    .data1 = 0x28B4D88B,
    .data2 = 0xE072,
    .data3 = 0x49E6,
    .data4 = .{ 0x80, 0x4D, 0x26, 0xED, 0xBE, 0x21, 0xA7, 0xB9 },
};

const WpcServer = sc.makeSimpleComObject(IID_IWindowsParentalControls);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const sc.Guid, riid: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = CLSID_WindowsParentalControls,
        .iid = IID_IWindowsParentalControls,
        .instance = &WpcServer.Factory.instance,
    }};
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

pub export fn ApplyParentalControlsW(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return sc.S_OK;
}
