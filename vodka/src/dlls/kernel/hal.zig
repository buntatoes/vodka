// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch hal.dll — Hardware Abstraction Layer PE module providing
// IRQL management, spinlocks, queued spinlocks, fast mutexes, performance
// counter / processor stall, PCI/bus config emulation, DMA common buffers,
// software interrupts, and I/O port / MMIO register accessors.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("kernel_drv_core.zig");

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;
const KIRQL = core.KIRQL;
const KSPIN_LOCK = core.KSPIN_LOCK;
const KLOCK_QUEUE_HANDLE = core.KLOCK_QUEUE_HANDLE;
const FAST_MUTEX = core.FAST_MUTEX;
const LARGE_INTEGER = core.LARGE_INTEGER;
const PHYSICAL_ADDRESS = core.PHYSICAL_ADDRESS;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// Virtual HAL State (Queued Spinlocks, PCI Bus Config, Soft Interrupts, I/O Ports)
// ---------------------------------------------------------------------------

const MAX_QUEUED_LOCKS: usize = 32;
const PCI_CONFIG_BYTES: usize = 256;
const IO_PORT_BANK_SIZE: usize = 65536;

var g_queued_locks: [MAX_QUEUED_LOCKS]KSPIN_LOCK = @splat(0);
var g_soft_irq_mask: std.atomic.Value(u32) = .init(0);
var g_pci_lock: KSPIN_LOCK = 0;
var g_pci_config_space: [PCI_CONFIG_BYTES]u8 = initPciConfig();
var g_io_port_bank: [IO_PORT_BANK_SIZE]u8 = @splat(0);
var g_dummy_adapter: [64]u8 align(16) = @splat(0);

fn initPciConfig() [PCI_CONFIG_BYTES]u8 {
    var cfg: [PCI_CONFIG_BYTES]u8 = @splat(0);
    // From-scratch virtual Vodka PCI host bridge vendor/device IDs (0x1B36 / 0x0008)
    cfg[0] = 0x36;
    cfg[1] = 0x1B;
    cfg[2] = 0x08;
    cfg[3] = 0x00;
    cfg[8] = 0x01; // Revision
    cfg[11] = 0x06; // Bridge device class
    return cfg;
}

// ---------------------------------------------------------------------------
// DllMain
// ---------------------------------------------------------------------------

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ---------------------------------------------------------------------------
// IRQL & Spinlock Exports
// ---------------------------------------------------------------------------

pub export fn KeGetCurrentIrql() callconv(win_cc) KIRQL {
    return core.keGetCurrentIrql();
}

pub export fn KfRaiseIrql(new_irql: KIRQL) callconv(win_cc) KIRQL {
    return core.kfRaiseIrql(new_irql);
}

pub export fn KfLowerIrql(new_irql: KIRQL) callconv(win_cc) void {
    core.keLowerIrql(new_irql);
}

pub export fn KeRaiseIrql(new_irql: KIRQL, old_irql: ?*KIRQL) callconv(win_cc) void {
    const prev = core.kfRaiseIrql(new_irql);
    if (old_irql) |out| out.* = prev;
}

pub export fn KeLowerIrql(new_irql: KIRQL) callconv(win_cc) void {
    core.keLowerIrql(new_irql);
}

pub export fn KeRaiseIrqlToDpcLevel() callconv(win_cc) KIRQL {
    return core.kfRaiseIrql(core.DISPATCH_LEVEL);
}

pub export fn KeAcquireSpinLock(spin_lock: ?*KSPIN_LOCK, old_irql: ?*KIRQL) callconv(win_cc) void {
    const lock = spin_lock orelse return;
    var prev: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(lock, &prev);
    if (old_irql) |out| out.* = prev;
}

pub export fn KeReleaseSpinLock(spin_lock: ?*KSPIN_LOCK, new_irql: KIRQL) callconv(win_cc) void {
    const lock = spin_lock orelse return;
    core.keReleaseSpinLock(lock, new_irql);
}

pub export fn KfAcquireSpinLock(spin_lock: ?*KSPIN_LOCK) callconv(win_cc) KIRQL {
    const lock = spin_lock orelse return core.keGetCurrentIrql();
    var prev: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(lock, &prev);
    return prev;
}

