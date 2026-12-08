// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE pdh.dll (x86_64, i386, aarch64).
// From-scratch Performance Data Helper (PDH) query & counter pool engine.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn PdhOpenQueryA(_: ?[*:0]const u8, user_data: usize, out_query: ?*?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhOpenQuery(user_data, out_query);
}

pub export fn PdhOpenQueryW(_: ?[*:0]const u16, user_data: usize, out_query: ?*?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhOpenQuery(user_data, out_query);
}

pub export fn PdhOpenQuery(src: ?[*:0]const u16, user_data: usize, out_query: ?*?*anyopaque) callconv(win_cc) u32 {
    return PdhOpenQueryW(src, user_data, out_query);
}

pub export fn PdhCloseQuery(query_h: ?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhCloseQuery(query_h);
}

pub export fn PdhAddCounterA(query_h: ?*anyopaque, path: ?[*:0]const u8, user_data: usize, out_counter: ?*?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhAddCounterA(query_h, path, user_data, out_counter);
}

pub export fn PdhAddCounterW(query_h: ?*anyopaque, path: ?[*:0]const u16, user_data: usize, out_counter: ?*?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhAddCounterW(query_h, path, user_data, out_counter);
}

pub export fn PdhAddEnglishCounterA(query_h: ?*anyopaque, path: ?[*:0]const u8, user_data: usize, out_counter: ?*?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhAddCounterA(query_h, path, user_data, out_counter);
}

pub export fn PdhAddEnglishCounterW(query_h: ?*anyopaque, path: ?[*:0]const u16, user_data: usize, out_counter: ?*?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhAddCounterW(query_h, path, user_data, out_counter);
}

pub export fn PdhRemoveCounter(counter_h: ?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhRemoveCounter(counter_h);
}

pub export fn PdhCollectQueryData(query_h: ?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhCollectQueryData(query_h);
}

pub export fn PdhCollectQueryDataWithTime(query_h: ?*anyopaque, out_ts: ?*i64) callconv(win_cc) u32 {
    const rc = sc.pdhCollectQueryData(query_h);
    if (rc == sc.ERROR_SUCCESS) {
        if (out_ts) |ts| ts.* = 133500000000000000;
    }
    return rc;
}

pub export fn PdhCollectQueryDataEx(query_h: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.pdhCollectQueryData(query_h);
}

pub export fn PdhGetFormattedCounterValue(
    counter_h: ?*anyopaque,
    fmt: u32,
    out_type: ?*u32,
    out_val: ?*sc.PDH_FMT_COUNTERVALUE,
) callconv(win_cc) u32 {
    return sc.pdhGetFormattedCounterValue(counter_h, fmt, out_type, out_val);
}

pub export fn PdhGetRawCounterValue(
    counter_h: ?*anyopaque,
    out_type: ?*u32,
    out_raw: ?*sc.PDH_RAW_COUNTER,
) callconv(win_cc) u32 {
    return sc.pdhGetRawCounterValue(counter_h, out_type, out_raw);
}

pub export fn PdhCalculateCounterFromRawValue(
    counter_h: ?*anyopaque,
    fmt: u32,
    _: ?*const sc.PDH_RAW_COUNTER,
    _: ?*const sc.PDH_RAW_COUNTER,
    out_val: ?*sc.PDH_FMT_COUNTERVALUE,
) callconv(win_cc) u32 {
    return sc.pdhGetFormattedCounterValue(counter_h, fmt, null, out_val);
}

