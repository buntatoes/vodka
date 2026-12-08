// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows Network Store Interface Proxy driver (nsiproxy.sys).
// Serves NSI MIB tables for loopback (127.0.0.1) and primary Ethernet (10.0.2.15),
// including interface records, unicast IPv4 addresses, and IPv4 route tables.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// NSI Table IDs, IOCTL Codes & Record Structures
// ---------------------------------------------------------------------------
pub const NSI_TABLE_INTERFACES: u32 = 1;
pub const NSI_TABLE_UNICAST_IPV4: u32 = 2;
pub const NSI_TABLE_ROUTES_IPV4: u32 = 3;

pub const IOCTL_NSI_GET_PARAMETER: u32 = 0x00120007;
pub const IOCTL_NSI_GET_ALL_PARAMETERS: u32 = 0x0012000B;
pub const IOCTL_NSI_ENUMERATE_OBJECTS_ALL_PARAMETERS: u32 = 0x0012001B;

pub const NsiInterfaceRecord = extern struct {
    luid: drv.NET_LUID,
    index: u32,
    if_type: u32,
    mtu: u32,
    oper_status: u32, // 1 = Up
    mac: [6]u8,
    mac_len: u8,
    pad: u8 = 0,
};

pub const NsiUnicastIpv4Record = extern struct {
    luid: drv.NET_LUID,
    index: u32,
    ipv4: [4]u8,
    prefix_length: u8,
    dad_state: u8,
    pad: [2]u8 = .{ 0, 0 },
};

pub const NsiRouteIpv4Record = extern struct {
    luid: drv.NET_LUID,
    index: u32,
    dest: [4]u8,
    gateway: [4]u8,
    prefix_length: u8,
    pad: [3]u8 = .{ 0, 0, 0 },
    metric: u32,
};

const g_interfaces = [_]NsiInterfaceRecord{
    .{
        .luid = drv.NET_LUID.make(24, 0),
        .index = 1,
        .if_type = 24,
        .mtu = 65536,
        .oper_status = 1,
        .mac = .{ 0, 0, 0, 0, 0, 0 },
        .mac_len = 0,
    },
    .{
        .luid = drv.NET_LUID.make(6, 0),
        .index = 2,
        .if_type = 6,
        .mtu = 1500,
        .oper_status = 1,
        .mac = .{ 0x52, 0x54, 0x00, 0x56, 0x44, 0x4B },
        .mac_len = 6,
    },
};

const g_unicast = [_]NsiUnicastIpv4Record{
    .{ .luid = drv.NET_LUID.make(24, 0), .index = 1, .ipv4 = .{ 127, 0, 0, 1 }, .prefix_length = 8, .dad_state = 4 },
    .{ .luid = drv.NET_LUID.make(6, 0), .index = 2, .ipv4 = .{ 10, 0, 2, 15 }, .prefix_length = 24, .dad_state = 4 },
};

const g_routes = [_]NsiRouteIpv4Record{
    .{ .luid = drv.NET_LUID.make(24, 0), .index = 1, .dest = .{ 127, 0, 0, 0 }, .gateway = .{ 0, 0, 0, 0 }, .prefix_length = 8, .metric = 1 },
    .{ .luid = drv.NET_LUID.make(6, 0), .index = 2, .dest = .{ 10, 0, 2, 0 }, .gateway = .{ 0, 0, 0, 0 }, .prefix_length = 24, .metric = 25 },
    .{ .luid = drv.NET_LUID.make(6, 0), .index = 2, .dest = .{ 0, 0, 0, 0 }, .gateway = .{ 10, 0, 2, 2 }, .prefix_length = 0, .metric = 25 },
};

fn tableBytes(table_id: u32) ?struct { data: []const u8, count: u32, elem_size: usize } {
    return switch (table_id) {
        NSI_TABLE_INTERFACES => .{
            .data = std.mem.sliceAsBytes(&g_interfaces),
            .count = g_interfaces.len,
            .elem_size = @sizeOf(NsiInterfaceRecord),
        },
        NSI_TABLE_UNICAST_IPV4 => .{
            .data = std.mem.sliceAsBytes(&g_unicast),
            .count = g_unicast.len,
            .elem_size = @sizeOf(NsiUnicastIpv4Record),
        },
        NSI_TABLE_ROUTES_IPV4 => .{
            .data = std.mem.sliceAsBytes(&g_routes),
            .count = g_routes.len,
            .elem_size = @sizeOf(NsiRouteIpv4Record),
        },
        else => null,
    };
}

