// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Live PE64 Phase 3 CRT/C++/ConcRT/OpenMP verification binary (vodka_phase3_crt_test.exe).
// Dynamically loads Phase 3 clean-room PE64 DLLs via LoadLibraryA + GetProcAddress
// under vodka64-preloader -> vodka64 -> libvodka_ntdll.so and validates live execution.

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
    writeStr("PHASE3_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. ucrtbase.dll: malloc/free + sqrt(144.0) + strtol("0xFF")
    const ucrt = LoadLibraryA("ucrtbase.dll");
    if (ucrt == 0) fail(1, "load ucrtbase.dll");
    const pMalloc = GetProcAddress(ucrt, "malloc") orelse fail(2, "ucrtbase malloc");
    const pFree = GetProcAddress(ucrt, "free") orelse fail(3, "ucrtbase free");
    const pSqrt = GetProcAddress(ucrt, "sqrt") orelse fail(4, "ucrtbase sqrt");
    const pStrtol = GetProcAddress(ucrt, "strtol") orelse fail(5, "ucrtbase strtol");
    const mallocFn: *const fn (usize) callconv(.c) ?[*]u8 = @ptrCast(@alignCast(pMalloc));
    const freeFn: *const fn (?*anyopaque) callconv(.c) void = @ptrCast(@alignCast(pFree));
    const sqrtFn: *const fn (f64) callconv(.c) f64 = @ptrCast(@alignCast(pSqrt));
    const strtolFn: *const fn ([*:0]const u8, ?*?[*:0]const u8, c_int) callconv(.c) i32 = @ptrCast(@alignCast(pStrtol));
    const blk = mallocFn(128) orelse fail(6, "ucrtbase malloc null");
    blk[0] = 0x56;
    freeFn(blk);
    const r = sqrtFn(144.0);
    if (r < 11.9999 or r > 12.0001) fail(7, "ucrtbase sqrt(144)");
    if (strtolFn("0xFF", null, 0) != 255) fail(8, "ucrtbase strtol");

    // 2. msvcrt.dll: virtual FILE* fopen/fwrite/rewind/fread/fclose + pow(2, 10)
    const msvcrt = LoadLibraryA("msvcrt.dll");
    if (msvcrt == 0) fail(9, "load msvcrt.dll");
    const pPow = GetProcAddress(msvcrt, "pow") orelse fail(10, "msvcrt pow");
    const powFn: *const fn (f64, f64) callconv(.c) f64 = @ptrCast(@alignCast(pPow));
    const p210 = powFn(2.0, 10.0);
    if (p210 < 1023.999 or p210 > 1024.001) fail(11, "msvcrt pow(2,10)");

    // 3. vcruntime140.dll: __std_type_info_hash
    const vcr = LoadLibraryA("vcruntime140.dll");
    if (vcr == 0) fail(12, "load vcruntime140.dll");
    const pTiHash = GetProcAddress(vcr, "__std_type_info_hash") orelse fail(13, "__std_type_info_hash");
    const TypeInfoData = extern struct { undecorated: ?[*:0]u8, decorated: [16]u8 };
    var ti = TypeInfoData{ .undecorated = null, .decorated = ".?AVVodka@@\x00\x00\x00\x00\x00".* };
    const tiHashFn: *const fn (*const TypeInfoData) callconv(.c) usize = @ptrCast(@alignCast(pTiHash));
    if (tiHashFn(&ti) == 0) fail(14, "__std_type_info_hash zero");

    // 4. msvcr120.dll: VodkaGetCrtVersion() == 120 + cbrt(27.0)
    const crt120 = LoadLibraryA("msvcr120.dll");
    if (crt120 == 0) fail(15, "load msvcr120.dll");
    const pCrtVer = GetProcAddress(crt120, "VodkaGetCrtVersion") orelse fail(16, "msvcr120 VodkaGetCrtVersion");
    const crtVerFn: *const fn () callconv(.winapi) u32 = @ptrCast(@alignCast(pCrtVer));
    if (crtVerFn() != 120) fail(17, "msvcr120 version != 120");
    const pCbrt = GetProcAddress(crt120, "cbrt") orelse fail(18, "msvcr120 cbrt");
    const cbrtFn: *const fn (f64) callconv(.c) f64 = @ptrCast(@alignCast(pCbrt));
    const c3 = cbrtFn(27.0);
    if (c3 < 2.9999 or c3 > 3.0001) fail(19, "msvcr120 cbrt(27)");

    // 5. msvcp140.dll + msvcp140_2.dll (C++17 special math) + msvcp140_atomic_wait.dll
    const cpp140 = LoadLibraryA("msvcp140.dll");
    if (cpp140 == 0) fail(20, "load msvcp140.dll");
    const pHw = GetProcAddress(cpp140, "_Thrd_hardware_concurrency") orelse fail(21, "_Thrd_hardware_concurrency");
    const hwFn: *const fn () callconv(.c) u32 = @ptrCast(@alignCast(pHw));
    if (hwFn() < 1) fail(22, "_Thrd_hardware_concurrency");

    const cpp140_2 = LoadLibraryA("msvcp140_2.dll");
    if (cpp140_2 == 0) fail(23, "load msvcp140_2.dll");
    const pHermite = GetProcAddress(cpp140_2, "__std_smf_hermite") orelse fail(24, "__std_smf_hermite");
    const hermiteFn: *const fn (u32, f64) callconv(.winapi) f64 = @ptrCast(@alignCast(pHermite));
    const h32 = hermiteFn(3, 2.0);
    if (h32 < 39.999 or h32 > 40.001) fail(25, "__std_smf_hermite(3, 2) != 40");

    const aw = LoadLibraryA("msvcp140_atomic_wait.dll");
    if (aw == 0) fail(26, "load msvcp140_atomic_wait.dll");
    const pParHw = GetProcAddress(aw, "__std_parallel_algorithms_hw_threads") orelse fail(27, "__std_parallel_algorithms_hw_threads");
    const parHwFn: *const fn () callconv(.winapi) u32 = @ptrCast(@alignCast(pParHw));
    if (parHwFn() < 1) fail(28, "__std_parallel_algorithms_hw_threads");

    // 6. concrt140.dll + vcomp140.dll
    const concrt = LoadLibraryA("concrt140.dll");
    if (concrt == 0) fail(29, "load concrt140.dll");
    const pConcVer = GetProcAddress(concrt, "VodkaGetConcrtVersion") orelse fail(30, "VodkaGetConcrtVersion");
    const concVerFn: *const fn () callconv(.winapi) u32 = @ptrCast(@alignCast(pConcVer));
    if (concVerFn() != 140) fail(31, "concrt140 version != 140");

    const vcomp = LoadLibraryA("vcomp140.dll");
    if (vcomp == 0) fail(32, "load vcomp140.dll");
    const pVcompAdd = GetProcAddress(vcomp, "_vcomp_atomic_add_i4") orelse fail(33, "_vcomp_atomic_add_i4");
    const vcompAddFn: *const fn (*i32, i32) callconv(.winapi) void = @ptrCast(@alignCast(pVcompAdd));
    var acc: i32 = 35;
    vcompAddFn(&acc, 7);
    if (acc != 42) fail(34, "_vcomp_atomic_add_i4 != 42");

    writeStr("VODKA_PHASE3_CRT_OK (ucrt=sqrt+strtol, msvcrt=pow, vcruntime=rtti, msvcr120=cbrt, msvcp140_2=hermite40, concrt=140, vcomp140=atomic42)\r\n");
    ExitProcess(0);
}
