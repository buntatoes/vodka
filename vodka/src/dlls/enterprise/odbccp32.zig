// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE odbccp32.dll (x86_64, i386, aarch64).
// From-scratch ODBC Installer & DSN Configuration library.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn SQLGetInstalledDrivers(buf: ?[*]u8, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    return ec.odbcGetInstalledDriversA(buf, max, out);
}

pub export fn SQLGetInstalledDriversW(buf: ?[*]u16, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    return ec.odbcGetInstalledDriversW(buf, max, out);
}

pub export fn SQLGetAvailableDrivers(_: ?[*:0]const u8, buf: ?[*]u8, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    return ec.odbcGetInstalledDriversA(buf, max, out);
}

pub export fn SQLGetAvailableDriversW(_: ?[*:0]const u16, buf: ?[*]u16, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    return ec.odbcGetInstalledDriversW(buf, max, out);
}

pub export fn SQLConfigDataSource(_: ?*anyopaque, req: u16, driver: ?[*:0]const u8, attrs: ?[*:0]const u8) callconv(win_cc) DllBool {
    return ec.odbcConfigDataSourceA(req, driver, attrs);
}

pub export fn SQLConfigDataSourceW(_: ?*anyopaque, req: u16, driver: ?[*:0]const u16, attrs: ?[*:0]const u16) callconv(win_cc) DllBool {
    var d_a: [64]u8 = @splat(0);
    var a_a: [128]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(ec.sliceFromWString(driver), &d_a);
    _ = utf16.utf16ToAsciiBuf(ec.sliceFromWString(attrs), &a_a);
    return ec.odbcConfigDataSourceA(req, @ptrCast(&d_a[0]), @ptrCast(&a_a[0]));
}

pub export fn SQLValidDSN(dsn: ?[*:0]const u8) callconv(win_cc) DllBool {
    return ec.odbcValidDsnA(dsn);
}

pub export fn SQLValidDSNW(dsn: ?[*:0]const u16) callconv(win_cc) DllBool {
    var a: [64]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(ec.sliceFromWString(dsn), &a);
    return ec.odbcValidDsnA(@ptrCast(&a[0]));
}

pub export fn SQLWriteDSNToIni(dsn: ?[*:0]const u8, driver: ?[*:0]const u8) callconv(win_cc) DllBool {
    var attr: [96]u8 = @splat(0);
    const s = std.fmt.bufPrint(&attr, "DSN={s}", .{ec.sliceFromCString(dsn)}) catch return ec.dllFalse();
    if (s.len < attr.len) attr[s.len] = 0;
    return ec.odbcConfigDataSourceA(ec.ODBC_ADD_DSN, driver, @ptrCast(&attr[0]));
}

pub export fn SQLWriteDSNToIniW(dsn: ?[*:0]const u16, driver: ?[*:0]const u16) callconv(win_cc) DllBool {
    var n_a: [64]u8 = @splat(0);
    var d_a: [64]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(ec.sliceFromWString(dsn), &n_a);
    _ = utf16.utf16ToAsciiBuf(ec.sliceFromWString(driver), &d_a);
    return SQLWriteDSNToIni(@ptrCast(&n_a[0]), @ptrCast(&d_a[0]));
}

pub export fn SQLRemoveDSNFromIni(dsn: ?[*:0]const u8) callconv(win_cc) DllBool {
    var attr: [96]u8 = @splat(0);
    const s = std.fmt.bufPrint(&attr, "DSN={s}", .{ec.sliceFromCString(dsn)}) catch return ec.dllFalse();
    if (s.len < attr.len) attr[s.len] = 0;
    return ec.odbcConfigDataSourceA(ec.ODBC_REMOVE_DSN, null, @ptrCast(&attr[0]));
}

pub export fn SQLRemoveDSNFromIniW(dsn: ?[*:0]const u16) callconv(win_cc) DllBool {
    var n_a: [64]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(ec.sliceFromWString(dsn), &n_a);
    return SQLRemoveDSNFromIni(@ptrCast(&n_a[0]));
}

pub export fn SQLGetConfigMode(mode: ?*u16) callconv(win_cc) DllBool {
    return ec.odbcGetConfigMode(mode);
}

