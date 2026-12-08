// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows WMI Library kernel driver (wmilib.sys).
// Dispatches WMI GUID queries/sets/method calls and records fired WMI events.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// WMI ABI Types & Constants
// ---------------------------------------------------------------------------
pub const IRP_MN_QUERY_ALL_DATA: u8 = 0x00;
pub const IRP_MN_QUERY_SINGLE_INSTANCE: u8 = 0x01;
pub const IRP_MN_CHANGE_SINGLE_INSTANCE: u8 = 0x02;
pub const IRP_MN_CHANGE_SINGLE_ITEM: u8 = 0x03;
pub const IRP_MN_ENABLE_EVENTS: u8 = 0x04;
pub const IRP_MN_DISABLE_EVENTS: u8 = 0x05;
pub const IRP_MN_ENABLE_COLLECTION: u8 = 0x06;
pub const IRP_MN_DISABLE_COLLECTION: u8 = 0x07;
pub const IRP_MN_REGINFO: u8 = 0x08;
pub const IRP_MN_EXECUTE_METHOD: u8 = 0x09;
pub const IRP_MN_REGINFO_EX: u8 = 0x0B;

pub const SYSCTL_IRP_DISPOSITION = enum(u32) {
    IrpProcessed = 0,
    IrpNotCompleted = 1,
    IrpNotWmi = 2,
    IrpForward = 3,
};

pub const WMIGUIDREGINFO = extern struct {
    guid: ?*const abi.Guid = null,
    instance_count: u32 = 0,
    flags: u32 = 0,
};

pub const QueryWmiDataBlockFn = *const fn (
    device_object: ?*drv.DEVICE_OBJECT,
    irp: ?*drv.IRP,
    guid_index: u32,
    instance_index: u32,
    instance_count: u32,
    instance_length_array: ?[*]u32,
    buffer_avail: u32,
    buffer: ?[*]u8,
) callconv(win_cc) i32;

pub const SetWmiDataBlockFn = *const fn (
    device_object: ?*drv.DEVICE_OBJECT,
    irp: ?*drv.IRP,
    guid_index: u32,
    instance_index: u32,
    buffer_size: u32,
    buffer: ?[*]u8,
) callconv(win_cc) i32;

pub const ExecuteWmiMethodFn = *const fn (
    device_object: ?*drv.DEVICE_OBJECT,
    irp: ?*drv.IRP,
    guid_index: u32,
    instance_index: u32,
    method_id: u32,
    in_buffer_size: u32,
    out_buffer_size: u32,
    buffer: ?[*]u8,
) callconv(win_cc) i32;

pub const WMILIB_CONTEXT = extern struct {
    guid_count: u32 = 0,
    guid_list: ?[*]const WMIGUIDREGINFO = null,
    query_wmi_reg_info: ?*const anyopaque = null,
    query_wmi_data_block: ?QueryWmiDataBlockFn = null,
    set_wmi_data_block: ?SetWmiDataBlockFn = null,
    set_wmi_data_item: ?*const anyopaque = null,
    execute_wmi_method: ?ExecuteWmiMethodFn = null,
    wmi_function_control: ?*const anyopaque = null,
};

/// Minimal WMI IRP dispatch descriptor passed via irp.user_buffer in Vodka WMI calls.
pub const WmiIrpParams = extern struct {
    minor_function: u8 = IRP_MN_QUERY_SINGLE_INSTANCE,
    reserved: [3]u8 = .{ 0, 0, 0 },
    guid: abi.Guid = abi.IID_IUnknown,
    instance_index: u32 = 0,
    method_id: u32 = 0,
    buffer_size: u32 = 0,
    buffer: ?[*]u8 = null,
};

const WmiEventRecord = struct {
    valid: bool = false,
    guid: abi.Guid = abi.IID_IUnknown,
    instance_index: u32 = 0,
    data_size: u32 = 0,
    data: [64]u8 = @splat(0),
};

const MAX_EVENTS: usize = 16;
var g_lock: drv.SpinLock = .{};
var g_events: [MAX_EVENTS]WmiEventRecord = @splat(.{});
var g_event_count: u32 = 0;