pub export fn KfReleaseSpinLock(spin_lock: ?*KSPIN_LOCK, new_irql: KIRQL) callconv(win_cc) void {
    const lock = spin_lock orelse return;
    core.keReleaseSpinLock(lock, new_irql);
}

pub export fn KeAcquireInStackQueuedSpinLock(
    spin_lock: ?*KSPIN_LOCK,
    lock_handle: ?*KLOCK_QUEUE_HANDLE,
) callconv(win_cc) void {
    const lock = spin_lock orelse return;
    const h = lock_handle orelse return;
    h.lock_queue_next = null;
    h.lock_queue_lock = lock;
    core.keAcquireSpinLock(lock, &h.old_irql);
}

pub export fn KeReleaseInStackQueuedSpinLock(lock_handle: ?*KLOCK_QUEUE_HANDLE) callconv(win_cc) void {
    const h = lock_handle orelse return;
    const lock = h.lock_queue_lock orelse return;
    core.keReleaseSpinLock(lock, h.old_irql);
    h.lock_queue_lock = null;
}

pub export fn KeAcquireQueuedSpinLock(number: usize) callconv(win_cc) KIRQL {
    const idx = number % MAX_QUEUED_LOCKS;
    var prev: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&g_queued_locks[idx], &prev);
    return prev;
}

pub export fn KeReleaseQueuedSpinLock(number: usize, old_irql: KIRQL) callconv(win_cc) void {
    const idx = number % MAX_QUEUED_LOCKS;
    core.keReleaseSpinLock(&g_queued_locks[idx], old_irql);
}

pub export fn KeTryToAcquireQueuedSpinLock(number: usize, old_irql: ?*KIRQL) callconv(win_cc) u8 {
    const idx = number % MAX_QUEUED_LOCKS;
    const prev = core.kfRaiseIrql(core.DISPATCH_LEVEL);
    if (core.keTryToAcquireSpinLock(&g_queued_locks[idx])) {
        if (old_irql) |out| out.* = prev;
        return 1;
    }
    core.keLowerIrql(prev);
    return 0;
}

// ---------------------------------------------------------------------------
// Fast Mutexes
// ---------------------------------------------------------------------------

pub export fn ExAcquireFastMutex(fast_mutex: ?*FAST_MUTEX) callconv(win_cc) void {
    const fm = fast_mutex orelse return;
    const prev = core.kfRaiseIrql(core.APC_LEVEL);
    while (@cmpxchgWeak(i32, &fm.count, 1, 0, .acquire, .monotonic) != null) {
        _ = @atomicRmw(u32, &fm.contention, .Add, 1, .monotonic);
        std.atomic.spinLoopHint();
    }
    fm.old_irql = prev;
}

pub export fn ExReleaseFastMutex(fast_mutex: ?*FAST_MUTEX) callconv(win_cc) void {
    const fm = fast_mutex orelse return;
    const old: KIRQL = @truncate(fm.old_irql);
    @atomicStore(i32, &fm.count, 1, .release);
    core.keLowerIrql(old);
}

pub export fn ExTryToAcquireFastMutex(fast_mutex: ?*FAST_MUTEX) callconv(win_cc) u8 {
    const fm = fast_mutex orelse return 0;
    const prev = core.kfRaiseIrql(core.APC_LEVEL);
    if (@cmpxchgStrong(i32, &fm.count, 1, 0, .acquire, .monotonic) == null) {
        fm.old_irql = prev;
        return 1;
    }
    core.keLowerIrql(prev);
    return 0;
}

// ---------------------------------------------------------------------------
// Timers & Processor Stall
// ---------------------------------------------------------------------------

pub export fn KeQueryPerformanceCounter(perf_freq: ?*LARGE_INTEGER) callconv(win_cc) LARGE_INTEGER {
    return core.keQueryPerformanceCounter(perf_freq);
}

pub export fn KeStallExecutionProcessor(microseconds: u32) callconv(win_cc) void {
    core.keStallExecutionProcessor(microseconds);
}

// ---------------------------------------------------------------------------
// Bus Configuration, DMA Common Buffers, Interrupts
// ---------------------------------------------------------------------------

