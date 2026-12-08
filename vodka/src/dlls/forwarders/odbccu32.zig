// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE odbccu32.dll (ODBC Cursor Library).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const SQL_SUCCESS: i16 = 0;
pub const SQL_SUCCESS_WITH_INFO: i16 = 1;
pub const SQL_NO_DATA: i16 = 100;
pub const SQL_ERROR: i16 = -1;
pub const SQL_INVALID_HANDLE: i16 = -2;

pub const SQL_HANDLE_ENV: i16 = 1;
pub const SQL_HANDLE_DBC: i16 = 2;
pub const SQL_HANDLE_STMT: i16 = 3;
pub const SQL_HANDLE_DESC: i16 = 4;

pub const SQL_FETCH_NEXT: i16 = 1;
pub const SQL_FETCH_FIRST: i16 = 2;
pub const SQL_FETCH_LAST: i16 = 3;
pub const SQL_FETCH_PRIOR: i16 = 4;
pub const SQL_FETCH_ABSOLUTE: i16 = 5;
pub const SQL_FETCH_RELATIVE: i16 = 6;

pub const SQL_ATTR_CURSOR_TYPE: i32 = 6;
pub const SQL_ATTR_CONCURRENCY: i32 = 7;
pub const SQL_ATTR_ROW_NUMBER: i32 = 14;
pub const SQL_ATTR_MAX_ROWS: i32 = 1;

pub const SQL_C_CHAR: i16 = 1;
pub const SQL_C_SLONG: i16 = -16;
pub const SQL_C_LONG: i16 = 4;

const MAX_HANDLES = 32;

const OdbcHandle = struct {
    active: bool = false,
    kind: i16 = 0,
    cursor_open: bool = false,
    row_count: i32 = 0,
    row_pos: i32 = 0, // 0 = before first, 1..row_count = valid row, row_count+1 = after last
    cursor_type: usize = 3, // SQL_CURSOR_STATIC
    concurrency: usize = 1, // SQL_CONCUR_READ_ONLY
    max_rows: usize = 0,
    row_values: [4]i32 = .{ 1, 2, 3, 4 },
};

var g_handles: [MAX_HANDLES]OdbcHandle = @splat(.{});