// ---------------------------------------------------------------------------
// Exported WMI Library API (6 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllInitialize(_: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn DllUnload() callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn WmiSystemControl(
    wmi_lib_info: ?*WMILIB_CONTEXT,
    device_object: ?*drv.DEVICE_OBJECT,
    irp: ?*drv.IRP,
    irp_disposition: ?*SYSCTL_IRP_DISPOSITION,
) callconv(win_cc) i32 {
    const info = wmi_lib_info orelse return drv.STATUS_INVALID_PARAMETER;
    const req = irp orelse return drv.STATUS_INVALID_PARAMETER;
    const disp = irp_disposition orelse return drv.STATUS_INVALID_PARAMETER;

    const params_ptr = req.user_buffer orelse {
        disp.* = .IrpNotWmi;
        return drv.STATUS_SUCCESS;
    };
    const params: *const WmiIrpParams = @ptrCast(@alignCast(params_ptr));

    if (params.minor_function == IRP_MN_REGINFO or params.minor_function == IRP_MN_REGINFO_EX) {
        req.io_status.u.status = drv.STATUS_SUCCESS;
        req.io_status.information = info.guid_count * @sizeOf(WMIGUIDREGINFO);
        disp.* = .IrpProcessed;
        return drv.STATUS_SUCCESS;
    }

    // Match GUID in guid_list
    const glist = info.guid_list orelse {
        disp.* = .IrpNotCompleted;
        return drv.STATUS_WMI_GUID_NOT_FOUND;
    };
    var matched_idx: ?u32 = null;
    var inst_count: u32 = 0;
    for (0..info.guid_count) |i| {
        if (glist[i].guid) |g| {
            if (g.eql(params.guid)) {
                matched_idx = @intCast(i);
                inst_count = glist[i].instance_count;
                break;
            }
        }
    }
    const guid_idx = matched_idx orelse {
        disp.* = .IrpNotCompleted;
        req.io_status.u.status = drv.STATUS_WMI_GUID_NOT_FOUND;
        return drv.STATUS_WMI_GUID_NOT_FOUND;
    };
    if (params.instance_index >= inst_count and inst_count > 0) {
        disp.* = .IrpNotCompleted;
        req.io_status.u.status = drv.STATUS_WMI_INSTANCE_NOT_FOUND;
        return drv.STATUS_WMI_INSTANCE_NOT_FOUND;
    }

    switch (params.minor_function) {
        IRP_MN_QUERY_ALL_DATA, IRP_MN_QUERY_SINGLE_INSTANCE => {
            if (info.query_wmi_data_block) |cb| {
                var lengths: [1]u32 = .{params.buffer_size};
                const st = cb(device_object, req, guid_idx, params.instance_index, 1, &lengths, params.buffer_size, params.buffer);
                disp.* = .IrpProcessed;
                return st;
            }
            disp.* = .IrpNotCompleted;
            return drv.STATUS_WMI_GUID_NOT_FOUND;
        },
        IRP_MN_CHANGE_SINGLE_INSTANCE => {
            if (info.set_wmi_data_block) |cb| {
                const st = cb(device_object, req, guid_idx, params.instance_index, params.buffer_size, params.buffer);
                disp.* = .IrpProcessed;
                return st;
            }
            disp.* = .IrpNotCompleted;
            return drv.STATUS_NOT_SUPPORTED;
        },
        IRP_MN_EXECUTE_METHOD => {
            if (info.execute_wmi_method) |cb| {
                const st = cb(device_object, req, guid_idx, params.instance_index, params.method_id, params.buffer_size, params.buffer_size, params.buffer);
                disp.* = .IrpProcessed;
                return st;
            }
            disp.* = .IrpNotCompleted;
            return drv.STATUS_NOT_SUPPORTED;
        },
        IRP_MN_ENABLE_EVENTS, IRP_MN_DISABLE_EVENTS, IRP_MN_ENABLE_COLLECTION, IRP_MN_DISABLE_COLLECTION => {
            req.io_status.u.status = drv.STATUS_SUCCESS;
            req.io_status.information = 0;
            disp.* = .IrpProcessed;
            return drv.STATUS_SUCCESS;
        },
        else => {
            disp.* = .IrpNotWmi;
            return drv.STATUS_NOT_SUPPORTED;
        },
    }
}

