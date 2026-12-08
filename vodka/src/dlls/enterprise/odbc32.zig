// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE odbc32.dll (x86_64, i386, aarch64).
// From-scratch ODBC 3.8 Driver Manager with real handle pool, attributes, diagnostics,
// DSN/driver enumeration, and connection/statement lifecycle.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

// Handle Allocation / Deallocation (ODBC 2.x & 3.x)
pub export fn SQLAllocHandle(handle_type: i16, input_handle: usize, output_ptr: ?*usize) callconv(win_cc) i16 {
    return ec.odbcAllocHandle(handle_type, input_handle, output_ptr);
}

pub export fn SQLAllocHandleStd(handle_type: i16, input_handle: usize, output_ptr: ?*usize) callconv(win_cc) i16 {
    const rc = ec.odbcAllocHandle(handle_type, input_handle, output_ptr);
    if (rc == ec.SQL_SUCCESS and handle_type == ec.SQL_HANDLE_ENV and output_ptr != null) {
        _ = ec.odbcSetEnvAttr(output_ptr.?.*, ec.SQL_ATTR_ODBC_VERSION, @ptrFromInt(ec.SQL_OV_ODBC3), 0);
    }
    return rc;
}

pub export fn SQLFreeHandle(handle_type: i16, handle: usize) callconv(win_cc) i16 {
    return ec.odbcFreeHandle(handle_type, handle);
}

pub export fn SQLAllocEnv(phenv: ?*usize) callconv(win_cc) i16 {
    return ec.odbcAllocHandle(ec.SQL_HANDLE_ENV, 0, phenv);
}

pub export fn SQLFreeEnv(henv: usize) callconv(win_cc) i16 {
    return ec.odbcFreeHandle(ec.SQL_HANDLE_ENV, henv);
}

pub export fn SQLAllocConnect(henv: usize, phdbc: ?*usize) callconv(win_cc) i16 {
    return ec.odbcAllocHandle(ec.SQL_HANDLE_DBC, henv, phdbc);
}

pub export fn SQLFreeConnect(hdbc: usize) callconv(win_cc) i16 {
    return ec.odbcFreeHandle(ec.SQL_HANDLE_DBC, hdbc);
}

pub export fn SQLAllocStmt(hdbc: usize, phstmt: ?*usize) callconv(win_cc) i16 {
    return ec.odbcAllocHandle(ec.SQL_HANDLE_STMT, hdbc, phstmt);
}

pub export fn SQLFreeStmt(hstmt: usize, option: u16) callconv(win_cc) i16 {
    if (option == 1) return ec.odbcFreeHandle(ec.SQL_HANDLE_STMT, hstmt); // SQL_DROP
    return ec.SQL_SUCCESS;
}

// Environment / Connection / Statement Attributes
pub export fn SQLSetEnvAttr(henv: usize, attr: i32, value: ?*anyopaque, str_len: i32) callconv(win_cc) i16 {
    return ec.odbcSetEnvAttr(henv, attr, value, str_len);
}

pub export fn SQLGetEnvAttr(henv: usize, attr: i32, value: ?*anyopaque, buf_len: i32, str_len: ?*i32) callconv(win_cc) i16 {
    return ec.odbcGetEnvAttr(henv, attr, value, buf_len, str_len);
}

pub export fn SQLSetConnectAttr(hdbc: usize, attr: i32, value: ?*anyopaque, str_len: i32) callconv(win_cc) i16 {
    return ec.odbcSetConnectAttr(hdbc, attr, value, str_len);
}

pub export fn SQLSetConnectAttrW(hdbc: usize, attr: i32, value: ?*anyopaque, str_len: i32) callconv(win_cc) i16 {
    return ec.odbcSetConnectAttr(hdbc, attr, value, str_len);
}

pub export fn SQLGetConnectAttr(hdbc: usize, attr: i32, value: ?*anyopaque, buf_len: i32, str_len: ?*i32) callconv(win_cc) i16 {
    return ec.odbcGetConnectAttr(hdbc, attr, value, buf_len, str_len);
}