pub export fn HalGetBusDataByOffset(
    bus_data_type: u32,
    bus_number: u32,
    slot_number: u32,
    buffer: ?[*]u8,
    offset: u32,
    length: u32,
) callconv(win_cc) u32 {
    _ = bus_data_type;
    _ = bus_number;
    _ = slot_number;
    const dst = buffer orelse return 0;
    if (offset >= PCI_CONFIG_BYTES or length == 0) return 0;

    var old_irql: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&g_pci_lock, &old_irql);
    defer core.keReleaseSpinLock(&g_pci_lock, old_irql);

    const start: usize = @intCast(offset);
    const n: usize = @min(@as(usize, length), PCI_CONFIG_BYTES - start);
    for (0..n) |i| dst[i] = g_pci_config_space[start + i];
    return @intCast(n);
}

pub export fn HalGetBusData(
    bus_data_type: u32,
    bus_number: u32,
    slot_number: u32,
    buffer: ?[*]u8,
    length: u32,
) callconv(win_cc) u32 {
    return HalGetBusDataByOffset(bus_data_type, bus_number, slot_number, buffer, 0, length);
}

pub export fn HalSetBusDataByOffset(
    bus_data_type: u32,
    bus_number: u32,
    slot_number: u32,
    buffer: ?[*]const u8,
    offset: u32,
    length: u32,
) callconv(win_cc) u32 {
    _ = bus_data_type;
    _ = bus_number;
    _ = slot_number;
    const src = buffer orelse return 0;
    if (offset >= PCI_CONFIG_BYTES or length == 0) return 0;

    var old_irql: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&g_pci_lock, &old_irql);
    defer core.keReleaseSpinLock(&g_pci_lock, old_irql);

    const start: usize = @intCast(offset);
    const n: usize = @min(@as(usize, length), PCI_CONFIG_BYTES - start);
    for (0..n) |i| g_pci_config_space[start + i] = src[i];
    return @intCast(n);
}

pub export fn HalSetBusData(
    bus_data_type: u32,
    bus_number: u32,
    slot_number: u32,
    buffer: ?[*]const u8,
    length: u32,
) callconv(win_cc) u32 {
    return HalSetBusDataByOffset(bus_data_type, bus_number, slot_number, buffer, 0, length);
}

pub export fn HalTranslateBusAddress(
    interface_type: u32,
    bus_number: u32,
    bus_address: PHYSICAL_ADDRESS,
    address_space: ?*u32,
    translated_address: ?*PHYSICAL_ADDRESS,
) callconv(win_cc) u8 {
    _ = interface_type;
    _ = bus_number;
    const out = translated_address orelse return 0;
    out.quad_part = bus_address.quad_part;
    if (address_space) |as_ptr| {
        as_ptr.* = 0; // Memory space
    }
    return 1;
}

pub export fn HalAllocateCommonBuffer(
    dma_adapter: ?*anyopaque,
    length: u32,
    logical_address: ?*PHYSICAL_ADDRESS,
    cache_enabled: u8,
) callconv(win_cc) ?*anyopaque {
    _ = dma_adapter;
    _ = cache_enabled;
    const ptr = core.exAllocatePoolWithTag(0, @as(usize, length), 0x414D_4448) orelse return null; // 'HDMA'
    if (logical_address) |la| {
        la.* = core.mmGetPhysicalAddress(ptr);
    }
    return ptr;
}

pub export fn HalFreeCommonBuffer(
    dma_adapter: ?*anyopaque,
    length: u32,
    logical_address: PHYSICAL_ADDRESS,
    virtual_address: ?*anyopaque,
    cache_enabled: u8,
) callconv(win_cc) void {
    _ = dma_adapter;
    _ = length;
    _ = logical_address;
    _ = cache_enabled;
    core.exFreePoolWithTag(virtual_address, 0x414D_4448);
}

pub export fn HalGetAdapter(
    device_description: ?*const anyopaque,
    number_of_map_registers: ?*u32,
) callconv(win_cc) ?*anyopaque {
    _ = device_description;
    if (number_of_map_registers) |regs| {
        regs.* = 64;
    }
    return @ptrCast(&g_dummy_adapter);
}

