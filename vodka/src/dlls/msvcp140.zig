// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcp140.dll — MSVC 14.x C++ Standard Library runtime.
// Exports threading (_Thrd_*), mutexes (_Mtx_*), condition variables (_Cnd_*),
// monotonic clocks (_Xtime_* / _Query_perf_*), diagnostics (_X* / _Syserror_map /
// _Winerror_map), numeric parsers (_Stolx / _Stodx), locale/ctype/collation,
// shared_ptr spinlock, and std::filesystem runtime helpers.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("cpp/stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 1400;
}

// ============================================================================
// Threading (_Thrd_*)
// ============================================================================

pub export fn _Thrd_id() callconv(.c) core.ThrdId {
    return core.thrdId();
}

pub export fn _Thrd_current() callconv(.c) core.ThrdT {
    return core.thrdCurrent();
}

pub export fn _Thrd_hardware_concurrency() callconv(.c) u32 {
    return core.thrdHardwareConcurrency();
}

pub export fn _Thrd_sleep(xt: ?*const core.Xtime) callconv(.c) void {
    core.thrdSleep(xt);
}

pub export fn _Thrd_yield() callconv(.c) void {
    core.thrdYield();
}

pub export fn _Thrd_equal(a: core.ThrdT, b: core.ThrdT) callconv(.c) c_int {
    return core.thrdEqual(a, b);
}

pub export fn _Thrd_start(thr: ?*core.ThrdT, func: ?core.ThrdStartFn, arg: ?*anyopaque) callconv(.c) c_int {
    return core.thrdStart(thr, func, arg);
}

pub export fn _Thrd_join(thr: core.ThrdT, code: ?*c_int) callconv(.c) c_int {
    return core.thrdJoin(thr, code);
}

pub export fn _Thrd_detach(thr: core.ThrdT) callconv(.c) c_int {
    return core.thrdDetach(thr);
}

// ============================================================================
// Mutexes (_Mtx_*)
// ============================================================================

pub export fn _Mtx_init(mtx_out: ?*core.MtxT, mtype: c_int) callconv(.c) c_int {
    return core.mtxInit(mtx_out, mtype);
}

pub export fn _Mtx_init_in_situ(mtx: core.MtxT, mtype: c_int) callconv(.c) void {
    core.mtxInitInSitu(mtx, mtype);
}

pub export fn _Mtx_destroy(mtx: core.MtxT) callconv(.c) void {
    core.mtxDestroy(mtx);
}

pub export fn _Mtx_destroy_in_situ(mtx: core.MtxT) callconv(.c) void {
    core.mtxDestroyInSitu(mtx);
}

pub export fn _Mtx_lock(mtx: core.MtxT) callconv(.c) c_int {
    return core.mtxLock(mtx);
}

pub export fn _Mtx_trylock(mtx: core.MtxT) callconv(.c) c_int {
    return core.mtxTrylock(mtx);
}

pub export fn _Mtx_timedlock(mtx: core.MtxT, xt: ?*const core.Xtime) callconv(.c) c_int {
    return core.mtxTimedlock(mtx, xt);
}

pub export fn _Mtx_unlock(mtx: core.MtxT) callconv(.c) c_int {
    return core.mtxUnlock(mtx);
}

pub export fn _Mtx_current_owns(mtx: core.MtxT) callconv(.c) c_int {
    return core.mtxCurrentOwns(mtx);
}

pub export fn _Mtx_clear_owner(mtx: core.MtxT) callconv(.c) void {
    core.mtxClearOwner(mtx);
}

pub export fn _Mtx_reset_owner(mtx: core.MtxT) callconv(.c) void {
    core.mtxResetOwner(mtx);
}

pub export fn _Mtx_getconcrtcs(mtx: core.MtxT) callconv(.c) ?*anyopaque {
    return core.mtxGetconcrtcs(mtx);
}

// ============================================================================
// Condition Variables (_Cnd_*)
// ============================================================================

pub export fn _Cnd_init(cnd_out: ?*core.CndT) callconv(.c) c_int {
    return core.cndInit(cnd_out);
}

pub export fn _Cnd_init_in_situ(cnd: core.CndT) callconv(.c) void {
    core.cndInitInSitu(cnd);
}

pub export fn _Cnd_destroy(cnd: core.CndT) callconv(.c) void {
    core.cndDestroy(cnd);
}

pub export fn _Cnd_destroy_in_situ(cnd: core.CndT) callconv(.c) void {
    core.cndDestroyInSitu(cnd);
}

