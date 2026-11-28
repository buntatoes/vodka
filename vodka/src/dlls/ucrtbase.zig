// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Phase 3: Vodka native Windows PE ucrtbase.dll (x86_64, i386, aarch64 Windows PE).
// Clean-room Universal C Runtime (C11 / UCRT) backed by crt/crt_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const crt = @import("crt/crt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Heap Allocator
// ============================================================================

pub export fn malloc(size: usize) callconv(.c) ?*anyopaque {
    return crt.mallocImpl(size);
}
pub export fn calloc(nmemb: usize, size: usize) callconv(.c) ?*anyopaque {
    return crt.callocImpl(nmemb, size);
}
pub export fn realloc(ptr: ?*anyopaque, new_size: usize) callconv(.c) ?*anyopaque {
    return crt.reallocImpl(ptr, new_size);
}
pub export fn free(ptr: ?*anyopaque) callconv(.c) void {
    crt.freeImpl(ptr);
}
pub export fn _msize(ptr: ?*anyopaque) callconv(.c) usize {
    return crt.msizeImpl(ptr);
}
pub export fn _expand(ptr: ?*anyopaque, new_size: usize) callconv(.c) ?*anyopaque {
    return crt.expandImpl(ptr, new_size);
}
pub export fn _aligned_malloc(size: usize, alignment: usize) callconv(.c) ?*anyopaque {
    return crt.alignedMallocImpl(size, alignment);
}
pub export fn _aligned_realloc(memblock: ?*anyopaque, size: usize, alignment: usize) callconv(.c) ?*anyopaque {
    return crt.alignedReallocImpl(memblock, size, alignment);
}
pub export fn _aligned_free(memblock: ?*anyopaque) callconv(.c) void {
    crt.alignedFreeImpl(memblock);
}
pub export fn _strdup(s: ?[*:0]const u8) callconv(.c) ?[*:0]u8 {
    return crt.strdupImpl(s);
}
pub export fn _wcsdup(s: ?[*:0]const u16) callconv(.c) ?[*:0]u16 {
    return crt.wcsdupImpl(s);
}

// ============================================================================
// Memory & String Operations (Narrow + Wide + _s + MB/WC)
// ============================================================================

pub export fn memcpy(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.memcpyImpl(dst, src, n);
}
pub export fn memcpy_s(dst: ?[*]u8, dstsz: usize, src: ?[*]const u8, count: usize) callconv(.c) c_int {
    return crt.memcpySImpl(dst, dstsz, src, count);
}
pub export fn memmove(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.memmoveImpl(dst, src, n);
}
pub export fn memmove_s(dst: ?[*]u8, dstsz: usize, src: ?[*]const u8, count: usize) callconv(.c) c_int {
    return crt.memmoveSImpl(dst, dstsz, src, count);
}
pub export fn memset(dst: [*]u8, ch: c_int, n: usize) callconv(.c) [*]u8 {
    return crt.memsetImpl(dst, ch, n);
}
pub export fn memcmp(a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int {
    return crt.memcmpImpl(a, b, n);
}
pub export fn memchr(s: [*]const u8, ch: c_int, n: usize) callconv(.c) ?[*]const u8 {
    return crt.memchrImpl(s, ch, n);
}
pub export fn _memccpy(dst: [*]u8, src: [*]const u8, ch: c_int, n: usize) callconv(.c) ?[*]u8 {
    return crt.memccpyImpl(dst, src, ch, n);
}

pub export fn strlen(s: [*:0]const u8) callconv(.c) usize {
    return crt.strlenImpl(s);
}
pub export fn strnlen(s: [*]const u8, max_len: usize) callconv(.c) usize {
    return crt.strnlenImpl(s, max_len);
}
pub export fn strcpy(dst: [*]u8, src: [*:0]const u8) callconv(.c) [*]u8 {
    return crt.strcpyImpl(dst, src);
}
pub export fn strcpy_s(dst: ?[*]u8, dstsz: usize, src: ?[*:0]const u8) callconv(.c) c_int {
    return crt.strcpySImpl(dst, dstsz, src);
}
pub export fn strncpy(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.strncpyImpl(dst, src, n);
}
pub export fn strncpy_s(dst: ?[*]u8, dstsz: usize, src: ?[*]const u8, count: usize) callconv(.c) c_int {
    return crt.strncpySImpl(dst, dstsz, src, count);
}
pub export fn strcat(dst: [*:0]u8, src: [*:0]const u8) callconv(.c) [*:0]u8 {
    return crt.strcatImpl(dst, src);
}
pub export fn strcat_s(dst: ?[*]u8, dstsz: usize, src: ?[*:0]const u8) callconv(.c) c_int {
    return crt.strcatSImpl(dst, dstsz, src);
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
pub export fn strchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    return crt.strchrImpl(s, ch);
}
pub export fn strrchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    return crt.strrchrImpl(s, ch);
}
pub export fn strstr(haystack: [*:0]const u8, needle: [*:0]const u8) callconv(.c) ?[*:0]const u8 {
    return crt.strstrImpl(haystack, needle);
}
pub export fn strspn(s: [*:0]const u8, accept: [*:0]const u8) callconv(.c) usize {
    return crt.strspnImpl(s, accept);
}
pub export fn strcspn(s: [*:0]const u8, reject: [*:0]const u8) callconv(.c) usize {
    return crt.strcspnImpl(s, reject);
}
pub export fn strpbrk(s: [*:0]const u8, accept: [*:0]const u8) callconv(.c) ?[*:0]const u8 {
    return crt.strpbrkImpl(s, accept);
}
pub export fn strtok(str: ?[*:0]u8, delim: [*:0]const u8) callconv(.c) ?[*:0]u8 {
    return crt.strtokImpl(str, delim);
}
pub export fn strtok_s(str: ?[*:0]u8, delim: [*:0]const u8, ctx: *?[*:0]u8) callconv(.c) ?[*:0]u8 {
    return crt.strtokSImpl(str, delim, ctx);
}
pub export fn strerror(errnum: c_int) callconv(.c) [*:0]const u8 {
    return crt.strerrorImpl(errnum);
}

