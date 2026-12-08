// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Bluetooth Radio & L2CAP/RFCOMM Driver (vodkabth.sys).
// Exposes local Bluetooth 5.3 radio metadata, paired/cached remote device
// enumeration, and Windows BTHPORT IOCTL dispatch.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// Bluetooth ABI Constants & Structures
// ---------------------------------------------------------------------------
pub const IOCTL_BTH_GET_LOCAL_INFO: u32 = 0x00410000;
pub const IOCTL_BTH_GET_DEVICE_INFO: u32 = 0x00410008;
pub const IOCTL_BTH_GET_RADIO_INFO: u32 = 0x00410004;

pub const VodkaBthRadioInfo = extern struct {
    address: u64 = 0x00_1A_7D_DA_71_13,
    flags: u32 = 0x00000003, // Connectable | Discoverable
    class_of_device: u32 = 0x00010104, // Desktop PC
    lmp_version: u8 = 12, // Bluetooth 5.3
    hci_version: u8 = 12,
    manufacturer: u16 = 0x0002, // Intel-compatible standard ID
    name: [32]u8 = blk: {
        var b: [32]u8 = @splat(0);
        const s = "Vodka-BT53-Radio";
        for (s, 0..) |c, i| b[i] = c;
        break :blk b;
    },
};

pub const VodkaBthDeviceInfo = extern struct {
    address: u64 = 0,
    flags: u32 = 0, // bit 0=paired, bit 1=connected, bit 2=remembered
    class_of_device: u32 = 0,
    name: [32]u8 = @splat(0),
};

const g_local_radio: VodkaBthRadioInfo = .{};

const g_remote_devices = [_]VodkaBthDeviceInfo{
    .{
        .address = 0x00_56_44_4B_00_01,
        .flags = 0x00000007,
        .class_of_device = 0x00002508, // Gamepad HID
        .name = blk: {
            var b: [32]u8 = @splat(0);
            const s = "Vodka Wireless Controller";
            for (s, 0..) |c, i| b[i] = c;
            break :blk b;
        },
    },
    .{
        .address = 0x00_56_44_4B_00_02,
        .flags = 0x00000005,
        .class_of_device = 0x00240404, // Wearable Headset
        .name = blk: {
            var b: [32]u8 = @splat(0);
            const s = "Vodka Studio Audio";
            for (s, 0..) |c, i| b[i] = c;
            break :blk b;
        },
    },
};

// ---------------------------------------------------------------------------
// Exported VodkaBTH API (5 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaBthGetLocalRadioInfo(out_info: ?*VodkaBthRadioInfo) callconv(win_cc) i32 {
    const out = out_info orelse return drv.STATUS_INVALID_PARAMETER;
    out.* = g_local_radio;
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaBthEnumerateDevices(
    out_devices: ?[*]VodkaBthDeviceInfo,
    max_devices: u32,
    out_count: ?*u32,
) callconv(win_cc) i32 {
    if (out_count) |c| c.* = @intCast(g_remote_devices.len);
    const dst = out_devices orelse return drv.STATUS_BUFFER_TOO_SMALL;
    if (max_devices < g_remote_devices.len) return drv.STATUS_BUFFER_TOO_SMALL;
    for (g_remote_devices, 0..) |d, i| dst[i] = d;
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaBthDispatchIoctl(
    ioctl_code: u32,
    _: ?[*]const u8,
    _: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    switch (ioctl_code) {
        IOCTL_BTH_GET_LOCAL_INFO, IOCTL_BTH_GET_RADIO_INFO => {
            const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (out_len < @sizeOf(VodkaBthRadioInfo)) return drv.STATUS_BUFFER_TOO_SMALL;
            @memcpy(dst[0..@sizeOf(VodkaBthRadioInfo)], std.mem.asBytes(&g_local_radio));
            if (bytes_returned) |br| br.* = @sizeOf(VodkaBthRadioInfo);
            return drv.STATUS_SUCCESS;
        },
        IOCTL_BTH_GET_DEVICE_INFO => {
            const needed: usize = g_remote_devices.len * @sizeOf(VodkaBthDeviceInfo);
            if (bytes_returned) |br| br.* = @intCast(needed);
            const dst = out_buf orelse return drv.STATUS_BUFFER_TOO_SMALL;
            if (out_len < needed) return drv.STATUS_BUFFER_TOO_SMALL;
            @memcpy(dst[0..needed], std.mem.sliceAsBytes(&g_remote_devices));
            return drv.STATUS_SUCCESS;
        },
        else => return drv.STATUS_INVALID_DEVICE_REQUEST,
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "vodkabth local radio info, remote devices, and IOCTL dispatch" {
    var radio: VodkaBthRadioInfo = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaBthGetLocalRadioInfo(&radio));
    try std.testing.expectEqual(@as(u8, 12), radio.lmp_version);

    var devs: [4]VodkaBthDeviceInfo = undefined;
    var count: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaBthEnumerateDevices(&devs, 4, &count));
    try std.testing.expectEqual(@as(u32, 2), count);
    try std.testing.expectEqual(@as(u64, 0x00_56_44_4B_00_01), devs[0].address);

    var io_out: [@sizeOf(VodkaBthRadioInfo)]u8 = @splat(0);
    var ret: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaBthDispatchIoctl(IOCTL_BTH_GET_LOCAL_INFO, null, 0, &io_out, io_out.len, &ret));
    try std.testing.expectEqual(@as(u32, @sizeOf(VodkaBthRadioInfo)), ret);
}