// ---------------------------------------------------------------------------
// Exported NSI Proxy API (6 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaNsiEnumerateObjectsAllParameters(
    table_id: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    out_count: ?*u32,
    bytes_written: ?*u32,
) callconv(win_cc) i32 {
    const tbl = tableBytes(table_id) orelse return drv.STATUS_NOT_FOUND;
    if (out_count) |c| c.* = tbl.count;
    if (bytes_written) |bw| bw.* = @intCast(tbl.data.len);
    const dst = out_buf orelse return drv.STATUS_BUFFER_TOO_SMALL;
    if (out_len < tbl.data.len) return drv.STATUS_BUFFER_TOO_SMALL;
    @memcpy(dst[0..tbl.data.len], tbl.data);
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaNsiGetAllParameters(
    table_id: u32,
    object_index: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_written: ?*u32,
) callconv(win_cc) i32 {
    const tbl = tableBytes(table_id) orelse return drv.STATUS_NOT_FOUND;
    if (object_index >= tbl.count) return drv.STATUS_NOT_FOUND;
    if (bytes_written) |bw| bw.* = @intCast(tbl.elem_size);
    const dst = out_buf orelse return drv.STATUS_BUFFER_TOO_SMALL;
    if (out_len < tbl.elem_size) return drv.STATUS_BUFFER_TOO_SMALL;
    const off: usize = @as(usize, object_index) * tbl.elem_size;
    @memcpy(dst[0..tbl.elem_size], tbl.data[off .. off + tbl.elem_size]);
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaNsiGetParameter(
    table_id: u32,
    object_index: u32,
    field_offset: u32,
    out_buf: ?[*]u8,
    out_len: u32,
) callconv(win_cc) i32 {
    const tbl = tableBytes(table_id) orelse return drv.STATUS_NOT_FOUND;
    if (object_index >= tbl.count) return drv.STATUS_NOT_FOUND;
    const dst = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
    const foff: usize = field_offset;
    const flen: usize = out_len;
    if (foff + flen > tbl.elem_size) return drv.STATUS_INVALID_PARAMETER;
    const base: usize = @as(usize, object_index) * tbl.elem_size;
    @memcpy(dst[0..flen], tbl.data[base + foff .. base + foff + flen]);
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaNsiDispatchIoctl(
    ioctl_code: u32,
    in_buf: ?[*]const u8,
    in_len: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    const ib = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
    if (in_len < 4) return drv.STATUS_INVALID_PARAMETER;
    const table_id = std.mem.readInt(u32, ib[0..4], .little);
    switch (ioctl_code) {
        IOCTL_NSI_ENUMERATE_OBJECTS_ALL_PARAMETERS => {
            var cnt: u32 = 0;
            return VodkaNsiEnumerateObjectsAllParameters(table_id, out_buf, out_len, &cnt, bytes_returned);
        },
        IOCTL_NSI_GET_ALL_PARAMETERS => {
            if (in_len < 8) return drv.STATUS_INVALID_PARAMETER;
            const obj_idx = std.mem.readInt(u32, ib[4..8], .little);
            return VodkaNsiGetAllParameters(table_id, obj_idx, out_buf, out_len, bytes_returned);
        },
        IOCTL_NSI_GET_PARAMETER => {
            if (in_len < 12) return drv.STATUS_INVALID_PARAMETER;
            const obj_idx = std.mem.readInt(u32, ib[4..8], .little);
            const foff = std.mem.readInt(u32, ib[8..12], .little);
            const st = VodkaNsiGetParameter(table_id, obj_idx, foff, out_buf, out_len);
            if (st == drv.STATUS_SUCCESS) {
                if (bytes_returned) |br| br.* = out_len;
            }
            return st;
        },
        else => return drv.STATUS_INVALID_DEVICE_REQUEST,
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "nsiproxy enumerates loopback, NIC, unicast IPv4, and routes" {
    var recs: [2]NsiUnicastIpv4Record = undefined;
    var count: u32 = 0;
    var written: u32 = 0;
    try std.testing.expectEqual(
        drv.STATUS_SUCCESS,
        VodkaNsiEnumerateObjectsAllParameters(NSI_TABLE_UNICAST_IPV4, std.mem.sliceAsBytes(&recs).ptr, @sizeOf(@TypeOf(recs)), &count, &written),
    );
    try std.testing.expectEqual(@as(u32, 2), count);
    try std.testing.expectEqualSlices(u8, &.{ 127, 0, 0, 1 }, &recs[0].ipv4);
    try std.testing.expectEqualSlices(u8, &.{ 10, 0, 2, 15 }, &recs[1].ipv4);

    // IOCTL route fetch for default gateway (index 2)
    var io_in: [8]u8 = undefined;
    std.mem.writeInt(u32, io_in[0..4], NSI_TABLE_ROUTES_IPV4, .little);
    std.mem.writeInt(u32, io_in[4..8], 2, .little);
    var route: NsiRouteIpv4Record = undefined;
    try std.testing.expectEqual(
        drv.STATUS_SUCCESS,
        VodkaNsiDispatchIoctl(IOCTL_NSI_GET_ALL_PARAMETERS, &io_in, 8, std.mem.asBytes(&route).ptr, @sizeOf(NsiRouteIpv4Record), &written),
    );
    try std.testing.expectEqualSlices(u8, &.{ 10, 0, 2, 2 }, &route.gateway);
}
