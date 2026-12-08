// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows Transport Driver Interface kernel driver (tdi.sys).
// Implements TDI PnP/device/address registration, NetBIOS address builders,
// real MDL chain byte-copy helpers, default transport event handlers, and CTE
// event/timer/block primitives.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// TDI & CTE ABI Structures
// ---------------------------------------------------------------------------
pub const TDI_ADDRESS_TYPE_NETBIOS: u16 = 17;

pub const TA_NETBIOS_ADDRESS = extern struct {
    ta_address_count: i32 = 1,
    address_length: u16 = 18,
    address_type: u16 = TDI_ADDRESS_TYPE_NETBIOS,
    netbios_name_type: u16 = 0,
    netbios_name: [16]u8 = @splat(' '),
};

pub const CTEEvent = extern struct {
    ce_scheduled: u32 = 0,
    ce_handler: ?*const anyopaque = null,
    ce_arg: ?*anyopaque = null,
};

pub const CTETimer = extern struct {
    t_running: u32 = 0,
    t_due_ms: u32 = 0,
    t_handler: ?*const anyopaque = null,
    t_arg: ?*anyopaque = null,
};

pub const CTEBlockStruc = extern struct {
    cbs_status: u32 = 0,
    cbs_signaled: u32 = 0,
};

const MAX_REGS: usize = 16;
var g_lock: drv.SpinLock = .{};
var g_pnp_handlers: [MAX_REGS]bool = @splat(false);
var g_dev_objs: [MAX_REGS]bool = @splat(false);
var g_net_addrs: [MAX_REGS]bool = @splat(false);

