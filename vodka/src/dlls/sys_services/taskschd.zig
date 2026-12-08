// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE taskschd.dll (x86_64, i386, aarch64).
// From-scratch Task Scheduler 2.0 (CLSID_TaskScheduler / ITaskService) COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub const CLSID_TaskScheduler = sc.Guid{
    .data1 = 0x0F87369F,
    .data2 = 0xA4E5,
    .data3 = 0x4CFC,
    .data4 = .{ 0xBD, 0x3E, 0x73, 0xE6, 0x15, 0x45, 0x72, 0xDD },
};

pub const IID_ITaskService = sc.Guid{
    .data1 = 0x2FABA4C7,
    .data2 = 0x4DA9,
    .data3 = 0x4013,
    .data4 = .{ 0x96, 0x97, 0x20, 0xCC, 0x3F, 0xD4, 0x0F, 0x85 },
};

const TaskSchdServer = sc.makeSimpleComObject(IID_ITaskService);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const sc.Guid, riid: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = CLSID_TaskScheduler,
        .iid = IID_ITaskService,
        .instance = &TaskSchdServer.Factory.instance,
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

pub export fn DllGetVersion(info: ?*anyopaque) callconv(win_cc) i32 {
    const p = info orelse return sc.E_INVALIDARG;
    const fields: [*]u32 = @ptrCast(@alignCast(p));
    fields[1] = 10; // Major
    fields[2] = 0; // Minor
    fields[3] = 19041; // Build
    fields[4] = 2; // Platform NT
    return sc.S_OK;
}
