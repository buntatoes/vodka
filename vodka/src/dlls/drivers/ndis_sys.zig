// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows NDIS 6.50 kernel driver (ndis.sys).
// Implements NDIS pool memory, events, spinlocks, miniport & protocol driver
// registration, configuration store, NetBufferList pools, and timers.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// NDIS ABI Structures
// ---------------------------------------------------------------------------
pub const NDIS_EVENT = extern struct {
    signaled: u32 = 0,
    reserved: u32 = 0,
};

pub const NDIS_SPIN_LOCK = extern struct {
    spin_lock: u32 = 0,
    old_irql: u8 = 0,
    pad: [3]u8 = .{ 0, 0, 0 },
};

pub const NDIS_CONFIGURATION_PARAMETER = extern struct {
    parameter_type: u32 = 0, // 0=Integer, 1=HexInteger, 2=String
    integer_data: u32 = 0,
    string_data: drv.UNICODE_STRING = .{},
};

pub const NET_BUFFER = extern struct {
    next: ?*NET_BUFFER = null,
    current_mdl: ?*drv.MDL = null,
    current_mdl_offset: u32 = 0,
    data_length: u32 = 0,
    mdl_chain: ?*drv.MDL = null,
    data_offset: u32 = 0,
};

pub const NET_BUFFER_LIST = extern struct {
    next: ?*NET_BUFFER_LIST = null,
    first_net_buffer: ?*NET_BUFFER = null,
    context: ?*anyopaque = null,
    nbl_pool_handle: ?*anyopaque = null,
    status: i32 = 0,
    nbl_flags: u32 = 0,
};

const MAX_DRIVERS: usize = 16;
const MAX_NBL_POOLS: usize = 16;
const MAX_NBLS: usize = 64;

const NblSlot = struct {
    in_use: bool = false,
    nbl: NET_BUFFER_LIST = .{},
    nb: NET_BUFFER = .{},
};

var g_lock: drv.SpinLock = .{};
var g_mem_pool: drv.FixedPool(4096, 64) = .{};
var g_miniports: [MAX_DRIVERS]bool = @splat(false);
var g_protocols: [MAX_DRIVERS]bool = @splat(false);
var g_configs: [MAX_DRIVERS]bool = @splat(false);
var g_nbl_pools: [MAX_NBL_POOLS]bool = @splat(false);
var g_nbls: [MAX_NBLS]NblSlot = @splat(.{});
var g_rx_indications: u32 = 0;
var g_tx_completions: u32 = 0;

// ---------------------------------------------------------------------------
// Exported NDIS API (34 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn NdisGetVersion() callconv(win_cc) u32 {
    return 0x00060032; // NDIS 6.50
}

pub export fn NdisAllocateMemoryWithTag(
    virtual_address: ?*?*anyopaque,
    length: u32,
    tag: u32,
) callconv(win_cc) i32 {
    const out = virtual_address orelse return drv.NDIS_STATUS_INVALID_PARAMETER;
    const p = g_mem_pool.alloc(length, tag) orelse {
        out.* = null;
        return drv.NDIS_STATUS_RESOURCES;
    };
    out.* = @ptrCast(p);
    return drv.NDIS_STATUS_SUCCESS;
}

pub export fn NdisAllocateMemoryWithTagPriority(
    _: ?*anyopaque,
    length: u32,
    tag: u32,
    _: u32,
) callconv(win_cc) ?*anyopaque {
    return @ptrCast(g_mem_pool.alloc(length, tag) orelse return null);
}

pub export fn NdisFreeMemory(virtual_address: ?*anyopaque, _: u32, _: u32) callconv(win_cc) void {
    _ = g_mem_pool.free(virtual_address);
}

pub export fn NdisZeroMemory(destination: ?[*]u8, length: u32) callconv(win_cc) void {
    const dst = destination orelse return;
    @memset(dst[0..length], 0);
}

