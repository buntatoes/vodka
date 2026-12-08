// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win16 Remote Access Service (rasapi16.dll16) for Vodka.
// Implements RasDial16, RasHangUp16, RasEnumConnections16, RasGetConnectStatus16,
// and RasEnumEntries16 with standard RAS error codes.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const ERROR_SUCCESS: u32 = abi.ERROR_SUCCESS;
pub const ERROR_INVALID_HANDLE: u32 = abi.ERROR_INVALID_HANDLE;
pub const ERROR_INVALID_PARAMETER: u32 = abi.ERROR_INVALID_PARAMETER;
pub const ERROR_BUFFER_TOO_SMALL: u32 = 603;
pub const ERROR_CANNOT_OPEN_PHONEBOOK: u32 = 621;
pub const ERROR_PORT_DISCONNECTED: u32 = 631;
pub const ERROR_NO_CONNECTION: u32 = 668;

pub const RASCONNSTATUS16 = extern struct {
    dwSize: u32,
    rasconnstate: u32,
    dwError: u32,
    szDeviceType: [17]u8,
    szDeviceName: [33]u8,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn RasDial16(
    _: ?*anyopaque,
    _: ?[*:0]const u8,
    lpDialParams: ?*const anyopaque,
    _: u32,
    _: ?*anyopaque,
    lphRasConn: ?*u32,
) callconv(abi.win_cc) u32 {
    if (lphRasConn) |h| h.* = 0;
    if (lpDialParams == null or lphRasConn == null) return ERROR_INVALID_PARAMETER;
    return ERROR_NO_CONNECTION;
}

pub export fn RasHangUp16(hrasconn: u32) callconv(abi.win_cc) u32 {
    if (hrasconn == 0) return ERROR_INVALID_HANDLE;
    return ERROR_INVALID_HANDLE;
}

pub export fn RasEnumConnections16(
    _: ?*anyopaque,
    lpcb: ?*u32,
    lpcConnections: ?*u32,
) callconv(abi.win_cc) u32 {
    const cb = lpcb orelse return ERROR_INVALID_PARAMETER;
    const count = lpcConnections orelse return ERROR_INVALID_PARAMETER;
    cb.* = 0;
    count.* = 0;
    return ERROR_SUCCESS;
}

pub export fn RasGetConnectStatus16(
    hrasconn: u32,
    lprasconnstatus: ?*RASCONNSTATUS16,
) callconv(abi.win_cc) u32 {
    const st = lprasconnstatus orelse return ERROR_INVALID_PARAMETER;
    if (st.dwSize < @sizeOf(RASCONNSTATUS16)) return ERROR_BUFFER_TOO_SMALL;
    if (hrasconn == 0) return ERROR_INVALID_HANDLE;
    return ERROR_INVALID_HANDLE;
}

pub export fn RasEnumEntries16(
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*anyopaque,
    lpcb: ?*u32,
    lpcEntries: ?*u32,
) callconv(abi.win_cc) u32 {
    const cb = lpcb orelse return ERROR_INVALID_PARAMETER;
    const count = lpcEntries orelse return ERROR_INVALID_PARAMETER;
    cb.* = 0;
    count.* = 0;
    return ERROR_SUCCESS;
}

test "rasapi16_dll16 connection enumeration, dial, status, and hangup" {
    var cb: u32 = 256;
    var count: u32 = 7;
    try std.testing.expectEqual(ERROR_SUCCESS, RasEnumConnections16(null, &cb, &count));
    try std.testing.expectEqual(@as(u32, 0), count);

    cb = 256;
    count = 3;
    try std.testing.expectEqual(ERROR_SUCCESS, RasEnumEntries16(null, null, null, &cb, &count));
    try std.testing.expectEqual(@as(u32, 0), count);

    var hconn: u32 = 123;
    var params: u32 = 0;
    try std.testing.expectEqual(ERROR_NO_CONNECTION, RasDial16(null, null, &params, 0, null, &hconn));
    try std.testing.expectEqual(@as(u32, 0), hconn);
    try std.testing.expectEqual(ERROR_INVALID_HANDLE, RasHangUp16(1));

    var status = std.mem.zeroes(RASCONNSTATUS16);
    status.dwSize = @sizeOf(RASCONNSTATUS16);
    try std.testing.expectEqual(ERROR_INVALID_HANDLE, RasGetConnectStatus16(1, &status));
}
