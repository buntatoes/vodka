// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Phase 2: Vodka native Windows PE kernelbase.dll (x86_64, i386, aarch64 Windows PE).
// Clean-room Apache-2.0 Win32 base API backed by core/nt_core.zig and base_impl.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const base = @import("base_impl.zig");
const nt = @import("core/nt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const BOOL = base.BOOL;
pub const DWORD = base.DWORD;
pub const WORD = u16;
pub const WCHAR = base.WCHAR;
pub const PVOID = nt.PVOID;
pub const HANDLE = nt.HANDLE;
pub const SIZE_T = nt.SIZE_T;
pub const ATOM = nt.ATOM;
pub const LCID = nt.LCID;

pub export fn DllMain(_: PVOID, _: u32, _: PVOID) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Core Error, Version, Tick, String & CodePage Conversions
// ============================================================================

pub export fn GetLastError() callconv(win_cc) DWORD {
    return nt.getLastError();
}

pub export fn SetLastError(err: DWORD) callconv(win_cc) void {
    base.setLastError(err);
    nt.setLastError(err);
}

pub export fn GetVersion() callconv(win_cc) DWORD {
    return base.getVersion();
}

pub export fn GetTickCount64() callconv(win_cc) u64 {
    return base.getTickCount64();
}

pub export fn GetTickCount() callconv(win_cc) DWORD {
    return base.getTickCount();
}

pub export fn lstrlenA(s: ?[*:0]const u8) callconv(win_cc) i32 {
    return base.strlenA(s);
}

pub export fn lstrlenW(s: ?[*:0]const WCHAR) callconv(win_cc) i32 {
    return base.strlenW(s);
}

pub export fn lstrcmpA(a: [*:0]const u8, b: [*:0]const u8) callconv(win_cc) i32 {
    return base.strcmpA(a, b);
}

pub export fn lstrcmpW(a: [*:0]const WCHAR, b: [*:0]const WCHAR) callconv(win_cc) i32 {
    return base.strcmpW(a, b);
}

pub export fn lstrcpyA(dst: ?[*]u8, src: ?[*:0]const u8) callconv(win_cc) ?[*]u8 {
    return nt.lstrcpyA(dst, src);
}

pub export fn lstrcpyW(dst: ?[*]WCHAR, src: ?[*:0]const WCHAR) callconv(win_cc) ?[*]WCHAR {
    return nt.lstrcpyW(dst, src);
}

pub export fn lstrcpynA(dst: ?[*]u8, src: ?[*:0]const u8, max_len: i32) callconv(win_cc) ?[*]u8 {
    return nt.lstrcpynA(dst, src, max_len);
}

pub export fn lstrcpynW(dst: ?[*]WCHAR, src: ?[*:0]const WCHAR, max_len: i32) callconv(win_cc) ?[*]WCHAR {
    return nt.lstrcpynW(dst, src, max_len);
}

pub export fn lstrcatA(dst: ?[*]u8, src: ?[*:0]const u8) callconv(win_cc) ?[*]u8 {
    return nt.lstrcatA(dst, src);
}

pub export fn lstrcatW(dst: ?[*]WCHAR, src: ?[*:0]const WCHAR) callconv(win_cc) ?[*]WCHAR {
    return nt.lstrcatW(dst, src);
}

pub export fn lstrcmpiA(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(win_cc) i32 {
    return nt.lstrcmpiA(a, b);
}

pub export fn lstrcmpiW(a: ?[*:0]const WCHAR, b: ?[*:0]const WCHAR) callconv(win_cc) i32 {
    return nt.lstrcmpiW(a, b);
}

pub export fn MultiByteToWideChar(
    cp: u32,
    _: u32,
    src: ?[*]const u8,
    src_len: i32,
    dst: ?[*]WCHAR,
    dst_cap: i32,
) callconv(win_cc) i32 {
    const r = base.multiByteToWideChar(cp, src, src_len, dst, dst_cap);
    if (r == 0) nt.setLastError(base.getLastError());
    return r;
}

pub export fn WideCharToMultiByte(
    _: u32,
    _: u32,
    src: ?[*]const WCHAR,
    src_len: i32,
    dst: ?[*]u8,
    dst_cap: i32,
    _: ?[*:0]const u8,
    _: ?*BOOL,
) callconv(win_cc) i32 {
    const r = base.wideCharToMultiByte(src, src_len, dst, dst_cap);
    if (r == 0) nt.setLastError(base.getLastError());
    return r;
}

// ============================================================================
// Heap, Local & Global Memory Exports
// ============================================================================

pub export fn GetProcessHeap() callconv(win_cc) HANDLE {
    return nt.getProcessHeap();
}

pub export fn HeapCreate(options: DWORD, initial_size: SIZE_T, max_size: SIZE_T) callconv(win_cc) HANDLE {
    return nt.createHeap(options, null, max_size, initial_size, null, null);
}

pub export fn HeapDestroy(heap: HANDLE) callconv(win_cc) BOOL {
    return if (nt.destroyHeap(heap)) 1 else 0;
}

pub export fn HeapAlloc(heap: HANDLE, flags: DWORD, bytes: SIZE_T) callconv(win_cc) PVOID {
    return nt.allocateHeap(heap, flags, bytes);
}

pub export fn HeapReAlloc(heap: HANDLE, flags: DWORD, mem: PVOID, bytes: SIZE_T) callconv(win_cc) PVOID {
    return nt.reAllocateHeap(heap, flags, mem, bytes);
}

pub export fn HeapFree(heap: HANDLE, flags: DWORD, mem: PVOID) callconv(win_cc) BOOL {
    return if (nt.freeHeap(heap, flags, mem)) 1 else 0;
}

pub export fn HeapSize(heap: HANDLE, flags: DWORD, mem: PVOID) callconv(win_cc) SIZE_T {
    return nt.sizeHeap(heap, flags, mem);
}

pub export fn HeapValidate(heap: HANDLE, flags: DWORD, mem: PVOID) callconv(win_cc) BOOL {
    return if (nt.validateHeap(heap, flags, mem)) 1 else 0;
}

pub export fn LocalAlloc(flags: u32, bytes: SIZE_T) callconv(win_cc) HANDLE {
    const hflags: DWORD = if ((flags & 0x0040) != 0) nt.HEAP_ZERO_MEMORY else 0;
    return nt.allocateHeap(nt.getProcessHeap(), hflags, bytes);
}

pub export fn LocalReAlloc(mem: HANDLE, bytes: SIZE_T, flags: u32) callconv(win_cc) HANDLE {
    const hflags: DWORD = if ((flags & 0x0040) != 0) nt.HEAP_ZERO_MEMORY else 0;
    return nt.reAllocateHeap(nt.getProcessHeap(), hflags, mem, bytes);
}

pub export fn LocalFree(mem: HANDLE) callconv(win_cc) HANDLE {
    if (mem == null) return null;
    return if (nt.freeHeap(nt.getProcessHeap(), 0, mem)) null else mem;
}

pub export fn LocalSize(mem: HANDLE) callconv(win_cc) SIZE_T {
    const sz = nt.sizeHeap(nt.getProcessHeap(), 0, mem);
    return if (sz == std.math.maxInt(SIZE_T)) 0 else sz;
}

pub export fn GlobalAlloc(flags: u32, bytes: SIZE_T) callconv(win_cc) HANDLE {
    return LocalAlloc(flags, bytes);
}

pub export fn GlobalReAlloc(mem: HANDLE, bytes: SIZE_T, flags: u32) callconv(win_cc) HANDLE {
    return LocalReAlloc(mem, bytes, flags);
}

pub export fn GlobalFree(mem: HANDLE) callconv(win_cc) HANDLE {
    return LocalFree(mem);
}

pub export fn GlobalSize(mem: HANDLE) callconv(win_cc) SIZE_T {
    return LocalSize(mem);
}

pub export fn GlobalLock(mem: HANDLE) callconv(win_cc) PVOID {
    return mem;
}

pub export fn GlobalUnlock(mem: HANDLE) callconv(win_cc) BOOL {
    return if (mem != null) 1 else 0;
}

// ============================================================================
// Synchronization Exports
// ============================================================================

pub export fn InitializeSRWLock(lock: *nt.SRWLOCK) callconv(win_cc) void {
    nt.initializeSRWLock(lock);
}

pub export fn AcquireSRWLockExclusive(lock: *nt.SRWLOCK) callconv(win_cc) void {
    nt.acquireSRWLockExclusive(lock);
}

pub export fn ReleaseSRWLockExclusive(lock: *nt.SRWLOCK) callconv(win_cc) void {
    nt.releaseSRWLockExclusive(lock);
}

pub export fn TryAcquireSRWLockExclusive(lock: *nt.SRWLOCK) callconv(win_cc) u8 {
    return if (nt.tryAcquireSRWLockExclusive(lock)) 1 else 0;
}

pub export fn AcquireSRWLockShared(lock: *nt.SRWLOCK) callconv(win_cc) void {
    nt.acquireSRWLockShared(lock);
}

pub export fn ReleaseSRWLockShared(lock: *nt.SRWLOCK) callconv(win_cc) void {
    nt.releaseSRWLockShared(lock);
}

pub export fn TryAcquireSRWLockShared(lock: *nt.SRWLOCK) callconv(win_cc) u8 {
    return if (nt.tryAcquireSRWLockShared(lock)) 1 else 0;
}

pub export fn InitializeConditionVariable(cv: *nt.CONDITION_VARIABLE) callconv(win_cc) void {
    nt.initializeConditionVariable(cv);
}

pub export fn WakeConditionVariable(cv: *nt.CONDITION_VARIABLE) callconv(win_cc) void {
    nt.wakeConditionVariable(cv);
}

pub export fn WakeAllConditionVariable(cv: *nt.CONDITION_VARIABLE) callconv(win_cc) void {
    nt.wakeAllConditionVariable(cv);
}

pub export fn SleepConditionVariableSRW(cv: *nt.CONDITION_VARIABLE, srw: *nt.SRWLOCK, timeout_ms: DWORD, flags: DWORD) callconv(win_cc) BOOL {
    return if (nt.sleepConditionVariableSRW(cv, srw, timeout_ms, flags)) 1 else 0;
}

pub export fn SleepConditionVariableCS(cv: *nt.CONDITION_VARIABLE, cs: *nt.RTL_CRITICAL_SECTION, timeout_ms: DWORD) callconv(win_cc) BOOL {
    return if (nt.sleepConditionVariableCS(cv, cs, timeout_ms)) 1 else 0;
}

pub export fn InitializeCriticalSection(cs: *nt.RTL_CRITICAL_SECTION) callconv(win_cc) void {
    nt.initializeCriticalSection(cs);
}

pub export fn InitializeCriticalSectionAndSpinCount(cs: *nt.RTL_CRITICAL_SECTION, spin_count: DWORD) callconv(win_cc) BOOL {
    return if (nt.initializeCriticalSectionAndSpinCount(cs, spin_count)) 1 else 0;
}

pub export fn InitializeCriticalSectionEx(cs: *nt.RTL_CRITICAL_SECTION, spin_count: DWORD, _: DWORD) callconv(win_cc) BOOL {
    return if (nt.initializeCriticalSectionAndSpinCount(cs, spin_count)) 1 else 0;
}

pub export fn EnterCriticalSection(cs: *nt.RTL_CRITICAL_SECTION) callconv(win_cc) void {
    nt.enterCriticalSection(cs);
}

pub export fn TryEnterCriticalSection(cs: *nt.RTL_CRITICAL_SECTION) callconv(win_cc) BOOL {
    return if (nt.tryEnterCriticalSection(cs)) 1 else 0;
}

pub export fn LeaveCriticalSection(cs: *nt.RTL_CRITICAL_SECTION) callconv(win_cc) void {
    nt.leaveCriticalSection(cs);
}

pub export fn DeleteCriticalSection(cs: *nt.RTL_CRITICAL_SECTION) callconv(win_cc) void {
    nt.deleteCriticalSection(cs);
}

pub export fn InitOnceInitialize(once: *nt.INIT_ONCE) callconv(win_cc) void {
    nt.initOnceInitialize(once);
}

pub export fn InitOnceExecuteOnce(once: *nt.INIT_ONCE, init_fn: nt.INIT_ONCE_FN, param: PVOID, context: ?*PVOID) callconv(win_cc) BOOL {
    return if (nt.initOnceExecuteOnce(once, init_fn, param, context)) 1 else 0;
}

pub export fn InitOnceBeginInitialize(once: *nt.INIT_ONCE, flags: DWORD, pending: *BOOL, context: ?*PVOID) callconv(win_cc) BOOL {
    const st = nt.initOnceBeginInitialize(once, flags, pending, context);
    return if (st == nt.STATUS_SUCCESS or st == nt.STATUS_PENDING) 1 else 0;
}

pub export fn InitOnceComplete(once: *nt.INIT_ONCE, flags: DWORD, context: PVOID) callconv(win_cc) BOOL {
    return if (nt.initOnceComplete(once, flags, context) == nt.STATUS_SUCCESS) 1 else 0;
}

pub export fn WaitOnAddress(addr: ?*const anyopaque, cmp: ?*const anyopaque, size: SIZE_T, timeout_ms: DWORD) callconv(win_cc) BOOL {
    return if (nt.waitOnAddress(addr, cmp, size, timeout_ms)) 1 else 0;
}

pub export fn WakeByAddressSingle(addr: ?*const anyopaque) callconv(win_cc) void {
    nt.wakeByAddressSingle(addr);
}

pub export fn WakeByAddressAll(addr: ?*const anyopaque) callconv(win_cc) void {
    nt.wakeByAddressAll(addr);
}

// ============================================================================
// ThreadPool & Fiber Exports
// ============================================================================

pub export fn CreateThreadpoolWork(cb: ?nt.TP_WORK_CALLBACK, ctx: PVOID, env: PVOID) callconv(win_cc) PVOID {
    var work: PVOID = null;
    if (nt.tpAllocWork(&work, cb, ctx, env) != nt.STATUS_SUCCESS) return null;
    return work;
}

pub export fn SubmitThreadpoolWork(work: PVOID) callconv(win_cc) void {
    nt.tpPostWork(work);
}

pub export fn WaitForThreadpoolWorkCallbacks(work: PVOID, cancel_pending: BOOL) callconv(win_cc) void {
    nt.tpWaitForWork(work, if (cancel_pending != 0) 1 else 0);
}

pub export fn CloseThreadpoolWork(work: PVOID) callconv(win_cc) void {
    nt.tpReleaseWork(work);
}

pub export fn ConvertThreadToFiber(param: PVOID) callconv(win_cc) PVOID {
    return nt.convertThreadToFiber(param);
}

pub export fn ConvertThreadToFiberEx(param: PVOID, _: DWORD) callconv(win_cc) PVOID {
    return nt.convertThreadToFiber(param);
}

pub export fn ConvertFiberToThread() callconv(win_cc) BOOL {
    return if (nt.convertFiberToThread()) 1 else 0;
}

pub export fn CreateFiber(stack_size: SIZE_T, start: ?nt.FIBER_START_ROUTINE, param: PVOID) callconv(win_cc) PVOID {
    return nt.createFiber(stack_size, start, param);
}

pub export fn CreateFiberEx(commit: SIZE_T, _: SIZE_T, _: DWORD, start: ?nt.FIBER_START_ROUTINE, param: PVOID) callconv(win_cc) PVOID {
    return nt.createFiber(commit, start, param);
}

pub export fn DeleteFiber(fiber: PVOID) callconv(win_cc) void {
    nt.deleteFiber(fiber);
}

pub export fn SwitchToFiber(fiber: PVOID) callconv(win_cc) void {
    nt.switchToFiber(fiber);
}

pub export fn IsThreadAFiber() callconv(win_cc) BOOL {
    return if (nt.isThreadAFiber()) 1 else 0;
}

// ============================================================================
// TLS & FLS Exports
// ============================================================================

pub export fn TlsAlloc() callconv(win_cc) DWORD {
    return nt.tlsAlloc();
}

pub export fn TlsGetValue(idx: DWORD) callconv(win_cc) PVOID {
    return nt.tlsGetValue(idx);
}

pub export fn TlsSetValue(idx: DWORD, val: PVOID) callconv(win_cc) BOOL {
    return if (nt.tlsSetValue(idx, val)) 1 else 0;
}

pub export fn TlsFree(idx: DWORD) callconv(win_cc) BOOL {
    return if (nt.tlsFree(idx)) 1 else 0;
}

pub export fn FlsAlloc(cb: ?nt.FLS_CALLBACK) callconv(win_cc) DWORD {
    return nt.flsAlloc(cb);
}

pub export fn FlsGetValue(idx: DWORD) callconv(win_cc) PVOID {
    return nt.flsGetValue(idx);
}

pub export fn FlsSetValue(idx: DWORD, val: PVOID) callconv(win_cc) BOOL {
    return if (nt.flsSetValue(idx, val)) 1 else 0;
}

pub export fn FlsFree(idx: DWORD) callconv(win_cc) BOOL {
    return if (nt.flsFree(idx)) 1 else 0;
}

// ============================================================================
// NLS / Locale / CodePage Exports
// ============================================================================

pub export fn CompareStringOrdinal(s1: ?[*]const WCHAR, l1: i32, s2: ?[*]const WCHAR, l2: i32, ignore_case: BOOL) callconv(win_cc) i32 {
    return nt.compareStringOrdinal(s1, l1, s2, l2, ignore_case);
}

pub export fn CompareStringEx(locale: ?[*:0]const WCHAR, flags: DWORD, s1: ?[*]const WCHAR, l1: i32, s2: ?[*]const WCHAR, l2: i32, _: PVOID, _: PVOID, _: isize) callconv(win_cc) i32 {
    return nt.compareStringEx(locale, flags, s1, l1, s2, l2);
}

pub export fn CompareStringW(_: LCID, flags: DWORD, s1: ?[*]const WCHAR, l1: i32, s2: ?[*]const WCHAR, l2: i32) callconv(win_cc) i32 {
    return nt.compareStringEx(null, flags, s1, l1, s2, l2);
}

pub export fn LCMapStringEx(locale: ?[*:0]const WCHAR, flags: DWORD, src: ?[*]const WCHAR, slen: i32, dst: ?[*]WCHAR, dlen: i32, _: PVOID, _: PVOID, _: isize) callconv(win_cc) i32 {
    return nt.lcMapStringEx(locale, flags, src, slen, dst, dlen);
}

pub export fn GetLocaleInfoEx(locale: ?[*:0]const WCHAR, lc_type: DWORD, data: ?[*]WCHAR, data_len: i32) callconv(win_cc) i32 {
    return nt.getLocaleInfoEx(locale, lc_type, data, data_len);
}

pub export fn IsValidCodePage(cp: u32) callconv(win_cc) BOOL {
    return if (nt.isValidCodePage(cp)) 1 else 0;
}

pub export fn GetACP() callconv(win_cc) u32 {
    return 1252;
}

pub export fn GetOEMCP() callconv(win_cc) u32 {
    return 437;
}

pub export fn GetCPInfo(cp: u32, info: *nt.CPINFO) callconv(win_cc) BOOL {
    return if (nt.getCPInfo(cp, info)) 1 else 0;
}

pub export fn GetCPInfoExW(cp: u32, flags: DWORD, info: *nt.CPINFOEXW) callconv(win_cc) BOOL {
    return if (nt.getCPInfoEx(cp, flags, info)) 1 else 0;
}

pub export fn GetUserDefaultLCID() callconv(win_cc) LCID {
    return 0x0409;
}

pub export fn GetSystemDefaultLCID() callconv(win_cc) LCID {
    return 0x0409;
}

pub export fn GetUserDefaultLocaleName(buf: ?[*]WCHAR, cap: i32) callconv(win_cc) i32 {
    return nt.getLocaleInfoEx(null, nt.LOCALE_SNAME, buf, cap);
}

pub export fn GetSystemDefaultLocaleName(buf: ?[*]WCHAR, cap: i32) callconv(win_cc) i32 {
    return nt.getLocaleInfoEx(null, nt.LOCALE_SNAME, buf, cap);
}

// ============================================================================
// Time, System, Directories, Atoms, Environment, Pointer Encoding, Debug
// ============================================================================

pub export fn QueryPerformanceCounter(counter: *i64) callconv(win_cc) BOOL {
    return if (nt.queryPerformanceCounter(counter)) 1 else 0;
}

pub export fn QueryPerformanceFrequency(freq: *i64) callconv(win_cc) BOOL {
    return if (nt.queryPerformanceFrequency(freq)) 1 else 0;
}

pub export fn GetSystemTime(st: *nt.SYSTEMTIME) callconv(win_cc) void {
    nt.getSystemTime(st);
}

pub export fn GetLocalTime(st: *nt.SYSTEMTIME) callconv(win_cc) void {
    nt.getLocalTime(st);
}

pub export fn GetSystemTimeAsFileTime(ft: *nt.FILETIME) callconv(win_cc) void {
    nt.getSystemTimeAsFileTime(ft);
}

pub export fn GetSystemTimePreciseAsFileTime(ft: *nt.FILETIME) callconv(win_cc) void {
    nt.getSystemTimeAsFileTime(ft);
}

pub export fn SystemTimeToFileTime(st: *const nt.SYSTEMTIME, ft: *nt.FILETIME) callconv(win_cc) BOOL {
    return if (nt.systemTimeToFileTime(st, ft)) 1 else 0;
}

pub export fn FileTimeToSystemTime(ft: *const nt.FILETIME, st: *nt.SYSTEMTIME) callconv(win_cc) BOOL {
    return if (nt.fileTimeToSystemTime(ft, st)) 1 else 0;
}

pub export fn CompareFileTime(a: *const nt.FILETIME, b: *const nt.FILETIME) callconv(win_cc) i32 {
    return nt.compareFileTime(a, b);
}

pub export fn GetVersionExA(info: *nt.OsVersionInfoA) callconv(win_cc) BOOL {
    return if (nt.getVersionExA(info)) 1 else 0;
}

pub export fn GetVersionExW(info: *nt.RtlOsVersionInfoW) callconv(win_cc) BOOL {
    return if (nt.getVersionExW(info)) 1 else 0;
}

pub export fn VerifyVersionInfoW(ver: *const nt.RtlOsVersionInfoExW, type_mask: DWORD, cond_mask: u64) callconv(win_cc) BOOL {
    const st = nt.rtlVerifyVersionInfo(ver, type_mask, cond_mask);
    if (st != nt.STATUS_SUCCESS) {
        nt.setLastError(nt.ERROR_OLD_WIN_VERSION);
        return 0;
    }
    return 1;
}

pub export fn GetComputerNameA(buf: ?[*]u8, size: ?*DWORD) callconv(win_cc) BOOL {
    return if (nt.getComputerNameA(buf, size)) 1 else 0;
}

pub export fn GetComputerNameW(buf: ?[*]WCHAR, size: ?*DWORD) callconv(win_cc) BOOL {
    return if (nt.getComputerNameW(buf, size)) 1 else 0;
}

pub export fn GetSystemDirectoryA(buf: ?[*]u8, cap: u32) callconv(win_cc) u32 {
    return nt.copyAsciiToBufA("C:\\Windows\\system32", buf, cap);
}

pub export fn GetSystemDirectoryW(buf: ?[*]WCHAR, cap: u32) callconv(win_cc) u32 {
    return nt.copyAsciiToBufW("C:\\Windows\\system32", buf, cap);
}

pub export fn GetWindowsDirectoryA(buf: ?[*]u8, cap: u32) callconv(win_cc) u32 {
    return nt.copyAsciiToBufA("C:\\Windows", buf, cap);
}

pub export fn GetWindowsDirectoryW(buf: ?[*]WCHAR, cap: u32) callconv(win_cc) u32 {
    return nt.copyAsciiToBufW("C:\\Windows", buf, cap);
}

pub export fn GetTempPathA(cap: DWORD, buf: ?[*]u8) callconv(win_cc) DWORD {
    return nt.copyAsciiToBufA("C:\\Users\\vodka\\AppData\\Local\\Temp\\", buf, cap);
}

pub export fn GetTempPathW(cap: DWORD, buf: ?[*]WCHAR) callconv(win_cc) DWORD {
    return nt.copyAsciiToBufW("C:\\Users\\vodka\\AppData\\Local\\Temp\\", buf, cap);
}

pub export fn GetCurrentProcessId() callconv(win_cc) DWORD {
    return nt.getCurrentProcessId();
}

pub export fn GetCurrentThreadId() callconv(win_cc) DWORD {
    return nt.getCurrentThreadId();
}

pub export fn GetCurrentProcess() callconv(win_cc) HANDLE {
    return nt.getCurrentProcess();
}

pub export fn GetCurrentThread() callconv(win_cc) HANDLE {
    return nt.getCurrentThread();
}

pub export fn GetErrorMode() callconv(win_cc) u32 {
    return nt.getErrorMode();
}

pub export fn SetErrorMode(mode: u32) callconv(win_cc) u32 {
    return nt.setErrorMode(mode);
}

pub export fn GlobalAddAtomA(name: ?[*:0]const u8) callconv(win_cc) ATOM {
    return nt.addAtomA(name);
}

pub export fn GlobalAddAtomW(name: ?[*:0]const WCHAR) callconv(win_cc) ATOM {
    return nt.addAtomW(name);
}

pub export fn GlobalFindAtomA(name: ?[*:0]const u8) callconv(win_cc) ATOM {
    return nt.findAtomA(name);
}

pub export fn GlobalFindAtomW(name: ?[*:0]const WCHAR) callconv(win_cc) ATOM {
    return nt.findAtomW(name);
}

pub export fn GlobalDeleteAtom(atom: ATOM) callconv(win_cc) ATOM {
    return nt.deleteAtom(atom);
}

pub export fn GlobalGetAtomNameA(atom: ATOM, buf: ?[*]u8, size: i32) callconv(win_cc) u32 {
    return nt.getAtomNameA(atom, buf, size);
}

pub export fn GlobalGetAtomNameW(atom: ATOM, buf: ?[*]WCHAR, size: i32) callconv(win_cc) u32 {
    return nt.getAtomNameW(atom, buf, size);
}

pub export fn GetEnvironmentVariableA(name: ?[*:0]const u8, buf: ?[*]u8, size: DWORD) callconv(win_cc) DWORD {
    return nt.getEnvironmentVariableA(name, buf, size);
}

pub export fn GetEnvironmentVariableW(name_opt: ?[*:0]const WCHAR, buf_opt: ?[*]WCHAR, size: DWORD) callconv(win_cc) DWORD {
    const name = name_opt orelse {
        nt.setLastError(nt.ERROR_ENVVAR_NOT_FOUND);
        return 0;
    };
    var len: usize = 0;
    while (name[len] != 0) : (len += 1) {}
    const dst: []WCHAR = if (buf_opt) |b| b[0..size] else &.{};
    return nt.getEnvironmentVariable(name[0..len], dst);
}

pub export fn SetEnvironmentVariableA(name: ?[*:0]const u8, value: ?[*:0]const u8) callconv(win_cc) BOOL {
    return if (nt.setEnvironmentVariableA(name, value)) 1 else 0;
}

pub export fn SetEnvironmentVariableW(name_opt: ?[*:0]const WCHAR, val_opt: ?[*:0]const WCHAR) callconv(win_cc) BOOL {
    const name = name_opt orelse {
        nt.setLastError(nt.ERROR_INVALID_PARAMETER);
        return 0;
    };
    var klen: usize = 0;
    while (name[klen] != 0) : (klen += 1) {}
    if (val_opt) |vp| {
        var vlen: usize = 0;
        while (vp[vlen] != 0) : (vlen += 1) {}
        return if (nt.setEnvironmentVariable(name[0..klen], vp[0..vlen])) 1 else 0;
    }
    return if (nt.setEnvironmentVariable(name[0..klen], null)) 1 else 0;
}

pub export fn ExpandEnvironmentStringsA(src: ?[*:0]const u8, dst: ?[*]u8, size: DWORD) callconv(win_cc) DWORD {
    return nt.expandEnvironmentStringsA(src, dst, size);
}

pub export fn ExpandEnvironmentStringsW(src_opt: ?[*:0]const WCHAR, dst_opt: ?[*]WCHAR, size: DWORD) callconv(win_cc) DWORD {
    const src = src_opt orelse return 0;
    var slen: usize = 0;
    while (src[slen] != 0) : (slen += 1) {}
    const dst: []WCHAR = if (dst_opt) |d| d[0..size] else &.{};
    return nt.expandEnvironmentStrings(src[0..slen], dst);
}

pub export fn EncodePointer(ptr: PVOID) callconv(win_cc) PVOID {
    return nt.encodePointer(ptr);
}

pub export fn DecodePointer(ptr: PVOID) callconv(win_cc) PVOID {
    return nt.decodePointer(ptr);
}

pub export fn AddVectoredExceptionHandler(first: u32, handler: ?nt.VECTORED_EXCEPTION_HANDLER) callconv(win_cc) PVOID {
    return nt.rtlAddVectoredExceptionHandler(first, handler);
}

pub export fn RemoveVectoredExceptionHandler(handle: PVOID) callconv(win_cc) u32 {
    return nt.rtlRemoveVectoredExceptionHandler(handle);
}

pub export fn OutputDebugStringA(_: ?[*:0]const u8) callconv(win_cc) void {}
pub export fn OutputDebugStringW(_: ?[*:0]const WCHAR) callconv(win_cc) void {}

pub export fn IsDebuggerPresent() callconv(win_cc) BOOL {
    return nt.getCurrentPeb().being_debugged;
}

pub export fn CheckRemoteDebuggerPresent(_: HANDLE, present: ?*BOOL) callconv(win_cc) BOOL {
    const p = present orelse {
        nt.setLastError(nt.ERROR_INVALID_PARAMETER);
        return 0;
    };
    p.* = 0;
    return 1;
}

pub export fn Sleep(ms: DWORD) callconv(win_cc) void {
    const spins: usize = @min(@as(usize, 1024), @as(usize, ms));
    for (0..spins) |_| std.atomic.spinLoopHint();
}

pub export fn SwitchToThread() callconv(win_cc) BOOL {
    std.atomic.spinLoopHint();
    return 1;
}

pub export fn CloseHandle(handle: HANDLE) callconv(win_cc) BOOL {
    const st = nt.ntClose(handle);
    if (st != nt.STATUS_SUCCESS) {
        nt.setLastError(nt.rtlNtStatusToDosError(st));
        return 0;
    }
    return 1;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "Vodka PE kernelbase UTF-8 <-> UTF-16LE codecs and Win32 string APIs" {
    const utf8 = "Vodka-Zig";
    var wide: [32]base.WCHAR = @splat(0);
    const wlen = MultiByteToWideChar(base.CP_UTF8, 0, utf8.ptr, -1, &wide, 32);
    try std.testing.expectEqual(@as(i32, 10), wlen);
    try std.testing.expectEqual(@as(i32, 9), lstrlenW(@ptrCast(&wide)));

    var back: [32]u8 = @splat(0);
    const blen = WideCharToMultiByte(base.CP_UTF8, 0, &wide, -1, &back, 32, null, null);
    try std.testing.expectEqual(@as(i32, 10), blen);
    try std.testing.expectEqualStrings("Vodka-Zig", back[0..9]);

    SetLastError(42);
    try std.testing.expectEqual(@as(base.DWORD, 42), GetLastError());
    try std.testing.expectEqual(@as(base.DWORD, (19045 << 16) | 10), GetVersion());
}

test "Vodka PE kernelbase Phase 2 Heap, Sync, NLS, Atoms, Env, QPC, PointerEncoding" {
    const mem = HeapAlloc(GetProcessHeap(), nt.HEAP_ZERO_MEMORY, 128);
    try std.testing.expect(mem != null);
    try std.testing.expectEqual(@as(SIZE_T, 128), HeapSize(GetProcessHeap(), 0, mem));
    const enc = EncodePointer(mem);
    try std.testing.expect(enc != mem);
    try std.testing.expectEqual(mem, DecodePointer(enc));
    try std.testing.expectEqual(@as(BOOL, 1), HeapFree(GetProcessHeap(), 0, mem));

    const lm = LocalAlloc(0x0040, 48);
    try std.testing.expectEqual(@as(SIZE_T, 48), LocalSize(lm));
    try std.testing.expectEqual(@as(HANDLE, null), LocalFree(lm));

    var sbuf: [32]u8 = @splat(0);
    _ = lstrcpyA(&sbuf, "Vodka");
    _ = lstrcatA(&sbuf, "-Base");
    try std.testing.expectEqual(@as(i32, 0), lstrcmpiA(@ptrCast(&sbuf), "vodka-base"));

    var loc_name: [32]WCHAR = @splat(0);
    try std.testing.expectEqual(@as(i32, 6), GetUserDefaultLocaleName(&loc_name, 32));
    try std.testing.expectEqual(@as(u32, 1252), GetACP());
    try std.testing.expectEqual(@as(u32, 437), GetOEMCP());

    const atom = GlobalAddAtomA("KernelBaseAtom");
    try std.testing.expect(atom >= 0xC000);
    var abuf: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 14), GlobalGetAtomNameA(atom, &abuf, 32));
    try std.testing.expectEqual(@as(ATOM, 0), GlobalDeleteAtom(atom));

    var dir_a: [64]u8 = @splat(0);
    const dlen = GetSystemDirectoryA(&dir_a, 64);
    try std.testing.expectEqualStrings("C:\\Windows\\system32", dir_a[0..dlen]);

    var q1: i64 = 0;
    var q2: i64 = 0;
    try std.testing.expectEqual(@as(BOOL, 1), QueryPerformanceCounter(&q1));
    try std.testing.expectEqual(@as(BOOL, 1), QueryPerformanceCounter(&q2));
    try std.testing.expect(q2 > q1);
}
