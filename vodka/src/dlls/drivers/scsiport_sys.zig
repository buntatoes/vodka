// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows SCSI Port Miniport kernel driver (scsiport.sys).
// Implements miniport registration, logical unit extensions, uncached DMA
// buffers, virtual port I/O registers, SRB completion, and PCI config stubs.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// SCSI Port ABI Types
// ---------------------------------------------------------------------------
pub const SCSI_PHYSICAL_ADDRESS = extern struct {
    low_part: u32 = 0,
    high_part: i32 = 0,
};

pub const HW_INITIALIZATION_DATA = extern struct {
    hw_initialization_data_size: u32 = @sizeOf(HW_INITIALIZATION_DATA),
    adapter_interface_type: u32 = 0,
    hw_initialize: ?*const anyopaque = null,
    hw_start_io: ?*const anyopaque = null,
    hw_interrupt: ?*const anyopaque = null,
    hw_find_adapter: ?*const anyopaque = null,
    hw_reset_bus: ?*const anyopaque = null,
    hw_dma_started: ?*const anyopaque = null,
    hw_adapter_state: ?*const anyopaque = null,
    device_extension_size: u32 = 0,
    specific_lu_extension_size: u32 = 0,
    srb_extension_size: u32 = 0,
    number_of_access_ranges: u32 = 0,
};

const MAX_MINIPORTS: usize = 8;
const MAX_LUS: usize = 16;

const LuSlot = struct {
    in_use: bool = false,
    path_id: u8 = 0,
    target_id: u8 = 0,
    lun: u8 = 0,
    ext: [128]u8 align(16) = @splat(0),
};

var g_lock: drv.SpinLock = .{};
var g_miniport_count: u32 = 0;
var g_completed_requests: u32 = 0;
var g_error_log_count: u32 = 0;
var g_lus: [MAX_LUS]LuSlot = @splat(.{});
var g_uncached_pool: drv.FixedPool(4096, 8) = .{};
var g_bus_config: [256]u8 = @splat(0);
var g_bus_config_init: bool = false;
var g_debug_prints: u32 = 0;

fn ensureBusConfig() void {
    if (g_bus_config_init) return;
    g_bus_config_init = true;
    // Synthetic Vodka virtual SCSI controller PCI header (Vendor 0x1AF4, Device 0x1004)
    std.mem.writeInt(u16, g_bus_config[0..2], 0x1AF4, .little);
    std.mem.writeInt(u16, g_bus_config[2..4], 0x1004, .little);
    g_bus_config[0x0A] = 0x00; // Subclass: SCSI
    g_bus_config[0x0B] = 0x01; // Class: Mass Storage
}

// ---------------------------------------------------------------------------
// Exported SCSI Port API (27 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllInitialize(_: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn ScsiPortInitialize(
    argument1: ?*anyopaque,
    _: ?*anyopaque,
    hw_init_data: ?*HW_INITIALIZATION_DATA,
    _: ?*anyopaque,
) callconv(win_cc) u32 {
    _ = argument1;
    const init = hw_init_data orelse return @bitCast(drv.STATUS_INVALID_PARAMETER);
    if (init.hw_initialization_data_size == 0) return @bitCast(drv.STATUS_INVALID_PARAMETER);
    g_lock.lock();
    defer g_lock.unlock();
    if (g_miniport_count < MAX_MINIPORTS) g_miniport_count += 1;
    return 0; // STATUS_SUCCESS
}

pub export fn ScsiPortNotification(
    notification_type: u32,
    hw_device_extension: ?*anyopaque,
    arg: ?*anyopaque,
) callconv(win_cc) void {
    _ = hw_device_extension;
    // RequestComplete == 0
    if (notification_type == 0) {
        if (arg) |p| {
            const srb: *drv.SCSI_REQUEST_BLOCK = @ptrCast(@alignCast(p));
            if (srb.srb_status == 0) srb.srb_status = 0x01; // SRB_STATUS_SUCCESS
        }
        g_lock.lock();
        g_completed_requests +%= 1;
        g_lock.unlock();
    }
}