fn allocSlot(table: *[MAX_REGS]bool, base: usize, out_handle: ?*?*anyopaque) i32 {
    const out = out_handle orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (table, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            out.* = @ptrFromInt(base + idx);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

fn freeSlot(table: *[MAX_REGS]bool, base: usize, handle: ?*anyopaque) i32 {
    const raw = @intFromPtr(handle orelse return drv.STATUS_INVALID_HANDLE);
    if (raw < base) return drv.STATUS_INVALID_HANDLE;
    const idx = raw - base;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx >= MAX_REGS or !table[idx]) return drv.STATUS_INVALID_HANDLE;
    table[idx] = false;
    return drv.STATUS_SUCCESS;
}

fn mdlBytes(mdl: *drv.MDL) ?[]u8 {
    const ptr = mdl.mapped_system_va orelse mdl.start_va orelse return null;
    const base: [*]u8 = @ptrCast(ptr);
    const off: usize = mdl.byte_offset;
    const len: usize = mdl.byte_count;
    return base[off .. off + len];
}

// ---------------------------------------------------------------------------
// Exported TDI & CTE API (28 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn TdiInitialize() callconv(win_cc) void {}

pub export fn TdiRegisterPnPHandlers(
    _: ?*const anyopaque,
    _: u32,
    binding_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return allocSlot(&g_pnp_handlers, 0x54440001, binding_handle);
}

pub export fn TdiDeregisterPnPHandlers(binding_handle: ?*anyopaque) callconv(win_cc) i32 {
    return freeSlot(&g_pnp_handlers, 0x54440001, binding_handle);
}

pub export fn TdiRegisterDeviceObject(
    _: ?*const drv.UNICODE_STRING,
    registration_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return allocSlot(&g_dev_objs, 0x54450001, registration_handle);
}

pub export fn TdiDeregisterDeviceObject(registration_handle: ?*anyopaque) callconv(win_cc) i32 {
    return freeSlot(&g_dev_objs, 0x54450001, registration_handle);
}

pub export fn TdiRegisterNetAddress(
    _: ?*const anyopaque,
    _: ?*const drv.UNICODE_STRING,
    _: ?*const anyopaque,
    registration_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return allocSlot(&g_net_addrs, 0x54460001, registration_handle);
}

pub export fn TdiDeregisterNetAddress(registration_handle: ?*anyopaque) callconv(win_cc) i32 {
    return freeSlot(&g_net_addrs, 0x54460001, registration_handle);
}

pub export fn TdiMapUserRequest(
    _: ?*drv.DEVICE_OBJECT,
    irp: ?*drv.IRP,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (irp == null) return drv.STATUS_INVALID_PARAMETER;
    return drv.STATUS_NOT_IMPLEMENTED;
}

pub export fn TdiBuildNetbiosAddress(
    netbios_name: ?[*]const u8,
    is_group_name: u8,
    netbios_addr: ?*TA_NETBIOS_ADDRESS,
) callconv(win_cc) void {
    const out = netbios_addr orelse return;
    out.* = .{
        .ta_address_count = 1,
        .address_length = 18,
        .address_type = TDI_ADDRESS_TYPE_NETBIOS,
        .netbios_name_type = if (is_group_name != 0) 1 else 0,
        .netbios_name = @splat(' '),
    };
    if (netbios_name) |nm| {
        for (0..16) |i| {
            if (nm[i] == 0) break;
            out.netbios_name[i] = nm[i];
        }
    }
}

pub export fn TdiBuildNetbiosAddressEa(
    buffer: ?[*]u8,
    is_group_name: u8,
    netbios_name: ?[*]const u8,
) callconv(win_cc) i32 {
    const dst = buffer orelse return drv.STATUS_INVALID_PARAMETER;
    // FILE_FULL_EA_INFORMATION header (8 bytes) + "TransportAddress\0" (17 bytes) + TA_NETBIOS_ADDRESS
    const ea_name = "TransportAddress";
    std.mem.writeInt(u32, dst[0..4], 0, .little); // NextEntryOffset
    dst[4] = 0; // Flags
    dst[5] = @intCast(ea_name.len); // EaNameLength
    std.mem.writeInt(u16, dst[6..8], @sizeOf(TA_NETBIOS_ADDRESS), .little);
    @memcpy(dst[8 .. 8 + ea_name.len], ea_name);
    dst[8 + ea_name.len] = 0;
    var ta: TA_NETBIOS_ADDRESS = .{};
    TdiBuildNetbiosAddress(netbios_name, is_group_name, &ta);
    const val_off: usize = 8 + ea_name.len + 1;
    @memcpy(dst[val_off .. val_off + @sizeOf(TA_NETBIOS_ADDRESS)], std.mem.asBytes(&ta));
    return drv.STATUS_SUCCESS;
}

pub export fn TdiCopyBufferToMdl(
    source_buffer: ?[*]const u8,
    source_offset: u32,
    source_bytes_to_copy: u32,
    destination_mdl_chain: ?*drv.MDL,
    destination_offset: u32,
    bytes_copied: ?*u32,
) callconv(win_cc) i32 {
    const src = source_buffer orelse return drv.STATUS_INVALID_PARAMETER;
    var mdl = destination_mdl_chain;
    var dst_skip: usize = destination_offset;
    var src_pos: usize = source_offset;
    var remaining: usize = source_bytes_to_copy;
    var copied: usize = 0;

    while (mdl) |m| {
        if (remaining == 0) break;
        const buf = mdlBytes(m) orelse return drv.STATUS_INVALID_PARAMETER;
        if (dst_skip >= buf.len) {
            dst_skip -= buf.len;
        } else {
            const avail: usize = buf.len - dst_skip;
            const n: usize = @min(avail, remaining);
            @memcpy(buf[dst_skip .. dst_skip + n], src[src_pos .. src_pos + n]);
            src_pos += n;
            remaining -= n;
            copied += n;
            dst_skip = 0;
        }
        mdl = m.next;
    }
    if (bytes_copied) |bc| bc.* = @intCast(copied);
    return if (remaining == 0) drv.STATUS_SUCCESS else drv.STATUS_BUFFER_OVERFLOW;
}

pub export fn TdiCopyMdlToBuffer(
    source_mdl_chain: ?*drv.MDL,
    source_offset: u32,
    destination_buffer: ?[*]u8,
    destination_offset: u32,
    destination_buffer_size: u32,
    bytes_copied: ?*u32,
) callconv(win_cc) i32 {
    const dst = destination_buffer orelse return drv.STATUS_INVALID_PARAMETER;
    var mdl = source_mdl_chain;
    var src_skip: usize = source_offset;
    var dst_pos: usize = destination_offset;
    if (dst_pos > destination_buffer_size) return drv.STATUS_INVALID_PARAMETER;
    var remaining: usize = @as(usize, destination_buffer_size) - dst_pos;
    var copied: usize = 0;

    while (mdl) |m| {
        if (remaining == 0) break;
        const buf = mdlBytes(m) orelse return drv.STATUS_INVALID_PARAMETER;
        if (src_skip >= buf.len) {
            src_skip -= buf.len;
        } else {
            const avail: usize = buf.len - src_skip;
            const n: usize = @min(avail, remaining);
            @memcpy(dst[dst_pos .. dst_pos + n], buf[src_skip .. src_skip + n]);
            dst_pos += n;
            remaining -= n;
            copied += n;
            src_skip = 0;
        }
        mdl = m.next;
    }
    if (bytes_copied) |bc| bc.* = @intCast(copied);
    return drv.STATUS_SUCCESS;
}

pub export fn TdiCopyMdlChainToMdlChain(
    source_mdl_chain: ?*drv.MDL,
    source_offset: u32,
    destination_mdl_chain: ?*drv.MDL,
    destination_offset: u32,
    bytes_copied: ?*u32,
) callconv(win_cc) i32 {
    var src_mdl = source_mdl_chain;
    var dst_mdl = destination_mdl_chain;
    var s_off: usize = source_offset;
    var d_off: usize = destination_offset;
    var total: usize = 0;

    while (src_mdl != null and dst_mdl != null) {
        const sb = mdlBytes(src_mdl.?) orelse return drv.STATUS_INVALID_PARAMETER;
        const db = mdlBytes(dst_mdl.?) orelse return drv.STATUS_INVALID_PARAMETER;
        if (s_off >= sb.len) {
            s_off -= sb.len;
            src_mdl = src_mdl.?.next;
            continue;
        }
        if (d_off >= db.len) {
            d_off -= db.len;
            dst_mdl = dst_mdl.?.next;
            continue;
        }
        const s_avail: usize = sb.len - s_off;
        const d_avail: usize = db.len - d_off;
        const n: usize = @min(s_avail, d_avail);
        @memcpy(db[d_off .. d_off + n], sb[s_off .. s_off + n]);
        s_off += n;
        d_off += n;
        total += n;
    }
    if (bytes_copied) |bc| bc.* = @intCast(total);
    return drv.STATUS_SUCCESS;
}

pub export fn TdiDefaultConnectHandler(_: ?*anyopaque, _: i32, _: ?*anyopaque, _: i32, _: ?*anyopaque, _: i32, _: ?*anyopaque, _: ?*?*anyopaque, _: ?*?*drv.IRP) callconv(win_cc) i32 {
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn TdiDefaultDisconnectHandler(_: ?*anyopaque, _: ?*anyopaque, _: i32, _: ?*anyopaque, _: i32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn TdiDefaultErrorHandler(_: ?*anyopaque, _: i32) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn TdiDefaultReceiveHandler(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: usize, _: usize, bytes_taken: ?*usize, _: ?*anyopaque, io_req_pkt: ?*?*drv.IRP) callconv(win_cc) i32 {
    if (bytes_taken) |bt| bt.* = 0;
    if (io_req_pkt) |p| p.* = null;
    return drv.STATUS_DATA_ERROR;
}

pub export fn TdiDefaultRcvDatagramHandler(_: ?*anyopaque, _: i32, _: ?*anyopaque, _: i32, _: ?*anyopaque, _: u32, _: usize, _: usize, bytes_taken: ?*usize, _: ?*anyopaque, io_req_pkt: ?*?*drv.IRP) callconv(win_cc) i32 {
    if (bytes_taken) |bt| bt.* = 0;
    if (io_req_pkt) |p| p.* = null;
    return drv.STATUS_DATA_ERROR;
}

pub export fn TdiDefaultChainedReceiveHandler(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, _: u32, _: ?*drv.MDL, _: ?*anyopaque) callconv(win_cc) i32 {
    return drv.STATUS_DATA_ERROR;
}

pub export fn TdiOpenNetbiosAddress(
    file_handle: ?*?*anyopaque,
    _: ?[*]u8,
    _: ?*anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (file_handle) |fh| fh.* = @ptrFromInt(0x544E0001);
    return drv.STATUS_SUCCESS;
}

pub export fn CTEInitialize() callconv(win_cc) i32 {
    return 1;
}

pub export fn CTEInitEvent(event: ?*CTEEvent, handler: ?*const anyopaque) callconv(win_cc) void {
    if (event) |e| e.* = .{ .ce_scheduled = 0, .ce_handler = handler, .ce_arg = null };
}

pub export fn CTEInitTimer(timer: ?*CTETimer) callconv(win_cc) void {
    if (timer) |t| t.* = .{};
}

pub export fn CTEStartTimer(
    timer: ?*CTETimer,
    due_time_ms: u32,
    handler: ?*const anyopaque,
    context: ?*anyopaque,
) callconv(win_cc) ?*anyopaque {
    const t = timer orelse return null;
    t.t_running = 1;
    t.t_due_ms = due_time_ms;
    t.t_handler = handler;
    t.t_arg = context;
    return @ptrCast(t);
}

pub export fn CTEBlock(block_struct: ?*CTEBlockStruc) callconv(win_cc) u32 {
    const b = block_struct orelse return @bitCast(drv.STATUS_INVALID_PARAMETER);
    return b.cbs_status;
}

pub export fn CTESignal(block_struct: ?*CTEBlockStruc, status: u32) callconv(win_cc) void {
    if (block_struct) |b| {
        b.cbs_status = status;
        b.cbs_signaled = 1;
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "tdi MDL chain copy, NetBIOS builder, and CTE block/signal" {
    var buf1: [8]u8 = @splat(0);
    var buf2: [8]u8 = @splat(0);
    var mdl2 = drv.MDL{ .mapped_system_va = &buf2, .byte_count = 8 };
    var mdl1 = drv.MDL{ .next = &mdl2, .mapped_system_va = &buf1, .byte_count = 8 };

    const payload = "VodkaTDI_MDL_OK!";
    var copied: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, TdiCopyBufferToMdl(payload.ptr, 0, payload.len, &mdl1, 0, &copied));
    try std.testing.expectEqual(@as(u32, 16), copied);
    try std.testing.expectEqualStrings("VodkaTDI", &buf1);
    try std.testing.expectEqualStrings("_MDL_OK!", &buf2);

    var out: [16]u8 = @splat(0);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, TdiCopyMdlToBuffer(&mdl1, 0, &out, 0, 16, &copied));
    try std.testing.expectEqualStrings(payload, &out);

    var ta: TA_NETBIOS_ADDRESS = .{};
    TdiBuildNetbiosAddress("VODKAHOST\x00", 0, &ta);
    try std.testing.expectEqual(TDI_ADDRESS_TYPE_NETBIOS, ta.address_type);
    try std.testing.expectEqualStrings("VODKAHOST       ", &ta.netbios_name);

    var blk: CTEBlockStruc = .{};
    CTESignal(&blk, 0);
    try std.testing.expectEqual(@as(u32, 0), CTEBlock(&blk));
}
