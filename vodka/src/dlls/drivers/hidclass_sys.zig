// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows HID Class Driver (hidclass.sys).
// Manages registered HID minidrivers, top-level collections, and HID class IOCTLs.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// HID Class ABI Constants & Structures
// ---------------------------------------------------------------------------
pub const IOCTL_HID_GET_COLLECTION_DESCRIPTOR: u32 = 0x000B0193;
pub const IOCTL_HID_GET_COLLECTION_INFORMATION: u32 = 0x000B01A8;
pub const IOCTL_HID_GET_MANUFACTURER_STRING: u32 = 0x000B01BA;
pub const IOCTL_HID_GET_PRODUCT_STRING: u32 = 0x000B01BE;
pub const IOCTL_HID_GET_SERIALNUMBER_STRING: u32 = 0x000B01C2;
pub const IOCTL_HID_GET_FEATURE: u32 = 0x000B0192;
pub const IOCTL_HID_SET_FEATURE: u32 = 0x000B0191;

pub const HID_MINIDRIVER_REGISTRATION = extern struct {
    revision: u32 = 1,
    driver_object: ?*drv.DRIVER_OBJECT = null,
    registry_path: ?*drv.UNICODE_STRING = null,
    device_extension_size: u32 = 0,
    devices_are_polled: u8 = 0,
    reserved: [3]u8 = .{ 0, 0, 0 },
};

pub const HID_COLLECTION_INFORMATION = extern struct {
    descriptor_size: u32 = 0,
    polled: u8 = 0,
    reserved1: [1]u8 = .{0},
    vendor_id: u16 = 0x045E,
    product_id: u16 = 0x028E,
    version_number: u16 = 0x0100,
};

const MAX_MINIDRIVERS: usize = 16;

const MinidriverEntry = struct {
    in_use: bool = false,
    revision: u32 = 0,
    device_extension_size: u32 = 0,
    polled: u8 = 0,
};

var g_lock: drv.SpinLock = .{};
var g_minidrivers: [MAX_MINIDRIVERS]MinidriverEntry = @splat(.{});
var g_collection_count: u32 = 1; // Default virtual HID collection
var g_feature_report: [64]u8 = @splat(0);
var g_feature_len: usize = 8;

// Default HID Gamepad report descriptor exposed via IOCTL_HID_GET_COLLECTION_DESCRIPTOR
const DEFAULT_HID_DESC = [_]u8{
    0x05, 0x01, // Usage Page (Generic Desktop)
    0x09, 0x05, // Usage (Gamepad)
    0xA1, 0x01, // Collection (Application)
    0x05, 0x09, //   Usage Page (Button)
    0x19, 0x01, //   Usage Minimum (1)
    0x29, 0x10, //   Usage Maximum (16)
    0x15, 0x00, //   Logical Minimum (0)
    0x25, 0x01, //   Logical Maximum (1)
    0x75, 0x01, //   Report Size (1)
    0x95, 0x10, //   Report Count (16)
    0x81, 0x02, //   Input (Data,Var,Abs)
    0xC0, //       End Collection
};

fn writeWideStringOut(text: []const u8, out_buf: ?[*]u8, out_len: u32, bytes_returned: ?*u32) i32 {
    const needed: usize = (text.len + 1) * 2;
    if (bytes_returned) |br| br.* = @intCast(needed);
    const dst = out_buf orelse return drv.STATUS_BUFFER_TOO_SMALL;
    if (out_len < needed) return drv.STATUS_BUFFER_TOO_SMALL;
    var tmp: [64]u16 = @splat(0);
    const n = utf16.asciiToUtf16Buf(text, &tmp);
    for (0..n + 1) |i| {
        std.mem.writeInt(u16, dst[i * 2 ..][0..2], tmp[i], .little);
    }
    return drv.STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Exported HID Class API (5 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn HidRegisterMinidriver(reg: ?*HID_MINIDRIVER_REGISTRATION) callconv(win_cc) i32 {
    const r = reg orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_minidrivers) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .revision = r.revision,
                .device_extension_size = r.device_extension_size,
                .polled = r.devices_are_polled,
            };
            g_collection_count += 1;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn VodkaHidClassGetCollectionCount() callconv(win_cc) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    return g_collection_count;
}