pub export fn wcslen(s: [*:0]const u16) callconv(.c) usize {
    return crt.wcslenImpl(s);
}
pub export fn wcsnlen(s: [*]const u16, max_len: usize) callconv(.c) usize {
    return crt.wcsnlenImpl(s, max_len);
}
pub export fn wcscpy(dst: [*]u16, src: [*:0]const u16) callconv(.c) [*]u16 {
    return crt.wcscpyImpl(dst, src);
}
pub export fn wcscpy_s(dst: ?[*]u16, dstsz: usize, src: ?[*:0]const u16) callconv(.c) c_int {
    return crt.wcscpySImpl(dst, dstsz, src);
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
pub export fn _wcsnicmp(a: [*]const u16, b: [*]const u16, n: usize) callconv(.c) c_int {
    return crt.wcsnicmpImpl(a, b, n);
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
pub export fn wcstok_s(str: ?[*:0]u16, delim: [*:0]const u16, ctx: *?[*:0]u16) callconv(.c) ?[*:0]u16 {
    return crt.wcstokSImpl(str, delim, ctx);
}
pub export fn mbstowcs(pwcs: ?[*]u16, s: [*:0]const u8, n: usize) callconv(.c) usize {
    return crt.mbstowcsImpl(pwcs, s, n);
}
pub export fn wcstombs(s: ?[*]u8, pwcs: [*:0]const u16, n: usize) callconv(.c) usize {
    return crt.wcstombsImpl(s, pwcs, n);
}
pub export fn mbtowc(pwc: ?*u16, s: ?[*]const u8, n: usize) callconv(.c) c_int {
    return crt.mbtowcImpl(pwc, s, n);
}
pub export fn wctomb(s: ?[*]u8, wc: u16) callconv(.c) c_int {
    return crt.wctombImpl(s, wc);
}

// ============================================================================
// Formatting, Parsing, Sorting, Searching, Integer Math & PRNG
// ============================================================================

pub export fn vsnprintf(buf: ?[*]u8, cap: usize, fmt: [*:0]const u8, ap_in: crt.CrtVaList) callconv(.c) c_int {
    return crt.vsnprintfC(buf, cap, fmt, ap_in);
}
pub export fn vsprintf(buf: [*]u8, fmt: [*:0]const u8, ap_in: crt.CrtVaList) callconv(.c) c_int {
    return crt.vsprintfC(buf, fmt, ap_in);
}
pub export fn vsscanf(str: [*:0]const u8, fmt: [*:0]const u8, ap_in: crt.CrtVaList) callconv(.c) c_int {
    return crt.vsscanfC(str, fmt, ap_in);
}
pub export fn vprintf(fmt: [*:0]const u8, ap_in: crt.CrtVaList) callconv(.c) c_int {
    return crt.vprintfC(fmt, ap_in);
}
pub export fn vfprintf(stream: ?*crt.CrtFile, fmt: [*:0]const u8, ap_in: crt.CrtVaList) callconv(.c) c_int {
    return crt.vfprintfC(stream, fmt, ap_in);
}
pub export fn vswprintf(buf: ?[*]u16, cap: usize, fmt: [*:0]const u16, ap_in: crt.CrtVaList) callconv(.c) c_int {
    return crt.vsnwprintfC(buf, cap, fmt, ap_in);
}
comptime {
    @export(&crt.snprintfEntry, .{ .name = "snprintf" });
    @export(&crt.snprintfEntry, .{ .name = "_snprintf" });
    @export(&crt.sprintfEntry, .{ .name = "sprintf" });
    @export(&crt.sprintfSEntry, .{ .name = "sprintf_s" });
    @export(&crt.snwprintfEntry, .{ .name = "_snwprintf" });
    @export(&crt.snwprintfEntry, .{ .name = "swprintf" });
    @export(&crt.sscanfEntry, .{ .name = "sscanf" });
    @export(&crt.printfEntry, .{ .name = "printf" });
    @export(&crt.fprintfEntry, .{ .name = "fprintf" });
}
pub export fn puts(s: ?[*:0]const u8) callconv(.c) c_int {
    return crt.putsImpl(s);
}
pub export fn putchar(ch: c_int) callconv(.c) c_int {
    return crt.fputcImpl(ch, crt.acrtIobFuncImpl(1));
}
pub export fn getchar() callconv(.c) c_int {
    return crt.fgetcImpl(crt.acrtIobFuncImpl(0));
}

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
pub export fn strtod(s: [*:0]const u8, endptr: ?*?[*:0]const u8) callconv(.c) f64 {
    return crt.strtodImpl(s, endptr);
}
pub export fn strtof(s: [*:0]const u8, endptr: ?*?[*:0]const u8) callconv(.c) f32 {
    return crt.strtofImpl(s, endptr);
}
pub export fn wcstol(s: [*:0]const u16, endptr: ?*?[*:0]const u16, base: c_int) callconv(.c) c_long {
    return crt.wcstolImpl(s, endptr, base);
}
pub export fn wcstoul(s: [*:0]const u16, endptr: ?*?[*:0]const u16, base: c_int) callconv(.c) c_ulong {
    return crt.wcstoulImpl(s, endptr, base);
}
pub export fn wcstod(s: [*:0]const u16, endptr: ?*?[*:0]const u16) callconv(.c) f64 {
    return crt.wcstodImpl(s, endptr);
}
pub export fn _itoa(val: c_int, buf: [*]u8, radix: c_int) callconv(.c) [*]u8 {
    return crt.itoaImpl(val, buf, radix);
}
pub export fn _ltoa(val: c_long, buf: [*]u8, radix: c_int) callconv(.c) [*]u8 {
    return crt.ltoaImpl(val, buf, radix);
}
pub export fn _i64toa(val: i64, buf: [*]u8, radix: c_int) callconv(.c) [*]u8 {
    return crt.i64toaImpl(val, buf, radix);
}
pub export fn _ui64toa(val: u64, buf: [*]u8, radix: c_int) callconv(.c) [*]u8 {
    return crt.ui64toaImpl(val, buf, radix);
}
pub export fn _itow(val: c_int, buf: [*]u16, radix: c_int) callconv(.c) [*]u16 {
    return crt.itowImpl(val, buf, radix);
}

pub export fn qsort(base: ?*anyopaque, nmemb: usize, size: usize, compar: crt.QSortCmp) callconv(.c) void {
    crt.qsortImpl(base, nmemb, size, compar);
}
pub export fn qsort_s(base: ?*anyopaque, nmemb: usize, size: usize, compar: crt.QSortSCmp, ctx: ?*anyopaque) callconv(.c) void {
    crt.qsortSImpl(base, nmemb, size, compar, ctx);
}
pub export fn bsearch(key: ?*const anyopaque, base: ?*const anyopaque, nmemb: usize, size: usize, compar: crt.QSortCmp) callconv(.c) ?*anyopaque {
    return crt.bsearchImpl(key, base, nmemb, size, compar);
}
pub export fn bsearch_s(key: ?*const anyopaque, base: ?*const anyopaque, nmemb: usize, size: usize, compar: crt.QSortSCmp, ctx: ?*anyopaque) callconv(.c) ?*anyopaque {
    return crt.bsearchSImpl(key, base, nmemb, size, compar, ctx);
}

pub export fn abs(x: c_int) callconv(.c) c_int {
    return crt.absImpl(x);
}
pub export fn labs(x: c_long) callconv(.c) c_long {
    return crt.labsImpl(x);
}
pub export fn llabs(x: i64) callconv(.c) i64 {
    return crt.llabsImpl(x);
}
pub export fn div(numer: c_int, denom: c_int) callconv(.c) crt.DivT {
    return crt.divImpl(numer, denom);
}
pub export fn ldiv(numer: c_long, denom: c_long) callconv(.c) crt.LDivT {
    return crt.ldivImpl(numer, denom);
}
pub export fn lldiv(numer: i64, denom: i64) callconv(.c) crt.LLDivT {
    return crt.lldivImpl(numer, denom);
}
pub export fn srand(seed: c_uint) callconv(.c) void {
    crt.srandImpl(seed);
}
pub export fn rand() callconv(.c) c_int {
    return crt.randImpl();
}
pub export fn rand_s(out: ?*c_uint) callconv(.c) c_int {
    return crt.randSImpl(out);
}

// ============================================================================
// Buffered FILE* Streams & Low-Level FD Table
// ============================================================================

pub export fn __acrt_iob_func(idx: c_uint) callconv(.c) ?*crt.CrtFile {
    return crt.acrtIobFuncImpl(idx);
}
pub export fn fopen(path: ?[*:0]const u8, mode: ?[*:0]const u8) callconv(.c) ?*crt.CrtFile {
    return crt.fopenImpl(path, mode);
}
pub export fn fopen_s(out: ?*?*crt.CrtFile, path: ?[*:0]const u8, mode: ?[*:0]const u8) callconv(.c) c_int {
    return crt.fopenSImpl(out, path, mode);
}
pub export fn _wfopen(path: ?[*:0]const u16, mode: ?[*:0]const u16) callconv(.c) ?*crt.CrtFile {
    return crt.wfopenImpl(path, mode);
}
pub export fn fclose(stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.fcloseImpl(stream);
}
pub export fn fread(ptr: ?*anyopaque, size: usize, nmemb: usize, stream: ?*crt.CrtFile) callconv(.c) usize {
    return crt.freadImpl(ptr, size, nmemb, stream);
}
pub export fn fwrite(ptr: ?*const anyopaque, size: usize, nmemb: usize, stream: ?*crt.CrtFile) callconv(.c) usize {
    return crt.fwriteImpl(ptr, size, nmemb, stream);
}
pub export fn fseek(stream: ?*crt.CrtFile, offset: c_long, origin: c_int) callconv(.c) c_int {
    return crt.fseekImpl(stream, offset, origin);
}
pub export fn _fseeki64(stream: ?*crt.CrtFile, offset: i64, origin: c_int) callconv(.c) c_int {
    return crt.fseeki64Impl(stream, offset, origin);
}
pub export fn ftell(stream: ?*crt.CrtFile) callconv(.c) c_long {
    return crt.ftellImpl(stream);
}
pub export fn _ftelli64(stream: ?*crt.CrtFile) callconv(.c) i64 {
    return crt.ftelli64Impl(stream);
}
pub export fn rewind(stream: ?*crt.CrtFile) callconv(.c) void {
    crt.rewindImpl(stream);
}
pub export fn fflush(stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.fflushImpl(stream);
}
pub export fn feof(stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.feofImpl(stream);
}
pub export fn ferror(stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.ferrorImpl(stream);
}
pub export fn clearerr(stream: ?*crt.CrtFile) callconv(.c) void {
    crt.clearerrImpl(stream);
}
pub export fn fgetc(stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.fgetcImpl(stream);
}
pub export fn fputc(ch: c_int, stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.fputcImpl(ch, stream);
}
pub export fn ungetc(ch: c_int, stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.ungetcImpl(ch, stream);
}
pub export fn fgets(buf: ?[*]u8, n: c_int, stream: ?*crt.CrtFile) callconv(.c) ?[*]u8 {
    return crt.fgetsImpl(buf, n, stream);
}
pub export fn fputs(s: ?[*:0]const u8, stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.fputsImpl(s, stream);
}
pub export fn setvbuf(stream: ?*crt.CrtFile, buf: ?[*]u8, mode: c_int, size: usize) callconv(.c) c_int {
    return crt.setvbufImpl(stream, buf, mode, size);
}
pub export fn tmpfile() callconv(.c) ?*crt.CrtFile {
    return crt.tmpfileImpl();
}

pub export fn _open(path: [*:0]const u8, oflags: c_int, pmode: c_int) callconv(.c) c_int {
    return crt.openImpl(path, oflags, pmode);
}
pub export fn _close(fd: c_int) callconv(.c) c_int {
    return crt.closeImpl(fd);
}
pub export fn _read(fd: c_int, buf: ?*anyopaque, count: c_uint) callconv(.c) c_int {
    return crt.readImpl(fd, buf, count);
}
pub export fn _write(fd: c_int, buf: ?*const anyopaque, count: c_uint) callconv(.c) c_int {
    return crt.writeImpl(fd, buf, count);
}
pub export fn _lseek(fd: c_int, offset: c_long, origin: c_int) callconv(.c) c_long {
    return crt.lseekImpl(fd, offset, origin);
}
pub export fn _lseeki64(fd: c_int, offset: i64, origin: c_int) callconv(.c) i64 {
    return crt.lseek64Impl(fd, offset, origin);
}
pub export fn _eof(fd: c_int) callconv(.c) c_int {
    return crt.eofFdImpl(fd);
}
pub export fn _fileno(stream: ?*crt.CrtFile) callconv(.c) c_int {
    return crt.filenoImpl(stream);
}
pub export fn _isatty(fd: c_int) callconv(.c) c_int {
    return crt.isattyImpl(fd);
}
pub export fn _dup(fd: c_int) callconv(.c) c_int {
    return crt.dupImpl(fd);
}
pub export fn _stat64(path: [*:0]const u8, st: ?*crt.Stat64) callconv(.c) c_int {
    return crt.stat64Impl(path, st);
}
pub export fn _fstat64(fd: c_int, st: ?*crt.Stat64) callconv(.c) c_int {
    return crt.fstat64Impl(fd, st);
}

// ============================================================================
// IEEE-754 Math Suite (f64 & f32)
// ============================================================================

pub export fn sin(x: f64) callconv(.c) f64 {
    return crt.sinImpl(x);
}
pub export fn sinf(x: f32) callconv(.c) f32 {
    return crt.sinfImpl(x);
}
pub export fn cos(x: f64) callconv(.c) f64 {
    return crt.cosImpl(x);
}
pub export fn cosf(x: f32) callconv(.c) f32 {
    return crt.cosfImpl(x);
}
pub export fn tan(x: f64) callconv(.c) f64 {
    return crt.tanImpl(x);
}
pub export fn tanf(x: f32) callconv(.c) f32 {
    return crt.tanfImpl(x);
}
pub export fn asin(x: f64) callconv(.c) f64 {
    return crt.asinImpl(x);
}
pub export fn asinf(x: f32) callconv(.c) f32 {
    return crt.asinfImpl(x);
}
pub export fn acos(x: f64) callconv(.c) f64 {
    return crt.acosImpl(x);
}
pub export fn acosf(x: f32) callconv(.c) f32 {
    return crt.acosfImpl(x);
}
pub export fn atan(x: f64) callconv(.c) f64 {
    return crt.atanImpl(x);
}
pub export fn atanf(x: f32) callconv(.c) f32 {
    return crt.atanfImpl(x);
}
pub export fn atan2(y: f64, x: f64) callconv(.c) f64 {
    return crt.atan2Impl(y, x);
}
pub export fn atan2f(y: f32, x: f32) callconv(.c) f32 {
    return crt.atan2fImpl(y, x);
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
pub export fn exp(x: f64) callconv(.c) f64 {
    return crt.expImpl(x);
}
pub export fn expf(x: f32) callconv(.c) f32 {
    return crt.expfImpl(x);
}
pub export fn exp2(x: f64) callconv(.c) f64 {
    return crt.exp2Impl(x);
}
pub export fn expm1(x: f64) callconv(.c) f64 {
    return crt.expm1Impl(x);
}
pub export fn log(x: f64) callconv(.c) f64 {
    return crt.logImpl(x);
}
pub export fn logf(x: f32) callconv(.c) f32 {
    return crt.logfImpl(x);
}
pub export fn log10(x: f64) callconv(.c) f64 {
    return crt.log10Impl(x);
}
pub export fn log10f(x: f32) callconv(.c) f32 {
    return crt.log10fImpl(x);
}
pub export fn log2(x: f64) callconv(.c) f64 {
    return crt.log2Impl(x);
}
pub export fn log1p(x: f64) callconv(.c) f64 {
    return crt.log1pImpl(x);
}
pub export fn pow(x: f64, y: f64) callconv(.c) f64 {
    return crt.powImpl(x, y);
}
pub export fn powf(x: f32, y: f32) callconv(.c) f32 {
    return crt.powfImpl(x, y);
}
pub export fn sqrt(x: f64) callconv(.c) f64 {
    return crt.sqrtImpl(x);
}
pub export fn sqrtf(x: f32) callconv(.c) f32 {
    return crt.sqrtfImpl(x);
}
pub export fn cbrt(x: f64) callconv(.c) f64 {
    return crt.cbrtImpl(x);
}
pub export fn hypot(x: f64, y: f64) callconv(.c) f64 {
    return crt.hypotImpl(x, y);
}
pub export fn hypotf(x: f32, y: f32) callconv(.c) f32 {
    return crt.hypotfImpl(x, y);
}
pub export fn fabs(x: f64) callconv(.c) f64 {
    return crt.fabsImpl(x);
}
pub export fn fabsf(x: f32) callconv(.c) f32 {
    return crt.fabsfImpl(x);
}
pub export fn ceil(x: f64) callconv(.c) f64 {
    return crt.ceilImpl(x);
}
pub export fn ceilf(x: f32) callconv(.c) f32 {
    return crt.ceilfImpl(x);
}
pub export fn floor(x: f64) callconv(.c) f64 {
    return crt.floorImpl(x);
}
pub export fn floorf(x: f32) callconv(.c) f32 {
    return crt.floorfImpl(x);
}
pub export fn trunc(x: f64) callconv(.c) f64 {
    return crt.truncImpl(x);
}
pub export fn truncf(x: f32) callconv(.c) f32 {
    return crt.truncfImpl(x);
}
pub export fn round(x: f64) callconv(.c) f64 {
    return crt.roundImpl(x);
}
pub export fn roundf(x: f32) callconv(.c) f32 {
    return crt.roundfImpl(x);
}
pub export fn rint(x: f64) callconv(.c) f64 {
    return crt.rintImpl(x);
}
pub export fn nearbyint(x: f64) callconv(.c) f64 {
    return crt.nearbyintImpl(x);
}
pub export fn fmod(x: f64, y: f64) callconv(.c) f64 {
    return crt.fmodImpl(x, y);
}
pub export fn fmodf(x: f32, y: f32) callconv(.c) f32 {
    return crt.fmodfImpl(x, y);
}
pub export fn remainder(x: f64, y: f64) callconv(.c) f64 {
    return crt.remainderImpl(x, y);
}
pub export fn copysign(x: f64, y: f64) callconv(.c) f64 {
    return crt.copysignImpl(x, y);
}
pub export fn ldexp(x: f64, exp_v: c_int) callconv(.c) f64 {
    return crt.ldexpImpl(x, exp_v);
}
pub export fn ldexpf(x: f32, exp_v: c_int) callconv(.c) f32 {
    return crt.ldexpfImpl(x, exp_v);
}
pub export fn frexp(x: f64, exp_out: *c_int) callconv(.c) f64 {
    return crt.frexpImpl(x, exp_out);
}
pub export fn frexpf(x: f32, exp_out: *c_int) callconv(.c) f32 {
    return crt.frexpfImpl(x, exp_out);
}
pub export fn modf(x: f64, iptr: *f64) callconv(.c) f64 {
    return crt.modfImpl(x, iptr);
}
pub export fn modff(x: f32, iptr: *f32) callconv(.c) f32 {
    return crt.modffImpl(x, iptr);
}
pub export fn fma(x: f64, y: f64, z: f64) callconv(.c) f64 {
    return crt.fmaImpl(x, y, z);
}
pub export fn fmaf(x: f32, y: f32, z: f32) callconv(.c) f32 {
    return crt.fmafImpl(x, y, z);
}
pub export fn fmin(x: f64, y: f64) callconv(.c) f64 {
    return crt.fminImpl(x, y);
}
pub export fn fmax(x: f64, y: f64) callconv(.c) f64 {
    return crt.fmaxImpl(x, y);
}
pub export fn fdim(x: f64, y: f64) callconv(.c) f64 {
    return crt.fdimImpl(x, y);
}
pub export fn scalbn(x: f64, n: c_int) callconv(.c) f64 {
    return crt.scalbnImpl(x, n);
}
pub export fn ilogb(x: f64) callconv(.c) c_int {
    return crt.ilogbImpl(x);
}
pub export fn logb(x: f64) callconv(.c) f64 {
    return crt.logbImpl(x);
}
pub export fn erf(x: f64) callconv(.c) f64 {
    return crt.erfImpl(x);
}
pub export fn erfc(x: f64) callconv(.c) f64 {
    return crt.erfcImpl(x);
}
pub export fn tgamma(x: f64) callconv(.c) f64 {
    return crt.tgammaImpl(x);
}
pub export fn lgamma(x: f64) callconv(.c) f64 {
    return crt.lgammaImpl(x);
}
pub export fn _isnan(x: f64) callconv(.c) c_int {
    return crt.isnanImpl(x);
}
pub export fn _finite(x: f64) callconv(.c) c_int {
    return crt.finiteImpl(x);
}
pub export fn _fpclass(x: f64) callconv(.c) c_int {
    return crt.fpclassImpl(x);
}
pub export fn cabs(z: crt.Complex64) callconv(.c) f64 {
    return crt.cabsImpl(z);
}
pub export fn _cabs(z: crt.Complex64) callconv(.c) f64 {
    return crt.cabsImpl(z);
}
pub export fn cabsf(z: crt.Complex32) callconv(.c) f32 {
    return crt.cabsfImpl(z);
}

// ============================================================================
// Time, Locale & ctype
// ============================================================================

pub export fn time(out: ?*i64) callconv(.c) i64 {
    return crt.time64Impl(out);
}
pub export fn _time64(out: ?*i64) callconv(.c) i64 {
    return crt.time64Impl(out);
}
pub export fn clock() callconv(.c) c_long {
    return crt.clockImpl();
}
pub export fn difftime(t1: i64, t0: i64) callconv(.c) f64 {
    return crt.difftimeImpl(t1, t0);
}
pub export fn gmtime(tptr: ?*const i64) callconv(.c) ?*crt.Tm {
    return crt.gmtime64Impl(tptr);
}
pub export fn _gmtime64(tptr: ?*const i64) callconv(.c) ?*crt.Tm {
    return crt.gmtime64Impl(tptr);
}
pub export fn _gmtime64_s(out: ?*crt.Tm, tptr: ?*const i64) callconv(.c) c_int {
    return crt.gmtime64SImpl(out, tptr);
}
pub export fn localtime(tptr: ?*const i64) callconv(.c) ?*crt.Tm {
    return crt.localtime64Impl(tptr);
}
pub export fn _localtime64(tptr: ?*const i64) callconv(.c) ?*crt.Tm {
    return crt.localtime64Impl(tptr);
}
pub export fn _localtime64_s(out: ?*crt.Tm, tptr: ?*const i64) callconv(.c) c_int {
    return crt.localtime64SImpl(out, tptr);
}
pub export fn mktime(tm: ?*crt.Tm) callconv(.c) i64 {
    return crt.mktime64Impl(tm);
}
pub export fn _mktime64(tm: ?*crt.Tm) callconv(.c) i64 {
    return crt.mktime64Impl(tm);
}
pub export fn strftime(dst: [*]u8, max_len: usize, fmt: [*:0]const u8, tm: *const crt.Tm) callconv(.c) usize {
    return crt.strftimeImpl(dst, max_len, fmt, tm);
}
pub export fn setlocale(category: c_int, locale: ?[*:0]const u8) callconv(.c) ?[*:0]const u8 {
    return crt.setlocaleImpl(category, locale);
}
pub export fn localeconv() callconv(.c) *crt.LConv {
    return crt.localeconvImpl();
}

pub export fn isalpha(c: c_int) callconv(.c) c_int {
    return crt.isalphaImpl(c);
}
pub export fn isupper(c: c_int) callconv(.c) c_int {
    return crt.isupperImpl(c);
}
pub export fn islower(c: c_int) callconv(.c) c_int {
    return crt.islowerImpl(c);
}
pub export fn isdigit(c: c_int) callconv(.c) c_int {
    return crt.isdigitImpl(c);
}
pub export fn isxdigit(c: c_int) callconv(.c) c_int {
    return crt.isxdigitImpl(c);
}
pub export fn isalnum(c: c_int) callconv(.c) c_int {
    return crt.isalnumImpl(c);
}
pub export fn isspace(c: c_int) callconv(.c) c_int {
    return crt.isspaceImpl(c);
}
pub export fn isblank(c: c_int) callconv(.c) c_int {
    return crt.isblankImpl(c);
}
pub export fn ispunct(c: c_int) callconv(.c) c_int {
    return crt.ispunctImpl(c);
}
pub export fn isprint(c: c_int) callconv(.c) c_int {
    return crt.isprintImpl(c);
}
pub export fn isgraph(c: c_int) callconv(.c) c_int {
    return crt.isgraphImpl(c);
}
pub export fn iscntrl(c: c_int) callconv(.c) c_int {
    return crt.iscntrlImpl(c);
}
pub export fn isascii(c: c_int) callconv(.c) c_int {
    return crt.isasciiImpl(c);
}
pub export fn tolower(c: c_int) callconv(.c) c_int {
    return crt.tolowerImpl(c);
}
pub export fn toupper(c: c_int) callconv(.c) c_int {
    return crt.toupperImpl(c);
}
pub export fn iswalpha(c: u16) callconv(.c) c_int {
    return crt.iswalphaImpl(c);
}
pub export fn iswupper(c: u16) callconv(.c) c_int {
    return crt.iswupperImpl(c);
}
pub export fn iswlower(c: u16) callconv(.c) c_int {
    return crt.iswlowerImpl(c);
}
pub export fn iswdigit(c: u16) callconv(.c) c_int {
    return crt.iswdigitImpl(c);
}
pub export fn iswxdigit(c: u16) callconv(.c) c_int {
    return crt.iswxdigitImpl(c);
}
pub export fn iswalnum(c: u16) callconv(.c) c_int {
    return crt.iswalnumImpl(c);
}
pub export fn iswspace(c: u16) callconv(.c) c_int {
    return crt.iswspaceImpl(c);
}
pub export fn iswblank(c: u16) callconv(.c) c_int {
    return crt.iswblankImpl(c);
}
pub export fn iswpunct(c: u16) callconv(.c) c_int {
    return crt.iswpunctImpl(c);
}
pub export fn iswprint(c: u16) callconv(.c) c_int {
    return crt.iswprintImpl(c);
}
pub export fn iswgraph(c: u16) callconv(.c) c_int {
    return crt.iswgraphImpl(c);
}
pub export fn iswcntrl(c: u16) callconv(.c) c_int {
    return crt.iswcntrlImpl(c);
}
pub export fn towlower(c: u16) callconv(.c) u16 {
    return crt.towlowerImpl(c);
}
pub export fn towupper(c: u16) callconv(.c) u16 {
    return crt.towupperImpl(c);
}

// ============================================================================
// setjmp / longjmp & Runtime Control
// ============================================================================

comptime {
    @export(&crt.setjmpNaked, .{ .name = "_setjmp" });
    @export(&crt.setjmpNaked, .{ .name = "setjmp" });
    @export(&crt.longjmpNaked, .{ .name = "longjmp" });
}

pub export fn _errno() callconv(.c) *c_int {
    return crt.errnoPtr();
}
pub export fn _doserrno() callconv(.c) *u32 {
    return crt.doserrnoPtr();
}
pub export fn _set_errno(val: c_int) callconv(.c) c_int {
    return crt.setErrno(val);
}
pub export fn _get_errno(out: ?*c_int) callconv(.c) c_int {
    return crt.getErrno(out);
}
pub export fn _initterm(start: [*]const ?crt.InitFn, end: [*]const ?crt.InitFn) callconv(.c) void {
    crt.inittermImpl(start, end);
}
pub export fn _initterm_e(start: [*]const ?crt.InitEFn, end: [*]const ?crt.InitEFn) callconv(.c) c_int {
    return crt.inittermEImpl(start, end);
}
pub export fn _onexit(func: ?crt.OnexitFn) callconv(.c) ?crt.OnexitFn {
    return crt.onexitImpl(func);
}
pub export fn atexit(func: ?crt.AtexitFn) callconv(.c) c_int {
    return crt.atexitImpl(func);
}
pub export fn signal(sig: c_int, handler: usize) callconv(.c) usize {
    return crt.signalImpl(sig, handler);
}
pub export fn raise(sig: c_int) callconv(.c) c_int {
    return crt.raiseImpl(sig);
}
pub export fn _controlfp(new_val: c_uint, mask: c_uint) callconv(.c) c_uint {
    return crt.controlfpImpl(new_val, mask);
}
pub export fn _controlfp_s(cur: ?*c_uint, new_val: c_uint, mask: c_uint) callconv(.c) c_int {
    return crt.controlfpSImpl(cur, new_val, mask);
}
pub export fn _clearfp() callconv(.c) c_uint {
    return crt.clearfpImpl();
}
pub export fn _statusfp() callconv(.c) c_uint {
    return crt.statusfpImpl();
}
pub export fn _beginthreadex(
    sec: ?*anyopaque,
    stack_size: c_uint,
    start_address: ?crt.ThreadStartRoutine,
    arglist: ?*anyopaque,
    initflag: c_uint,
    thrdaddr: ?*c_uint,
) callconv(.c) usize {
    return crt.beginthreadexImpl(sec, stack_size, start_address, arglist, initflag, thrdaddr);
}
pub export fn _endthreadex(retval: c_uint) callconv(.c) void {
    crt.endthreadexImpl(retval);
}

// ============================================================================
// UCRT-Specific Exports (onexit tables, argv/env, __stdio_common_*, _o_*)
// ============================================================================

pub export fn _initialize_onexit_table(table: ?*crt.OnexitTable) callconv(.c) c_int {
    return crt.initializeOnexitTableImpl(table);
}
pub export fn _register_onexit_function(table: ?*crt.OnexitTable, func: ?crt.OnexitFn) callconv(.c) c_int {
    return crt.registerOnexitFunctionImpl(table, func);
}
pub export fn _execute_onexit_table(table: ?*crt.OnexitTable) callconv(.c) c_int {
    return crt.executeOnexitTableImpl(table);
}

pub export fn _configure_narrow_argv(mode: c_int) callconv(.c) c_int {
    return crt.configureNarrowArgvImpl(mode);
}
pub export fn _configure_wide_argv(mode: c_int) callconv(.c) c_int {
    return crt.configureWideArgvImpl(mode);
}
pub export fn _get_initial_narrow_environment() callconv(.c) [*]?[*:0]const u8 {
    return crt.getInitialNarrowEnvImpl();
}
pub export fn _get_initial_wide_environment() callconv(.c) [*]?[*:0]const u16 {
    return crt.getInitialWideEnvImpl();
}
pub export fn __p___argc() callconv(.c) *c_int {
    return crt.argcPtr();
}
pub export fn __p___argv() callconv(.c) *[*]?[*:0]const u8 {
    return crt.argvPtr();
}
pub export fn __p___wargv() callconv(.c) *[*]?[*:0]const u16 {
    return crt.wargvPtr();
}

pub export fn __stdio_common_vsprintf(
    options: u64,
    buf: ?[*]u8,
    buf_count: usize,
    fmt: [*:0]const u8,
    locale: ?*anyopaque,
    arglist: crt.CrtVaList,
) callconv(.c) c_int {
    _ = options;
    _ = locale;
    return crt.vsnprintfC(buf, buf_count, fmt, arglist);
}

pub export fn __stdio_common_vswprintf(
    options: u64,
    buf: ?[*]u16,
    buf_count: usize,
    fmt: [*:0]const u16,
    locale: ?*anyopaque,
    arglist: crt.CrtVaList,
) callconv(.c) c_int {
    _ = options;
    _ = locale;
    return crt.vsnwprintfC(buf, buf_count, fmt, arglist);
}

pub export fn __stdio_common_vsscanf(
    options: u64,
    buf: [*:0]const u8,
    buf_count: usize,
    fmt: [*:0]const u8,
    locale: ?*anyopaque,
    arglist: crt.CrtVaList,
) callconv(.c) c_int {
    _ = options;
    _ = buf_count;
    _ = locale;
    return crt.vsscanfC(buf, fmt, arglist);
}

pub export fn __stdio_common_vfprintf(
    options: u64,
    stream: ?*crt.CrtFile,
    fmt: [*:0]const u8,
    locale: ?*anyopaque,
    arglist: crt.CrtVaList,
) callconv(.c) c_int {
    _ = options;
    _ = locale;
    return crt.vfprintfC(stream, fmt, arglist);
}

pub export fn _o_malloc(size: usize) callconv(.c) ?*anyopaque {
    return crt.mallocImpl(size);
}
pub export fn _o_calloc(nmemb: usize, size: usize) callconv(.c) ?*anyopaque {
    return crt.callocImpl(nmemb, size);
}
pub export fn _o_realloc(ptr: ?*anyopaque, new_size: usize) callconv(.c) ?*anyopaque {
    return crt.reallocImpl(ptr, new_size);
}
pub export fn _o_free(ptr: ?*anyopaque) callconv(.c) void {
    crt.freeImpl(ptr);
}
pub export fn _o_sin(x: f64) callconv(.c) f64 {
    return crt.sinImpl(x);
}
pub export fn _o_cos(x: f64) callconv(.c) f64 {
    return crt.cosImpl(x);
}
pub export fn _o_sqrt(x: f64) callconv(.c) f64 {
    return crt.sqrtImpl(x);
}
pub export fn _o_fabs(x: f64) callconv(.c) f64 {
    return crt.fabsImpl(x);
}
pub export fn _o_floor(x: f64) callconv(.c) f64 {
    return crt.floorImpl(x);
}
pub export fn _o_ceil(x: f64) callconv(.c) f64 {
    return crt.ceilImpl(x);
}
pub export fn _o_pow(x: f64, y: f64) callconv(.c) f64 {
    return crt.powImpl(x, y);
}
pub export fn _o_exp(x: f64) callconv(.c) f64 {
    return crt.expImpl(x);
}
pub export fn _o_log(x: f64) callconv(.c) f64 {
    return crt.logImpl(x);
}
pub export fn _o_qsort(base: ?*anyopaque, nmemb: usize, size: usize, compar: crt.QSortCmp) callconv(.c) void {
    crt.qsortImpl(base, nmemb, size, compar);
}
pub export fn _o_bsearch(key: ?*const anyopaque, base: ?*const anyopaque, nmemb: usize, size: usize, compar: crt.QSortCmp) callconv(.c) ?*anyopaque {
    return crt.bsearchImpl(key, base, nmemb, size, compar);
}

// ============================================================================
// Tests
// ============================================================================

fn testUcrtStdioCommonHelper(buf: [*]u8, cap: usize, fmt: [*:0]const u8, ...) callconv(.c) c_int {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    return __stdio_common_vsprintf(0, buf, cap, fmt, null, ap);
}

test "Vodka PE ucrtbase exports and _errno" {
    try std.testing.expectEqual(@as(usize, 8), strlen("ucrtbase"));
    _errno().* = 13;
    try std.testing.expectEqual(@as(c_int, 13), _errno().*);
}

test "Vodka PE ucrtbase Phase 3 UCRT-specific exports" {
    try std.testing.expect(__acrt_iob_func(0) != null);
    try std.testing.expect(__acrt_iob_func(1) != null);
    try std.testing.expect(__acrt_iob_func(2) != null);
    try std.testing.expect(__acrt_iob_func(3) == null);

    try std.testing.expectEqual(@as(c_int, 0), _configure_narrow_argv(1));
    try std.testing.expectEqual(@as(c_int, 0), _configure_wide_argv(1));
    try std.testing.expect(_get_initial_narrow_environment()[0] != null);
    try std.testing.expect(_get_initial_wide_environment()[0] != null);

    const p = _o_malloc(32) orelse return error.OutOfMemory;
    _o_free(p);
    try std.testing.expectApproxEqAbs(@as(f64, 4.0), _o_sqrt(16.0), 1e-14);

    var out: [64]u8 = @splat(0);
    const n = testUcrtStdioCommonHelper(&out, out.len, "UCRT=%d %.1f", @as(c_int, 10), @as(f64, 2.5));
    try std.testing.expectEqualStrings("UCRT=10 2.5", out[0..@intCast(n)]);
}