pub export fn SQLSetConfigMode(mode: u16) callconv(win_cc) DllBool {
    return ec.odbcSetConfigMode(mode);
}

pub export fn SQLInstallerError(i_err: u16, err_code: ?*u32, msg: ?[*]u8, max: u16, out: ?*u16) callconv(win_cc) i16 {
    return ec.odbcInstallerErrorA(i_err, err_code, msg, max, out);
}

pub export fn SQLInstallerErrorW(i_err: u16, err_code: ?*u32, msg: ?[*]u16, max: u16, out: ?*u16) callconv(win_cc) i16 {
    var abuf: [128]u8 = @splat(0);
    var alen: u16 = 0;
    const rc = ec.odbcInstallerErrorA(i_err, err_code, &abuf, 128, &alen);
    if (rc != ec.SQL_SUCCESS) return rc;
    if (out) |o| o.* = alen;
    if (msg != null and max > 0) _ = ec.copyWStringFromAscii(msg.?[0..max], abuf[0..alen]);
    return ec.SQL_SUCCESS;
}

pub export fn SQLPostInstallerError(err_code: u32, msg: ?[*:0]const u8) callconv(win_cc) i16 {
    return ec.odbcPostInstallerErrorA(err_code, msg);
}

pub export fn SQLPostInstallerErrorW(err_code: u32, msg: ?[*:0]const u16) callconv(win_cc) i16 {
    var abuf: [128]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(ec.sliceFromWString(msg), &abuf);
    return ec.odbcPostInstallerErrorA(err_code, @ptrCast(&abuf[0]));
}

