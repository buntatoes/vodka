// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Virtual HID / Gamepad / evdev Bus Driver (vodkabus.sys).
// Manages virtual HID bus device nodes, input report queues, and bus IOCTLs.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// VodkaBus IOCTL & Device Descriptor ABI
// ---------------------------------------------------------------------------
pub const IOCTL_VODKABUS_GET_DEVICE_COUNT: u32 = 0x00222000;
pub const IOCTL_VODKABUS_ENUM_DEVICES: u32 = 0x00222004;
pub const IOCTL_VODKABUS_READ_LATEST_REPORT: u32 = 0x00222008;

pub const VodkaBusDeviceInfo = extern struct {
    device_id: u32 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
    version: u16 = 0,
    is_gamepad: u8 = 0,
    active: u8 = 0,
    report_count: u32 = 0,
};

const MAX_BUS_DEVICES: usize = 16;
const MAX_REPORT_LEN: usize = 64;

const BusDeviceSlot = struct {
    info: VodkaBusDeviceInfo = .{},
    last_report_len: u32 = 0,
    last_report: [MAX_REPORT_LEN]u8 = @splat(0),
};

var g_lock: drv.SpinLock = .{};
var g_devices: [MAX_BUS_DEVICES]BusDeviceSlot = @splat(.{});
var g_next_id: u32 = 1;

fn findByIdLocked(device_id: u32) ?*BusDeviceSlot {
    for (&g_devices) |*slot| {
        if (slot.info.active != 0 and slot.info.device_id == device_id) return slot;
    }
    return null;
}

// ---------------------------------------------------------------------------
// Exported VodkaBus API (7 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaBusAddDevice(
    vendor_id: u16,
    product_id: u16,
    version: u16,
    is_gamepad: u8,
    out_device_id: ?*u32,
) callconv(win_cc) i32 {
    const out = out_device_id orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_devices) |*slot| {
        if (slot.info.active == 0) {
            const id = g_next_id;
            g_next_id +%= 1;
            slot.* = .{
                .info = .{
                    .device_id = id,
                    .vendor_id = vendor_id,
                    .product_id = product_id,
                    .version = version,
                    .is_gamepad = is_gamepad,
                    .active = 1,
                    .report_count = 0,
                },
            };
            out.* = id;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn VodkaBusRemoveDevice(device_id: u32) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findByIdLocked(device_id) orelse return drv.STATUS_NOT_FOUND;
    slot.* = .{};
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaBusGetDeviceCount() callconv(win_cc) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    var count: u32 = 0;
    for (&g_devices) |*slot| {
        if (slot.info.active != 0) count += 1;
    }
    return count;
}

pub export fn VodkaBusSubmitInputReport(
    device_id: u32,
    report: ?[*]const u8,
    report_len: u32,
) callconv(win_cc) i32 {
    const rep = report orelse return drv.STATUS_INVALID_PARAMETER;
    if (report_len == 0 or report_len > MAX_REPORT_LEN) return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findByIdLocked(device_id) orelse return drv.STATUS_NOT_FOUND;
    @memcpy(slot.last_report[0..report_len], rep[0..report_len]);
    slot.last_report_len = report_len;
    slot.info.report_count +%= 1;
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaBusDispatchIoctl(
    ioctl_code: u32,
    in_buf: ?[*]const u8,
    in_len: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    switch (ioctl_code) {
        IOCTL_VODKABUS_GET_DEVICE_COUNT => {
            const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (out_len < 4) return drv.STATUS_BUFFER_TOO_SMALL;
            std.mem.writeInt(u32, dst[0..4], VodkaBusGetDeviceCount(), .little);
            if (bytes_returned) |br| br.* = 4;
            return drv.STATUS_SUCCESS;
        },
        IOCTL_VODKABUS_ENUM_DEVICES => {
            const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            g_lock.lock();
            defer g_lock.unlock();
            var off: usize = 0;
            for (&g_devices) |*slot| {
                if (slot.info.active == 0) continue;
                if (off + @sizeOf(VodkaBusDeviceInfo) > out_len) break;
                @memcpy(dst[off .. off + @sizeOf(VodkaBusDeviceInfo)], std.mem.asBytes(&slot.info));
                off += @sizeOf(VodkaBusDeviceInfo);
            }
            if (bytes_returned) |br| br.* = @intCast(off);
            return drv.STATUS_SUCCESS;
        },
        IOCTL_VODKABUS_READ_LATEST_REPORT => {
            const ib = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
            const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (in_len < 4) return drv.STATUS_INVALID_PARAMETER;
            const dev_id = std.mem.readInt(u32, ib[0..4], .little);
            g_lock.lock();
            defer g_lock.unlock();
            const slot = findByIdLocked(dev_id) orelse return drv.STATUS_NOT_FOUND;
            const n: usize = @min(@as(usize, slot.last_report_len), @as(usize, out_len));
            @memcpy(dst[0..n], slot.last_report[0..n]);
            if (bytes_returned) |br| br.* = @intCast(n);
            return drv.STATUS_SUCCESS;
        },
        else => return drv.STATUS_INVALID_DEVICE_REQUEST,
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "vodkabus add/remove virtual gamepad, submit report, and IOCTL readback" {
    var dev_id: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaBusAddDevice(0x045E, 0x028E, 0x0114, 1, &dev_id));
    try std.testing.expectEqual(@as(u32, 1), VodkaBusGetDeviceCount());

    const rep = [_]u8{ 0x00, 0x10, 0x20, 0x30, 0x40 };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaBusSubmitInputReport(dev_id, &rep, rep.len));

    var id_in: [4]u8 = undefined;
    std.mem.writeInt(u32, &id_in, dev_id, .little);
    var out: [16]u8 = @splat(0);
    var ret: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaBusDispatchIoctl(IOCTL_VODKABUS_READ_LATEST_REPORT, &id_in, 4, &out, 16, &ret));
    try std.testing.expectEqual(@as(u32, 5), ret);
    try std.testing.expectEqualSlices(u8, &rep, out[0..5]);

    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaBusRemoveDevice(dev_id));
    try std.testing.expectEqual(@as(u32, 0), VodkaBusGetDeviceCount());
}