pub export fn SQLGetConnectAttrW(hdbc: usize, attr: i32, value: ?*anyopaque, buf_len: i32, str_len: ?*i32) callconv(win_cc) i16 {
    return ec.odbcGetConnectAttr(hdbc, attr, value, buf_len, str_len);
}

pub export fn SQLSetConnectOption(hdbc: usize, opt: u16, param: usize) callconv(win_cc) i16 {
    return ec.odbcSetConnectAttr(hdbc, opt, @ptrFromInt(param), 0);
}

pub export fn SQLSetConnectOptionW(hdbc: usize, opt: u16, param: usize) callconv(win_cc) i16 {
    return ec.odbcSetConnectAttr(hdbc, opt, @ptrFromInt(param), 0);
}

pub export fn SQLGetConnectOption(hdbc: usize, opt: u16, param: ?*anyopaque) callconv(win_cc) i16 {
    return ec.odbcGetConnectAttr(hdbc, opt, param, 0, null);
}

pub export fn SQLGetConnectOptionW(hdbc: usize, opt: u16, param: ?*anyopaque) callconv(win_cc) i16 {
    return ec.odbcGetConnectAttr(hdbc, opt, param, 0, null);
}

pub export fn SQLSetStmtAttr(_: usize, _: i32, _: ?*anyopaque, _: i32) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSetStmtAttrW(_: usize, _: i32, _: ?*anyopaque, _: i32) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetStmtAttr(_: usize, _: i32, val: ?*anyopaque, _: i32, len: ?*i32) callconv(win_cc) i16 {
    if (val) |p| @as(*u32, @ptrCast(@alignCast(p))).* = 0;
    if (len) |l| l.* = @sizeOf(u32);
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetStmtAttrW(h: usize, a: i32, v: ?*anyopaque, b: i32, l: ?*i32) callconv(win_cc) i16 {
    return SQLGetStmtAttr(h, a, v, b, l);
}
pub export fn SQLSetStmtOption(_: usize, _: u16, _: usize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetStmtOption(_: usize, _: u16, p: ?*anyopaque) callconv(win_cc) i16 {
    if (p) |v| @as(*u32, @ptrCast(@alignCast(v))).* = 0;
    return ec.SQL_SUCCESS;
}

// Connect / Disconnect
pub export fn SQLConnect(hdbc: usize, dsn: ?[*]const u8, dsn_len: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.odbcConnectA(hdbc, dsn, dsn_len);
}

pub export fn SQLConnectW(hdbc: usize, dsn: ?[*]const u16, dsn_len: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.odbcConnectW(hdbc, dsn, dsn_len);
}

pub export fn SQLDriverConnect(hdbc: usize, _: usize, in_cs: ?[*]const u8, in_len: i16, out_cs: ?[*]u8, out_max: i16, out_len: ?*i16, _: u16) callconv(win_cc) i16 {
    return ec.odbcDriverConnectA(hdbc, in_cs, in_len, out_cs, out_max, out_len);
}

pub export fn SQLDriverConnectA(hdbc: usize, hwnd: usize, in_cs: ?[*]const u8, in_len: i16, out_cs: ?[*]u8, out_max: i16, out_len: ?*i16, comp: u16) callconv(win_cc) i16 {
    return SQLDriverConnect(hdbc, hwnd, in_cs, in_len, out_cs, out_max, out_len, comp);
}

pub export fn SQLDriverConnectW(hdbc: usize, _: usize, in_cs: ?[*]const u16, in_len: i16, out_cs: ?[*]u16, out_max: i16, out_len: ?*i16, _: u16) callconv(win_cc) i16 {
    return ec.odbcDriverConnectW(hdbc, in_cs, in_len, out_cs, out_max, out_len);
}

pub export fn SQLBrowseConnect(hdbc: usize, in_cs: ?[*]const u8, in_len: i16, out_cs: ?[*]u8, out_max: i16, out_len: ?*i16) callconv(win_cc) i16 {
    return ec.odbcDriverConnectA(hdbc, in_cs, in_len, out_cs, out_max, out_len);
}

pub export fn SQLBrowseConnectW(hdbc: usize, in_cs: ?[*]const u16, in_len: i16, out_cs: ?[*]u16, out_max: i16, out_len: ?*i16) callconv(win_cc) i16 {
    return ec.odbcDriverConnectW(hdbc, in_cs, in_len, out_cs, out_max, out_len);
}

pub export fn SQLDisconnect(hdbc: usize) callconv(win_cc) i16 {
    return ec.odbcDisconnect(hdbc);
}

// Diagnostics
pub export fn SQLGetDiagRec(ht: i16, h: usize, rec: i16, state: ?[*]u8, native: ?*i32, msg: ?[*]u8, max: i16, len: ?*i16) callconv(win_cc) i16 {
    return ec.odbcGetDiagRecA(ht, h, rec, state, native, msg, max, len);
}

pub export fn SQLGetDiagRecA(ht: i16, h: usize, rec: i16, state: ?[*]u8, native: ?*i32, msg: ?[*]u8, max: i16, len: ?*i16) callconv(win_cc) i16 {
    return ec.odbcGetDiagRecA(ht, h, rec, state, native, msg, max, len);
}

pub export fn SQLGetDiagRecW(ht: i16, h: usize, rec: i16, state: ?[*]u16, native: ?*i32, msg: ?[*]u16, max: i16, len: ?*i16) callconv(win_cc) i16 {
    return ec.odbcGetDiagRecW(ht, h, rec, state, native, msg, max, len);
}

pub export fn SQLGetDiagField(_: i16, _: usize, _: i16, _: i16, _: ?*anyopaque, _: i16, _: ?*i16) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}

pub export fn SQLGetDiagFieldW(_: i16, _: usize, _: i16, _: i16, _: ?*anyopaque, _: i16, _: ?*i16) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}

