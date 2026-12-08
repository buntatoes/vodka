// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msvcr120.dll (CRT version 120; x86_64, i386, aarch64).
// From-scratch VC++ 12.0 (2013) C runtime with C99 math (round/trunc/cbrt/hypot/
// fmax/fmin/copysign), strtoll/strtoull/atoll, and safe `_s` APIs backed by crt_compat.zig.

const std = @import("std");
const builtin = @import("builtin");
const crt = @import("crt_compat.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const DLL_PROCESS_DETACH: u32 = 0;

pub const CriticalSection = extern struct {
    debug_info: ?*anyopaque = null,
    lock_count: i32 = -1,
    recursion_count: i32 = 0,
    owning_thread: ?*anyopaque = null,
    lock_semaphore: ?*anyopaque = null,
    spin_count: usize = 0,
};

pub export fn DllMain(_: ?*anyopaque, reason: u32, _: ?*anyopaque) callconv(crt.win_cc) crt.DllBool {
    if (reason == DLL_PROCESS_DETACH) crt.runAtExitHandlers();
    return crt.dllTrue();
}

pub export fn VodkaGetCrtVersion() callconv(.c) u32 {
    return crt.CrtVersion.MSVCR120;
}

// Heap
pub export fn malloc(size: usize) callconv(.c) ?*anyopaque {
    return crt.mallocImpl(size);
}
pub export fn calloc(count: usize, size: usize) callconv(.c) ?*anyopaque {
    return crt.callocImpl(count, size);
}
pub export fn realloc(ptr: ?*anyopaque, new_size: usize) callconv(.c) ?*anyopaque {
    return crt.reallocImpl(ptr, new_size);
}
pub export fn _recalloc(ptr: ?*anyopaque, count: usize, size: usize) callconv(.c) ?*anyopaque {
    return crt.recallocImpl(ptr, count, size);
}
pub export fn free(ptr: ?*anyopaque) callconv(.c) void {
    crt.freeImpl(ptr);
}
pub export fn _msize(ptr: ?*const anyopaque) callconv(.c) usize {
    return crt.msizeImpl(ptr);
}
pub export fn _aligned_malloc(size: usize, alignment: usize) callconv(.c) ?*anyopaque {
    return crt.alignedMallocImpl(size, alignment);
}
pub export fn _aligned_free(ptr: ?*anyopaque) callconv(.c) void {
    crt.alignedFreeImpl(ptr);
}
pub export fn _strdup(s: ?[*:0]const u8) callconv(.c) ?[*:0]u8 {
    return crt.strdupImpl(s);
}
pub export fn _wcsdup(s: ?[*:0]const u16) callconv(.c) ?[*:0]u16 {
    return crt.wcsdupImpl(s);
}

// Memory & Safe Memory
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
pub export fn memcpy_s(dst: ?[*]u8, dst_size: usize, src: ?[*]const u8, count: usize) callconv(.c) c_int {
    return crt.memcpySImpl(dst, dst_size, src, count);
}
pub export fn memmove_s(dst: ?[*]u8, dst_size: usize, src: ?[*]const u8, count: usize) callconv(.c) c_int {
    return crt.memmoveSImpl(dst, dst_size, src, count);
}

// Narrow strings & Safe _s APIs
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
pub export fn strcpy_s(dst: ?[*]u8, dst_size: usize, src: ?[*:0]const u8) callconv(.c) c_int {
    return crt.strcpySImpl(dst, dst_size, src);
}
pub export fn strncpy_s(dst: ?[*]u8, dst_size: usize, src: ?[*]const u8, count: usize) callconv(.c) c_int {
    return crt.strncpySImpl(dst, dst_size, src, count);
}
pub export fn strcat_s(dst: ?[*]u8, dst_size: usize, src: ?[*:0]const u8) callconv(.c) c_int {
    return crt.strcatSImpl(dst, dst_size, src);
}
pub export fn strerror_s(buf: ?[*]u8, buf_size: usize, errnum: c_int) callconv(.c) c_int {
    return crt.strerrorSImpl(buf, buf_size, errnum);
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
pub export fn strchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    return crt.strchrImpl(s, ch);
}
pub export fn strrchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    return crt.strrchrImpl(s, ch);
}
pub export fn strstr(haystack: [*:0]const u8, needle: [*:0]const u8) callconv(.c) ?[*:0]const u8 {
    return crt.strstrImpl(haystack, needle);
}