pub export fn _Cnd_wait(cnd: core.CndT, mtx: core.MtxT) callconv(.c) c_int {
    return core.cndWait(cnd, mtx);
}

pub export fn _Cnd_timedwait(cnd: core.CndT, mtx: core.MtxT, xt: ?*const core.Xtime) callconv(.c) c_int {
    return core.cndTimedwait(cnd, mtx, xt);
}

pub export fn _Cnd_signal(cnd: core.CndT) callconv(.c) c_int {
    return core.cndSignal(cnd);
}

pub export fn _Cnd_broadcast(cnd: core.CndT) callconv(.c) c_int {
    return core.cndBroadcast(cnd);
}

pub export fn _Cnd_do_broadcast_at_thread_exit() callconv(.c) void {
    core.cndDoBroadcastAtThreadExit();
}

pub export fn _Cnd_register_at_thread_exit(cnd: core.CndT, mtx: core.MtxT, p: ?*c_int) callconv(.c) void {
    core.cndRegisterAtThreadExit(cnd, mtx, p);
}

pub export fn _Cnd_unregister_at_thread_exit(mtx: core.MtxT) callconv(.c) void {
    core.cndUnregisterAtThreadExit(mtx);
}

// ============================================================================
// Time & Performance Counters (_Xtime_*, _Query_perf_*)
// ============================================================================

pub export fn _Xtime_get_ticks() callconv(.c) i64 {
    return core.xtimeGetTicks();
}

pub export fn xtime_get(xt: ?*core.Xtime, kind: c_int) callconv(.c) c_int {
    return core.xtimeGet(xt, kind);
}

pub export fn _Xtime_diff_to_millis(xt: ?*const core.Xtime) callconv(.c) u32 {
    return core.xtimeDiffToMillis(xt);
}

pub export fn _Xtime_diff_to_millis2(xt1: ?*const core.Xtime, xt2: ?*const core.Xtime) callconv(.c) u32 {
    return core.xtimeDiffToMillis2(xt1, xt2);
}

pub export fn _Query_perf_counter() callconv(.c) i64 {
    return core.queryPerfCounter();
}

pub export fn _Query_perf_frequency() callconv(.c) i64 {
    return core.queryPerfFrequency();
}

// ============================================================================
// Diagnostics & Error Mapping
// ============================================================================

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

pub export fn _XGetLastError() callconv(.c) u32 {
    return core.xGetLastError();
}

pub export fn _Syserror_map(err: c_int) callconv(.c) ?[*:0]const u8 {
    return core.syserrorMap(err);
}

pub export fn _Winerror_map(winerr: c_int) callconv(.c) c_int {
    return core.winerrorMap(winerr);
}

pub export fn _Winerror_message(winerr: u32, buf: ?[*]u8, size: u32) callconv(.c) u32 {
    return core.winerrorMessage(winerr, buf, size);
}

// ============================================================================
// Numeric Parsing (_Stolx, _Stoulx, _Stollx, _Stoullx, _Stodx, _Stofx, _Stoldx)
// ============================================================================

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

// ============================================================================
// Locale, Ctype, Collation, Multibyte & Shared Pointer Spinlock
// ============================================================================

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

pub export fn _Lock_shared_ptr_spin_lock() callconv(.c) void {
    core.lockSharedPtrSpinLock();
}

pub export fn _Unlock_shared_ptr_spin_lock() callconv(.c) void {
    core.unlockSharedPtrSpinLock();
}

// ============================================================================
// std::filesystem Runtime Helpers
// ============================================================================

pub export fn _Current_get(buf: ?[*]u16) callconv(.c) ?[*:0]u16 {
    return core.fsCurrentGet(buf);
}

pub export fn _Current_set(path: ?[*:0]const u16) callconv(.c) c_int {
    return core.fsCurrentSet(path);
}

pub export fn _Stat(path: ?[*:0]const u16, err: ?*c_int) callconv(.c) c_int {
    return core.fsStat(path, err);
}

pub export fn _Lstat(path: ?[*:0]const u16, err: ?*c_int) callconv(.c) c_int {
    return core.fsLstat(path, err);
}

pub export fn _File_size(path: ?[*:0]const u16) callconv(.c) u64 {
    return core.fsFileSize(path);
}

pub export fn _Make_dir(path: ?[*:0]const u16) callconv(.c) c_int {
    return core.fsMakeDir(path);
}

pub export fn _Remove_dir(path: ?[*:0]const u16) callconv(.c) c_int {
    return core.fsRemoveDir(path);
}

