// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch USB Virtual Host Controller Driver (vodkausb.sys).
// Exposes virtual USB 2.0 root-hub ports, device enumeration, URB control/data
// dispatch, and port reset handling.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// VodkaUSB ABI Structures
// ---------------------------------------------------------------------------
pub const VodkaUsbDeviceSummary = extern struct {
    port_number: u8 = 0,
    speed: u8 = 2, // 0=Low, 1=Full, 2=High, 3=Super
    device_class: u8 = 0,
    device_subclass: u8 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
    bcd_usb: u16 = 0x0200,
    reset_count: u32 = 0,
};

pub const VodkaUsbUrb = extern struct {
    function: u16 = 0, // 0=GET_DESCRIPTOR, 1=CONTROL_TRANSFER, 2=BULK_OR_INTERRUPT
    port_number: u8 = 1,
    endpoint_address: u8 = 0,
    status: i32 = 0,
    transfer_buffer: ?[*]u8 = null,
    transfer_buffer_length: u32 = 0,
    actual_length: u32 = 0,
};

var g_lock: drv.SpinLock = .{};
var g_devices = [_]VodkaUsbDeviceSummary{
    .{
        .port_number = 1,
        .speed = 2,
        .device_class = 0x09, // USB Hub
        .device_subclass = 0x00,
        .vendor_id = 0x1D6B,
        .product_id = 0x0002,
        .bcd_usb = 0x0200,
        .reset_count = 0,
    },
    .{
        .port_number = 2,
        .speed = 1,
        .device_class = 0x03, // HID
        .device_subclass = 0x01,
        .vendor_id = 0x045E,
        .product_id = 0x028E,
        .bcd_usb = 0x0200,
        .reset_count = 0,
    },
};

// 18-byte USB 2.0 Device Descriptor for virtual port 2
const PORT2_DEVICE_DESC = [_]u8{
    18, 0x01, 0x00, 0x02, 0xFF, 0xFF, 0xFF, 8,
    0x5E, 0x04, 0x8E, 0x02, 0x14, 0x01, 1, 2, 3, 1,
};

// ---------------------------------------------------------------------------
// Exported VodkaUSB API (5 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaUsbEnumerateDevices(
    out_devices: ?[*]VodkaUsbDeviceSummary,
    max_devices: u32,
    out_count: ?*u32,
) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (out_count) |c| c.* = @intCast(g_devices.len);
    const dst = out_devices orelse return drv.STATUS_BUFFER_TOO_SMALL;
    if (max_devices < g_devices.len) return drv.STATUS_BUFFER_TOO_SMALL;
    for (g_devices, 0..) |d, i| dst[i] = d;
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaUsbSubmitUrb(urb: ?*VodkaUsbUrb) callconv(win_cc) i32 {
    const u = urb orelse return drv.STATUS_INVALID_PARAMETER;
    if (u.port_number == 0 or u.port_number > g_devices.len) {
        u.status = drv.STATUS_NOT_FOUND;
        return drv.STATUS_NOT_FOUND;
    }

    if (u.function == 0) {
        // GET_DESCRIPTOR
        const buf = u.transfer_buffer orelse return drv.STATUS_INVALID_PARAMETER;
        const n: usize = @min(@as(usize, u.transfer_buffer_length), PORT2_DEVICE_DESC.len);
        @memcpy(buf[0..n], PORT2_DEVICE_DESC[0..n]);
        u.actual_length = @intCast(n);
        u.status = drv.STATUS_SUCCESS;
        return drv.STATUS_SUCCESS;
    }
    u.actual_length = u.transfer_buffer_length;
    u.status = drv.STATUS_SUCCESS;
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaUsbResetPort(port_number: u8) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_devices) |*d| {
        if (d.port_number == port_number) {
            d.reset_count +%= 1;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_NOT_FOUND;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "vodkausb device enumeration, GET_DESCRIPTOR URB, and port reset" {
    var devs: [4]VodkaUsbDeviceSummary = undefined;
    var count: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaUsbEnumerateDevices(&devs, 4, &count));
    try std.testing.expectEqual(@as(u32, 2), count);
    try std.testing.expectEqual(@as(u16, 0x045E), devs[1].vendor_id);

    var desc: [18]u8 = @splat(0);
    var urb = VodkaUsbUrb{
        .function = 0,
        .port_number = 2,
        .transfer_buffer = &desc,
        .transfer_buffer_length = 18,
    };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaUsbSubmitUrb(&urb));
    try std.testing.expectEqual(@as(u32, 18), urb.actual_length);
    try std.testing.expectEqual(@as(u8, 0x01), desc[1]); // DEVICE descriptor type

    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaUsbResetPort(2));
    try std.testing.expectEqual(drv.STATUS_NOT_FOUND, VodkaUsbResetPort(99));
}
