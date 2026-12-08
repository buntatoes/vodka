// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE kernel32.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch BSD-3-Clause Win32 kernel32 API backed by core/nt_core.zig and base_impl.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const base = @import("base_impl.zig");
const nt = @import("core/nt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const BOOL = base.BOOL;
pub const DWORD = base.DWORD;
pub const WORD = u16;
pub const WCHAR = base.WCHAR;
pub const PVOID = nt.PVOID;
pub const HANDLE = nt.HANDLE;
pub const SIZE_T = nt.SIZE_T;
pub const ATOM = nt.ATOM;
pub const LCID = nt.LCID;

pub const PROCESSOR_ARCHITECTURE_INTEL: WORD = 0;
pub const PROCESSOR_ARCHITECTURE_AMD64: WORD = 9;
pub const PROCESSOR_ARCHITECTURE_ARM64: WORD = 12;

pub const SystemInfo = extern struct {
    wProcessorArchitecture: WORD,
    wReserved: WORD,
    dwPageSize: DWORD,
    lpMinimumApplicationAddress: ?*anyopaque,
    lpMaximumApplicationAddress: ?*anyopaque,
    dwActiveProcessorMask: usize,
    dwNumberOfProcessors: DWORD,
    dwProcessorType: DWORD,
    dwAllocationGranularity: DWORD,
    wProcessorLevel: WORD,
    wProcessorRevision: WORD,
};

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: PVOID, _: u32, _: PVOID) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Existing System, Error, Version, Tick & String Exports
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

const CpuIdRegs = struct { eax: u32 = 0, ebx: u32 = 0, ecx: u32 = 0, edx: u32 = 0 };

fn peCpuid(leaf: u32, subleaf: u32) CpuIdRegs {
    if (builtin.cpu.arch == .x86_64) {
        var eax: u32 = undefined;
        var ebx: u32 = undefined;
        var ecx: u32 = undefined;
        var edx: u32 = undefined;
        asm volatile ("cpuid"
            : [eax] "={eax}" (eax),
              [ebx] "={ebx}" (ebx),
              [ecx] "={ecx}" (ecx),
              [edx] "={edx}" (edx),
            : [in_eax] "{eax}" (leaf),
              [in_ecx] "{ecx}" (subleaf),
        );
        return .{ .eax = eax, .ebx = ebx, .ecx = ecx, .edx = edx };
    } else if (builtin.cpu.arch == .x86) {
        var eax: u32 = undefined;
        var ebx: u32 = undefined;
        var ecx: u32 = undefined;
        var edx: u32 = undefined;
        asm volatile (
            \\xchgl %%ebx, %[ebx_out]
            \\cpuid
            \\xchgl %%ebx, %[ebx_out]
            : [eax] "={eax}" (eax),
              [ebx_out] "=r" (ebx),
              [ecx] "={ecx}" (ecx),
              [edx] "={edx}" (edx),
            : [in_eax] "{eax}" (leaf),
              [in_ecx] "{ecx}" (subleaf),
        );
        return .{ .eax = eax, .ebx = ebx, .ecx = ecx, .edx = edx };
    }
    return .{};
}

fn peXgetbv0() u64 {
    if (builtin.cpu.arch == .x86_64 or builtin.cpu.arch == .x86) {
        var lo: u32 = undefined;
        var hi: u32 = undefined;
        asm volatile ("xgetbv"
            : [lo] "={eax}" (lo),
              [hi] "={edx}" (hi),
            : [xcr] "{ecx}" (@as(u32, 0)),
        );
        return (@as(u64, hi) << 32) | @as(u64, lo);
    }
    return 0;
}

const PeCpuProbe = struct {
    level: WORD = 6,
    revision: WORD = 0,
    num_cpus: DWORD = 1,
    active_mask: usize = 1,
    leaf1_ecx: u32 = 0,
    leaf1_edx: u32 = 0,
    leaf7_ebx: u32 = 0,
    ext1_edx: u32 = 0,
    xcr0: u64 = 0,
};