pub export fn NdisMoveMemory(destination: ?[*]u8, source: ?[*]const u8, length: u32) callconv(win_cc) void {
    const dst = destination orelse return;
    const src = source orelse return;
    const n: usize = length;
    if (n == 0) return;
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

pub export fn NdisEqualMemory(source1: ?[*]const u8, source2: ?[*]const u8, length: u32) callconv(win_cc) u32 {
    const a = source1 orelse return 0;
    const b = source2 orelse return 0;
    return if (std.mem.eql(u8, a[0..length], b[0..length])) 1 else 0;
}

pub export fn NdisInitializeEvent(event: ?*NDIS_EVENT) callconv(win_cc) void {
    if (event) |e| e.* = .{ .signaled = 0 };
}

pub export fn NdisSetEvent(event: ?*NDIS_EVENT) callconv(win_cc) void {
    if (event) |e| e.signaled = 1;
}

pub export fn NdisResetEvent(event: ?*NDIS_EVENT) callconv(win_cc) void {
    if (event) |e| e.signaled = 0;
}

pub export fn NdisWaitEvent(event: ?*NDIS_EVENT, _: u32) callconv(win_cc) u8 {
    const e = event orelse return 0;
    return if (e.signaled != 0) 1 else 0;
}

pub export fn NdisAllocateSpinLock(spin_lock: ?*NDIS_SPIN_LOCK) callconv(win_cc) void {
    if (spin_lock) |sl| sl.* = .{};
}

pub export fn NdisFreeSpinLock(spin_lock: ?*NDIS_SPIN_LOCK) callconv(win_cc) void {
    if (spin_lock) |sl| sl.* = .{};
}

pub export fn NdisAcquireSpinLock(spin_lock: ?*NDIS_SPIN_LOCK) callconv(win_cc) void {
    const sl = spin_lock orelse return;
    sl.old_irql = drv.raiseIrql(drv.DISPATCH_LEVEL);
    while (@atomicRmw(u32, &sl.spin_lock, .Xchg, 1, .acquire) != 0) {
        std.atomic.spinLoopHint();
    }
}

pub export fn NdisReleaseSpinLock(spin_lock: ?*NDIS_SPIN_LOCK) callconv(win_cc) void {
    const sl = spin_lock orelse return;
    const prev = sl.old_irql;
    @atomicStore(u32, &sl.spin_lock, 0, .release);
    drv.lowerIrql(prev);
}

pub export fn NdisMRegisterMiniportDriver(
    _: ?*drv.DRIVER_OBJECT,
    _: ?*drv.UNICODE_STRING,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    ndis_miniport_driver_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ndis_miniport_driver_handle orelse return drv.NDIS_STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_miniports, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            out.* = @ptrFromInt(0x4E4D0001 + idx);
            return drv.NDIS_STATUS_SUCCESS;
        }
    }
    return drv.NDIS_STATUS_RESOURCES;
}

pub export fn NdisMDeregisterMiniportDriver(handle: ?*anyopaque) callconv(win_cc) void {
    const raw = @intFromPtr(handle orelse return);
    if (raw < 0x4E4D0001) return;
    const idx = raw - 0x4E4D0001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx < MAX_DRIVERS) g_miniports[idx] = false;
}

pub export fn NdisMSetMiniportAttributes(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return drv.NDIS_STATUS_SUCCESS;
}

pub export fn NdisMIndicateReceiveNetBufferLists(
    _: ?*anyopaque,
    _: ?*NET_BUFFER_LIST,
    _: u32,
    number_of_nbls: u32,
    _: u32,
) callconv(win_cc) void {
    g_lock.lock();
    g_rx_indications +%= number_of_nbls;
    g_lock.unlock();
}

pub export fn NdisMSendNetBufferListsComplete(
    _: ?*anyopaque,
    nbls: ?*NET_BUFFER_LIST,
    _: u32,
) callconv(win_cc) void {
    var cur = nbls;
    var count: u32 = 0;
    while (cur) |n| {
        n.status = drv.NDIS_STATUS_SUCCESS;
        count += 1;
        cur = n.next;
    }
    g_lock.lock();
    g_tx_completions +%= count;
    g_lock.unlock();
}

pub export fn NdisRegisterProtocolDriver(
    _: ?*anyopaque,
    _: ?*const anyopaque,
    ndis_protocol_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ndis_protocol_handle orelse return drv.NDIS_STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_protocols, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            out.* = @ptrFromInt(0x4E500001 + idx);
            return drv.NDIS_STATUS_SUCCESS;
        }
    }
    return drv.NDIS_STATUS_RESOURCES;
}

pub export fn NdisDeregisterProtocolDriver(handle: ?*anyopaque) callconv(win_cc) void {
    const raw = @intFromPtr(handle orelse return);
    if (raw < 0x4E500001) return;
    const idx = raw - 0x4E500001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx < MAX_DRIVERS) g_protocols[idx] = false;
}

pub export fn NdisOpenConfigurationEx(
    _: ?*const anyopaque,
    configuration_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = configuration_handle orelse return drv.NDIS_STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_configs, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            out.* = @ptrFromInt(0x4E430001 + idx);
            return drv.NDIS_STATUS_SUCCESS;
        }
    }
    return drv.NDIS_STATUS_RESOURCES;
}

var g_cfg_param: NDIS_CONFIGURATION_PARAMETER = .{ .parameter_type = 0, .integer_data = 1500 };

