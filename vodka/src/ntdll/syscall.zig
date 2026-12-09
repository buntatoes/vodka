// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka ntdll Unix syscall dispatcher and core NT runtime syscalls
// (NtQuerySystemTime, NtQueryPerformanceCounter, NtDelayExecution, virtual memory).

const std = @import("std");
const virtual = @import("virtual.zig");
const vm_h = @import("vm_core_h");

pub const Status = u32;
pub const STATUS_SUCCESS: Status = 0x00000000;
pub const STATUS_INVALID_PARAMETER: Status = 0xc000000d;
pub const STATUS_NOT_IMPLEMENTED: Status = 0xc0000002;
pub const STATUS_NO_MEMORY: Status = 0xc0000017;

pub const TICKS_PER_SEC: i64 = 10_000_000;
pub const TICKS_1601_TO_1970: i64 = 116_444_736_000_000_000;

const CLOCK_REALTIME: c_int = 0;
const builtin = @import("builtin");
const CLOCK_MONOTONIC: c_int = if (builtin.os.tag == .freebsd) 4 else 1;

const Timespec = extern struct {
    tv_sec: i64,
    tv_nsec: i64,
};

extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;

pub const SyscallId = enum(u32) {
    query_system_time = 0,
    query_performance_counter = 1,
    delay_execution = 2,
    allocate_virtual_memory = 3,
    free_virtual_memory = 4,
    protect_virtual_memory = 5,
    _,
};

pub const AllocVmArgs = extern struct {
    base_address: usize,
    region_size: usize,
    allocation_type: u32,
    protect: u32,
};

pub const FreeVmArgs = extern struct {
    base_address: usize,
    free_type: u32,
};

pub const ProtectVmArgs = extern struct {
    base_address: usize,
    region_size: usize,
    new_protect: u32,
    old_protect: u32,
};

pub const PerfCounterArgs = extern struct {
    counter: i64,
    frequency: i64,
};

pub fn ntQuerySystemTime(out_ticks: *i64) Status {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    if (clock_gettime(CLOCK_REALTIME, &ts) != 0) return STATUS_INVALID_PARAMETER;
    out_ticks.* = vm_h.vm_core_h__vm_nt_system_time(ts.tv_sec, ts.tv_nsec);
    return STATUS_SUCCESS;
}

pub fn ntQueryPerformanceCounter(counter: *i64, frequency: ?*i64) Status {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return STATUS_INVALID_PARAMETER;
    counter.* = vm_h.vm_core_h__vm_nt_perf_counter(ts.tv_sec, ts.tv_nsec);
    if (frequency) |f| f.* = TICKS_PER_SEC;
    return STATUS_SUCCESS;
}

pub fn ntDelayExecution(interval_100ns: i64) Status {
    const d = vm_h.vm_core_h__vm_nt_delay_to_timespec(interval_100ns);
    if (!d.should_sleep) return STATUS_SUCCESS;
    const req = Timespec{
        .tv_sec = d.tv_sec,
        .tv_nsec = d.tv_nsec,
    };
    _ = nanosleep(&req, null);
    return STATUS_SUCCESS;
}

pub const SyscallDispatcher = struct {
    vm: virtual.VirtualMemory,

    pub fn init(allocator: std.mem.Allocator) SyscallDispatcher {
        return .{ .vm = virtual.VirtualMemory.init(allocator) };
    }

    pub fn deinit(self: *SyscallDispatcher) void {
        self.vm.deinit();
    }

    pub fn dispatch(self: *SyscallDispatcher, id: u32, arg_ptr: ?*anyopaque) Status {
        const sc: SyscallId = @enumFromInt(id);
        switch (sc) {
            .query_system_time => {
                const out: *i64 = @ptrCast(@alignCast(arg_ptr orelse return STATUS_INVALID_PARAMETER));
                return ntQuerySystemTime(out);
            },
            .query_performance_counter => {
                const args: *PerfCounterArgs = @ptrCast(@alignCast(arg_ptr orelse return STATUS_INVALID_PARAMETER));
                return ntQueryPerformanceCounter(&args.counter, &args.frequency);
            },
            .delay_execution => {
                const interval: *const i64 = @ptrCast(@alignCast(arg_ptr orelse return STATUS_INVALID_PARAMETER));
                return ntDelayExecution(interval.*);
            },
            .allocate_virtual_memory => {
                const args: *AllocVmArgs = @ptrCast(@alignCast(arg_ptr orelse return STATUS_INVALID_PARAMETER));
                const reg = self.vm.allocate(args.base_address, args.region_size, args.allocation_type, args.protect) catch return STATUS_NO_MEMORY;
                args.base_address = reg.base;
                args.region_size = reg.size;
                return STATUS_SUCCESS;
            },
            .free_virtual_memory => {
                const args: *FreeVmArgs = @ptrCast(@alignCast(arg_ptr orelse return STATUS_INVALID_PARAMETER));
                self.vm.freeRegion(args.base_address, args.free_type) catch return STATUS_INVALID_PARAMETER;
                return STATUS_SUCCESS;
            },
            .protect_virtual_memory => {
                const args: *ProtectVmArgs = @ptrCast(@alignCast(arg_ptr orelse return STATUS_INVALID_PARAMETER));
                args.old_protect = self.vm.protectRegion(args.base_address, args.region_size, args.new_protect) catch return STATUS_INVALID_PARAMETER;
                return STATUS_SUCCESS;
            },
            else => return STATUS_NOT_IMPLEMENTED,
        }
    }
};

test "SyscallDispatcher handles NT time, QPC, delay, and virtual memory syscalls" {
    const allocator = std.testing.allocator;
    var disp = SyscallDispatcher.init(allocator);
    defer disp.deinit();

    var sys_time: i64 = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, disp.dispatch(@intFromEnum(SyscallId.query_system_time), &sys_time));
    try std.testing.expect(sys_time > TICKS_1601_TO_1970);

    var qpc = PerfCounterArgs{ .counter = 0, .frequency = 0 };
    try std.testing.expectEqual(STATUS_SUCCESS, disp.dispatch(@intFromEnum(SyscallId.query_performance_counter), &qpc));
    try std.testing.expectEqual(TICKS_PER_SEC, qpc.frequency);

    var alloc_args = AllocVmArgs{
        .base_address = 0,
        .region_size = 4096,
        .allocation_type = virtual.MEM_RESERVE | virtual.MEM_COMMIT,
        .protect = virtual.PAGE_READWRITE,
    };
    try std.testing.expectEqual(STATUS_SUCCESS, disp.dispatch(@intFromEnum(SyscallId.allocate_virtual_memory), &alloc_args));
    try std.testing.expect(alloc_args.base_address != 0);

    var prot_args = ProtectVmArgs{
        .base_address = alloc_args.base_address,
        .region_size = 4096,
        .new_protect = virtual.PAGE_READONLY,
        .old_protect = 0,
    };
    try std.testing.expectEqual(STATUS_SUCCESS, disp.dispatch(@intFromEnum(SyscallId.protect_virtual_memory), &prot_args));
    try std.testing.expectEqual(virtual.PAGE_READWRITE, prot_args.old_protect);

    var free_args = FreeVmArgs{
        .base_address = alloc_args.base_address,
        .free_type = virtual.MEM_RELEASE,
    };
    try std.testing.expectEqual(STATUS_SUCCESS, disp.dispatch(@intFromEnum(SyscallId.free_virtual_memory), &free_args));
}