pub export fn SQLInstallDriver(_: ?[*:0]const u8, _: ?[*:0]const u8, path_out: ?[*]u8, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    const dir = "C:\\Windows\\System32";
    if (out) |o| o.* = @intCast(dir.len);
    if (path_out != null and max > 0) _ = ec.copyCString(path_out.?[0..max], dir);
    return ec.dllTrue();
}
pub export fn SQLInstallDriverW(_: ?[*:0]const u16, _: ?[*:0]const u16, path_out: ?[*]u16, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    const dir = "C:\\Windows\\System32";
    if (out) |o| o.* = @intCast(dir.len);
    if (path_out != null and max > 0) _ = ec.copyWStringFromAscii(path_out.?[0..max], dir);
    return ec.dllTrue();
}
pub export fn SQLInstallDriverEx(a: ?[*:0]const u8, b: ?[*:0]const u8, c: ?[*]u8, d: u16, e: ?*u16, _: u16, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 1;
    return SQLInstallDriver(a, b, c, d, e);
}
pub export fn SQLInstallDriverExW(a: ?[*:0]const u16, b: ?[*:0]const u16, c: ?[*]u16, d: u16, e: ?*u16, _: u16, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 1;
    return SQLInstallDriverW(a, b, c, d, e);
}
pub export fn SQLInstallDriverManager(path_out: ?[*]u8, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    return SQLInstallDriver(null, null, path_out, max, out);
}
pub export fn SQLInstallDriverManagerW(path_out: ?[*]u16, max: u16, out: ?*u16) callconv(win_cc) DllBool {
    return SQLInstallDriverW(null, null, path_out, max, out);
}
pub export fn SQLRemoveDriverManager(usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 0;
    return ec.dllTrue();
}
pub export fn SQLRemoveDriver(_: ?[*:0]const u8, _: DllBool, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 0;
    return ec.dllTrue();
}
pub export fn SQLRemoveDriverW(_: ?[*:0]const u16, _: DllBool, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 0;
    return ec.dllTrue();
}
pub export fn SQLConfigDriver(_: ?*anyopaque, _: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*]u8, _: u16, out: ?*u16) callconv(win_cc) DllBool {
    if (out) |o| o.* = 0;
    return ec.dllTrue();
}
pub export fn SQLConfigDriverW(_: ?*anyopaque, _: u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*]u16, _: u16, out: ?*u16) callconv(win_cc) DllBool {
    if (out) |o| o.* = 0;
    return ec.dllTrue();
}
pub export fn SQLRemoveDefaultDataSource() callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLInstallODBC(_: ?*anyopaque, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLInstallODBCW(_: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLManageDataSources(_: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLCreateDataSource(_: ?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLCreateDataSourceW(_: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLGetTranslator(_: ?*anyopaque, _: ?[*]u8, _: u16, _: ?*u16, _: ?[*]u8, _: u16, _: ?*u16, _: ?*u32) callconv(win_cc) DllBool {
    return ec.dllFalse();
}
pub export fn SQLGetTranslatorW(_: ?*anyopaque, _: ?[*]u16, _: u16, _: ?*u16, _: ?[*]u16, _: u16, _: ?*u16, _: ?*u32) callconv(win_cc) DllBool {
    return ec.dllFalse();
}
pub export fn SQLInstallTranslator(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*]u8, _: u16, _: ?*u16, _: u16, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 1;
    return ec.dllTrue();
}
pub export fn SQLInstallTranslatorW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*]u16, _: u16, _: ?*u16, _: u16, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 1;
    return ec.dllTrue();
}
pub export fn SQLInstallTranslatorEx(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*]u8, _: u16, _: ?*u16, _: u16, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 1;
    return ec.dllTrue();
}
pub export fn SQLInstallTranslatorExW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*]u16, _: u16, _: ?*u16, _: u16, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 1;
    return ec.dllTrue();
}
pub export fn SQLRemoveTranslator(_: ?[*:0]const u8, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 0;
    return ec.dllTrue();
}
pub export fn SQLRemoveTranslatorW(_: ?[*:0]const u16, usage: ?*u32) callconv(win_cc) DllBool {
    if (usage) |u| u.* = 0;
    return ec.dllTrue();
}
pub export fn SQLWritePrivateProfileString(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLWritePrivateProfileStringW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLGetPrivateProfileString(_: ?[*:0]const u8, _: ?[*:0]const u8, def: ?[*:0]const u8, ret: ?[*]u8, size: i32, _: ?[*:0]const u8) callconv(win_cc) i32 {
    if (ret == null or size <= 0) return 0;
    return @intCast(ec.copyCString(ret.?[0..@intCast(size)], ec.sliceFromCString(def)));
}
pub export fn SQLGetPrivateProfileStringW(_: ?[*:0]const u16, _: ?[*:0]const u16, def: ?[*:0]const u16, ret: ?[*]u16, size: i32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    if (ret == null or size <= 0) return 0;
    return @intCast(ec.copyWString(ret.?[0..@intCast(size)], ec.sliceFromWString(def)));
}
pub export fn SQLReadFileDSN(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*]u8, _: u16, out: ?*u16) callconv(win_cc) DllBool {
    if (out) |o| o.* = 0;
    return ec.dllFalse();
}
pub export fn SQLReadFileDSNW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*]u16, _: u16, out: ?*u16) callconv(win_cc) DllBool {
    if (out) |o| o.* = 0;
    return ec.dllFalse();
}
pub export fn SQLWriteFileDSN(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn SQLWriteFileDSNW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn ODBCCPlApplet(_: usize, msg: u32, _: isize, lparam2: isize) callconv(win_cc) isize {
    return ec.handleCplApplet(msg, lparam2, 1, 2, 3);
}

test "odbccp32 installed drivers and DSN configuration" {
    var buf: [256]u8 = undefined;
    var out_len: u16 = 0;
    try std.testing.expectEqual(ec.dllTrue(), SQLGetInstalledDrivers(&buf, 256, &out_len));
    try std.testing.expect(out_len > 10);
    try std.testing.expectEqual(ec.dllTrue(), SQLValidDSN("MyVodkaDB"));
    try std.testing.expectEqual(ec.dllFalse(), SQLValidDSN("Bad[DSN]"));
    try std.testing.expectEqual(ec.dllTrue(), SQLConfigDataSource(null, ec.ODBC_ADD_DSN, "Vodka ODBC Driver", "DSN=TestAppDB;"));
    try std.testing.expectEqual(ec.dllTrue(), SQLConfigDataSource(null, ec.ODBC_REMOVE_DSN, "Vodka ODBC Driver", "DSN=TestAppDB;"));
}
