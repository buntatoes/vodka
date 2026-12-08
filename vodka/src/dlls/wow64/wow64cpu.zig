// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wow64cpu.dll — CPU mode transition bridge, architecture
// helpers (x86_64/x86/aarch64 inline asm), WOW64_CONTEXT save/restore, and
// instruction cache synchronization.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const NTSTATUS = i32;
pub const STATUS_SUCCESS: NTSTATUS = abi.STATUS_SUCCESS;
pub const STATUS_INVALID_PARAMETER: NTSTATUS = abi.STATUS_INVALID_PARAMETER;
pub const STATUS_INVALID_HANDLE: NTSTATUS = @bitCast(@as(u32, 0xC0000008));

pub const WOW64_CONTEXT_i386: u32 = 0x00010000;
pub const WOW64_CONTEXT_CONTROL: u32 = WOW64_CONTEXT_i386 | 0x00000001;
pub const WOW64_CONTEXT_INTEGER: u32 = WOW64_CONTEXT_i386 | 0x00000002;
pub const WOW64_CONTEXT_SEGMENTS: u32 = WOW64_CONTEXT_i386 | 0x00000004;
pub const WOW64_CONTEXT_FLOATING_POINT: u32 = WOW64_CONTEXT_i386 | 0x00000008;
pub const WOW64_CONTEXT_DEBUG_REGISTERS: u32 = WOW64_CONTEXT_i386 | 0x00000010;
pub const WOW64_CONTEXT_EXTENDED_REGISTERS: u32 = WOW64_CONTEXT_i386 | 0x00000020;
pub const WOW64_CONTEXT_ALL: u32 = WOW64_CONTEXT_CONTROL | WOW64_CONTEXT_INTEGER | WOW64_CONTEXT_SEGMENTS |
    WOW64_CONTEXT_FLOATING_POINT | WOW64_CONTEXT_DEBUG_REGISTERS | WOW64_CONTEXT_EXTENDED_REGISTERS;

pub const PF_FLOATING_POINT_PRECISION_ERRATA: u32 = 0;
pub const PF_FLOATING_POINT_EMULATED: u32 = 1;
pub const PF_COMPARE_EXCHANGE_DOUBLE: u32 = 2;
pub const PF_MMX_INSTRUCTIONS_AVAILABLE: u32 = 3;
pub const PF_XMMI_INSTRUCTIONS_AVAILABLE: u32 = 6;
pub const PF_RDTSC_INSTRUCTION_AVAILABLE: u32 = 8;
pub const PF_PAE_ENABLED: u32 = 9;
pub const PF_XMMI64_INSTRUCTIONS_AVAILABLE: u32 = 10;
pub const PF_NX_ENABLED: u32 = 12;
pub const PF_SSE3_INSTRUCTIONS_AVAILABLE: u32 = 13;
pub const PF_COMPARE_EXCHANGE128: u32 = 14;
pub const PF_FASTFAIL_AVAILABLE: u32 = 23;

pub const WOW64_FLOATING_SAVE_AREA = extern struct {
    control_word: u32 = 0x027F,
    status_word: u32 = 0,
    tag_word: u32 = 0xFFFF,
    error_offset: u32 = 0,
    error_selector: u32 = 0,
    data_offset: u32 = 0,
    data_selector: u32 = 0,
    register_area: [80]u8 = @splat(0),
    cr0_npx_state: u32 = 0,
};

pub const WOW64_CONTEXT = extern struct {
    context_flags: u32 = WOW64_CONTEXT_ALL,
    dr0: u32 = 0,
    dr1: u32 = 0,
    dr2: u32 = 0,
    dr3: u32 = 0,
    dr6: u32 = 0,
    dr7: u32 = 0,
    float_save: WOW64_FLOATING_SAVE_AREA = .{},
    seg_gs: u32 = 0x2B,
    seg_fs: u32 = 0x53,
    seg_es: u32 = 0x2B,
    seg_ds: u32 = 0x2B,
    edi: u32 = 0,
    esi: u32 = 0,
    ebx: u32 = 0,
    edx: u32 = 0,
    ecx: u32 = 0,
    eax: u32 = 0,
    ebp: u32 = 0,
    eip: u32 = 0,
    seg_cs: u32 = 0x23,
    eflags: u32 = 0x00000202,
    esp: u32 = 0,
    seg_ss: u32 = 0x2B,
    extended_registers: [512]u8 = @splat(0),
};

pub const CpuidResult = struct {
    eax: u32,
    ebx: u32,
    ecx: u32,
    edx: u32,
};

// ---------------------------------------------------------------------------
// Architecture-specific inline assembly primitives
// ---------------------------------------------------------------------------

pub fn cpuPause() void {
    switch (builtin.cpu.arch) {
        .x86_64, .x86 => asm volatile ("pause"),
        .aarch64 => asm volatile ("yield"),
        else => std.atomic.spinLoopHint(),
    }
}

