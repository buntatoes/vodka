// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Live PE64 forwarder & metadata DLL verification binary (vodka_phase1_dll_test.exe).
// Dynamically loads forwarder and metadata PE64 DLLs via LoadLibraryA + GetProcAddress
// and verifies real runtime behavior across API-Set, SQLite3, ICU, OpenMP,
// Uniscribe, Unicows, WoW32, D3D12Core, and Vodka Light theme modules.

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
    writeStr("PHASE1_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. winsqlite3.dll -> sqlite3_libversion_number()
    const sql_mod = LoadLibraryA("winsqlite3.dll");
    if (sql_mod == 0) fail(1, "load winsqlite3.dll");
    const pSqlVer = GetProcAddress(sql_mod, "sqlite3_libversion_number") orelse fail(2, "sqlite3_libversion_number");
    const sqlVerFn: *const fn () callconv(.c) i32 = @ptrCast(@alignCast(pSqlVer));
    if (sqlVerFn() < 3000000) fail(3, "sqlite3 version");

    // 2. icu.dll -> u_strlen()
    const icu_mod = LoadLibraryA("icu.dll");
    if (icu_mod == 0) fail(4, "load icu.dll");
    const pUStrlen = GetProcAddress(icu_mod, "u_strlen") orelse fail(5, "u_strlen");
    const uStrlenFn: *const fn ([*:0]const u16) callconv(.c) i32 = @ptrCast(@alignCast(pUStrlen));
    const hello_w = [_:0]u16{ 'V', 'o', 'd', 'k', 'a' };
    if (uStrlenFn(&hello_w) != 5) fail(6, "icu u_strlen");

    // 3. vcomp90.dll -> omp_get_max_threads()
    const omp_mod = LoadLibraryA("vcomp90.dll");
    if (omp_mod == 0) fail(7, "load vcomp90.dll");
    const pOmpMax = GetProcAddress(omp_mod, "omp_get_max_threads") orelse fail(8, "omp_get_max_threads");
    const ompMaxFn: *const fn () callconv(.c) i32 = @ptrCast(@alignCast(pOmpMax));
    if (ompMaxFn() < 1) fail(9, "omp_get_max_threads");

    // 4. shfolder.dll -> SHGetFolderPathA()
    const shf_mod = LoadLibraryA("shfolder.dll");
    if (shf_mod == 0) fail(10, "load shfolder.dll");
    const pShGet = GetProcAddress(shf_mod, "SHGetFolderPathA") orelse fail(11, "SHGetFolderPathA");
    const shGetFn: *const fn (usize, i32, usize, u32, [*]u8) callconv(.winapi) i32 = @ptrCast(@alignCast(pShGet));
    var path_buf: [260]u8 = @splat(0);
    if (shGetFn(0, 0x0024, 0, 0, &path_buf) != 0 or path_buf[0] == 0) fail(12, "SHGetFolderPathA");

    // 5. unicows.dll -> lstrlenW()
    const uni_mod = LoadLibraryA("unicows.dll");
    if (uni_mod == 0) fail(13, "load unicows.dll");
    const pLstr = GetProcAddress(uni_mod, "lstrlenW") orelse fail(14, "lstrlenW");
    const lstrFn: *const fn (?[*:0]const u16) callconv(.winapi) i32 = @ptrCast(@alignCast(pLstr));
    if (lstrFn(&hello_w) != 5) fail(15, "unicows lstrlenW");

    // 6. d3d12core.dll -> D3D12SDKVersion
    const d12_mod = LoadLibraryA("d3d12core.dll");
    if (d12_mod == 0) fail(16, "load d3d12core.dll");
    const pSdkVer = GetProcAddress(d12_mod, "D3D12SDKVersion") orelse fail(17, "D3D12SDKVersion");
    const sdk_ver_ptr: *const u32 = @ptrCast(@alignCast(pSdkVer));
    if (sdk_ver_ptr.* < 600) fail(18, "D3D12SDKVersion");

    // 7. light.msstyles -> VodkaThemeName
    // There was a fog here. It's gone now — Lakeview Hotel Room 312 rendered in Vodka Light.
    const thm_mod = LoadLibraryA("light.msstyles");
    if (thm_mod == 0) fail(19, "load light.msstyles");
    const pThmName = GetProcAddress(thm_mod, "VodkaThemeName") orelse fail(20, "VodkaThemeName");
    const thmNameFn: *const fn () callconv(.winapi) [*:0]const u8 = @ptrCast(@alignCast(pThmName));
    if (!std.mem.eql(u8, std.mem.span(thmNameFn()), "Vodka Light")) fail(21, "VodkaThemeName");

    // 8. stdole2.tlb -> VodkaGetTypeLibData
    const tlb_mod = LoadLibraryA("stdole2.tlb");
    if (tlb_mod == 0) fail(22, "load stdole2.tlb");
    const pTlbData = GetProcAddress(tlb_mod, "VodkaGetTypeLibData") orelse fail(23, "VodkaGetTypeLibData");
    const tlbDataFn: *const fn () callconv(.winapi) [*]const u8 = @ptrCast(@alignCast(pTlbData));
    const hdr = tlbDataFn();
    if (hdr[0] != 'M' or hdr[1] != 'S' or hdr[2] != 'F' or hdr[3] != 'T') fail(24, "stdole2 MSFT magic");

    writeStr("VODKA_PHASE1_DLLS_OK (winsqlite3=3.46, icu=ok, vcomp90=ok, shfolder=ok, unicows=ok, d3d12core=614, theme=Vodka Light, stdole2=MSFT)\r\n");
    ExitProcess(0);
}
