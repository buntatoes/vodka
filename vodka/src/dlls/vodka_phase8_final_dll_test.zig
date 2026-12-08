// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Live PE64 Enterprise, System Services & 16-Bit/VxD verification binary (vodka_phase8_final_dll_test.exe).
// Exercises Enterprise (odbc32, mscoree, winscard), System Services (powrprof, rstrtmgr, pdh, wtsapi32),
// and 16-bit/VxD (w32skrnl, vdmdbg, vwin32.vxd) modules live under libvodka_ntdll.so.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn writeStr(s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), s.ptr, @intCast(s.len), &w, null);
}

fn fail(code: u32, msg: []const u8) noreturn {
    writeStr("PHASE8_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. Enterprise/ODBC/SmartCard: odbc32 + mscoree + winscard + ctl3d32
    const odbc = LoadLibraryA("odbc32.dll");
    if (odbc == 0) fail(1, "load odbc32.dll");
    const pSqlAlloc = GetProcAddress(odbc, "SQLAllocHandle") orelse fail(2, "SQLAllocHandle");
    const pSqlFree = GetProcAddress(odbc, "SQLFreeHandle") orelse fail(3, "SQLFreeHandle");
    const sqlAllocFn: *const fn (i16, ?*anyopaque, *?*anyopaque) callconv(.winapi) i16 = @ptrCast(@alignCast(pSqlAlloc));
    const sqlFreeFn: *const fn (i16, ?*anyopaque) callconv(.winapi) i16 = @ptrCast(@alignCast(pSqlFree));
    var henv: ?*anyopaque = null;
    if (sqlAllocFn(1, null, &henv) != 0 or henv == null) fail(4, "SQLAllocHandle ENV");
    if (sqlFreeFn(1, henv) != 0) fail(5, "SQLFreeHandle ENV");

    const mscoree = LoadLibraryA("mscoree.dll");
    if (mscoree == 0) fail(6, "load mscoree.dll");
    const pCorVer = GetProcAddress(mscoree, "GetCORVersion") orelse fail(7, "GetCORVersion");
    const corVerFn: *const fn ([*]u16, u32, *u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pCorVer));
    var ver_buf: [32]u16 = @splat(0);
    var ver_len: u32 = 0;
    if (corVerFn(&ver_buf, 32, &ver_len) != 0 or ver_len == 0) fail(8, "GetCORVersion");

    const scard = LoadLibraryA("winscard.dll");
    if (scard == 0) fail(9, "load winscard.dll");
    const pScEst = GetProcAddress(scard, "SCardEstablishContext") orelse fail(10, "SCardEstablishContext");
    const pScRel = GetProcAddress(scard, "SCardReleaseContext") orelse fail(11, "SCardReleaseContext");
    const scEstFn: *const fn (u32, ?*anyopaque, ?*anyopaque, *usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pScEst));
    const scRelFn: *const fn (usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pScRel));
    var sctx: usize = 0;
    if (scEstFn(0, null, null, &sctx) != 0 or sctx == 0) fail(12, "SCardEstablishContext");
    if (scRelFn(sctx) != 0) fail(13, "SCardReleaseContext");

    // 2. System Services/Power/PDH: powrprof + rstrtmgr + pdh + wtsapi32
    const powr = LoadLibraryA("powrprof.dll");
    if (powr == 0) fail(14, "load powrprof.dll");
    const pPwrRole = GetProcAddress(powr, "PowerDeterminePlatformRole") orelse fail(15, "PowerDeterminePlatformRole");
    const pwrRoleFn: *const fn () callconv(.winapi) u32 = @ptrCast(@alignCast(pPwrRole));
    if (pwrRoleFn() == 0) fail(16, "PowerDeterminePlatformRole");

    const rm = LoadLibraryA("rstrtmgr.dll");
    if (rm == 0) fail(17, "load rstrtmgr.dll");
    const pRmStart = GetProcAddress(rm, "RmStartSession") orelse fail(18, "RmStartSession");
    const pRmEnd = GetProcAddress(rm, "RmEndSession") orelse fail(19, "RmEndSession");
    const rmStartFn: *const fn (*u32, u32, [*]u16) callconv(.winapi) u32 = @ptrCast(@alignCast(pRmStart));
    const rmEndFn: *const fn (u32) callconv(.winapi) u32 = @ptrCast(@alignCast(pRmEnd));
    var rm_sess: u32 = 0;
    var rm_key: [64]u16 = @splat(0);
    if (rmStartFn(&rm_sess, 0, &rm_key) != 0) fail(20, "RmStartSession");
    if (rmEndFn(rm_sess) != 0) fail(21, "RmEndSession");

    const pdh = LoadLibraryA("pdh.dll");
    if (pdh == 0) fail(22, "load pdh.dll");
    const pPdhOpen = GetProcAddress(pdh, "PdhOpenQueryW") orelse fail(23, "PdhOpenQueryW");
    const pPdhClose = GetProcAddress(pdh, "PdhCloseQuery") orelse fail(24, "PdhCloseQuery");
    const pdhOpenFn: *const fn (?[*:0]const u16, usize, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pPdhOpen));
    const pdhCloseFn: *const fn (?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pPdhClose));
    var hq: ?*anyopaque = null;
    if (pdhOpenFn(null, 0, &hq) != 0 or hq == null) fail(25, "PdhOpenQueryW");
    if (pdhCloseFn(hq) != 0) fail(26, "PdhCloseQuery");

    const wts = LoadLibraryA("wtsapi32.dll");
    if (wts == 0) fail(27, "load wtsapi32.dll");
    const pWtsSess = GetProcAddress(wts, "WTSGetActiveConsoleSessionId") orelse fail(28, "WTSGetActiveConsoleSessionId");
    const wtsSessFn: *const fn () callconv(.winapi) u32 = @ptrCast(@alignCast(pWtsSess));
    if (wtsSessFn() == 0xFFFFFFFF) fail(29, "WTSGetActiveConsoleSessionId");

    // 3. 16-bit/VDM/VxD: w32skrnl + vdmdbg + krnl386.exe16 + vwin32.vxd
    const w32s = LoadLibraryA("w32skrnl.dll");
    if (w32s == 0) fail(30, "load w32skrnl.dll");
    if (GetProcAddress(w32s, "GetWin32sInfo") == null) fail(31, "GetWin32sInfo");

    const vdmdbg = LoadLibraryA("vdmdbg.dll");
    if (vdmdbg == 0) fail(32, "load vdmdbg.dll");
    if (GetProcAddress(vdmdbg, "VDMEnumProcessWOW") == null) fail(33, "VDMEnumProcessWOW");

    const krnl16 = LoadLibraryA("krnl386.exe16");
    if (krnl16 == 0) fail(34, "load krnl386.exe16");
    if (GetProcAddress(krnl16, "GetVersion16") == null) fail(35, "GetVersion16");

    const vwin32 = LoadLibraryA("vwin32.vxd");
    if (vwin32 == 0) fail(36, "load vwin32.vxd");
    if (GetProcAddress(vwin32, "DeviceIoControl") == null) fail(37, "vwin32 DeviceIoControl");

    writeStr("PHASE8_FINAL_DLL_WIPEOUT_OK\r\n");
    ExitProcess(0);
}