pub export fn _Unlink(path: ?[*:0]const u16) callconv(.c) c_int {
    return core.fsUnlink(path);
}

pub export fn _Rename(old_path: ?[*:0]const u16, new_path: ?[*:0]const u16) callconv(.c) c_int {
    return core.fsRename(old_path, new_path);
}

pub export fn _Temp_get(buf: ?[*]u16) callconv(.c) ?[*:0]u16 {
    return core.fsTempGet(buf);
}

pub export fn _Equivalent(p1: ?[*:0]const u16, p2: ?[*:0]const u16) callconv(.c) c_int {
    return core.fsEquivalent(p1, p2);
}

pub export fn _Copy_file(src: ?[*:0]const u16, dst: ?[*:0]const u16) callconv(.c) c_int {
    return core.fsCopyFile(src, dst);
}

pub export fn _Hard_links(path: ?[*:0]const u16) callconv(.c) u64 {
    return core.fsHardLinks(path);
}

pub export fn _Last_write_time(path: ?[*:0]const u16) callconv(.c) i64 {
    return core.fsLastWriteTime(path);
}

pub export fn _Set_last_write_time(path: ?[*:0]const u16, t: i64) callconv(.c) c_int {
    return core.fsSetLastWriteTime(path, t);
}

pub export fn _Statvfs(path: ?[*:0]const u16) callconv(.c) core.SpaceInfo {
    return core.fsStatvfs(path);
}

pub export fn _Open_dir(first_name: ?[*]u16, path: ?[*:0]const u16, err: ?*c_int, ftype: ?*c_int) callconv(.c) ?*anyopaque {
    return core.fsOpenDir(first_name, path, err, ftype);
}

pub export fn _Read_dir(dest: ?[*]u16, handle: ?*anyopaque, ftype: ?*c_int) callconv(.c) ?[*:0]u16 {
    return core.fsReadDir(dest, handle, ftype);
}

pub export fn _Close_dir(handle: ?*anyopaque) callconv(.c) void {
    core.fsCloseDir(handle);
}

// ============================================================================
// Tests
// ============================================================================

test "Vodka PE msvcp140 thread concurrency export" {
    try std.testing.expectEqual(@as(u32, 8), _Thrd_hardware_concurrency());
}

test "msvcp140 mutex, condvar, numeric, locale, error map, and filesystem exports" {
    try std.testing.expectEqual(@as(u32, 1400), VodkaGetStlVersion());
    try std.testing.expect(_Xtime_get_ticks() >= 1_000_000_000);
    try std.testing.expectEqual(@as(i64, 10_000_000), _Query_perf_frequency());

    var mtx: core.MtxT = null;
    try std.testing.expectEqual(core.THRD_SUCCESS, _Mtx_init(&mtx, core.MTX_PLAIN | core.MTX_RECURSIVE));
    try std.testing.expectEqual(core.THRD_SUCCESS, _Mtx_lock(mtx));
    try std.testing.expectEqual(@as(c_int, 1), _Mtx_current_owns(mtx));
    try std.testing.expectEqual(core.THRD_SUCCESS, _Mtx_unlock(mtx));
    _Mtx_destroy(mtx);

    _Lock_shared_ptr_spin_lock();
    _Unlock_shared_ptr_spin_lock();

    try std.testing.expectEqual(@as(c_int, 13), _Winerror_map(5)); // ERROR_ACCESS_DENIED -> EACCES
    var msg_buf: [64]u8 = @splat(0);
    const msg_len = _Winerror_message(2, &msg_buf, 64);
    try std.testing.expect(msg_len > 0);
    try std.testing.expectEqualStrings("no such file or directory", msg_buf[0..msg_len]);

    var perr: c_int = 0;
    try std.testing.expectEqual(@as(i32, 1337), _Stolx("1337", null, 10, &perr));
    try std.testing.expectApproxEqAbs(@as(f64, 2.71828), _Stodx("2.71828", null, 0, &perr), 1e-9);
    try std.testing.expectEqual(@as(c_int, 'a'), _Tolower('A', null));
    try std.testing.expectEqual(@as(c_int, 'Z'), _Toupper('z', null));

    const temp_sub = std.unicode.utf8ToUtf16LeStringLiteral("C:\\Temp\\VodkaSub");
    try std.testing.expectEqual(@as(c_int, 1), _Make_dir(temp_sub));
    var serr: c_int = 0;
    try std.testing.expectEqual(core.FS_TYPE_DIRECTORY, _Stat(temp_sub, &serr));
    try std.testing.expectEqual(@as(c_int, 1), _Remove_dir(temp_sub));
}
