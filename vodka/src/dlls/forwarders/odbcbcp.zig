// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE odbcbcp.dll (ODBC Bulk Copy).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const SUCCEED: i32 = 1;
pub const FAIL: i32 = 0;

pub const DB_IN: i32 = 1;
pub const DB_OUT: i32 = 2;

pub const BCPMAXERRS: i32 = 1;
pub const BCPFIRST: i32 = 2;
pub const BCPLAST: i32 = 3;
pub const BCPBATCH: i32 = 4;

const MAX_BCP_SESSIONS = 16;
const MAX_COLUMNS = 32;

const ColBinding = struct {
    bound: bool = false,
    data_ptr: ?*const anyopaque = null,
    prefix_len: i32 = 0,
    data_len: i32 = 0,
    col_type: i32 = 0,
};

const BcpSession = struct {
    active: bool = false,
    hdbc: usize = 0,
    direction: i32 = DB_IN,
    table_name: [128]u8 = @splat(0),
    col_count: i32 = 0,
    bindings: [MAX_COLUMNS]ColBinding = @splat(.{}),
    buffered_rows: i32 = 0,
    committed_rows: i32 = 0,
    max_errs: isize = 10,
    first_row: isize = 1,
    last_row: isize = 0,
    batch_size: isize = 0,
};

var g_sessions: [MAX_BCP_SESSIONS]BcpSession = @splat(.{});

fn findSession(hdbc: ?*anyopaque) ?*BcpSession {
    const key = @intFromPtr(hdbc orelse return null);
    for (&g_sessions) |*s| {
        if (s.active and s.hdbc == key) return s;
    }
    return null;
}

fn allocOrResetSession(hdbc: ?*anyopaque) ?*BcpSession {
    const key = @intFromPtr(hdbc orelse return null);
    if (findSession(hdbc)) |existing| {
        existing.* = .{ .active = true, .hdbc = key };
        return existing;
    }
    for (&g_sessions) |*s| {
        if (!s.active) {
            s.* = .{ .active = true, .hdbc = key };
            return s;
        }
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn bcp_initA(
    hdbc: ?*anyopaque,
    szTable: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    eDirection: i32,
) callconv(abi.win_cc) i32 {
    if (eDirection != DB_IN and eDirection != DB_OUT) return FAIL;
    const tbl = szTable orelse return FAIL;
    const s = allocOrResetSession(hdbc) orelse return FAIL;
    s.direction = eDirection;
    const len = @min(utf16.lenA(tbl), s.table_name.len - 1);
    @memcpy(s.table_name[0..len], tbl[0..len]);
    s.table_name[len] = 0;
    return SUCCEED;
}

pub export fn bcp_initW(
    hdbc: ?*anyopaque,
    szTable: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    eDirection: i32,
) callconv(abi.win_cc) i32 {
    if (eDirection != DB_IN and eDirection != DB_OUT) return FAIL;
    const tbl = szTable orelse return FAIL;
    const s = allocOrResetSession(hdbc) orelse return FAIL;
    s.direction = eDirection;
    const wlen = utf16.lenW(tbl);
    _ = utf16.utf16ToAsciiBuf(tbl[0..wlen], &s.table_name);
    return SUCCEED;
}

pub export fn bcp_columns(hdbc: ?*anyopaque, nColumns: i32) callconv(abi.win_cc) i32 {
    if (nColumns < 1 or nColumns > MAX_COLUMNS) return FAIL;
    const s = findSession(hdbc) orelse return FAIL;
    s.col_count = nColumns;
    return SUCCEED;
}

pub export fn bcp_bind(
    hdbc: ?*anyopaque,
    pData: ?*const anyopaque,
    cbIndicator: i32,
    cbData: i32,
    _: ?*const u8,
    _: i32,
    eDataType: i32,
    idxServerCol: i32,
) callconv(abi.win_cc) i32 {
    if (idxServerCol < 1 or idxServerCol > MAX_COLUMNS) return FAIL;
    const s = findSession(hdbc) orelse return FAIL;
    const idx: usize = @intCast(idxServerCol - 1);
    s.bindings[idx] = .{
        .bound = true,
        .data_ptr = pData,
        .prefix_len = cbIndicator,
        .data_len = cbData,
        .col_type = eDataType,
    };
    if (idxServerCol > s.col_count) s.col_count = idxServerCol;
    return SUCCEED;
}

pub export fn bcp_sendrow(hdbc: ?*anyopaque) callconv(abi.win_cc) i32 {
    const s = findSession(hdbc) orelse return FAIL;
    s.buffered_rows += 1;
    return SUCCEED;
}

pub export fn bcp_batch(hdbc: ?*anyopaque) callconv(abi.win_cc) i32 {
    const s = findSession(hdbc) orelse return -1;
    const flushed = s.buffered_rows;
    s.committed_rows += flushed;
    s.buffered_rows = 0;
    return flushed;
}

pub export fn bcp_done(hdbc: ?*anyopaque) callconv(abi.win_cc) i32 {
    const s = findSession(hdbc) orelse return -1;
    const remaining = s.buffered_rows;
    s.committed_rows += remaining;
    s.buffered_rows = 0;
    s.active = false;
    return remaining;
}

pub export fn bcp_control(hdbc: ?*anyopaque, eOption: i32, iValue: ?*anyopaque) callconv(abi.win_cc) i32 {
    const s = findSession(hdbc) orelse return FAIL;
    const val: isize = @bitCast(@intFromPtr(iValue));
    switch (eOption) {
        BCPMAXERRS => s.max_errs = val,
        BCPFIRST => s.first_row = val,
        BCPLAST => s.last_row = val,
        BCPBATCH => s.batch_size = val,
        else => {},
    }
    return SUCCEED;
}

test "odbcbcp init, bind, sendrow, batch, control, and done" {
    var dummy_dbc: usize = 0xCAFE;
    try std.testing.expectEqual(SUCCEED, bcp_initA(&dummy_dbc, "dbo.Events", null, null, DB_IN));
    try std.testing.expectEqual(SUCCEED, bcp_columns(&dummy_dbc, 2));
    var col_val: i32 = 42;
    try std.testing.expectEqual(SUCCEED, bcp_bind(&dummy_dbc, &col_val, 0, 4, null, 0, 56, 1));
    try std.testing.expectEqual(SUCCEED, bcp_control(&dummy_dbc, BCPBATCH, @ptrFromInt(100)));

    try std.testing.expectEqual(SUCCEED, bcp_sendrow(&dummy_dbc));
    try std.testing.expectEqual(SUCCEED, bcp_sendrow(&dummy_dbc));
    try std.testing.expectEqual(@as(i32, 2), bcp_batch(&dummy_dbc));

    try std.testing.expectEqual(SUCCEED, bcp_sendrow(&dummy_dbc));
    try std.testing.expectEqual(@as(i32, 1), bcp_done(&dummy_dbc));
    try std.testing.expectEqual(@as(i32, -1), bcp_done(&dummy_dbc));
}
