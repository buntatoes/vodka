// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msvcrtd.dll (Debug CRT version 60; x86_64, i386, aarch64).
// From-scratch debug C runtime with _malloc_dbg, _calloc_dbg, _realloc_dbg, _free_dbg,
// _CrtDbgReport, _CrtSetDbgFlag, and heap integrity checks backed by crt_compat.zig.

const std = @import("std");
const builtin = @import("builtin");
const crt = @import("crt_compat.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const DLL_PROCESS_DETACH: u32 = 0;

const CRTDBG_REPORT_FLAG: c_int = -1;
const CRTDBG_ALLOC_MEM_DF: c_int = 0x01;

var g_dbg_flag: std.atomic.Value(u32) = .init(@bitCast(CRTDBG_ALLOC_MEM_DF));
var g_report_modes: [3]std.atomic.Value(u32) = .{ .init(2), .init(2), .init(2) };
var g_dbg_report_count: std.atomic.Value(u32) = .init(0);
var g_break_alloc: std.atomic.Value(u32) = .init(0);

pub export fn DllMain(_: ?*anyopaque, reason: u32, _: ?*anyopaque) callconv(crt.win_cc) crt.DllBool {
    if (reason == DLL_PROCESS_DETACH) crt.runAtExitHandlers();
    return crt.dllTrue();
}

pub export fn VodkaGetCrtVersion() callconv(.c) u32 {
    return crt.CrtVersion.MSVCRTD;
}

// Debug CRT Heap & Diagnostics
pub export fn _malloc_dbg(size: usize, _: c_int, _: ?[*:0]const u8, line: c_int) callconv(.c) ?*anyopaque {
    return crt.mallocDbgImpl(size, if (line > 0) @intCast(line) else 0);
}
pub export fn _calloc_dbg(count: usize, size: usize, _: c_int, _: ?[*:0]const u8, _: c_int) callconv(.c) ?*anyopaque {
    return crt.callocImpl(count, size);
}
pub export fn _realloc_dbg(ptr: ?*anyopaque, new_size: usize, _: c_int, _: ?[*:0]const u8, _: c_int) callconv(.c) ?*anyopaque {
    return crt.reallocImpl(ptr, new_size);
}
pub export fn _free_dbg(ptr: ?*anyopaque, _: c_int) callconv(.c) void {
    crt.freeImpl(ptr);
}
pub export fn _msize_dbg(ptr: ?*const anyopaque, _: c_int) callconv(.c) usize {
    return crt.msizeImpl(ptr);
}
pub export fn _strdup_dbg(s: ?[*:0]const u8, _: c_int, _: ?[*:0]const u8, _: c_int) callconv(.c) ?[*:0]u8 {
    return crt.strdupImpl(s);
}
pub export fn _wcsdup_dbg(s: ?[*:0]const u16, _: c_int, _: ?[*:0]const u8, _: c_int) callconv(.c) ?[*:0]u16 {
    return crt.wcsdupImpl(s);
}
pub export fn _CrtDbgReport(report_type: c_int, _: ?[*:0]const u8, _: c_int, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(.c) c_int {
    _ = g_dbg_report_count.fetchAdd(1, .monotonic);
    return if (report_type >= 0 and report_type <= 2) 0 else -1;
}
pub export fn _CrtDbgReportW(report_type: c_int, _: ?[*:0]const u16, _: c_int, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(.c) c_int {
    _ = g_dbg_report_count.fetchAdd(1, .monotonic);
    return if (report_type >= 0 and report_type <= 2) 0 else -1;
}
pub export fn _CrtSetDbgFlag(new_flag: c_int) callconv(.c) c_int {
    const prev: c_int = @bitCast(g_dbg_flag.load(.acquire));
    if (new_flag != CRTDBG_REPORT_FLAG) {
        g_dbg_flag.store(@bitCast(new_flag), .release);
    }
    return prev;
}
pub export fn _CrtSetReportMode(report_type: c_int, report_mode: c_int) callconv(.c) c_int {
    if (report_type < 0 or report_type > 2) return -1;
    const idx: usize = @intCast(report_type);
    const prev: c_int = @bitCast(g_report_modes[idx].load(.acquire));
    if (report_mode != CRTDBG_REPORT_FLAG) {
        g_report_modes[idx].store(@bitCast(report_mode), .release);
    }
    return prev;
}
pub export fn _CrtCheckMemory() callconv(.c) c_int {
    return crt.checkHeapIntegrityImpl();
}
pub export fn _CrtIsValidHeapPointer(ptr: ?*const anyopaque) callconv(.c) c_int {
    return crt.isValidHeapPointerImpl(ptr);
}
pub export fn _CrtIsValidPointer(ptr: ?*const anyopaque, bytes: c_uint, _: c_int) callconv(.c) c_int {
    if (ptr == null or bytes == 0) return 0;
    return 1;
}
pub export fn _CrtDumpMemoryLeaks() callconv(.c) c_int {
    return if (crt.heapActiveBlocks() > 0) 1 else 0;
}
pub export fn _CrtSetBreakAlloc(break_alloc: c_long) callconv(.c) c_long {
    const prev: c_long = @intCast(g_break_alloc.load(.acquire));
    if (break_alloc >= 0) {
        g_break_alloc.store(@intCast(break_alloc), .release);
    }
    return prev;
}

// Standard Heap
pub export fn malloc(size: usize) callconv(.c) ?*anyopaque {
    return crt.mallocImpl(size);
}
pub export fn calloc(count: usize, size: usize) callconv(.c) ?*anyopaque {
    return crt.callocImpl(count, size);
}
pub export fn realloc(ptr: ?*anyopaque, new_size: usize) callconv(.c) ?*anyopaque {
    return crt.reallocImpl(ptr, new_size);
}
pub export fn free(ptr: ?*anyopaque) callconv(.c) void {
    crt.freeImpl(ptr);
}
pub export fn _msize(ptr: ?*const anyopaque) callconv(.c) usize {
    return crt.msizeImpl(ptr);
}
pub export fn _strdup(s: ?[*:0]const u8) callconv(.c) ?[*:0]u8 {
    return crt.strdupImpl(s);
}
pub export fn _wcsdup(s: ?[*:0]const u16) callconv(.c) ?[*:0]u16 {
    return crt.wcsdupImpl(s);
}

// Memory
pub export fn memcpy(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.memcpyImpl(dst, src, n);
}
pub export fn memmove(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.memmoveImpl(dst, src, n);
}
pub export fn memset(dst: [*]u8, ch: c_int, n: usize) callconv(.c) [*]u8 {
    return crt.memsetImpl(dst, ch, n);
}
pub export fn memcmp(a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int {
    return crt.memcmpImpl(a, b, n);
}
pub export fn memchr(ptr: [*]const u8, ch: c_int, n: usize) callconv(.c) ?[*]const u8 {
    return crt.memchrImpl(ptr, ch, n);
}

// Narrow strings
pub export fn strlen(s: [*:0]const u8) callconv(.c) usize {
    return crt.strlenImpl(s);
}
pub export fn strnlen(s: [*]const u8, max_len: usize) callconv(.c) usize {
    return crt.strnlenImpl(s, max_len);
}
pub export fn strcpy(dst: [*]u8, src: [*:0]const u8) callconv(.c) [*]u8 {
    return crt.strcpyImpl(dst, src);
}
pub export fn strncpy(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.strncpyImpl(dst, src, n);
}
pub export fn strcat(dst: [*:0]u8, src: [*:0]const u8) callconv(.c) [*:0]u8 {
    return crt.strcatImpl(dst, src);
}
pub export fn strncat(dst: [*:0]u8, src: [*]const u8, n: usize) callconv(.c) [*:0]u8 {
    return crt.strncatImpl(dst, src, n);
}
pub export fn strcmp(a: [*:0]const u8, b: [*:0]const u8) callconv(.c) c_int {
    return crt.strcmpImpl(a, b);
}
pub export fn strncmp(a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int {
    return crt.strncmpImpl(a, b, n);
}
pub export fn _stricmp(a: [*:0]const u8, b: [*:0]const u8) callconv(.c) c_int {
    return crt.stricmpImpl(a, b);
}
pub export fn _strnicmp(a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int {
    return crt.strnicmpImpl(a, b, n);
}
pub export fn _strlwr(s: [*:0]u8) callconv(.c) [*:0]u8 {
    return crt.strlwrImpl(s);
}
pub export fn _strupr(s: [*:0]u8) callconv(.c) [*:0]u8 {
    return crt.struprImpl(s);
}
pub export fn strchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    return crt.strchrImpl(s, ch);
}
pub export fn strrchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    return crt.strrchrImpl(s, ch);
}
pub export fn strstr(haystack: [*:0]const u8, needle: [*:0]const u8) callconv(.c) ?[*:0]const u8 {
    return crt.strstrImpl(haystack, needle);
}

// Wide strings
pub export fn wcslen(s: [*:0]const u16) callconv(.c) usize {
    return crt.wcslenImpl(s);
}
pub export fn wcscpy(dst: [*]u16, src: [*:0]const u16) callconv(.c) [*]u16 {
    return crt.wcscpyImpl(dst, src);
}
pub export fn wcsncpy(dst: [*]u16, src: [*]const u16, n: usize) callconv(.c) [*]u16 {
    return crt.wcsncpyImpl(dst, src, n);
}
pub export fn wcscat(dst: [*:0]u16, src: [*:0]const u16) callconv(.c) [*:0]u16 {
    return crt.wcscatImpl(dst, src);
}
pub export fn wcscmp(a: [*:0]const u16, b: [*:0]const u16) callconv(.c) c_int {
    return crt.wcscmpImpl(a, b);
}
pub export fn wcsncmp(a: [*]const u16, b: [*]const u16, n: usize) callconv(.c) c_int {
    return crt.wcsncmpImpl(a, b, n);
}
pub export fn _wcsicmp(a: [*:0]const u16, b: [*:0]const u16) callconv(.c) c_int {
    return crt.wcsicmpImpl(a, b);
}
pub export fn wcschr(s: [*:0]const u16, ch: u16) callconv(.c) ?[*:0]const u16 {
    return crt.wcschrImpl(s, ch);
}
pub export fn wcsrchr(s: [*:0]const u16, ch: u16) callconv(.c) ?[*:0]const u16 {
    return crt.wcsrchrImpl(s, ch);
}
pub export fn wcsstr(haystack: [*:0]const u16, needle: [*:0]const u16) callconv(.c) ?[*:0]const u16 {
    return crt.wcsstrImpl(haystack, needle);
}

// Numeric, sorting & PRNG
pub export fn atoi(s: [*:0]const u8) callconv(.c) c_int {
    return crt.atoiImpl(s);
}
pub export fn atol(s: [*:0]const u8) callconv(.c) c_long {
    return crt.atolImpl(s);
}
pub export fn atof(s: [*:0]const u8) callconv(.c) f64 {
    return crt.atofImpl(s);
}
pub export fn strtol(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) callconv(.c) c_long {
    return crt.strtolImpl(s, endptr, base);
}
pub export fn strtoul(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) callconv(.c) c_ulong {
    return crt.strtoulImpl(s, endptr, base);
}
pub export fn strtod(s: [*:0]const u8, endptr: ?*?[*:0]const u8) callconv(.c) f64 {
    return crt.strtodImpl(s, endptr);
}
pub export fn _itoa(val: c_int, dst: [*]u8, radix: c_int) callconv(.c) [*]u8 {
    return crt.itoaImpl(val, dst, radix);
}
pub export fn abs(x: c_int) callconv(.c) c_int {
    return crt.absImpl(x);
}
pub export fn labs(x: c_long) callconv(.c) c_long {
    return crt.labsImpl(x);
}
pub export fn qsort(base: ?*anyopaque, count: usize, size: usize, cmp: ?crt.CmpFn) callconv(.c) void {
    crt.qsortImpl(base, count, size, cmp);
}
pub export fn bsearch(key: ?*const anyopaque, base: ?*const anyopaque, count: usize, size: usize, cmp: ?crt.CmpFn) callconv(.c) ?*const anyopaque {
    return crt.bsearchImpl(key, base, count, size, cmp);
}
pub export fn rand() callconv(.c) c_int {
    return crt.randImpl();
}
pub export fn srand(seed: c_uint) callconv(.c) void {
    crt.srandImpl(seed);
}

// IEEE-754 Math
pub export fn sin(x: f64) callconv(.c) f64 {
    return crt.sinImpl(x);
}
pub export fn cos(x: f64) callconv(.c) f64 {
    return crt.cosImpl(x);
}
pub export fn tan(x: f64) callconv(.c) f64 {
    return crt.tanImpl(x);
}
pub export fn atan2(y: f64, x: f64) callconv(.c) f64 {
    return crt.atan2Impl(y, x);
}
pub export fn exp(x: f64) callconv(.c) f64 {
    return crt.expImpl(x);
}
pub export fn log(x: f64) callconv(.c) f64 {
    return crt.logImpl(x);
}
pub export fn log10(x: f64) callconv(.c) f64 {
    return crt.log10Impl(x);
}
pub export fn pow(x: f64, y: f64) callconv(.c) f64 {
    return crt.powImpl(x, y);
}
pub export fn sqrt(x: f64) callconv(.c) f64 {
    return crt.sqrtImpl(x);
}
pub export fn fabs(x: f64) callconv(.c) f64 {
    return crt.fabsImpl(x);
}
pub export fn ceil(x: f64) callconv(.c) f64 {
    return crt.ceilImpl(x);
}
pub export fn floor(x: f64) callconv(.c) f64 {
    return crt.floorImpl(x);
}
pub export fn fmod(x: f64, y: f64) callconv(.c) f64 {
    return crt.fmodImpl(x, y);
}
pub export fn ldexp(x: f64, e: c_int) callconv(.c) f64 {
    return crt.ldexpImpl(x, e);
}
pub export fn frexp(x: f64, exp_out: ?*c_int) callconv(.c) f64 {
    return crt.frexpImpl(x, exp_out);
}
pub export fn modf(x: f64, ipart_out: ?*f64) callconv(.c) f64 {
    return crt.modfImpl(x, ipart_out);
}
pub export fn sinh(x: f64) callconv(.c) f64 {
    return crt.sinhImpl(x);
}
pub export fn cosh(x: f64) callconv(.c) f64 {
    return crt.coshImpl(x);
}
pub export fn tanh(x: f64) callconv(.c) f64 {
    return crt.tanhImpl(x);
}

// ctype
pub export fn isalpha(c: c_int) callconv(.c) c_int {
    return crt.isalphaImpl(c);
}
pub export fn isdigit(c: c_int) callconv(.c) c_int {
    return crt.isdigitImpl(c);
}
pub export fn isalnum(c: c_int) callconv(.c) c_int {
    return crt.isalnumImpl(c);
}
pub export fn isspace(c: c_int) callconv(.c) c_int {
    return crt.isspaceImpl(c);
}
pub export fn isupper(c: c_int) callconv(.c) c_int {
    return crt.isupperImpl(c);
}
pub export fn islower(c: c_int) callconv(.c) c_int {
    return crt.islowerImpl(c);
}
pub export fn isxdigit(c: c_int) callconv(.c) c_int {
    return crt.isxdigitImpl(c);
}
pub export fn isprint(c: c_int) callconv(.c) c_int {
    return crt.isprintImpl(c);
}
pub export fn tolower(c: c_int) callconv(.c) c_int {
    return crt.tolowerImpl(c);
}
pub export fn toupper(c: c_int) callconv(.c) c_int {
    return crt.toupperImpl(c);
}

// Runtime, lifecycle & security
pub export fn _errno() callconv(.c) *c_int {
    return crt.errnoPtrImpl();
}
pub export fn __doserrno() callconv(.c) *u32 {
    return crt.doserrnoPtrImpl();
}
pub export fn _initterm(start: [*]const ?crt.InitFn, end: [*]const ?crt.InitFn) callconv(.c) void {
    crt.inittermImpl(start, end);
}
pub export fn _initterm_e(start: [*]const ?crt.InitEFn, end: [*]const ?crt.InitEFn) callconv(.c) c_int {
    return crt.inittermEImpl(start, end);
}
pub export fn atexit(func: ?crt.InitFn) callconv(.c) c_int {
    return crt.atexitImpl(func);
}
pub export fn _onexit(func: ?crt.OnExitFn) callconv(.c) ?crt.OnExitFn {
    return crt.onexitImpl(func);
}
pub export fn __security_check_cookie(cookie: usize) callconv(.c) void {
    crt.securityCheckCookieImpl(cookie);
}
pub export fn _purecall() callconv(.c) c_int {
    return crt.purecallImpl();
}
pub export fn __CxxFrameHandler3(a: ?*anyopaque, b: ?*anyopaque, c: ?*anyopaque, d: ?*anyopaque) callconv(.c) u32 {
    return crt.cxxFrameHandler3Impl(a, b, c, d);
}

test "Vodka PE msvcrtd.dll debug heap, CrtDbgReport, CrtSetDbgFlag, and leak check" {
    try std.testing.expectEqual(@as(u32, 60), VodkaGetCrtVersion());
    const p = _malloc_dbg(96, 1, "test.c", 42) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(usize, 96), _msize_dbg(p, 1));
    try std.testing.expectEqual(@as(c_int, 1), _CrtIsValidHeapPointer(p));
    try std.testing.expectEqual(@as(c_int, 1), _CrtDumpMemoryLeaks());
    _free_dbg(p, 1);
    try std.testing.expectEqual(@as(c_int, 1), _CrtCheckMemory());
    try std.testing.expectEqual(@as(c_int, 0), _CrtDumpMemoryLeaks());

    const prev_flag = _CrtSetDbgFlag(0x21);
    try std.testing.expectEqual(@as(c_int, 0x01), prev_flag);
    try std.testing.expectEqual(@as(c_int, 0x21), _CrtSetDbgFlag(-1));
    try std.testing.expectEqual(@as(c_int, 0), _CrtDbgReport(0, "test.c", 10, null, "warn"));
    try std.testing.expect(g_dbg_report_count.load(.monotonic) >= 1);
}
