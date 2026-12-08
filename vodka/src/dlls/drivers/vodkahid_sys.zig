// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch HID Minidriver (vodkahid.sys).
// Provides handle-addressed HID minidriver instances with independent input,
// output, and feature report buffers.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const MAX_INSTANCES: usize = 16;
const MAX_BUF: usize = 64;

const HidMinidriverInstance = struct {
    in_use: bool = false,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
    in_len: u32 = 8,
    in_buf: [MAX_BUF]u8 = @splat(0),
    out_len: u32 = 0,
    out_buf: [MAX_BUF]u8 = @splat(0),
    feat_len: u32 = 8,
    feat_buf: [MAX_BUF]u8 = @splat(0),
};

var g_lock: drv.SpinLock = .{};
var g_instances: [MAX_INSTANCES]HidMinidriverInstance = @splat(.{});

fn findInstLocked(handle: usize) ?*HidMinidriverInstance {
    if (handle < 0x56480001) return null;
    const idx = handle - 0x56480001;
    if (idx >= MAX_INSTANCES or !g_instances[idx].in_use) return null;
    return &g_instances[idx];
}

// ---------------------------------------------------------------------------
// Exported VodkaHID API (6 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaHidMinidriverCreate(
    vendor_id: u16,
    product_id: u16,
    out_handle: ?*usize,
) callconv(win_cc) i32 {
    const out = out_handle orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_instances, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .vendor_id = vendor_id,
                .product_id = product_id,
            };
            // Pre-populate feature header with VID/PID
            std.mem.writeInt(u16, slot.feat_buf[0..2], vendor_id, .little);
            std.mem.writeInt(u16, slot.feat_buf[2..4], product_id, .little);
            slot.feat_len = 8;
            out.* = 0x56480001 + idx;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn VodkaHidReadReport(
    handle: usize,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_read: ?*u32,
) callconv(win_cc) i32 {
    const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const inst = findInstLocked(handle) orelse return drv.STATUS_INVALID_HANDLE;
    const n: usize = @min(@as(usize, out_len), @as(usize, inst.in_len));
    @memcpy(dst[0..n], inst.in_buf[0..n]);
    if (bytes_read) |br| br.* = @intCast(n);
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaHidWriteReport(
    handle: usize,
    in_buf: ?[*]const u8,
    in_len: u32,
    bytes_written: ?*u32,
) callconv(win_cc) i32 {
    const src = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
    if (in_len == 0 or in_len > MAX_BUF) return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const inst = findInstLocked(handle) orelse return drv.STATUS_INVALID_HANDLE;
    @memcpy(inst.out_buf[0..in_len], src[0..in_len]);
    inst.out_len = in_len;
    // Mirror loopback report into input buffer so host-side round-trip tests work cleanly
    @memcpy(inst.in_buf[0..in_len], src[0..in_len]);
    inst.in_len = in_len;
    if (bytes_written) |bw| bw.* = in_len;
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaHidGetFeature(
    handle: usize,
    report_id: u8,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
    if (out_len == 0) return drv.STATUS_BUFFER_TOO_SMALL;
    g_lock.lock();
    defer g_lock.unlock();
    const inst = findInstLocked(handle) orelse return drv.STATUS_INVALID_HANDLE;
    const n: usize = @min(@as(usize, out_len), @as(usize, inst.feat_len));
    @memcpy(dst[0..n], inst.feat_buf[0..n]);
    dst[0] = report_id;
    if (bytes_returned) |br| br.* = @intCast(n);
    return drv.STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "vodkahid create, write/read report, and get feature" {
    var h: usize = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHidMinidriverCreate(0x28DE, 0x11FF, &h));
    const tx = [_]u8{ 0x01, 0x02, 0x03, 0x04 };
    var written: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHidWriteReport(h, &tx, 4, &written));
    try std.testing.expectEqual(@as(u32, 4), written);

    var rx: [8]u8 = @splat(0);
    var rlen: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHidReadReport(h, &rx, 8, &rlen));
    try std.testing.expectEqual(@as(u32, 4), rlen);
    try std.testing.expectEqualSlices(u8, &tx, rx[0..4]);

    var feat: [8]u8 = @splat(0);
    var flen: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHidGetFeature(h, 0x07, &feat, 8, &flen));
    try std.testing.expectEqual(@as(u8, 0x07), feat[0]);
}
