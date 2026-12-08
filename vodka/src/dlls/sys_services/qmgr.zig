// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE qmgr.dll (x86_64, i386, aarch64).
// From-scratch Background Intelligent Transfer Service (BITS) COM & Service DLL.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

const CLSID_BackgroundCopyManager = sc.Guid{
    .data1 = 0x4991D34B,
    .data2 = 0x80A1,
    .data3 = 0x4291,
    .data4 = .{ 0x83, 0xB6, 0x33, 0x28, 0x36, 0x6B, 0x90, 0x97 },
};

const CLSID_BackgroundCopyManager2_0 = sc.Guid{
    .data1 = 0x6D18AD12,
    .data2 = 0xBDE3,
    .data3 = 0x4393,
    .data4 = .{ 0xB3, 0x11, 0x09, 0x9C, 0x34, 0x6E, 0x6D, 0xF9 },
};

const CLSID_BackgroundCopyManager3_0 = sc.Guid{
    .data1 = 0x659CDEA7,
    .data2 = 0x489E,
    .data3 = 0x11D9,
    .data4 = .{ 0xA9, 0xCD, 0x00, 0x0D, 0x56, 0x96, 0x52, 0x51 },
};

const IID_IBackgroundCopyManager = sc.Guid{
    .data1 = 0x5CE34C0D,
    .data2 = 0x0DC9,
    .data3 = 0x4C1F,
    .data4 = .{ 0x89, 0x7C, 0xDA, 0xA1, 0xB7, 0x8C, 0xEE, 0x7C },
};

const BitsServer = sc.makeSimpleComObject(IID_IBackgroundCopyManager);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const sc.Guid, riid: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = CLSID_BackgroundCopyManager, .iid = IID_IBackgroundCopyManager, .instance = &BitsServer.Factory.instance },
        .{ .clsid = CLSID_BackgroundCopyManager2_0, .iid = IID_IBackgroundCopyManager, .instance = &BitsServer.Factory.instance },
        .{ .clsid = CLSID_BackgroundCopyManager3_0, .iid = IID_IBackgroundCopyManager, .instance = &BitsServer.Factory.instance },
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

pub export fn ServiceMain(_: u32, _: ?[*]?[*:0]u16) callconv(win_cc) void {}