fn getHandle(handle: ?*anyopaque, expected_kind: ?i16) ?*OdbcHandle {
    const ptr = handle orelse return null;
    const addr = @intFromPtr(ptr);
    const base = @intFromPtr(&g_handles[0]);
    const end = base + @sizeOf(@TypeOf(g_handles));
    if (addr < base or addr >= end) return null;
    if ((addr - base) % @sizeOf(OdbcHandle) != 0) return null;
    const h: *OdbcHandle = @ptrCast(@alignCast(ptr));
    if (!h.active) return null;
    if (expected_kind) |k| {
        if (h.kind != k) return null;
    }
    return h;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn SQLAllocHandle(
    HandleType: i16,
    InputHandle: ?*anyopaque,
    OutputHandlePtr: ?*?*anyopaque,
) callconv(abi.win_cc) i16 {
    const out = OutputHandlePtr orelse return SQL_ERROR;
    out.* = null;
    switch (HandleType) {
        SQL_HANDLE_ENV => {},
        SQL_HANDLE_DBC => {
            if (getHandle(InputHandle, SQL_HANDLE_ENV) == null) return SQL_INVALID_HANDLE;
        },
        SQL_HANDLE_STMT, SQL_HANDLE_DESC => {
            if (getHandle(InputHandle, SQL_HANDLE_DBC) == null) return SQL_INVALID_HANDLE;
        },
        else => return SQL_ERROR,
    }
    for (&g_handles) |*h| {
        if (!h.active) {
            h.* = .{ .active = true, .kind = HandleType };
            out.* = h;
            return SQL_SUCCESS;
        }
    }
    return SQL_ERROR;
}

pub export fn SQLFreeHandle(HandleType: i16, Handle: ?*anyopaque) callconv(abi.win_cc) i16 {
    const h = getHandle(Handle, HandleType) orelse return SQL_INVALID_HANDLE;
    h.active = false;
    return SQL_SUCCESS;
}

pub export fn SQLExecDirect(
    StatementHandle: ?*anyopaque,
    StatementText: ?[*]const u8,
    TextLength: i32,
) callconv(abi.win_cc) i16 {
    const h = getHandle(StatementHandle, SQL_HANDLE_STMT) orelse return SQL_INVALID_HANDLE;
    const text_ptr = StatementText orelse return SQL_ERROR;
    var len: usize = 0;
    if (TextLength < 0) {
        while (text_ptr[len] != 0 and len < 1024) : (len += 1) {}
    } else {
        len = @intCast(TextLength);
    }
    if (len == 0) return SQL_ERROR;

    const sql = text_ptr[0..len];
    var is_select = false;
    if (len >= 6) {
        var prefix: [6]u8 = undefined;
        for (0..6) |i| prefix[i] = std.ascii.toUpper(sql[i]);
        if (std.mem.eql(u8, &prefix, "SELECT")) is_select = true;
    }

    h.cursor_open = true;
    h.row_pos = 0;
    h.row_count = if (is_select) 2 else 0;
    h.row_values = .{ 100, 200, 300, 400 };
    return SQL_SUCCESS;
}

pub export fn SQLFetchScroll(
    StatementHandle: ?*anyopaque,
    FetchOrientation: i16,
    FetchOffset: isize,
) callconv(abi.win_cc) i16 {
    const h = getHandle(StatementHandle, SQL_HANDLE_STMT) orelse return SQL_INVALID_HANDLE;
    if (!h.cursor_open or h.row_count == 0) return SQL_NO_DATA;

    const next_pos: isize = switch (FetchOrientation) {
        SQL_FETCH_NEXT => @as(isize, h.row_pos) + 1,
        SQL_FETCH_PRIOR => @as(isize, h.row_pos) - 1,
        SQL_FETCH_FIRST => 1,
        SQL_FETCH_LAST => @as(isize, h.row_count),
        SQL_FETCH_ABSOLUTE => if (FetchOffset >= 0) FetchOffset else @as(isize, h.row_count) + FetchOffset + 1,
        SQL_FETCH_RELATIVE => @as(isize, h.row_pos) + FetchOffset,
        else => return SQL_ERROR,
    };

    if (next_pos < 1) {
        h.row_pos = 0;
        return SQL_NO_DATA;
    }
    if (next_pos > h.row_count) {
        h.row_pos = h.row_count + 1;
        return SQL_NO_DATA;
    }
    h.row_pos = @intCast(next_pos);
    return SQL_SUCCESS;
}

pub export fn SQLFetch(StatementHandle: ?*anyopaque) callconv(abi.win_cc) i16 {
    return SQLFetchScroll(StatementHandle, SQL_FETCH_NEXT, 0);
}

pub export fn SQLSetStmtAttr(
    StatementHandle: ?*anyopaque,
    Attribute: i32,
    ValuePtr: ?*anyopaque,
    _: i32,
) callconv(abi.win_cc) i16 {
    const h = getHandle(StatementHandle, SQL_HANDLE_STMT) orelse return SQL_INVALID_HANDLE;
    const val = @intFromPtr(ValuePtr);
    switch (Attribute) {
        SQL_ATTR_CURSOR_TYPE => h.cursor_type = val,
        SQL_ATTR_CONCURRENCY => h.concurrency = val,
        SQL_ATTR_MAX_ROWS => h.max_rows = val,
        else => {},
    }
    return SQL_SUCCESS;
}

pub export fn SQLGetStmtAttr(
    StatementHandle: ?*anyopaque,
    Attribute: i32,
    ValuePtr: ?*anyopaque,
    _: i32,
    StringLengthPtr: ?*i32,
) callconv(abi.win_cc) i16 {
    const h = getHandle(StatementHandle, SQL_HANDLE_STMT) orelse return SQL_INVALID_HANDLE;
    const out = ValuePtr orelse return SQL_ERROR;
    const dst: *usize = @ptrCast(@alignCast(out));
    dst.* = switch (Attribute) {
        SQL_ATTR_CURSOR_TYPE => h.cursor_type,
        SQL_ATTR_CONCURRENCY => h.concurrency,
        SQL_ATTR_MAX_ROWS => h.max_rows,
        SQL_ATTR_ROW_NUMBER => if (h.row_pos > 0 and h.row_pos <= h.row_count) @intCast(h.row_pos) else 0,
        else => 0,
    };
    if (StringLengthPtr) |lp| lp.* = @sizeOf(usize);
    return SQL_SUCCESS;
}

pub export fn SQLGetData(
    StatementHandle: ?*anyopaque,
    Col_or_Param_Num: u16,
    TargetType: i16,
    TargetValuePtr: ?*anyopaque,
    BufferLength: isize,
    StrLen_or_IndPtr: ?*isize,
) callconv(abi.win_cc) i16 {
    const h = getHandle(StatementHandle, SQL_HANDLE_STMT) orelse return SQL_INVALID_HANDLE;
    if (!h.cursor_open or h.row_pos < 1 or h.row_pos > h.row_count) return SQL_NO_DATA;
    if (Col_or_Param_Num == 0) return SQL_ERROR;
    const dst = TargetValuePtr orelse return SQL_ERROR;
    const row_idx: usize = @intCast(h.row_pos - 1);
    const val = h.row_values[row_idx];

    if (TargetType == SQL_C_SLONG or TargetType == SQL_C_LONG) {
        const out_i32: *i32 = @ptrCast(@alignCast(dst));
        out_i32.* = val;
        if (StrLen_or_IndPtr) |ind| ind.* = @sizeOf(i32);
        return SQL_SUCCESS;
    }
    if (TargetType == SQL_C_CHAR and BufferLength > 0) {
        const buf: [*]u8 = @ptrCast(dst);
        var tmp: [32]u8 = undefined;
        const formatted = std.fmt.bufPrint(&tmp, "{d}", .{val}) catch return SQL_ERROR;
        const cap: usize = @intCast(BufferLength);
        const copy_len = @min(formatted.len, cap - 1);
        @memcpy(buf[0..copy_len], formatted[0..copy_len]);
        buf[copy_len] = 0;
        if (StrLen_or_IndPtr) |ind| ind.* = @intCast(formatted.len);
        return if (copy_len < formatted.len) SQL_SUCCESS_WITH_INFO else SQL_SUCCESS;
    }
    return SQL_ERROR;
}

pub export fn SQLCloseCursor(StatementHandle: ?*anyopaque) callconv(abi.win_cc) i16 {
    const h = getHandle(StatementHandle, SQL_HANDLE_STMT) orelse return SQL_INVALID_HANDLE;
    h.cursor_open = false;
    h.row_pos = 0;
    h.row_count = 0;
    return SQL_SUCCESS;
}

test "odbccu32 alloc, exec, scrollable fetch, getdata, and close cursor" {
    var env: ?*anyopaque = null;
    var dbc: ?*anyopaque = null;
    var stmt: ?*anyopaque = null;
    try std.testing.expectEqual(SQL_SUCCESS, SQLAllocHandle(SQL_HANDLE_ENV, null, &env));
    try std.testing.expectEqual(SQL_SUCCESS, SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc));
    try std.testing.expectEqual(SQL_SUCCESS, SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt));

    try std.testing.expectEqual(SQL_SUCCESS, SQLSetStmtAttr(stmt, SQL_ATTR_MAX_ROWS, @ptrFromInt(50), 0));
    var max_rows: usize = 0;
    try std.testing.expectEqual(SQL_SUCCESS, SQLGetStmtAttr(stmt, SQL_ATTR_MAX_ROWS, &max_rows, 0, null));
    try std.testing.expectEqual(@as(usize, 50), max_rows);

    const query = "SELECT id FROM items";
    try std.testing.expectEqual(SQL_SUCCESS, SQLExecDirect(stmt, query.ptr, @intCast(query.len)));
    try std.testing.expectEqual(SQL_SUCCESS, SQLFetch(stmt));

    var val: i32 = 0;
    var ind: isize = 0;
    try std.testing.expectEqual(SQL_SUCCESS, SQLGetData(stmt, 1, SQL_C_SLONG, &val, 4, &ind));
    try std.testing.expectEqual(@as(i32, 100), val);

    try std.testing.expectEqual(SQL_SUCCESS, SQLFetchScroll(stmt, SQL_FETCH_LAST, 0));
    try std.testing.expectEqual(SQL_SUCCESS, SQLGetData(stmt, 1, SQL_C_SLONG, &val, 4, &ind));
    try std.testing.expectEqual(@as(i32, 200), val);

    try std.testing.expectEqual(SQL_SUCCESS, SQLFetchScroll(stmt, SQL_FETCH_PRIOR, 0));
    try std.testing.expectEqual(SQL_SUCCESS, SQLGetData(stmt, 1, SQL_C_SLONG, &val, 4, &ind));
    try std.testing.expectEqual(@as(i32, 100), val);

    try std.testing.expectEqual(SQL_SUCCESS, SQLCloseCursor(stmt));
    try std.testing.expectEqual(SQL_SUCCESS, SQLFreeHandle(SQL_HANDLE_STMT, stmt));
    try std.testing.expectEqual(SQL_SUCCESS, SQLFreeHandle(SQL_HANDLE_DBC, dbc));
    try std.testing.expectEqual(SQL_SUCCESS, SQLFreeHandle(SQL_HANDLE_ENV, env));
}