pub export fn ScsiPortCompleteRequest(
    _: ?*anyopaque,
    _: u8,
    _: u8,
    _: u8,
    _: u8,
) callconv(win_cc) void {
    g_lock.lock();
    g_completed_requests +%= 1;
    g_lock.unlock();
}

pub export fn ScsiPortGetDeviceBase(
    _: ?*anyopaque,
    _: u32,
    _: u32,
    io_address: SCSI_PHYSICAL_ADDRESS,
    _: u32,
    _: u8,
) callconv(win_cc) ?*anyopaque {
    const low: usize = @intCast(io_address.low_part);
    return if (low != 0) @ptrFromInt(low) else null;
}

pub export fn ScsiPortFreeDeviceBase(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}

pub export fn ScsiPortGetBusData(
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: u32,
    buffer: ?[*]u8,
    length: u32,
) callconv(win_cc) u32 {
    const dst = buffer orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    ensureBusConfig();
    const n: usize = @min(@as(usize, length), g_bus_config.len);
    @memcpy(dst[0..n], g_bus_config[0..n]);
    return @intCast(n);
}

pub export fn ScsiPortSetBusDataByOffset(
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: u32,
    buffer: ?[*]const u8,
    offset: u32,
    length: u32,
) callconv(win_cc) u32 {
    const src = buffer orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    ensureBusConfig();
    const off: usize = offset;
    if (off >= g_bus_config.len) return 0;
    const avail: usize = g_bus_config.len - off;
    const n: usize = @min(avail, @as(usize, length));
    @memcpy(g_bus_config[off .. off + n], src[0..n]);
    return @intCast(n);
}

pub export fn ScsiPortGetLogicalUnit(
    _: ?*anyopaque,
    path_id: u8,
    target_id: u8,
    lun: u8,
) callconv(win_cc) ?*anyopaque {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_lus) |*slot| {
        if (slot.in_use and slot.path_id == path_id and slot.target_id == target_id and slot.lun == lun) {
            return @ptrCast(&slot.ext[0]);
        }
    }
    for (&g_lus) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .path_id = path_id, .target_id = target_id, .lun = lun };
            return @ptrCast(&slot.ext[0]);
        }
    }
    return null;
}

pub export fn ScsiPortGetPhysicalAddress(
    _: ?*anyopaque,
    _: ?*drv.SCSI_REQUEST_BLOCK,
    virtual_address: ?*anyopaque,
    length: ?*u32,
) callconv(win_cc) SCSI_PHYSICAL_ADDRESS {
    if (length) |l| l.* = 4096;
    const addr: u64 = if (virtual_address) |p| @intFromPtr(p) else 0;
    return .{
        .low_part = @truncate(addr),
        .high_part = @bitCast(@as(u32, @truncate(addr >> 32))),
    };
}

pub export fn ScsiPortGetVirtualAddress(
    _: ?*anyopaque,
    physical_address: SCSI_PHYSICAL_ADDRESS,
) callconv(win_cc) ?*anyopaque {
    const addr: u64 = @as(u64, physical_address.low_part) | (@as(u64, @as(u32, @bitCast(physical_address.high_part))) << 32);
    const ptr_int: usize = @truncate(addr);
    return if (ptr_int != 0) @ptrFromInt(ptr_int) else null;
}

pub export fn ScsiPortGetSrb(
    _: ?*anyopaque,
    _: u8,
    _: u8,
    _: u8,
    _: i32,
) callconv(win_cc) ?*drv.SCSI_REQUEST_BLOCK {
    return null;
}

pub export fn ScsiPortGetUncachedExtension(
    _: ?*anyopaque,
    _: ?*anyopaque,
    number_of_bytes: u32,
) callconv(win_cc) ?*anyopaque {
    return @ptrCast(g_uncached_pool.alloc(number_of_bytes, 0x53435349) orelse return null);
}