// Wide strings & Safe _s APIs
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
pub export fn wcscpy_s(dst: ?[*]u16, dst_size: usize, src: ?[*:0]const u16) callconv(.c) c_int {
    return crt.wcscpySImpl(dst, dst_size, src);
}
pub export fn wcsncpy_s(dst: ?[*]u16, dst_size: usize, src: ?[*]const u16, count: usize) callconv(.c) c_int {
    return crt.wcsncpySImpl(dst, dst_size, src, count);
}
pub export fn wcscat_s(dst: ?[*]u16, dst_size: usize, src: ?[*:0]const u16) callconv(.c) c_int {
    return crt.wcscatSImpl(dst, dst_size, src);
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

// Numeric (including C99 strtoll / strtoull / atoll), sorting & PRNG
pub export fn atoi(s: [*:0]const u8) callconv(.c) c_int {
    return crt.atoiImpl(s);
}
pub export fn atol(s: [*:0]const u8) callconv(.c) c_long {
    return crt.atolImpl(s);
}
pub export fn atoll(s: [*:0]const u8) callconv(.c) i64 {
    return crt.atollImpl(s);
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
pub export fn strtoll(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) callconv(.c) i64 {
    return crt.strtollImpl(s, endptr, base);
}
pub export fn strtoull(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) callconv(.c) u64 {
    return crt.strtoullImpl(s, endptr, base);
}
pub export fn _strtoi64(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) callconv(.c) i64 {
    return crt.strtollImpl(s, endptr, base);
}
pub export fn _strtoui64(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) callconv(.c) u64 {
    return crt.strtoullImpl(s, endptr, base);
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

// IEEE-754 & C99 Math
pub export fn sin(x: f64) callconv(.c) f64 {
    return crt.sinImpl(x);
}
pub export fn cos(x: f64) callconv(.c) f64 {
    return crt.cosImpl(x);
}
pub export fn tan(x: f64) callconv(.c) f64 {
    return crt.tanImpl(x);
}
pub export fn asin(x: f64) callconv(.c) f64 {
    return crt.asinImpl(x);
}
pub export fn acos(x: f64) callconv(.c) f64 {
    return crt.acosImpl(x);
}
pub export fn atan(x: f64) callconv(.c) f64 {
    return crt.atanImpl(x);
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
pub export fn round(x: f64) callconv(.c) f64 {
    return crt.roundImpl(x);
}
pub export fn roundf(x: f32) callconv(.c) f32 {
    return crt.roundfImpl(x);
}
pub export fn trunc(x: f64) callconv(.c) f64 {
    return crt.truncImpl(x);
}
pub export fn truncf(x: f32) callconv(.c) f32 {
    return crt.truncfImpl(x);
}
pub export fn cbrt(x: f64) callconv(.c) f64 {
    return crt.cbrtImpl(x);
}
pub export fn cbrtf(x: f32) callconv(.c) f32 {
    return crt.cbrtfImpl(x);
}
pub export fn hypot(x: f64, y: f64) callconv(.c) f64 {
    return crt.hypotImpl(x, y);
}
pub export fn hypotf(x: f32, y: f32) callconv(.c) f32 {
    return crt.hypotfImpl(x, y);
}
pub export fn fmax(x: f64, y: f64) callconv(.c) f64 {
    return crt.fmaxImpl(x, y);
}
pub export fn fmaxf(x: f32, y: f32) callconv(.c) f32 {
    return crt.fmaxfImpl(x, y);
}
pub export fn fmin(x: f64, y: f64) callconv(.c) f64 {
    return crt.fminImpl(x, y);
}
pub export fn fminf(x: f32, y: f32) callconv(.c) f32 {
    return crt.fminfImpl(x, y);
}
pub export fn copysign(x: f64, y: f64) callconv(.c) f64 {
    return crt.copysignImpl(x, y);
}
pub export fn copysignf(x: f32, y: f32) callconv(.c) f32 {
    return crt.copysignfImpl(x, y);
}
pub export fn _isnan(x: f64) callconv(.c) c_int {
    return crt.isnanImpl(x);
}
pub export fn _finite(x: f64) callconv(.c) c_int {
    return crt.finiteImpl(x);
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

// Runtime, sync, safe errno & security
pub export fn __crtInitializeCriticalSectionEx(cs_opt: ?*CriticalSection, spin_count: u32, _: u32) callconv(.c) i32 {
    const cs = cs_opt orelse return 0;
    cs.debug_info = null;
    cs.lock_count = -1;
    cs.recursion_count = 0;
    cs.owning_thread = null;
    cs.lock_semaphore = null;
    cs.spin_count = @intCast(spin_count & 0x00FF_FFFF);
    return 1;
}
pub export fn _errno() callconv(.c) *c_int {
    return crt.errnoPtrImpl();
}
pub export fn __doserrno() callconv(.c) *u32 {
    return crt.doserrnoPtrImpl();
}
pub export fn _get_errno(out: ?*c_int) callconv(.c) c_int {
    return crt.getErrnoImpl(out);
}
pub export fn _set_errno(val: c_int) callconv(.c) c_int {
    return crt.setErrnoImpl(val);
}
pub export fn _get_doserrno(out: ?*u32) callconv(.c) c_int {
    return crt.getDoserrnoImpl(out);
}
pub export fn _set_doserrno(val: u32) callconv(.c) c_int {
    return crt.setDoserrnoImpl(val);
}
pub export fn _invalid_parameter_noinfo() callconv(.c) void {
    crt.invalidParameterNoInfoImpl();
}
pub export fn _invalid_parameter_noinfo_noreturn() callconv(.c) void {
    crt.invalidParameterNoInfoImpl();
}
pub export fn _encode_pointer(ptr: ?*anyopaque) callconv(.c) ?*anyopaque {
    return crt.encodePointerImpl(ptr);
}
pub export fn _decode_pointer(ptr: ?*anyopaque) callconv(.c) ?*anyopaque {
    return crt.decodePointerImpl(ptr);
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

test "Vodka PE msvcr120.dll version, C99 math, and strtoll/strtoull" {
    try std.testing.expectEqual(@as(u32, 120), VodkaGetCrtVersion());
    try std.testing.expectApproxEqAbs(@as(f64, 4.0), round(3.6), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, -3.0), trunc(-3.9), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 4.0), cbrt(64.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 13.0), hypot(5.0, 12.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 9.5), fmax(9.5, -2.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, -2.0), fmin(9.5, -2.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, -7.0), copysign(7.0, -1.0), 1e-12);
    try std.testing.expectEqual(@as(c_int, 1), _isnan(std.math.nan(f64)));
    try std.testing.expectEqual(@as(c_int, 1), _finite(42.0));

    try std.testing.expectEqual(@as(i64, -9000000000), strtoll("-9000000000", null, 10));
    try std.testing.expectEqual(@as(u64, 0x123456789ABC), strtoull("0x123456789ABC", null, 0));
    try std.testing.expectEqual(@as(i64, 123456789012), atoll("123456789012"));
}