pub export fn PdhGetFormattedCounterArrayA(_: ?*anyopaque, _: u32, buf_sz: ?*u32, item_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (buf_sz) |s| s.* = 0;
    if (item_cnt) |c| c.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhGetFormattedCounterArrayW(_: ?*anyopaque, _: u32, buf_sz: ?*u32, item_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (buf_sz) |s| s.* = 0;
    if (item_cnt) |c| c.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhGetRawCounterArrayA(_: ?*anyopaque, buf_sz: ?*u32, item_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (buf_sz) |s| s.* = 0;
    if (item_cnt) |c| c.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhGetRawCounterArrayW(_: ?*anyopaque, buf_sz: ?*u32, item_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (buf_sz) |s| s.* = 0;
    if (item_cnt) |c| c.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhValidatePathA(path: ?[*:0]const u8) callconv(win_cc) u32 {
    const p = path orelse return sc.PDH_INVALID_ARGUMENT;
    return sc.pdhValidatePathStr(p[0..utf16.lenA(p)]);
}

pub export fn PdhValidatePathW(path: ?[*:0]const u16) callconv(win_cc) u32 {
    const pw = path orelse return sc.PDH_INVALID_ARGUMENT;
    var abuf: [192]u8 = undefined;
    const n = utf16.utf16ToAsciiBuf(pw[0..utf16.lenW(pw)], &abuf);
    return sc.pdhValidatePathStr(abuf[0..n]);
}

pub export fn PdhValidatePathExA(_: ?*anyopaque, path: ?[*:0]const u8) callconv(win_cc) u32 {
    return PdhValidatePathA(path);
}

pub export fn PdhValidatePathExW(_: ?*anyopaque, path: ?[*:0]const u16) callconv(win_cc) u32 {
    return PdhValidatePathW(path);
}

pub export fn PdhMakeCounterPathA(elems: ?*const sc.PDH_COUNTER_PATH_ELEMENTS_A, out_buf: ?[*]u8, size_inout: ?*u32, _: u32) callconv(win_cc) u32 {
    return sc.pdhMakeCounterPathA(elems, out_buf, size_inout);
}

pub export fn PdhMakeCounterPathW(elems: ?*const sc.PDH_COUNTER_PATH_ELEMENTS_W, out_buf: ?[*]u16, size_inout: ?*u32, _: u32) callconv(win_cc) u32 {
    return sc.pdhMakeCounterPathW(elems, out_buf, size_inout);
}

pub export fn PdhLookupPerfIndexByNameA(_: ?[*:0]const u8, name: ?[*:0]const u8, out_idx: ?*u32) callconv(win_cc) u32 {
    return sc.pdhLookupPerfIndexByNameA(name, out_idx);
}

pub export fn PdhLookupPerfIndexByNameW(_: ?[*:0]const u16, name: ?[*:0]const u16, out_idx: ?*u32) callconv(win_cc) u32 {
    const nw = name orelse return sc.PDH_INVALID_ARGUMENT;
    var abuf: [128]u8 = undefined;
    const n = utf16.utf16ToAsciiBuf(nw[0..utf16.lenW(nw)], &abuf);
    abuf[n] = 0;
    return sc.pdhLookupPerfIndexByNameA(@ptrCast(&abuf[0]), out_idx);
}

pub export fn PdhLookupPerfNameByIndexA(_: ?[*:0]const u8, index: u32, buf: ?[*]u8, size_inout: ?*u32) callconv(win_cc) u32 {
    return sc.pdhLookupPerfNameByIndexA(index, buf, size_inout);
}

pub export fn PdhLookupPerfNameByIndexW(_: ?[*:0]const u16, index: u32, buf: ?[*]u16, size_inout: ?*u32) callconv(win_cc) u32 {
    return sc.pdhLookupPerfNameByIndexW(index, buf, size_inout);
}

pub export fn PdhGetDllVersion(out_ver: ?*u32) callconv(win_cc) u32 {
    const out = out_ver orelse return sc.PDH_INVALID_ARGUMENT;
    out.* = sc.PDH_CVERSION_WIN50;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhGetCounterTimeBase(_: ?*anyopaque, out_base: ?*i64) callconv(win_cc) u32 {
    const out = out_base orelse return sc.PDH_INVALID_ARGUMENT;
    out.* = 10_000_000;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhSetCounterScaleFactor(counter_h: ?*anyopaque, factor: i32) callconv(win_cc) u32 {
    return sc.pdhSetCounterScaleFactor(counter_h, factor);
}

pub export fn PdhSetDefaultRealTimeDataSource(_: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn PdhBindInputDataSourceA(out_ds: ?*?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) u32 {
    if (out_ds) |p| p.* = @ptrFromInt(0x50445301);
    return sc.ERROR_SUCCESS;
}

pub export fn PdhBindInputDataSourceW(out_ds: ?*?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) u32 {
    if (out_ds) |p| p.* = @ptrFromInt(0x50445301);
    return sc.ERROR_SUCCESS;
}

pub export fn PdhConnectMachineA(_: ?[*:0]const u8) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn PdhConnectMachineW(_: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn PdhEnumObjectsA(_: ?[*:0]const u8, _: ?[*:0]const u8, buf: ?[*]u8, size_inout: ?*u32, _: u32, _: i32) callconv(win_cc) u32 {
    const sz = size_inout orelse return sc.PDH_INVALID_ARGUMENT;
    const list = "Processor\x00Memory\x00System\x00\x00";
    if (buf == null or sz.* < list.len) {
        sz.* = list.len;
        return sc.PDH_MORE_DATA;
    }
    @memcpy(buf.?[0..list.len], list);
    sz.* = list.len;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhEnumObjectsW(_: ?[*:0]const u16, _: ?[*:0]const u16, buf: ?[*]u16, size_inout: ?*u32, _: u32, _: i32) callconv(win_cc) u32 {
    const sz = size_inout orelse return sc.PDH_INVALID_ARGUMENT;
    const list = "Processor\x00Memory\x00System\x00\x00";
    if (buf == null or sz.* < list.len) {
        sz.* = list.len;
        return sc.PDH_MORE_DATA;
    }
    for (list, 0..) |c, i| buf.?[i] = c;
    sz.* = list.len;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhEnumObjectItemsA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*]u8, c_sz: ?*u32, _: ?[*]u8, i_sz: ?*u32, _: u32, _: u32) callconv(win_cc) u32 {
    if (c_sz) |s| s.* = 0;
    if (i_sz) |s| s.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhEnumObjectItemsW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*]u16, c_sz: ?*u32, _: ?[*]u16, i_sz: ?*u32, _: u32, _: u32) callconv(win_cc) u32 {
    if (c_sz) |s| s.* = 0;
    if (i_sz) |s| s.* = 0;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhExpandCounterPathA(wild: ?[*:0]const u8, out_buf: ?[*]u8, size_inout: ?*u32) callconv(win_cc) u32 {
    const w = wild orelse return sc.PDH_INVALID_ARGUMENT;
    const sz = size_inout orelse return sc.PDH_INVALID_ARGUMENT;
    const s = w[0..utf16.lenA(w)];
    const req: u32 = @intCast(s.len + 2);
    if (out_buf == null or sz.* < req) {
        sz.* = req;
        return sc.PDH_MORE_DATA;
    }
    @memcpy(out_buf.?[0..s.len], s);
    out_buf.?[s.len] = 0;
    out_buf.?[s.len + 1] = 0;
    sz.* = req;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhExpandCounterPathW(wild: ?[*:0]const u16, out_buf: ?[*]u16, size_inout: ?*u32) callconv(win_cc) u32 {
    const w = wild orelse return sc.PDH_INVALID_ARGUMENT;
    const sz = size_inout orelse return sc.PDH_INVALID_ARGUMENT;
    const s = w[0..utf16.lenW(w)];
    const req: u32 = @intCast(s.len + 2);
    if (out_buf == null or sz.* < req) {
        sz.* = req;
        return sc.PDH_MORE_DATA;
    }
    @memcpy(out_buf.?[0..s.len], s);
    out_buf.?[s.len] = 0;
    out_buf.?[s.len + 1] = 0;
    sz.* = req;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhExpandWildCardPathA(_: ?[*:0]const u8, wild: ?[*:0]const u8, out_buf: ?[*]u8, size_inout: ?*u32, _: u32) callconv(win_cc) u32 {
    return PdhExpandCounterPathA(wild, out_buf, size_inout);
}

pub export fn PdhExpandWildCardPathW(_: ?[*:0]const u16, wild: ?[*:0]const u16, out_buf: ?[*]u16, size_inout: ?*u32, _: u32) callconv(win_cc) u32 {
    return PdhExpandCounterPathW(wild, out_buf, size_inout);
}

pub export fn PdhGetCounterInfoA(_: ?*anyopaque, _: u8, size_inout: ?*u32, buf: ?*anyopaque) callconv(win_cc) u32 {
    const sz = size_inout orelse return sc.PDH_INVALID_ARGUMENT;
    if (buf == null or sz.* < 64) {
        sz.* = 64;
        return sc.PDH_MORE_DATA;
    }
    const bytes: [*]u8 = @ptrCast(buf.?);
    @memset(bytes[0..64], 0);
    return sc.ERROR_SUCCESS;
}

pub export fn PdhGetCounterInfoW(_: ?*anyopaque, _: u8, size_inout: ?*u32, buf: ?*anyopaque) callconv(win_cc) u32 {
    const sz = size_inout orelse return sc.PDH_INVALID_ARGUMENT;
    if (buf == null or sz.* < 64) {
        sz.* = 64;
        return sc.PDH_MORE_DATA;
    }
    const bytes: [*]u8 = @ptrCast(buf.?);
    @memset(bytes[0..64], 0);
    return sc.ERROR_SUCCESS;
}

pub export fn PdhGetLogFileTypeA(_: ?[*:0]const u8, out_type: ?*u32) callconv(win_cc) u32 {
    if (out_type) |t| t.* = 1;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhGetLogFileTypeW(_: ?[*:0]const u16, out_type: ?*u32) callconv(win_cc) u32 {
    if (out_type) |t| t.* = 1;
    return sc.ERROR_SUCCESS;
}

pub export fn PdhVbAddCounter(query_h: ?*anyopaque, path: ?[*:0]const u8, out_counter: ?*?*anyopaque) callconv(win_cc) u32 {
    return PdhAddCounterA(query_h, path, 0, out_counter);
}

pub export fn PdhVbGetDoubleCounterValue(counter_h: ?*anyopaque, out_status: ?*u32) callconv(win_cc) f64 {
    var val: sc.PDH_FMT_COUNTERVALUE = undefined;
    const rc = PdhGetFormattedCounterValue(counter_h, sc.PDH_FMT_DOUBLE, null, &val);
    if (out_status) |s| s.* = rc;
    return if (rc == sc.ERROR_SUCCESS) val.u.doubleValue else 0.0;
}

test "pdh query, counter, path builder, lookup & formatted value" {
    var obj_buf = "Processor".*;
    var inst_buf = "_Total".*;
    var cnt_buf = "% Processor Time".*;
    const elems = sc.PDH_COUNTER_PATH_ELEMENTS_A{
        .szObjectName = @ptrCast(&obj_buf),
        .szInstanceName = @ptrCast(&inst_buf),
        .szCounterName = @ptrCast(&cnt_buf),
    };
    var path_buf: [128]u8 = undefined;
    var path_sz: u32 = path_buf.len;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhMakeCounterPathA(&elems, &path_buf, &path_sz, 0));
    try std.testing.expectEqualStrings("\\Processor(_Total)\\% Processor Time", path_buf[0 .. path_sz - 1]);
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhValidatePathA(@ptrCast(&path_buf)));

    var q: ?*anyopaque = null;
    var c: ?*anyopaque = null;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhOpenQueryA(null, 0, &q));
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhAddEnglishCounterA(q, @ptrCast(&path_buf), 0, &c));
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhCollectQueryData(q));

    var fval: sc.PDH_FMT_COUNTERVALUE = undefined;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhGetFormattedCounterValue(c, sc.PDH_FMT_DOUBLE, null, &fval));
    try std.testing.expect(fval.u.doubleValue >= 12.5);

    var idx: u32 = 0;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhLookupPerfIndexByNameA(null, "Processor", &idx));
    try std.testing.expectEqual(@as(u32, 238), idx);

    try std.testing.expectEqual(sc.ERROR_SUCCESS, PdhCloseQuery(q));
}