fn probePeCpu() PeCpuProbe {
    var out = PeCpuProbe{};
    const max_cpus: u32 = if (@sizeOf(usize) == 8) 64 else 32;

    if (builtin.cpu.arch == .x86_64 or builtin.cpu.arch == .x86) {
        const l0 = peCpuid(0, 0);
        const l1 = peCpuid(1, 0);
        out.leaf1_ecx = l1.ecx;
        out.leaf1_edx = l1.edx;

        const stepping: WORD = @intCast(l1.eax & 0xF);
        const base_model: WORD = @intCast((l1.eax >> 4) & 0xF);
        const base_family: WORD = @intCast((l1.eax >> 8) & 0xF);
        const ext_model: WORD = @intCast((l1.eax >> 16) & 0xF);
        const ext_family: WORD = @intCast((l1.eax >> 20) & 0xFF);
        const family: WORD = if (base_family == 0xF) base_family + ext_family else base_family;
        const model: WORD = if (base_family == 6 or base_family == 0xF) (ext_model << 4) | base_model else base_model;
        out.level = if (family != 0) family else 6;
        out.revision = (model << 8) | stepping;

        if (l0.eax >= 7) {
            out.leaf7_ebx = peCpuid(7, 0).ebx;
        }
        const le0 = peCpuid(0x80000000, 0);
        if (le0.eax >= 0x80000001) {
            out.ext1_edx = peCpuid(0x80000001, 0).edx;
        }
        if ((l1.ecx & (1 << 27)) != 0) {
            out.xcr0 = peXgetbv0();
        }

        // Determine logical CPU count from CPUID extended topology leaves (0x1F / 0x0B / 0x80000008 / 0x01).
        var logical_cnt: u32 = 0;
        if (l0.eax >= 0x1F) {
            const t1 = peCpuid(0x1F, 1);
            if ((t1.ebx & 0xFFFF) != 0) logical_cnt = t1.ebx & 0xFFFF;
        }
        if (logical_cnt == 0 and l0.eax >= 0x0B) {
            const t1 = peCpuid(0x0B, 1);
            if ((t1.ebx & 0xFFFF) != 0) logical_cnt = t1.ebx & 0xFFFF;
        }
        if (logical_cnt == 0 and le0.eax >= 0x80000008) {
            const amd_cnt = (peCpuid(0x80000008, 0).ecx & 0xFF) + 1;
            if (amd_cnt > 0) logical_cnt = amd_cnt;
        }
        if (logical_cnt == 0 and (l1.edx & (1 << 28)) != 0) {
            logical_cnt = (l1.ebx >> 16) & 0xFF;
        }
        if (logical_cnt == 0) logical_cnt = 1;
        const clamped = @min(logical_cnt, max_cpus);
        out.num_cpus = clamped;
        out.active_mask = if (clamped >= max_cpus) std.math.maxInt(usize) else (@as(usize, 1) << @intCast(clamped)) - 1;
    } else {
        out.level = 8; // ARMv8
        out.revision = 0;
        out.num_cpus = 4;
        out.active_mask = 0xF;
    }

    // On host Linux tests, prefer exact OS-online affinity mask.
    if (builtin.os.tag == .linux) {
        var set: [16]u64 = @splat(0);
        const rc = std.os.linux.syscall3(.sched_getaffinity, 0, @sizeOf(@TypeOf(set)), @intFromPtr(&set));
        if (std.os.linux.errno(rc) == .SUCCESS and set[0] != 0) {
            const mask: usize = @truncate(set[0]);
            const cnt: u32 = @popCount(mask);
            if (cnt > 0) {
                out.num_cpus = cnt;
                out.active_mask = mask;
            }
        }
    }

    return out;
}