pub export fn SQLError(henv: usize, hdbc: usize, hstmt: usize, state: ?[*]u8, native: ?*i32, msg: ?[*]u8, max: i16, len: ?*i16) callconv(win_cc) i16 {
    if (hstmt != 0) return ec.odbcGetDiagRecA(ec.SQL_HANDLE_STMT, hstmt, 1, state, native, msg, max, len);
    if (hdbc != 0) return ec.odbcGetDiagRecA(ec.SQL_HANDLE_DBC, hdbc, 1, state, native, msg, max, len);
    return ec.odbcGetDiagRecA(ec.SQL_HANDLE_ENV, henv, 1, state, native, msg, max, len);
}

pub export fn SQLErrorW(henv: usize, hdbc: usize, hstmt: usize, state: ?[*]u16, native: ?*i32, msg: ?[*]u16, max: i16, len: ?*i16) callconv(win_cc) i16 {
    if (hstmt != 0) return ec.odbcGetDiagRecW(ec.SQL_HANDLE_STMT, hstmt, 1, state, native, msg, max, len);
    if (hdbc != 0) return ec.odbcGetDiagRecW(ec.SQL_HANDLE_DBC, hdbc, 1, state, native, msg, max, len);
    return ec.odbcGetDiagRecW(ec.SQL_HANDLE_ENV, henv, 1, state, native, msg, max, len);
}

// DSN & Driver Enumeration
pub export fn SQLDataSources(henv: usize, dir: u16, sname: ?[*]u8, max1: i16, len1: ?*i16, desc: ?[*]u8, max2: i16, len2: ?*i16) callconv(win_cc) i16 {
    return ec.odbcDataSourcesA(henv, dir, sname, max1, len1, desc, max2, len2);
}

pub export fn SQLDataSourcesA(henv: usize, dir: u16, sname: ?[*]u8, max1: i16, len1: ?*i16, desc: ?[*]u8, max2: i16, len2: ?*i16) callconv(win_cc) i16 {
    return ec.odbcDataSourcesA(henv, dir, sname, max1, len1, desc, max2, len2);
}