pub export fn HalGetInterruptVector(
    interface_type: u32,
    bus_number: u32,
    bus_interrupt_level: u32,
    bus_interrupt_vector: u32,
    irql: ?*KIRQL,
    affinity: ?*usize,
) callconv(win_cc) u32 {
    _ = interface_type;
    _ = bus_number;
    if (irql) |out_irql| {
        const clamped: u32 = @min(bus_interrupt_level, 20);
        out_irql.* = @intCast(core.DISPATCH_LEVEL + 1 + clamped);
    }
    if (affinity) |out_aff| out_aff.* = 1;
    return 0x30 + (bus_interrupt_vector & 0x7F);
}

pub export fn HalRequestSoftwareInterrupt(request_irql: KIRQL) callconv(win_cc) void {
    const bit: u5 = @truncate(request_irql & 31);
    _ = g_soft_irq_mask.fetchOr(@as(u32, 1) << bit, .acq_rel);
}

pub export fn HalClearSoftwareInterrupt(request_irql: KIRQL) callconv(win_cc) void {
    const bit: u5 = @truncate(request_irql & 31);
    _ = g_soft_irq_mask.fetchAnd(~(@as(u32, 1) << bit), .acq_rel);
}

// ---------------------------------------------------------------------------
// Virtualized I/O Port & Volatile MMIO Register Accessors
// ---------------------------------------------------------------------------

fn portIndex(port: ?*anyopaque) usize {
    const p = port orelse return 0;
    return @intFromPtr(p) & (IO_PORT_BANK_SIZE - 1);
}

pub export fn READ_PORT_UCHAR(port: ?*anyopaque) callconv(win_cc) u8 {
    return g_io_port_bank[portIndex(port)];
}

pub export fn READ_PORT_USHORT(port: ?*anyopaque) callconv(win_cc) u16 {
    const idx = portIndex(port) & ~@as(usize, 1);
    return std.mem.readInt(u16, g_io_port_bank[idx..][0..2], .little);
}

pub export fn READ_PORT_ULONG(port: ?*anyopaque) callconv(win_cc) u32 {
    const idx = portIndex(port) & ~@as(usize, 3);
    return std.mem.readInt(u32, g_io_port_bank[idx..][0..4], .little);
}

pub export fn WRITE_PORT_UCHAR(port: ?*anyopaque, value: u8) callconv(win_cc) void {
    g_io_port_bank[portIndex(port)] = value;
}

pub export fn WRITE_PORT_USHORT(port: ?*anyopaque, value: u16) callconv(win_cc) void {
    const idx = portIndex(port) & ~@as(usize, 1);
    std.mem.writeInt(u16, g_io_port_bank[idx..][0..2], value, .little);
}

pub export fn WRITE_PORT_ULONG(port: ?*anyopaque, value: u32) callconv(win_cc) void {
    const idx = portIndex(port) & ~@as(usize, 3);
    std.mem.writeInt(u32, g_io_port_bank[idx..][0..4], value, .little);
}

pub export fn READ_REGISTER_UCHAR(register: ?*volatile u8) callconv(win_cc) u8 {
    const reg = register orelse return 0;
    return reg.*;
}

pub export fn READ_REGISTER_USHORT(register: ?*volatile u16) callconv(win_cc) u16 {
    const reg = register orelse return 0;
    return reg.*;
}

pub export fn READ_REGISTER_ULONG(register: ?*volatile u32) callconv(win_cc) u32 {
    const reg = register orelse return 0;
    return reg.*;
}

pub export fn WRITE_REGISTER_UCHAR(register: ?*volatile u8, value: u8) callconv(win_cc) void {
    const reg = register orelse return;
    reg.* = value;
}

pub export fn WRITE_REGISTER_USHORT(register: ?*volatile u16, value: u16) callconv(win_cc) void {
    const reg = register orelse return;
    reg.* = value;
}

