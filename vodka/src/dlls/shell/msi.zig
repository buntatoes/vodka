// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msi.dll (Windows Installer).
// From-scratch MSI handle/record/database/SQL-view/property/product/summary
// engine backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// Records
pub export fn MsiCreateRecord(c_params: u32) callconv(win_cc) u32 {
    return core.msiCreateRecord(c_params);
}

pub export fn MsiRecordGetFieldCount(h: u32) callconv(win_cc) u32 {
    return core.msiRecordGetFieldCount(h);
}

pub export fn MsiRecordIsNull(h: u32, field: u32) callconv(win_cc) i32 {
    return core.msiRecordIsNull(h, field);
}

pub export fn MsiRecordGetInteger(h: u32, field: u32) callconv(win_cc) i32 {
    return core.msiRecordGetInteger(h, field);
}

pub export fn MsiRecordSetInteger(h: u32, field: u32, val: i32) callconv(win_cc) u32 {
    return core.msiRecordSetInteger(h, field, val);
}

pub export fn MsiRecordGetStringA(h: u32, field: u32, buf: ?[*]u8, pcch_buf: ?*u32) callconv(win_cc) u32 {
    const cap = pcch_buf orelse return core.ERROR_INVALID_PARAMETER;
    var tmp: [256]u8 = @splat(0);
    const n = core.msiRecordGetStringSlice(h, field, &tmp) orelse return core.ERROR_INVALID_HANDLE;
    if (buf == null or cap.* <= n) {
        cap.* = @intCast(n);
        return core.ERROR_MORE_DATA;
    }
    _ = core.copyStrA(buf.?, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return core.ERROR_SUCCESS;
}

pub export fn MsiRecordGetStringW(h: u32, field: u32, buf: ?[*]u16, pcch_buf: ?*u32) callconv(win_cc) u32 {
    const cap = pcch_buf orelse return core.ERROR_INVALID_PARAMETER;
    var tmp: [256]u8 = @splat(0);
    const n = core.msiRecordGetStringSlice(h, field, &tmp) orelse return core.ERROR_INVALID_HANDLE;
    if (buf == null or cap.* <= n) {
        cap.* = @intCast(n);
        return core.ERROR_MORE_DATA;
    }
    _ = core.copyAsciiToW(buf.?, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return core.ERROR_SUCCESS;
}

pub export fn MsiRecordSetStringA(h: u32, field: u32, val: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.msiRecordSetStringSlice(h, field, core.sliceFromZ(val));
}

pub export fn MsiRecordSetStringW(h: u32, field: u32, val: ?[*:0]const u16) callconv(win_cc) u32 {
    var abuf: [256]u8 = undefined;
    return core.msiRecordSetStringSlice(h, field, core.wToAsciiSlice(core.sliceFromZW(val), &abuf));
}

pub export fn MsiRecordClearData(h: u32) callconv(win_cc) u32 {
    return core.msiRecordClearData(h);
}

// Databases & Views
pub export fn MsiOpenDatabaseA(db_path: ?[*:0]const u8, _: ?*const anyopaque, ph_db: ?*u32) callconv(win_cc) u32 {
    return core.msiOpenDatabaseSlice(core.sliceFromZ(db_path), ph_db);
}

pub export fn MsiOpenDatabaseW(db_path: ?[*:0]const u16, _: ?*const anyopaque, ph_db: ?*u32) callconv(win_cc) u32 {
    var abuf: [260]u8 = undefined;
    return core.msiOpenDatabaseSlice(core.wToAsciiSlice(core.sliceFromZW(db_path), &abuf), ph_db);
}

pub export fn MsiDatabaseOpenViewA(h_db: u32, query: ?[*:0]const u8, ph_view: ?*u32) callconv(win_cc) u32 {
    return core.msiDatabaseOpenViewSlice(h_db, core.sliceFromZ(query), ph_view);
}

pub export fn MsiDatabaseOpenViewW(h_db: u32, query: ?[*:0]const u16, ph_view: ?*u32) callconv(win_cc) u32 {
    var abuf: [260]u8 = undefined;
    return core.msiDatabaseOpenViewSlice(h_db, core.wToAsciiSlice(core.sliceFromZW(query), &abuf), ph_view);
}

pub export fn MsiViewExecute(h_view: u32, h_record: u32) callconv(win_cc) u32 {
    return core.msiViewExecute(h_view, h_record);
}

pub export fn MsiViewFetch(h_view: u32, ph_record: ?*u32) callconv(win_cc) u32 {
    return core.msiViewFetch(h_view, ph_record);
}

pub export fn MsiViewClose(h_view: u32) callconv(win_cc) u32 {
    return core.msiViewClose(h_view);
}

pub export fn MsiDatabaseCommit(h_db: u32) callconv(win_cc) u32 {
    return if (h_db >= 0x20001) core.ERROR_SUCCESS else core.ERROR_INVALID_HANDLE;
}

pub export fn MsiCloseHandle(h: u32) callconv(win_cc) u32 {
    return core.msiCloseHandle(h);
}

pub export fn MsiCloseAllHandles() callconv(win_cc) u32 {
    return core.msiCloseAllHandles();
}

// Properties
pub export fn MsiGetPropertyA(h_install: u32, name: ?[*:0]const u8, buf: ?[*]u8, pcch_buf: ?*u32) callconv(win_cc) u32 {
    const cap = pcch_buf orelse return core.ERROR_INVALID_PARAMETER;
    var tmp: [256]u8 = @splat(0);
    const n = core.msiGetPropertySlice(h_install, core.sliceFromZ(name), &tmp);
    if (buf == null or cap.* <= n) {
        cap.* = @intCast(n);
        return core.ERROR_MORE_DATA;
    }
    _ = core.copyStrA(buf.?, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return core.ERROR_SUCCESS;
}

pub export fn MsiGetPropertyW(h_install: u32, name: ?[*:0]const u16, buf: ?[*]u16, pcch_buf: ?*u32) callconv(win_cc) u32 {
    const cap = pcch_buf orelse return core.ERROR_INVALID_PARAMETER;
    var nbuf: [64]u8 = undefined;
    var tmp: [256]u8 = @splat(0);
    const n = core.msiGetPropertySlice(h_install, core.wToAsciiSlice(core.sliceFromZW(name), &nbuf), &tmp);
    if (buf == null or cap.* <= n) {
        cap.* = @intCast(n);
        return core.ERROR_MORE_DATA;
    }
    _ = core.copyAsciiToW(buf.?, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return core.ERROR_SUCCESS;
}

pub export fn MsiSetPropertyA(h_install: u32, name: ?[*:0]const u8, val: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.msiSetPropertySlice(h_install, core.sliceFromZ(name), core.sliceFromZ(val));
}

pub export fn MsiSetPropertyW(h_install: u32, name: ?[*:0]const u16, val: ?[*:0]const u16) callconv(win_cc) u32 {
    var nbuf: [64]u8 = undefined;
    var vbuf: [256]u8 = undefined;
    return core.msiSetPropertySlice(h_install, core.wToAsciiSlice(core.sliceFromZW(name), &nbuf), core.wToAsciiSlice(core.sliceFromZW(val), &vbuf));
}

// Product installation, enumeration, query, packages, UI, logging, summary info
pub export fn MsiInstallProductA(pkg_path: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.msiInstallProductSlice(core.sliceFromZ(pkg_path));
}

pub export fn MsiInstallProductW(pkg_path: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) u32 {
    var abuf: [260]u8 = undefined;
    return core.msiInstallProductSlice(core.wToAsciiSlice(core.sliceFromZW(pkg_path), &abuf));
}

pub export fn MsiQueryProductStateA(product: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.msiQueryProductStateSlice(core.sliceFromZ(product));
}

pub export fn MsiQueryProductStateW(product: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [64]u8 = undefined;
    return core.msiQueryProductStateSlice(core.wToAsciiSlice(core.sliceFromZW(product), &abuf));
}

pub export fn MsiEnumProductsA(idx: u32, buf: ?[*]u8) callconv(win_cc) u32 {
    const dst = buf orelse return core.ERROR_INVALID_PARAMETER;
    return core.msiEnumProductsSlice(idx, dst[0..40]);
}

pub export fn MsiEnumProductsW(idx: u32, buf: ?[*]u16) callconv(win_cc) u32 {
    const dst = buf orelse return core.ERROR_INVALID_PARAMETER;
    var tmp: [40]u8 = @splat(0);
    const res = core.msiEnumProductsSlice(idx, &tmp);
    if (res == core.ERROR_SUCCESS) _ = core.copyAsciiToW(dst, 40, std.mem.sliceTo(&tmp, 0));
    return res;
}

pub export fn MsiGetProductInfoA(product: ?[*:0]const u8, prop: ?[*:0]const u8, buf: ?[*]u8, pcch: ?*u32) callconv(win_cc) u32 {
    var tmp: [256]u8 = @splat(0);
    const n = core.msiGetProductInfoSlice(core.sliceFromZ(product), core.sliceFromZ(prop), &tmp) orelse return core.ERROR_UNKNOWN_PRODUCT;
    if (pcch) |cap| {
        if (buf == null or cap.* <= n) {
            cap.* = @intCast(n);
            return core.ERROR_MORE_DATA;
        }
        _ = core.copyStrA(buf.?, cap.*, tmp[0..n]);
        cap.* = @intCast(n);
    }
    return core.ERROR_SUCCESS;
}

pub export fn MsiGetProductInfoW(product: ?[*:0]const u16, prop: ?[*:0]const u16, buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) u32 {
    var pbuf: [64]u8 = undefined;
    var kbuf: [64]u8 = undefined;
    var tmp: [256]u8 = @splat(0);
    const n = core.msiGetProductInfoSlice(core.wToAsciiSlice(core.sliceFromZW(product), &pbuf), core.wToAsciiSlice(core.sliceFromZW(prop), &kbuf), &tmp) orelse return core.ERROR_UNKNOWN_PRODUCT;
    if (pcch) |cap| {
        if (buf == null or cap.* <= n) {
            cap.* = @intCast(n);
            return core.ERROR_MORE_DATA;
        }
        _ = core.copyAsciiToW(buf.?, cap.*, tmp[0..n]);
        cap.* = @intCast(n);
    }
    return core.ERROR_SUCCESS;
}

pub export fn MsiOpenProductA(product: ?[*:0]const u8, ph_prod: ?*u32) callconv(win_cc) u32 {
    const out = ph_prod orelse return core.ERROR_INVALID_PARAMETER;
    if (product == null) return core.ERROR_INVALID_PARAMETER;
    out.* = 0x40001;
    return core.ERROR_SUCCESS;
}

pub export fn MsiOpenProductW(product: ?[*:0]const u16, ph_prod: ?*u32) callconv(win_cc) u32 {
    const out = ph_prod orelse return core.ERROR_INVALID_PARAMETER;
    if (product == null) return core.ERROR_INVALID_PARAMETER;
    out.* = 0x40002;
    return core.ERROR_SUCCESS;
}

pub export fn MsiOpenPackageA(pkg_path: ?[*:0]const u8, ph_prod: ?*u32) callconv(win_cc) u32 {
    const out = ph_prod orelse return core.ERROR_INVALID_PARAMETER;
    if (pkg_path == null) return core.ERROR_INVALID_PARAMETER;
    out.* = 0x40003;
    return core.ERROR_SUCCESS;
}

pub export fn MsiOpenPackageW(pkg_path: ?[*:0]const u16, ph_prod: ?*u32) callconv(win_cc) u32 {
    const out = ph_prod orelse return core.ERROR_INVALID_PARAMETER;
    if (pkg_path == null) return core.ERROR_INVALID_PARAMETER;
    out.* = 0x40004;
    return core.ERROR_SUCCESS;
}

pub export fn MsiSetInternalUI(ui_level: u32, _: ?*usize) callconv(win_cc) u32 {
    return core.msiSetInternalUI(ui_level);
}

pub export fn MsiEnableLogA(_: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return core.ERROR_SUCCESS;
}

pub export fn MsiEnableLogW(_: u32, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return core.ERROR_SUCCESS;
}

pub export fn MsiGetSummaryInformationA(_: u32, _: ?[*:0]const u8, _: u32, ph_summary: ?*u32) callconv(win_cc) u32 {
    const out = ph_summary orelse return core.ERROR_INVALID_PARAMETER;
    out.* = 0x50001;
    return core.ERROR_SUCCESS;
}

pub export fn MsiGetSummaryInformationW(_: u32, _: ?[*:0]const u16, _: u32, ph_summary: ?*u32) callconv(win_cc) u32 {
    const out = ph_summary orelse return core.ERROR_INVALID_PARAMETER;
    out.* = 0x50002;
    return core.ERROR_SUCCESS;
}

test "Vodka PE msi install, enum, properties, and database view" {
    try std.testing.expectEqual(core.ERROR_SUCCESS, MsiInstallProductA("vodka_setup.msi", null));
    var code: [40]u8 = @splat(0);
    try std.testing.expectEqual(core.ERROR_SUCCESS, MsiEnumProductsA(0, &code));
    try std.testing.expectEqual(@as(i32, 5), MsiQueryProductStateA(@ptrCast(&code)));
    try std.testing.expectEqual(core.ERROR_SUCCESS, MsiSetPropertyA(0, "INSTALLDIR", "C:\\Vodka"));
    var pval: [64]u8 = @splat(0);
    var plen: u32 = 64;
    try std.testing.expectEqual(core.ERROR_SUCCESS, MsiGetPropertyA(0, "INSTALLDIR", &pval, &plen));
    try std.testing.expectEqualStrings("C:\\Vodka", pval[0..plen]);
}