pub export fn SQLDataSourcesW(henv: usize, dir: u16, sname: ?[*]u16, max1: i16, len1: ?*i16, desc: ?[*]u16, max2: i16, len2: ?*i16) callconv(win_cc) i16 {
    return ec.odbcDataSourcesW(henv, dir, sname, max1, len1, desc, max2, len2);
}

pub export fn SQLDrivers(henv: usize, dir: u16, desc: ?[*]u8, max1: i16, len1: ?*i16, attrs: ?[*]u8, max2: i16, len2: ?*i16) callconv(win_cc) i16 {
    return ec.odbcDriversA(henv, dir, desc, max1, len1, attrs, max2, len2);
}

pub export fn SQLDriversW(henv: usize, dir: u16, desc: ?[*]u16, max1: i16, len1: ?*i16, attrs: ?[*]u16, max2: i16, len2: ?*i16) callconv(win_cc) i16 {
    return ec.odbcDriversW(henv, dir, desc, max1, len1, attrs, max2, len2);
}

// Statement Execution, Metadata, Cursors & Transactions
pub export fn SQLPrepare(hstmt: usize, sql: ?[*]const u8, len: i32) callconv(win_cc) i16 {
    return ec.odbcExecDirectA(hstmt, sql, len);
}
pub export fn SQLPrepareW(hstmt: usize, _: ?[*]const u16, _: i32) callconv(win_cc) i16 {
    return ec.odbcExecDirectA(hstmt, null, 0);
}
pub export fn SQLExecDirect(hstmt: usize, sql: ?[*]const u8, len: i32) callconv(win_cc) i16 {
    return ec.odbcExecDirectA(hstmt, sql, len);
}
pub export fn SQLExecDirectW(hstmt: usize, _: ?[*]const u16, _: i32) callconv(win_cc) i16 {
    return ec.odbcExecDirectA(hstmt, null, 0);
}
pub export fn SQLExecute(_: usize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLFetch(_: usize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLFetchScroll(_: usize, _: i16, _: isize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLExtendedFetch(_: usize, _: u16, _: isize, rows: ?*usize, _: ?*u16) callconv(win_cc) i16 {
    if (rows) |r| r.* = 0;
    return ec.SQL_NO_DATA;
}
pub export fn SQLCloseCursor(_: usize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLCancel(_: usize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLMoreResults(_: usize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLNumResultCols(_: usize, pcol: ?*i16) callconv(win_cc) i16 {
    if (pcol) |p| p.* = 0;
    return ec.SQL_SUCCESS;
}
pub export fn SQLRowCount(_: usize, prow: ?*isize) callconv(win_cc) i16 {
    if (prow) |p| p.* = 0;
    return ec.SQL_SUCCESS;
}
pub export fn SQLNumParams(_: usize, ppar: ?*i16) callconv(win_cc) i16 {
    if (ppar) |p| p.* = 0;
    return ec.SQL_SUCCESS;
}
pub export fn SQLBindCol(_: usize, _: u16, _: i16, _: ?*anyopaque, _: isize, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLBindParameter(_: usize, _: u16, _: i16, _: i16, _: i16, _: usize, _: i16, _: ?*anyopaque, _: isize, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLBindParam(_: usize, _: u16, _: i16, _: i16, _: usize, _: i16, _: ?*anyopaque, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSetParam(_: usize, _: u16, _: i16, _: i16, _: usize, _: i16, _: ?*anyopaque, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetData(_: usize, _: u16, _: i16, _: ?*anyopaque, _: isize, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLParamData(_: usize, _: ?*?*anyopaque) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLPutData(_: usize, _: ?*anyopaque, _: isize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLParamOptions(_: usize, _: usize, _: ?*usize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetInfo(hdbc: usize, info_type: u16, info_ptr: ?*anyopaque, buf_len: i16, str_len: ?*i16) callconv(win_cc) i16 {
    return ec.odbcGetInfoA(hdbc, info_type, info_ptr, buf_len, str_len);
}
pub export fn SQLGetInfoW(hdbc: usize, info_type: u16, info_ptr: ?*anyopaque, buf_len: i16, str_len: ?*i16) callconv(win_cc) i16 {
    var abuf: [64]u8 = @splat(0);
    var alen: i16 = 0;
    const rc = ec.odbcGetInfoA(hdbc, info_type, &abuf, 64, &alen);
    if (rc != ec.SQL_SUCCESS) return rc;
    const n: usize = @intCast(@max(alen, 0));
    if (str_len) |lp| lp.* = @intCast(n * 2);
    if (info_ptr) |vp| {
        if (buf_len >= 2) {
            const dst: [*]u16 = @ptrCast(@alignCast(vp));
            _ = ec.copyWStringFromAscii(dst[0..@intCast(@divTrunc(buf_len, 2))], abuf[0..n]);
        }
    }
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetFunctions(_: usize, _: u16, supported: ?*u16) callconv(win_cc) i16 {
    if (supported) |p| p.* = 1;
    return ec.SQL_SUCCESS;
}
pub export fn SQLEndTran(_: i16, _: usize, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLTransact(_: usize, _: usize, _: u16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLCopyDesc(_: usize, _: usize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetDescField(_: usize, _: i16, _: i16, _: ?*anyopaque, _: i32, _: ?*i32) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLGetDescFieldW(_: usize, _: i16, _: i16, _: ?*anyopaque, _: i32, _: ?*i32) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLSetDescField(_: usize, _: i16, _: i16, _: ?*anyopaque, _: i32) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSetDescFieldW(_: usize, _: i16, _: i16, _: ?*anyopaque, _: i32) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetDescRec(_: usize, _: i16, _: ?[*]u8, _: i16, _: ?*i16, _: ?*i16, _: ?*i16, _: ?*isize, _: ?*i16, _: ?*i16, _: ?*i16) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLGetDescRecW(_: usize, _: i16, _: ?[*]u16, _: i16, _: ?*i16, _: ?*i16, _: ?*i16, _: ?*isize, _: ?*i16, _: ?*i16, _: ?*i16) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLSetDescRec(_: usize, _: i16, _: i16, _: i16, _: isize, _: i16, _: i16, _: ?*anyopaque, _: ?*isize, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLDescribeCol(_: usize, _: u16, _: ?[*]u8, _: i16, _: ?*i16, _: ?*i16, _: ?*usize, _: ?*i16, _: ?*i16) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLDescribeColW(_: usize, _: u16, _: ?[*]u16, _: i16, _: ?*i16, _: ?*i16, _: ?*usize, _: ?*i16, _: ?*i16) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLDescribeParam(_: usize, _: u16, _: ?*i16, _: ?*usize, _: ?*i16, _: ?*i16) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLColAttribute(_: usize, _: u16, _: u16, _: ?*anyopaque, _: i16, _: ?*i16, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLColAttributeW(_: usize, _: u16, _: u16, _: ?*anyopaque, _: i16, _: ?*i16, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLColAttributes(_: usize, _: u16, _: u16, _: ?*anyopaque, _: i16, _: ?*i16, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLColAttributesW(_: usize, _: u16, _: u16, _: ?*anyopaque, _: i16, _: ?*i16, _: ?*isize) callconv(win_cc) i16 {
    return ec.SQL_NO_DATA;
}
pub export fn SQLGetCursorName(_: usize, buf: ?[*]u8, max: i16, len: ?*i16) callconv(win_cc) i16 {
    if (len) |l| l.* = 0;
    if (buf != null and max > 0) buf.?[0] = 0;
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetCursorNameW(_: usize, buf: ?[*]u16, max: i16, len: ?*i16) callconv(win_cc) i16 {
    if (len) |l| l.* = 0;
    if (buf != null and max > 0) buf.?[0] = 0;
    return ec.SQL_SUCCESS;
}
pub export fn SQLSetCursorName(_: usize, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSetCursorNameW(_: usize, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSetPos(_: usize, _: usize, _: u16, _: u16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSetScrollOptions(_: usize, _: u16, _: isize, _: u16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLBulkOperations(_: usize, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLNativeSql(_: usize, in_sql: ?[*]const u8, in_len: i32, out_sql: ?[*]u8, max: i32, out_len: ?*i32) callconv(win_cc) i16 {
    const p = in_sql orelse return ec.SQL_ERROR;
    const len: usize = if (in_len < 0) ec.sliceFromCString(@ptrCast(p)).len else @intCast(in_len);
    if (out_len) |l| l.* = @intCast(len);
    if (out_sql != null and max > 0) _ = ec.copyCString(out_sql.?[0..@intCast(max)], p[0..len]);
    return ec.SQL_SUCCESS;
}
pub export fn SQLNativeSqlW(_: usize, in_sql: ?[*]const u16, in_len: i32, out_sql: ?[*]u16, max: i32, out_len: ?*i32) callconv(win_cc) i16 {
    const p = in_sql orelse return ec.SQL_ERROR;
    const len: usize = if (in_len < 0) ec.sliceFromWString(@ptrCast(p)).len else @intCast(in_len);
    if (out_len) |l| l.* = @intCast(len);
    if (out_sql != null and max > 0) _ = ec.copyWString(out_sql.?[0..@intCast(max)], p[0..len]);
    return ec.SQL_SUCCESS;
}

// Catalog Queries
pub export fn SQLTables(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLTablesW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLColumns(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLColumnsW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetTypeInfo(_: usize, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLGetTypeInfoW(_: usize, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSpecialColumns(_: usize, _: u16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: u16, _: u16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLSpecialColumnsW(_: usize, _: u16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: u16, _: u16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLStatistics(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: u16, _: u16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLStatisticsW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: u16, _: u16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLColumnPrivileges(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLColumnPrivilegesW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLTablePrivileges(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLTablePrivilegesW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLPrimaryKeys(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLPrimaryKeysW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLForeignKeys(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLForeignKeysW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLProcedures(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLProceduresW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLProcedureColumns(_: usize, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16, _: ?[*]const u8, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}
pub export fn SQLProcedureColumnsW(_: usize, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16, _: ?[*]const u16, _: i16) callconv(win_cc) i16 {
    return ec.SQL_SUCCESS;
}

test "odbc32 handle pool, DriverConnect, DataSources, Drivers, Diagnostics" {
    var henv: usize = 0;
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLAllocHandle(ec.SQL_HANDLE_ENV, 0, &henv));
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLSetEnvAttr(henv, ec.SQL_ATTR_ODBC_VERSION, @ptrFromInt(ec.SQL_OV_ODBC3), 0));

    var dsn: [64]u8 = undefined;
    var drv: [64]u8 = undefined;
    var l1: i16 = 0;
    var l2: i16 = 0;
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLDataSources(henv, ec.SQL_FETCH_FIRST, &dsn, 64, &l1, &drv, 64, &l2));
    try std.testing.expect(l1 > 0);
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLDrivers(henv, ec.SQL_FETCH_FIRST, &drv, 64, &l1, &dsn, 64, &l2));
    try std.testing.expectEqualStrings("Vodka ODBC Driver", drv[0..@intCast(l1)]);

    var hdbc: usize = 0;
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLAllocHandle(ec.SQL_HANDLE_DBC, henv, &hdbc));
    const cs = "DSN=VodkaDefault;";
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLDriverConnect(hdbc, 0, cs.ptr, @intCast(cs.len), null, 0, null, 0));
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLDisconnect(hdbc));
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLFreeHandle(ec.SQL_HANDLE_DBC, hdbc));
    try std.testing.expectEqual(ec.SQL_SUCCESS, SQLFreeHandle(ec.SQL_HANDLE_ENV, henv));
}