pub fn cpuBarrier() void {
    switch (builtin.cpu.arch) {
        .x86_64, .x86 => asm volatile ("lfence" ::: .{ .memory = true }),
        .aarch64 => {
            asm volatile ("dsb sy" ::: .{ .memory = true });
            asm volatile ("isb" ::: .{ .memory = true });
        },
        else => {},
    }
}

pub fn cpuCpuid(leaf: u32, subleaf: u32) CpuidResult {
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
    }
    return .{ .eax = 0, .ebx = 0, .ecx = 0, .edx = 0 };
}

// ---------------------------------------------------------------------------
// Process & thread CPU emulation state
// ---------------------------------------------------------------------------

// From-scratch x86 32-bit compatibility transition stub (far jump placeholder + ret).
const bop_transition_stub = [_]u8{
    0xEA, 0x00, 0x00, 0x00, 0x00, 0x33, 0x00, // jmp far 0x0033:0x00000000
    0xC3, // ret
};

// Vodka unix-call synthetic transition opcode magic ('VDKU').
const VODKA_UNIX_OPCODE_MAGIC: u32 = 0x5644_4B55;

const CpuThreadState = struct {
    initialized: bool = false,
    ctx: WOW64_CONTEXT = .{},
    simulate_steps: u64 = 0,
    suspend_count: u32 = 0,
    dirty_notifications: u32 = 0,
    icache_flushes: u32 = 0,
};

var g_process_initialized: std.atomic.Value(u32) = .init(0);
var g_turbo_thunk_state: std.atomic.Value(u32) = .init(1);
var g_total_icache_flushes: std.atomic.Value(u32) = .init(0);
var g_total_dirty_ranges: std.atomic.Value(u32) = .init(0);
threadlocal var tls_cpu: CpuThreadState = .{};

// ---------------------------------------------------------------------------
// Exported wow64cpu.dll ABI
// ---------------------------------------------------------------------------

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn BTCpuProcessInit() callconv(win_cc) NTSTATUS {
    cpuBarrier();
    g_process_initialized.store(1, .release);
    return STATUS_SUCCESS;
}

pub export fn BTCpuThreadInit() callconv(win_cc) NTSTATUS {
    tls_cpu.initialized = true;
    tls_cpu.ctx = .{};
    tls_cpu.simulate_steps = 0;
    tls_cpu.suspend_count = 0;
    return STATUS_SUCCESS;
}

pub export fn BTCpuThreadTerm() callconv(win_cc) void {
    tls_cpu.initialized = false;
}

pub export fn BTCpuSimulate() callconv(win_cc) void {
    if (!tls_cpu.initialized) {
        _ = BTCpuThreadInit();
    }
    cpuBarrier();
    cpuPause();
    tls_cpu.simulate_steps += 1;
}

pub export fn BTCpuResetToConsistentState(exception_pointers: ?*anyopaque) callconv(win_cc) NTSTATUS {
    _ = exception_pointers;
    tls_cpu.ctx.eflags = (tls_cpu.ctx.eflags & ~@as(u32, 0x00000100)) | 0x00000202; // clear TF, ensure IF
    tls_cpu.ctx.seg_cs = 0x23;
    tls_cpu.ctx.seg_ds = 0x2B;
    tls_cpu.ctx.seg_es = 0x2B;
    tls_cpu.ctx.seg_fs = 0x53;
    tls_cpu.ctx.seg_gs = 0x2B;
    tls_cpu.ctx.seg_ss = 0x2B;
    cpuBarrier();
    return STATUS_SUCCESS;
}

pub export fn BTCpuGetContext(
    thread_handle: usize,
    process_handle: usize,
    unknown: ?*anyopaque,
    context: ?*WOW64_CONTEXT,
) callconv(win_cc) NTSTATUS {
    _ = process_handle;
    _ = unknown;
    if (thread_handle == 0) return STATUS_INVALID_HANDLE;
    const dst = context orelse return STATUS_INVALID_PARAMETER;
    const flags = dst.context_flags;
    const src = &tls_cpu.ctx;

    if ((flags & (WOW64_CONTEXT_CONTROL & 0xFFFF)) != 0) {
        dst.ebp = src.ebp;
        dst.eip = src.eip;
        dst.seg_cs = src.seg_cs;
        dst.eflags = src.eflags;
        dst.esp = src.esp;
        dst.seg_ss = src.seg_ss;
    }
    if ((flags & (WOW64_CONTEXT_INTEGER & 0xFFFF)) != 0) {
        dst.edi = src.edi;
        dst.esi = src.esi;
        dst.ebx = src.ebx;
        dst.edx = src.edx;
        dst.ecx = src.ecx;
        dst.eax = src.eax;
    }
    if ((flags & (WOW64_CONTEXT_SEGMENTS & 0xFFFF)) != 0) {
        dst.seg_gs = src.seg_gs;
        dst.seg_fs = src.seg_fs;
        dst.seg_es = src.seg_es;
        dst.seg_ds = src.seg_ds;
    }
    if ((flags & (WOW64_CONTEXT_DEBUG_REGISTERS & 0xFFFF)) != 0) {
        dst.dr0 = src.dr0;
        dst.dr1 = src.dr1;
        dst.dr2 = src.dr2;
        dst.dr3 = src.dr3;
        dst.dr6 = src.dr6;
        dst.dr7 = src.dr7;
    }
    if ((flags & (WOW64_CONTEXT_FLOATING_POINT & 0xFFFF)) != 0) {
        dst.float_save = src.float_save;
    }
    if ((flags & (WOW64_CONTEXT_EXTENDED_REGISTERS & 0xFFFF)) != 0) {
        dst.extended_registers = src.extended_registers;
    }
    return STATUS_SUCCESS;
}