pub export fn ScsiPortFlushDma(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn ScsiPortStallExecution(delay_us: u32) callconv(win_cc) void {
    var i: u32 = 0;
    const limit: u32 = @min(delay_us, 1000);
    while (i < limit) : (i += 1) {
        std.atomic.spinLoopHint();
    }
}

pub export fn ScsiPortMoveMemory(
    write_buffer: ?[*]u8,
    read_buffer: ?[*]const u8,
    length: u32,
) callconv(win_cc) void {
    const dst = write_buffer orelse return;
    const src = read_buffer orelse return;
    const n: usize = length;
    if (n == 0) return;
    // Handle overlapping ranges safely
    const d_addr = @intFromPtr(dst);
    const s_addr = @intFromPtr(src);
    if (d_addr < s_addr or d_addr >= s_addr + n) {
        @memcpy(dst[0..n], src[0..n]);
    } else {
        var i: usize = n;
        while (i > 0) {
            i -= 1;
            dst[i] = src[i];
        }
    }
}

pub export fn ScsiPortConvertUlongToPhysicalAddress(ulong_address: u32) callconv(win_cc) SCSI_PHYSICAL_ADDRESS {
    return .{ .low_part = ulong_address, .high_part = 0 };
}

pub export fn ScsiPortConvertPhysicalAddressToUlong(address: SCSI_PHYSICAL_ADDRESS) callconv(win_cc) u32 {
    return address.low_part;
}

pub export fn ScsiPortLogError(
    _: ?*anyopaque,
    _: ?*drv.SCSI_REQUEST_BLOCK,
    _: u8,
    _: u8,
    _: u8,
    _: u32,
    _: u32,
) callconv(win_cc) void {
    g_lock.lock();
    g_error_log_count +%= 1;
    g_lock.unlock();
}

pub export fn ScsiPortReadPortUchar(port: ?*const volatile u8) callconv(win_cc) u8 {
    return if (port) |p| p.* else 0xFF;
}

pub export fn ScsiPortReadPortUshort(port: ?*const volatile u16) callconv(win_cc) u16 {
    return if (port) |p| p.* else 0xFFFF;
}

pub export fn ScsiPortReadPortUlong(port: ?*const volatile u32) callconv(win_cc) u32 {
    return if (port) |p| p.* else 0xFFFFFFFF;
}

pub export fn ScsiPortWritePortUchar(port: ?*volatile u8, value: u8) callconv(win_cc) void {
    if (port) |p| p.* = value;
}

pub export fn ScsiPortWritePortUshort(port: ?*volatile u16, value: u16) callconv(win_cc) void {
    if (port) |p| p.* = value;
}

pub export fn ScsiPortWritePortUlong(port: ?*volatile u32, value: u32) callconv(win_cc) void {
    if (port) |p| p.* = value;
}

pub export fn ScsiDebugPrint(_: u32, _: ?[*:0]const u8) callconv(win_cc) void {
    g_lock.lock();
    g_debug_prints +%= 1;
    g_lock.unlock();
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "scsiport miniport init, bus config, LU extension, and port I/O" {
    var init_data: HW_INITIALIZATION_DATA = .{};
    try std.testing.expectEqual(@as(u32, 0), ScsiPortInitialize(null, null, &init_data, null));

    var pci: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 16), ScsiPortGetBusData(null, 4, 0, 0, &pci, 16));
    try std.testing.expectEqual(@as(u16, 0x1AF4), std.mem.readInt(u16, pci[0..2], .little));

    const lu1 = ScsiPortGetLogicalUnit(null, 0, 1, 0);
    const lu2 = ScsiPortGetLogicalUnit(null, 0, 1, 0);
    try std.testing.expect(lu1 != null);
    try std.testing.expectEqual(lu1, lu2);

    var reg32: u32 = 0;
    ScsiPortWritePortUlong(&reg32, 0xCAFEBABE);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), ScsiPortReadPortUlong(&reg32));

    const pa = ScsiPortConvertUlongToPhysicalAddress(0x0010_2000);
    try std.testing.expectEqual(@as(u32, 0x0010_2000), ScsiPortConvertPhysicalAddressToUlong(pa));

    const dma = ScsiPortGetUncachedExtension(null, null, 256);
    try std.testing.expect(dma != null);
    _ = g_uncached_pool.free(dma);
}