pub export fn GetSystemInfo(info: *SystemInfo) callconv(win_cc) void {
    const arch_id: WORD = switch (builtin.cpu.arch) {
        .x86_64 => PROCESSOR_ARCHITECTURE_AMD64,
        .x86 => PROCESSOR_ARCHITECTURE_INTEL,
        .aarch64 => PROCESSOR_ARCHITECTURE_ARM64,
        else => PROCESSOR_ARCHITECTURE_AMD64,
    };
    const max_addr: usize = if (@sizeOf(usize) == 8) 0x00007ffffffeffff else 0x7ffeffff;
    const cpu = probePeCpu();
    info.* = .{
        .wProcessorArchitecture = arch_id,
        .wReserved = 0,
        .dwPageSize = 4096,
        .lpMinimumApplicationAddress = @ptrFromInt(0x10000),
        .lpMaximumApplicationAddress = @ptrFromInt(max_addr),
        .dwActiveProcessorMask = cpu.active_mask,
        .dwNumberOfProcessors = cpu.num_cpus,
        .dwProcessorType = if (arch_id == PROCESSOR_ARCHITECTURE_INTEL) 586 else 8664,
        .dwAllocationGranularity = 65536,
        .wProcessorLevel = cpu.level,
        .wProcessorRevision = cpu.revision,
    };
}

pub export fn GetNativeSystemInfo(info: *SystemInfo) callconv(win_cc) void {
    GetSystemInfo(info);
}

pub export fn IsProcessorFeaturePresent(feature: DWORD) callconv(win_cc) BOOL {
    if (builtin.cpu.arch != .x86_64 and builtin.cpu.arch != .x86) {
        return switch (feature) {
            12, 23 => 1,
            else => 0,
        };
    }
    const cpu = probePeCpu();
    const osxsave = (cpu.leaf1_ecx & (1 << 27)) != 0;
    const avx_os = osxsave and (cpu.xcr0 & 0x6) == 0x6;
    const avx512_os = osxsave and (cpu.xcr0 & 0xE6) == 0xE6;
    return switch (feature) {
        6 => if ((cpu.leaf1_edx & (1 << 25)) != 0) 1 else 0,
        8 => if ((cpu.leaf1_edx & (1 << 4)) != 0) 1 else 0,
        10 => if ((cpu.leaf1_edx & (1 << 26)) != 0) 1 else 0,
        12 => 1,
        13 => if ((cpu.leaf1_ecx & (1 << 0)) != 0) 1 else 0,
        14 => if ((cpu.leaf1_ecx & (1 << 13)) != 0) 1 else 0,
        17 => if (osxsave) 1 else 0,
        23 => 1,
        32 => if ((cpu.ext1_edx & (1 << 27)) != 0) 1 else 0,
        36 => if ((cpu.leaf1_ecx & (1 << 9)) != 0) 1 else 0,
        37 => if ((cpu.leaf1_ecx & (1 << 19)) != 0) 1 else 0,
        38 => if ((cpu.leaf1_ecx & (1 << 20)) != 0) 1 else 0,
        39 => if ((cpu.leaf1_ecx & (1 << 28)) != 0 and avx_os) 1 else 0,
        40 => if ((cpu.leaf7_ebx & (1 << 5)) != 0 and avx_os) 1 else 0,
        41 => if ((cpu.leaf7_ebx & (1 << 16)) != 0 and avx512_os) 1 else 0,
        else => 0,
    };
}

