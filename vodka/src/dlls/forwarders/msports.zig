// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE msports.dll (COM/LPT Port Database).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const COMDB_MIN_PORTS_ARBITRATED: u32 = 256;
pub const COMDB_MAX_PORTS_ARBITRATED: u32 = 4096;

pub const CDB_REPORT_BITS: u32 = 0x0;
pub const CDB_REPORT_BYTES: u32 = 0x1;

const MAX_HANDLES = 8;

var g_db_size: u32 = COMDB_MIN_PORTS_ARBITRATED;
var g_port_bits: [COMDB_MAX_PORTS_ARBITRATED / 8]u8 = @splat(0);
var g_handles: [MAX_HANDLES]bool = @splat(false);

fn validHandle(h: ?*anyopaque) ?usize {
    const ptr = h orelse return null;
    const v = @intFromPtr(ptr);
    if (v < 0x2000) return null;
    const idx = v - 0x2000;
    if (idx >= MAX_HANDLES or !g_handles[idx]) return null;
    return idx;
}

fn isPortClaimed(port_1based: u32) bool {
    const zero_idx = port_1based - 1;
    const byte_idx = zero_idx / 8;
    const bit_mask: u8 = @as(u8, 1) << @intCast(zero_idx % 8);
    return (g_port_bits[byte_idx] & bit_mask) != 0;
}

fn setPortClaimed(port_1based: u32, claimed: bool) void {
    const zero_idx = port_1based - 1;
    const byte_idx = zero_idx / 8;
    const bit_mask: u8 = @as(u8, 1) << @intCast(zero_idx % 8);
    if (claimed) {
        g_port_bits[byte_idx] |= bit_mask;
    } else {
        g_port_bits[byte_idx] &= ~bit_mask;
    }
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn ComDBOpen(PHComDB: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    const out = PHComDB orelse return @intCast(abi.ERROR_INVALID_PARAMETER);
    out.* = null;
    for (&g_handles, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            out.* = @ptrFromInt(0x2000 + idx);
            return @intCast(abi.ERROR_SUCCESS);
        }
    }
    return @intCast(abi.ERROR_NOT_ENOUGH_MEMORY);
}

pub export fn ComDBClose(HComDB: ?*anyopaque) callconv(abi.win_cc) i32 {
    const idx = validHandle(HComDB) orelse return @intCast(abi.ERROR_INVALID_HANDLE);
    g_handles[idx] = false;
    return @intCast(abi.ERROR_SUCCESS);
}

pub export fn ComDBGetCurrentPortUsage(
    HComDB: ?*anyopaque,
    Buffer: ?[*]u8,
    BufferSize: u32,
    ReportType: u32,
    MaxPortsReported: ?*u32,
) callconv(abi.win_cc) i32 {
    if (validHandle(HComDB) == null) return @intCast(abi.ERROR_INVALID_HANDLE);
    if (ReportType != CDB_REPORT_BITS and ReportType != CDB_REPORT_BYTES) {
        return @intCast(abi.ERROR_INVALID_PARAMETER);
    }
    const db_ports = g_db_size;
    if (Buffer == null) {
        if (MaxPortsReported) |mp| mp.* = db_ports;
        return @intCast(abi.ERROR_SUCCESS);
    }

    const dst = Buffer.?;
    if (ReportType == CDB_REPORT_BITS) {
        const needed_bytes = db_ports / 8;
        const copy_bytes = @min(BufferSize, needed_bytes);
        @memcpy(dst[0..copy_bytes], g_port_bits[0..copy_bytes]);
        if (MaxPortsReported) |mp| mp.* = copy_bytes * 8;
    } else {
        const report_ports = @min(BufferSize, db_ports);
        for (0..report_ports) |i| {
            dst[i] = if (isPortClaimed(@intCast(i + 1))) 1 else 0;
        }
        if (MaxPortsReported) |mp| mp.* = report_ports;
    }
    return @intCast(abi.ERROR_SUCCESS);
}

pub export fn ComDBClaimNextFreePort(HComDB: ?*anyopaque, ComNumber: ?*u32) callconv(abi.win_cc) i32 {
    if (validHandle(HComDB) == null) return @intCast(abi.ERROR_INVALID_HANDLE);
    const out = ComNumber orelse return @intCast(abi.ERROR_INVALID_PARAMETER);
    out.* = 0;

    var port: u32 = 1;
    while (port <= g_db_size) : (port += 1) {
        if (!isPortClaimed(port)) {
            setPortClaimed(port, true);
            out.* = port;
            return @intCast(abi.ERROR_SUCCESS);
        }
    }
    return @intCast(abi.ERROR_NOT_ENOUGH_MEMORY);
}

pub export fn ComDBReleasePort(HComDB: ?*anyopaque, ComNumber: u32) callconv(abi.win_cc) i32 {
    if (validHandle(HComDB) == null) return @intCast(abi.ERROR_INVALID_HANDLE);
    if (ComNumber < 1 or ComNumber > g_db_size) return @intCast(abi.ERROR_INVALID_PARAMETER);
    setPortClaimed(ComNumber, false);
    return @intCast(abi.ERROR_SUCCESS);
}

pub export fn ComDBResizeDatabase(HComDB: ?*anyopaque, NewSize: u32) callconv(abi.win_cc) i32 {
    if (validHandle(HComDB) == null) return @intCast(abi.ERROR_INVALID_HANDLE);
    if (NewSize < g_db_size or NewSize > COMDB_MAX_PORTS_ARBITRATED or (NewSize % 256) != 0) {
        return @intCast(abi.ERROR_INVALID_PARAMETER);
    }
    g_db_size = NewSize;
    return @intCast(abi.ERROR_SUCCESS);
}

test "msports COM port database claims, reports bitmask/bytes, releases, and resizes" {
    var hdb: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ComDBOpen(&hdb));
    try std.testing.expect(hdb != null);

    var p1: u32 = 0;
    var p2: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ComDBClaimNextFreePort(hdb, &p1));
    try std.testing.expectEqual(@as(i32, 0), ComDBClaimNextFreePort(hdb, &p2));
    try std.testing.expectEqual(@as(u32, 1), p1);
    try std.testing.expectEqual(@as(u32, 2), p2);

    var bits: [32]u8 = @splat(0);
    var max_reported: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ComDBGetCurrentPortUsage(hdb, &bits, 32, CDB_REPORT_BITS, &max_reported));
    try std.testing.expectEqual(@as(u32, 256), max_reported);
    try std.testing.expectEqual(@as(u8, 0x03), bits[0]);

    try std.testing.expectEqual(@as(i32, 0), ComDBReleasePort(hdb, 1));
    var p3: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ComDBClaimNextFreePort(hdb, &p3));
    try std.testing.expectEqual(@as(u32, 1), p3);

    try std.testing.expectEqual(@as(i32, 0), ComDBResizeDatabase(hdb, 512));
    var queried_size: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ComDBGetCurrentPortUsage(hdb, null, 0, CDB_REPORT_BITS, &queried_size));
    try std.testing.expectEqual(@as(u32, 512), queried_size);

    _ = ComDBReleasePort(hdb, 1);
    _ = ComDBReleasePort(hdb, 2);
    try std.testing.expectEqual(@as(i32, 0), ComDBClose(hdb));
}