pub export fn BTCpuSetContext(
    thread_handle: usize,
    process_handle: usize,
    unknown: ?*anyopaque,
    context: ?*const WOW64_CONTEXT,
) callconv(win_cc) NTSTATUS {
    _ = process_handle;
    _ = unknown;
    if (thread_handle == 0) return STATUS_INVALID_HANDLE;
    const src = context orelse return STATUS_INVALID_PARAMETER;
    const flags = src.context_flags;
    const dst = &tls_cpu.ctx;

    if ((flags & (WOW64_CONTEXT_CONTROL & 0xFFFF)) != 0) {
        dst.ebp = src.ebp;
        dst.eip = src.eip;
        dst.seg_cs = src.seg_cs;
        dst.eflags = src.eflags;
        dst.esp = src.esp;
        dst.seg_ss = src.seg_ss;
    }
    if ((flags & (WOW64_CONTEXT_INTEGER & 0xFFFF)) != 0) {
        dst.edi = src.edi;
        dst.esi = src.esi;
        dst.ebx = src.ebx;
        dst.edx = src.edx;
        dst.ecx = src.ecx;
        dst.eax = src.eax;
    }
    if ((flags & (WOW64_CONTEXT_SEGMENTS & 0xFFFF)) != 0) {
        dst.seg_gs = src.seg_gs;
        dst.seg_fs = src.seg_fs;
        dst.seg_es = src.seg_es;
        dst.seg_ds = src.seg_ds;
    }
    if ((flags & (WOW64_CONTEXT_DEBUG_REGISTERS & 0xFFFF)) != 0) {
        dst.dr0 = src.dr0;
        dst.dr1 = src.dr1;
        dst.dr2 = src.dr2;
        dst.dr3 = src.dr3;
        dst.dr6 = src.dr6;
        dst.dr7 = src.dr7;
    }
    if ((flags & (WOW64_CONTEXT_FLOATING_POINT & 0xFFFF)) != 0) {
        dst.float_save = src.float_save;
    }
    if ((flags & (WOW64_CONTEXT_EXTENDED_REGISTERS & 0xFFFF)) != 0) {
        dst.extended_registers = src.extended_registers;
    }
    return STATUS_SUCCESS;
}

pub export fn BTCpuGetBopCode() callconv(win_cc) [*]const u8 {
    return &bop_transition_stub;
}

pub export fn BTCpuIsProcessorFeaturePresent(feature: u32) callconv(win_cc) u8 {
    if (builtin.cpu.arch == .x86_64) {
        const info = cpuCpuid(1, 0);
        return switch (feature) {
            PF_FLOATING_POINT_PRECISION_ERRATA, PF_FLOATING_POINT_EMULATED => 0,
            PF_COMPARE_EXCHANGE_DOUBLE => if ((info.edx & (1 << 8)) != 0) 1 else 0,
            PF_MMX_INSTRUCTIONS_AVAILABLE => if ((info.edx & (1 << 23)) != 0) 1 else 0,
            PF_XMMI_INSTRUCTIONS_AVAILABLE => if ((info.edx & (1 << 25)) != 0) 1 else 0,
            PF_RDTSC_INSTRUCTION_AVAILABLE => if ((info.edx & (1 << 4)) != 0) 1 else 0,
            PF_PAE_ENABLED => if ((info.edx & (1 << 6)) != 0) 1 else 0,
            PF_XMMI64_INSTRUCTIONS_AVAILABLE => if ((info.edx & (1 << 26)) != 0) 1 else 0,
            PF_NX_ENABLED, PF_FASTFAIL_AVAILABLE => 1,
            PF_SSE3_INSTRUCTIONS_AVAILABLE => if ((info.ecx & 1) != 0) 1 else 0,
            PF_COMPARE_EXCHANGE128 => if ((info.ecx & (1 << 13)) != 0) 1 else 0,
            else => 0,
        };
    }
    // Emulated baseline on x86 / aarch64 targets
    return switch (feature) {
        PF_COMPARE_EXCHANGE_DOUBLE,
        PF_MMX_INSTRUCTIONS_AVAILABLE,
        PF_XMMI_INSTRUCTIONS_AVAILABLE,
        PF_RDTSC_INSTRUCTION_AVAILABLE,
        PF_XMMI64_INSTRUCTIONS_AVAILABLE,
        PF_NX_ENABLED,
        PF_FASTFAIL_AVAILABLE,
        => 1,
        else => 0,
    };
}