pub export fn GetEnabledXStateFeatures() callconv(win_cc) u64 {
    if (builtin.cpu.arch != .x86_64 and builtin.cpu.arch != .x86) return 0;
    const cpu = probePeCpu();
    const osxsave = (cpu.leaf1_ecx & (1 << 27)) != 0;
    if (osxsave and cpu.xcr0 != 0) {
        var mask: u64 = cpu.xcr0 & 0x3;
        if ((cpu.xcr0 & 0x6) == 0x6 and (cpu.leaf1_ecx & (1 << 28)) != 0) mask |= 0x4;
        if ((cpu.xcr0 & 0xE6) == 0xE6 and (cpu.leaf7_ebx & (1 << 16)) != 0) mask |= 0xE0;
        return mask;
    }
    var base_mask: u64 = 0;
    if ((cpu.leaf1_edx & (1 << 0)) != 0) base_mask |= 0x1;
    if ((cpu.leaf1_edx & (1 << 25)) != 0) base_mask |= 0x2;
    return base_mask;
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

test "Vodka PE kernel32 GetSystemInfo and processor features" {
    var si: SystemInfo = undefined;
    GetSystemInfo(&si);
    try std.testing.expectEqual(@as(DWORD, 4096), si.dwPageSize);
    try std.testing.expectEqual(@as(DWORD, 65536), si.dwAllocationGranularity);
    try std.testing.expect(si.dwNumberOfProcessors >= 1);
    try std.testing.expect(si.dwActiveProcessorMask != 0);
    try std.testing.expect(si.wProcessorLevel >= 6);
    try std.testing.expectEqual(@as(BOOL, 1), IsProcessorFeaturePresent(10));
    if (builtin.cpu.arch == .x86_64) {
        try std.testing.expect((GetEnabledXStateFeatures() & 0x3) == 0x3);
    }
}

test "Vodka PE kernel32 Heap, Sync, TLS, Time, Env, Version & ComputerName" {
    const h = HeapCreate(0, 0, 0);
    try std.testing.expect(h != null);
    const p = HeapAlloc(h, nt.HEAP_ZERO_MEMORY, 256);
    try std.testing.expect(p != null);
    try std.testing.expectEqual(@as(SIZE_T, 256), HeapSize(h, 0, p));
    try std.testing.expectEqual(@as(BOOL, 1), HeapFree(h, 0, p));
    try std.testing.expectEqual(@as(BOOL, 1), HeapDestroy(h));

    const gm = GlobalAlloc(0x0040, 64);
    try std.testing.expectEqual(gm, GlobalLock(gm));
    try std.testing.expectEqual(@as(BOOL, 1), GlobalUnlock(gm));
    try std.testing.expectEqual(@as(SIZE_T, 64), GlobalSize(gm));
    try std.testing.expectEqual(@as(HANDLE, null), GlobalFree(gm));

    var st: nt.SYSTEMTIME = undefined;
    var ft: nt.FILETIME = undefined;
    var st2: nt.SYSTEMTIME = undefined;
    GetSystemTime(&st);
    try std.testing.expect(st.wYear >= 2026);
    try std.testing.expectEqual(@as(BOOL, 1), SystemTimeToFileTime(&st, &ft));
    try std.testing.expectEqual(@as(BOOL, 1), FileTimeToSystemTime(&ft, &st2));
    try std.testing.expectEqual(st.wYear, st2.wYear);
    try std.testing.expectEqual(st.wMonth, st2.wMonth);
    try std.testing.expectEqual(st.wDay, st2.wDay);

    var comp_len: DWORD = 32;
    var comp_buf: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(BOOL, 1), GetComputerNameA(&comp_buf, &comp_len));
    try std.testing.expectEqualStrings("VODKA-PC", comp_buf[0..comp_len]);

    try std.testing.expectEqual(@as(BOOL, 1), SetEnvironmentVariableA("K32_KEY", "VodkaVal"));
    var exp_buf: [64]u8 = @splat(0);
    const exp_len = ExpandEnvironmentStringsA("%K32_KEY%-OK", &exp_buf, 64);
    try std.testing.expectEqualStrings("VodkaVal-OK", exp_buf[0 .. exp_len - 1]);

    const prev_mode = SetErrorMode(0x0001);
    try std.testing.expectEqual(@as(u32, 0x0001), GetErrorMode());
    _ = SetErrorMode(prev_mode);

    var rem_dbg: BOOL = 1;
    try std.testing.expectEqual(@as(BOOL, 1), CheckRemoteDebuggerPresent(GetCurrentProcess(), &rem_dbg));
    try std.testing.expectEqual(@as(BOOL, 0), rem_dbg);
    try std.testing.expectEqual(@as(BOOL, 0), IsDebuggerPresent());
}