pub export fn WmiCompleteRequest(
    _: ?*drv.DEVICE_OBJECT,
    irp: ?*drv.IRP,
    status: i32,
    buffer_used: u32,
    _: i8,
) callconv(win_cc) i32 {
    const req = irp orelse return drv.STATUS_INVALID_PARAMETER;
    req.io_status.u.status = status;
    req.io_status.information = buffer_used;
    return status;
}

pub export fn WmiFireEvent(
    _: ?*drv.DEVICE_OBJECT,
    guid: ?*const abi.Guid,
    instance_index: u32,
    event_data_size: u32,
    event_data: ?*anyopaque,
) callconv(win_cc) i32 {
    const g = guid orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const slot = &g_events[g_event_count % MAX_EVENTS];
    slot.* = .{
        .valid = true,
        .guid = g.*,
        .instance_index = instance_index,
        .data_size = event_data_size,
    };
    if (event_data) |ed| {
        const src: [*]const u8 = @ptrCast(ed);
        const n: usize = @min(@as(usize, event_data_size), slot.data.len);
        @memcpy(slot.data[0..n], src[0..n]);
    }
    g_event_count +%= 1;
    return drv.STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
const TEST_GUID = abi.Guid{
    .data1 = 0x12345678,
    .data2 = 0x1111,
    .data3 = 0x2222,
    .data4 = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0x01, 0x02, 0x03, 0x04 },
};

fn testQueryCb(
    dev: ?*drv.DEVICE_OBJECT,
    irp: ?*drv.IRP,
    guid_index: u32,
    _: u32,
    _: u32,
    _: ?[*]u32,
    buf_avail: u32,
    buf: ?[*]u8,
) callconv(win_cc) i32 {
    if (buf) |b| {
        if (buf_avail >= 4) {
            std.mem.writeInt(u32, b[0..4], 0x564D4900 + guid_index, .little);
            return WmiCompleteRequest(dev, irp, drv.STATUS_SUCCESS, 4, 0);
        }
    }
    return WmiCompleteRequest(dev, irp, drv.STATUS_BUFFER_TOO_SMALL, 4, 0);
}

test "wmilib GUID dispatch, WmiCompleteRequest, and WmiFireEvent" {
    const reg_list = [_]WMIGUIDREGINFO{
        .{ .guid = &TEST_GUID, .instance_count = 2, .flags = 0 },
    };
    var ctx: WMILIB_CONTEXT = .{
        .guid_count = 1,
        .guid_list = &reg_list,
        .query_wmi_data_block = &testQueryCb,
    };
    var out_buf: [8]u8 = @splat(0);
    var params: WmiIrpParams = .{
        .minor_function = IRP_MN_QUERY_SINGLE_INSTANCE,
        .guid = TEST_GUID,
        .instance_index = 0,
        .buffer_size = 8,
        .buffer = &out_buf,
    };
    var irp: drv.IRP = .{ .user_buffer = @ptrCast(&params) };
    var disp: SYSCTL_IRP_DISPOSITION = .IrpNotWmi;

    try std.testing.expectEqual(drv.STATUS_SUCCESS, WmiSystemControl(&ctx, null, &irp, &disp));
    try std.testing.expectEqual(SYSCTL_IRP_DISPOSITION.IrpProcessed, disp);
    try std.testing.expectEqual(@as(usize, 4), irp.io_status.information);
    try std.testing.expectEqual(@as(u32, 0x564D4900), std.mem.readInt(u32, out_buf[0..4], .little));

    var ev_payload = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, WmiFireEvent(null, &TEST_GUID, 0, 4, &ev_payload));
    try std.testing.expectEqual(@as(u32, 1), g_event_count);
}
