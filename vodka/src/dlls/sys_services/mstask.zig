// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mstask.dll (x86_64, i386, aarch64).
// From-scratch Legacy Task Scheduler (ITaskScheduler 1.0) COM & NetrJob API.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

const CLSID_CTaskScheduler = sc.Guid{
    .data1 = 0x148BD52A,
    .data2 = 0xA2AB,
    .data3 = 0x11CE,
    .data4 = .{ 0xB1, 0x1F, 0x00, 0xAA, 0x00, 0x53, 0x05, 0x03 },
};

const IID_ITaskScheduler = sc.Guid{
    .data1 = 0x148BD527,
    .data2 = 0xA2AB,
    .data3 = 0x11CE,
    .data4 = .{ 0xB1, 0x1F, 0x00, 0xAA, 0x00, 0x53, 0x05, 0x03 },
};

const MsTaskServer = sc.makeSimpleComObject(IID_ITaskScheduler);

var g_next_job_id = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const sc.Guid, riid: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = CLSID_CTaskScheduler,
        .iid = IID_ITaskScheduler,
        .instance = &MsTaskServer.Factory.instance,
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

pub export fn NetrJobAdd(_: ?[*:0]const u16, _: ?*const anyopaque, out_id: ?*u32) callconv(win_cc) u32 {
    if (out_id) |p| p.* = g_next_job_id.fetchAdd(1, .acq_rel);
    return sc.ERROR_SUCCESS;
}

pub export fn NetrJobDel(_: ?[*:0]const u16, _: u32, _: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn NetrJobEnum(_: ?[*:0]const u16, _: ?*anyopaque, _: u32, total: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    if (total) |t| t.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn NetrJobGetInfo(_: ?[*:0]const u16, _: u32, out_info: ?*?*anyopaque) callconv(win_cc) u32 {
    if (out_info) |p| p.* = null;
    return sc.ERROR_FILE_NOT_FOUND;
}

pub export fn ConvertAtJobsToTasks() callconv(win_cc) i32 {
    return sc.S_OK;
}