pub export fn NdisReadConfiguration(
    status_out: ?*i32,
    parameter_value: ?*?*NDIS_CONFIGURATION_PARAMETER,
    _: ?*anyopaque,
    keyword: ?*const drv.UNICODE_STRING,
    _: u32,
) callconv(win_cc) void {
    if (keyword) |kw| {
        if (kw.eqlAsciiIgnoreCase("MTU") or kw.eqlAsciiIgnoreCase("*JumboPacket")) {
            g_cfg_param.integer_data = 1500;
            if (parameter_value) |pv| pv.* = &g_cfg_param;
            if (status_out) |st| st.* = drv.NDIS_STATUS_SUCCESS;
            return;
        }
    }
    if (parameter_value) |pv| pv.* = null;
    if (status_out) |st| st.* = drv.NDIS_STATUS_FAILURE;
}

pub export fn NdisCloseConfiguration(handle: ?*anyopaque) callconv(win_cc) void {
    const raw = @intFromPtr(handle orelse return);
    if (raw < 0x4E430001) return;
    const idx = raw - 0x4E430001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx < MAX_DRIVERS) g_configs[idx] = false;
}

pub export fn NdisGetCurrentSystemTime(system_time: ?*i64) callconv(win_cc) void {
    if (system_time) |st| st.* = @intCast(drv.nextKernelTime100ns());
}

pub export fn NdisGetSystemUpTimeEx(uptime_ms: ?*i64) callconv(win_cc) void {
    if (uptime_ms) |u| u.* = @intCast(drv.nextKernelTime100ns() / 10_000);
}

pub export fn NdisStallExecution(microseconds: u32) callconv(win_cc) void {
    var i: u32 = 0;
    const lim: u32 = @min(microseconds, 1000);
    while (i < lim) : (i += 1) std.atomic.spinLoopHint();
}

pub export fn NdisAllocateNetBufferListPool(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) ?*anyopaque {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_nbl_pools, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            return @ptrFromInt(0x4E420001 + idx);
        }
    }
    return null;
}

pub export fn NdisFreeNetBufferListPool(pool_handle: ?*anyopaque) callconv(win_cc) void {
    const raw = @intFromPtr(pool_handle orelse return);
    if (raw < 0x4E420001) return;
    const idx = raw - 0x4E420001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx < MAX_NBL_POOLS) g_nbl_pools[idx] = false;
}

pub export fn NdisAllocateNetBufferAndNetBufferList(
    pool_handle: ?*anyopaque,
    _: u16,
    _: u16,
    mdl_chain: ?*drv.MDL,
    data_offset: u32,
    data_length: usize,
) callconv(win_cc) ?*NET_BUFFER_LIST {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_nbls) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            slot.nb = .{
                .current_mdl = mdl_chain,
                .mdl_chain = mdl_chain,
                .data_offset = data_offset,
                .data_length = @intCast(data_length),
            };
            slot.nbl = .{
                .first_net_buffer = &slot.nb,
                .nbl_pool_handle = pool_handle,
                .status = drv.NDIS_STATUS_SUCCESS,
            };
            return &slot.nbl;
        }
    }
    return null;
}

pub export fn NdisFreeNetBufferList(net_buffer_list: ?*NET_BUFFER_LIST) callconv(win_cc) void {
    const nbl = net_buffer_list orelse return;
    const addr = @intFromPtr(nbl);
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_nbls) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.nbl) == addr) {
            slot.in_use = false;
            return;
        }
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "ndis version, pool memory, spinlock, miniport, and NBL lifecycle" {
    try std.testing.expectEqual(@as(u32, 0x00060032), NdisGetVersion());

    var mem: ?*anyopaque = null;
    try std.testing.expectEqual(drv.NDIS_STATUS_SUCCESS, NdisAllocateMemoryWithTag(&mem, 128, 0x5349444E));
    try std.testing.expect(mem != null);
    NdisFreeMemory(mem, 128, 0);

    var ev: NDIS_EVENT = .{};
    NdisInitializeEvent(&ev);
    try std.testing.expectEqual(@as(u8, 0), NdisWaitEvent(&ev, 0));
    NdisSetEvent(&ev);
    try std.testing.expectEqual(@as(u8, 1), NdisWaitEvent(&ev, 0));

    var sl: NDIS_SPIN_LOCK = .{};
    NdisAllocateSpinLock(&sl);
    NdisAcquireSpinLock(&sl);
    NdisReleaseSpinLock(&sl);
    NdisFreeSpinLock(&sl);

    var mp: ?*anyopaque = null;
    try std.testing.expectEqual(drv.NDIS_STATUS_SUCCESS, NdisMRegisterMiniportDriver(null, null, null, null, &mp));
    const pool = NdisAllocateNetBufferListPool(mp, null) orelse return error.TestUnexpectedResult;
    const nbl = NdisAllocateNetBufferAndNetBufferList(pool, 0, 0, null, 0, 64) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u32, 64), nbl.first_net_buffer.?.data_length);
    NdisMSendNetBufferListsComplete(mp, nbl, 0);
    NdisFreeNetBufferList(nbl);
    NdisFreeNetBufferListPool(pool);
    NdisMDeregisterMiniportDriver(mp);
}