pub export fn VodkaHidClassDispatchIoctl(
    ioctl_code: u32,
    in_buf: ?[*]const u8,
    in_len: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    switch (ioctl_code) {
        IOCTL_HID_GET_COLLECTION_INFORMATION => {
            const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (out_len < @sizeOf(HID_COLLECTION_INFORMATION)) return drv.STATUS_BUFFER_TOO_SMALL;
            const info = HID_COLLECTION_INFORMATION{
                .descriptor_size = DEFAULT_HID_DESC.len,
                .polled = 0,
                .vendor_id = 0x045E,
                .product_id = 0x028E,
                .version_number = 0x0101,
            };
            @memcpy(dst[0..@sizeOf(HID_COLLECTION_INFORMATION)], std.mem.asBytes(&info));
            if (bytes_returned) |br| br.* = @sizeOf(HID_COLLECTION_INFORMATION);
            return drv.STATUS_SUCCESS;
        },
        IOCTL_HID_GET_COLLECTION_DESCRIPTOR => {
            if (bytes_returned) |br| br.* = DEFAULT_HID_DESC.len;
            const dst = out_buf orelse return drv.STATUS_BUFFER_TOO_SMALL;
            if (out_len < DEFAULT_HID_DESC.len) return drv.STATUS_BUFFER_TOO_SMALL;
            @memcpy(dst[0..DEFAULT_HID_DESC.len], &DEFAULT_HID_DESC);
            return drv.STATUS_SUCCESS;
        },
        IOCTL_HID_GET_MANUFACTURER_STRING => return writeWideStringOut("Vodka Input Labs", out_buf, out_len, bytes_returned),
        IOCTL_HID_GET_PRODUCT_STRING => return writeWideStringOut("Vodka Virtual HID Controller", out_buf, out_len, bytes_returned),
        IOCTL_HID_GET_SERIALNUMBER_STRING => return writeWideStringOut("VDK-HID-0001", out_buf, out_len, bytes_returned),
        IOCTL_HID_SET_FEATURE => {
            const src = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
            g_lock.lock();
            defer g_lock.unlock();
            const n: usize = @min(@as(usize, in_len), g_feature_report.len);
            @memcpy(g_feature_report[0..n], src[0..n]);
            g_feature_len = n;
            if (bytes_returned) |br| br.* = @intCast(n);
            return drv.STATUS_SUCCESS;
        },
        IOCTL_HID_GET_FEATURE => {
            const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            g_lock.lock();
            defer g_lock.unlock();
            const n: usize = @min(@as(usize, out_len), g_feature_len);
            @memcpy(dst[0..n], g_feature_report[0..n]);
            if (bytes_returned) |br| br.* = @intCast(n);
            return drv.STATUS_SUCCESS;
        },
        else => return drv.STATUS_INVALID_DEVICE_REQUEST,
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "hidclass minidriver registration and IOCTL collection/feature dispatch" {
    const before = VodkaHidClassGetCollectionCount();
    var reg: HID_MINIDRIVER_REGISTRATION = .{ .revision = 1, .device_extension_size = 64 };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, HidRegisterMinidriver(&reg));
    try std.testing.expectEqual(before + 1, VodkaHidClassGetCollectionCount());

    var info: HID_COLLECTION_INFORMATION = .{};
    var ret: u32 = 0;
    try std.testing.expectEqual(
        drv.STATUS_SUCCESS,
        VodkaHidClassDispatchIoctl(IOCTL_HID_GET_COLLECTION_INFORMATION, null, 0, std.mem.asBytes(&info).ptr, @sizeOf(HID_COLLECTION_INFORMATION), &ret),
    );
    try std.testing.expectEqual(@as(u16, 0x045E), info.vendor_id);

    const feat = [_]u8{ 0x01, 0xAA, 0x55, 0x77 };
    var feat_out: [4]u8 = @splat(0);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHidClassDispatchIoctl(IOCTL_HID_SET_FEATURE, &feat, 4, null, 0, &ret));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHidClassDispatchIoctl(IOCTL_HID_GET_FEATURE, null, 0, &feat_out, 4, &ret));
    try std.testing.expectEqualSlices(u8, &feat, &feat_out);
}