pub export fn WRITE_REGISTER_ULONG(register: ?*volatile u32, value: u32) callconv(win_cc) void {
    const reg = register orelse return;
    reg.* = value;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

test "hal IRQL, queued spinlocks, fast mutex, PCI bus config, DMA, ports, and MMIO registers" {
    // IRQL raise/lower
    const prev = KeRaiseIrqlToDpcLevel();
    try std.testing.expectEqual(core.DISPATCH_LEVEL, KeGetCurrentIrql());
    KeLowerIrql(prev);
    try std.testing.expectEqual(core.PASSIVE_LEVEL, KeGetCurrentIrql());

    // In-stack queued spinlock
    var lock: KSPIN_LOCK = 0;
    var qh: KLOCK_QUEUE_HANDLE = .{};
    KeAcquireInStackQueuedSpinLock(&lock, &qh);
    try std.testing.expectEqual(core.DISPATCH_LEVEL, KeGetCurrentIrql());
    KeReleaseInStackQueuedSpinLock(&qh);
    try std.testing.expectEqual(core.PASSIVE_LEVEL, KeGetCurrentIrql());

    // Numbered queued spinlock
    var q_old: KIRQL = 0;
    try std.testing.expectEqual(@as(u8, 1), KeTryToAcquireQueuedSpinLock(4, &q_old));
    KeReleaseQueuedSpinLock(4, q_old);

    // Fast mutex
    var fm: FAST_MUTEX = .{};
    try std.testing.expectEqual(@as(u8, 1), ExTryToAcquireFastMutex(&fm));
    try std.testing.expectEqual(core.APC_LEVEL, KeGetCurrentIrql());
    ExReleaseFastMutex(&fm);
    try std.testing.expectEqual(core.PASSIVE_LEVEL, KeGetCurrentIrql());

    // PCI bus data read/write
    var vendor: [4]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 4), HalGetBusData(4, 0, 0, &vendor, 4));
    try std.testing.expectEqual(@as(u8, 0x36), vendor[0]);
    try std.testing.expectEqual(@as(u8, 0x1B), vendor[1]);

    const patch = [_]u8{ 0xAA, 0xBB };
    try std.testing.expectEqual(@as(u32, 2), HalSetBusDataByOffset(4, 0, 0, &patch, 0x40, 2));
    var readback = [_]u8{ 0, 0 };
    try std.testing.expectEqual(@as(u32, 2), HalGetBusDataByOffset(4, 0, 0, &readback, 0x40, 2));
    try std.testing.expectEqualSlices(u8, &patch, &readback);

    // DMA common buffer + adapter
    var map_regs: u32 = 0;
    const adapter = HalGetAdapter(null, &map_regs).?;
    try std.testing.expectEqual(@as(u32, 64), map_regs);
    var phys: PHYSICAL_ADDRESS = .{};
    const dma_va = HalAllocateCommonBuffer(adapter, 512, &phys, 1).?;
    try std.testing.expect(phys.quad_part != 0);
    HalFreeCommonBuffer(adapter, 512, phys, dma_va, 1);

    // Software interrupts
    HalRequestSoftwareInterrupt(core.DISPATCH_LEVEL);
    try std.testing.expect((g_soft_irq_mask.load(.acquire) & (1 << core.DISPATCH_LEVEL)) != 0);
    HalClearSoftwareInterrupt(core.DISPATCH_LEVEL);
    try std.testing.expect((g_soft_irq_mask.load(.acquire) & (1 << core.DISPATCH_LEVEL)) == 0);

    // Virtual I/O ports & volatile registers
    const p32: *anyopaque = @ptrFromInt(0x0CF8);
    WRITE_PORT_ULONG(p32, 0x8000_1234);
    try std.testing.expectEqual(@as(u32, 0x8000_1234), READ_PORT_ULONG(p32));

    var mmio_u32: u32 = 0;
    WRITE_REGISTER_ULONG(&mmio_u32, 0xDEADBEEF);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), READ_REGISTER_ULONG(&mmio_u32));

    // QPC & Stall
    var freq: LARGE_INTEGER = .{};
    const t0 = KeQueryPerformanceCounter(&freq);
    KeStallExecutionProcessor(5);
    const t1 = KeQueryPerformanceCounter(null);
    try std.testing.expect(t1.quad_part > t0.quad_part);
    try std.testing.expectEqual(@as(i64, 10_000_000), freq.quad_part);
}