pub export fn BTCpuTurboThunkControl(enable: u32) callconv(win_cc) NTSTATUS {
    g_turbo_thunk_state.store(if (enable != 0) 1 else 0, .release);
    return STATUS_SUCCESS;
}

pub export fn BTCpuFlushInstructionCache2(base_address: ?*const anyopaque, size: usize) callconv(win_cc) void {
    _ = base_address;
    _ = size;
    cpuBarrier();
    tls_cpu.icache_flushes += 1;
    _ = g_total_icache_flushes.fetchAdd(1, .monotonic);
}

pub export fn BTCpuNotifyMemoryDirty(base_address: ?*anyopaque, size: usize) callconv(win_cc) void {
    _ = base_address;
    _ = size;
    cpuBarrier();
    tls_cpu.dirty_notifications += 1;
    _ = g_total_dirty_ranges.fetchAdd(1, .monotonic);
}

pub export fn BTCpuSuspendLocalThread(
    thread_handle: usize,
    previous_suspend_count: ?*u32,
) callconv(win_cc) NTSTATUS {
    if (thread_handle == 0) return STATUS_INVALID_HANDLE;
    const prev = tls_cpu.suspend_count;
    tls_cpu.suspend_count +|= 1;
    if (previous_suspend_count) |out| out.* = prev;
    return STATUS_SUCCESS;
}

pub export fn VodkaGetUnixOpcode() callconv(win_cc) u32 {
    return VODKA_UNIX_OPCODE_MAGIC;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

test "wow64cpu init, context save/restore, barriers, and features" {
    try std.testing.expectEqual(STATUS_SUCCESS, BTCpuProcessInit());
    try std.testing.expectEqual(STATUS_SUCCESS, BTCpuThreadInit());

    var in_ctx = WOW64_CONTEXT{
        .context_flags = WOW64_CONTEXT_CONTROL | WOW64_CONTEXT_INTEGER,
        .eax = 0x11223344,
        .ebx = 0x55667788,
        .eip = 0x00405000,
        .esp = 0x0018FE00,
        .eflags = 0x00000302, // TF set
    };
    try std.testing.expectEqual(STATUS_SUCCESS, BTCpuSetContext(1, 1, null, &in_ctx));

    try std.testing.expectEqual(STATUS_SUCCESS, BTCpuResetToConsistentState(null));

    var out_ctx = WOW64_CONTEXT{ .context_flags = WOW64_CONTEXT_CONTROL | WOW64_CONTEXT_INTEGER };
    try std.testing.expectEqual(STATUS_SUCCESS, BTCpuGetContext(1, 1, null, &out_ctx));
    try std.testing.expectEqual(@as(u32, 0x11223344), out_ctx.eax);
    try std.testing.expectEqual(@as(u32, 0x00000202), out_ctx.eflags); // TF cleared

    BTCpuSimulate();
    try std.testing.expect(tls_cpu.simulate_steps >= 1);

    const bop = BTCpuGetBopCode();
    try std.testing.expectEqual(@as(u8, 0xEA), bop[0]);
    try std.testing.expectEqual(@as(u8, 0xC3), bop[7]);

    try std.testing.expectEqual(@as(u8, 1), BTCpuIsProcessorFeaturePresent(PF_NX_ENABLED));
    try std.testing.expectEqual(STATUS_SUCCESS, BTCpuTurboThunkControl(0));
    try std.testing.expectEqual(@as(u32, 0), g_turbo_thunk_state.load(.acquire));

    BTCpuFlushInstructionCache2(null, 4096);
    BTCpuNotifyMemoryDirty(null, 4096);
    try std.testing.expect(tls_cpu.icache_flushes >= 1);
    try std.testing.expect(tls_cpu.dirty_notifications >= 1);

    var prev: u32 = 99;
    try std.testing.expectEqual(STATUS_SUCCESS, BTCpuSuspendLocalThread(3, &prev));
    try std.testing.expectEqual(@as(u32, 0), prev);
    try std.testing.expectEqual(VODKA_UNIX_OPCODE_MAGIC, VodkaGetUnixOpcode());

    BTCpuThreadTerm();
    try std.testing.expect(!tls_cpu.initialized);
}
