// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcp100.dll — Visual C++ 10.0 (2010) Standard C++ Library runtime.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 1000;
}

// Locale, Ctype, Collation & Multibyte
pub export fn _Getctype() callconv(.c) core.CtypeVec {
    return core.getCtype();
}
pub export fn _Getcvt() callconv(.c) core.CvtVec {
    return core.getCvt();
}
pub export fn _Getcoll() callconv(.c) core.CollVec {
    return core.getColl();
}
pub export fn _Getwctype(ch: u16, tbl: ?*const core.CtypeVec) callconv(.c) i16 {
    return core.getWctype(ch, tbl);
}
pub export fn _Getwctypes(first: ?[*]const u16, last: ?[*]const u16, dest: ?[*]i16, tbl: ?*const core.CtypeVec) callconv(.c) ?[*]const u16 {
    return core.getWctypes(first, last, dest, tbl);
}
pub export fn _Tolower(ch: c_int, tbl: ?*const core.CtypeVec) callconv(.c) c_int {
    return core.tolowerChar(ch, tbl);
}
pub export fn _Toupper(ch: c_int, tbl: ?*const core.CtypeVec) callconv(.c) c_int {
    return core.toupperChar(ch, tbl);
}
pub export fn _Towlower(ch: u16, tbl: ?*const core.CtypeVec) callconv(.c) u16 {
    return core.towlowerChar(ch, tbl);
}
pub export fn _Towupper(ch: u16, tbl: ?*const core.CtypeVec) callconv(.c) u16 {
    return core.towupperChar(ch, tbl);
}
pub export fn _Strcoll(first1: ?[*]const u8, last1: ?[*]const u8, first2: ?[*]const u8, last2: ?[*]const u8, coll: ?*const core.CollVec) callconv(.c) c_int {
    return core.strcollRange(first1, last1, first2, last2, coll);
}
pub export fn _Strxfrm(dst_first: ?[*]u8, dst_last: ?[*]u8, src_first: ?[*]const u8, src_last: ?[*]const u8, coll: ?*const core.CollVec) callconv(.c) usize {
    return core.strxfrmRange(dst_first, dst_last, src_first, src_last, coll);
}
pub export fn _Wcscoll(first1: ?[*]const u16, last1: ?[*]const u16, first2: ?[*]const u16, last2: ?[*]const u16, coll: ?*const core.CollVec) callconv(.c) c_int {
    return core.wcscollRange(first1, last1, first2, last2, coll);
}
pub export fn _Wcsxfrm(dst_first: ?[*]u16, dst_last: ?[*]u16, src_first: ?[*]const u16, src_last: ?[*]const u16, coll: ?*const core.CollVec) callconv(.c) usize {
    return core.wcsxfrmRange(dst_first, dst_last, src_first, src_last, coll);
}
pub export fn _Mbrtowc(pwc: ?*u16, s: ?[*]const u8, n: usize, pst: ?*core.MbstateT, cvt: ?*const core.CvtVec) callconv(.c) c_int {
    return core.mbrtowcImpl(pwc, s, n, pst, cvt);
}
pub export fn _Wcrtomb(s: ?[*]u8, wc: u16, pst: ?*core.MbstateT, cvt: ?*const core.CvtVec) callconv(.c) c_int {
    return core.wcrtombImpl(s, wc, pst, cvt);
}

// Numeric Parsing
pub export fn _Stolx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) callconv(.c) i32 {
    return core.stolx(s, endptr, base, perr);
}
pub export fn _Stoulx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) callconv(.c) u32 {
    return core.stoulx(s, endptr, base, perr);
}
pub export fn _Stollx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) callconv(.c) i64 {
    return core.stollx(s, endptr, base, perr);
}
pub export fn _Stoullx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) callconv(.c) u64 {
    return core.stoullx(s, endptr, base, perr);
}
pub export fn _Stodx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, pten: i32, perr: ?*c_int) callconv(.c) f64 {
    return core.stodx(s, endptr, pten, perr);
}
pub export fn _Stofx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, pten: i32, perr: ?*c_int) callconv(.c) f32 {
    return core.stofx(s, endptr, pten, perr);
}
pub export fn _Stoldx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, pten: i32, perr: ?*c_int) callconv(.c) f64 {
    return core.stoldx(s, endptr, pten, perr);
}

// Diagnostics, Error Mapping & Shared Pointer Spinlock
pub export fn _Xlength_error(msg: ?[*:0]const u8) callconv(.c) void {
    core.xLengthError(msg);
}
pub export fn _Xout_of_range(msg: ?[*:0]const u8) callconv(.c) void {
    core.xOutOfRange(msg);
}
pub export fn _Xinvalid_argument(msg: ?[*:0]const u8) callconv(.c) void {
    core.xInvalidArgument(msg);
}
pub export fn _Xbad_alloc() callconv(.c) void {
    core.xBadAlloc();
}
pub export fn _Xbad_function_call() callconv(.c) void {
    core.xBadFunctionCall();
}
pub export fn _Xoverflow_error(msg: ?[*:0]const u8) callconv(.c) void {
    core.xOverflowError(msg);
}
pub export fn _Xruntime_error(msg: ?[*:0]const u8) callconv(.c) void {
    core.xRuntimeError(msg);
}
pub export fn _Xregex_error(code: c_int) callconv(.c) void {
    core.xRegexError(code);
}
pub export fn _Syserror_map(err: c_int) callconv(.c) ?[*:0]const u8 {
    return core.syserrorMap(err);
}
pub export fn _Winerror_map(winerr: c_int) callconv(.c) c_int {
    return core.winerrorMap(winerr);
}
pub export fn _Lock_shared_ptr_spin_lock() callconv(.c) void {
    core.lockSharedPtrSpinLock();
}
pub export fn _Unlock_shared_ptr_spin_lock() callconv(.c) void {
    core.unlockSharedPtrSpinLock();
}
pub export fn _Get_std_stream(which: u32) callconv(.c) *core.IrtStream {
    return core.irtGetStdStream(which);
}

test "msvcp100 STL runtime exports" {
    try std.testing.expectEqual(@as(u32, 1000), VodkaGetStlVersion());
    try std.testing.expectEqual(@as(c_int, 2), _Winerror_map(2));
    _Lock_shared_ptr_spin_lock();
    _Unlock_shared_ptr_spin_lock();
}
