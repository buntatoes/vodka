// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Microsoft Concurrency Runtime (ConcRT) & OpenMP 2.0/3.0
// runtime engine. Self-contained, syscall-free, 32-bit x86 safe (no 64-bit
// atomics), portable across x86_64-windows, x86-windows, aarch64-windows,
// and host `zig test`.

const std = @import("std");
const builtin = @import("builtin");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ============================================================================
// Portable PE DLL ABI Helpers
// ============================================================================

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub inline fn dllTrue() DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub inline fn dllFalse() DllBool {
    return if (builtin.os.tag == .windows) .FALSE else 0;
}

pub const S_OK: i32 = 0;
pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));

// ============================================================================
// 32-Bit Safe SpinLock & Striped Lock Table (Zero 64-Bit Atomics)
// ============================================================================

pub const SpinLock = extern struct {
    state: u32 = 0,

    pub fn lock(self: *SpinLock) void {
        while (@cmpxchgWeak(u32, &self.state, 0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn tryLock(self: *SpinLock) bool {
        return @cmpxchgStrong(u32, &self.state, 0, 1, .acquire, .monotonic) == null;
    }

    pub fn unlock(self: *SpinLock) void {
        @atomicStore(u32, &self.state, 0, .release);
    }
};

const STRIPE_COUNT: usize = 64;
var g_atomic_stripes: [STRIPE_COUNT]SpinLock = @splat(.{});

inline fn stripeForPtr(ptr: usize) *SpinLock {
    const idx: usize = ((ptr >> 3) ^ (ptr >> 9)) & (STRIPE_COUNT - 1);
    return &g_atomic_stripes[idx];
}

// ============================================================================
// Monotonic High-Resolution Wall Clock (Syscall-Free, 32-Bit Safe)
// ============================================================================

var g_clock_lock: SpinLock = .{};
var g_clock_ticks_us: u64 = 1_000_000; // Start at 1.000000s

pub fn clockAdvanceMicros(delta_us: u64) u64 {
    g_clock_lock.lock();
    defer g_clock_lock.unlock();
    g_clock_ticks_us +%= delta_us;
    return g_clock_ticks_us;
}

pub fn clockReadMicros() u64 {
    return clockAdvanceMicros(1);
}

// ============================================================================
// ConcRT Fixed-Pool Suballocator (16-Byte Aligned, Coalescing Free-List)
// ============================================================================

const POOL_CAPACITY: usize = 512 * 1024; // 512 KiB static arena
const BLOCK_MAGIC: u32 = 0x5643_5254; // "VCRT"
const BLOCK_ALIGN: usize = 16;

const BlockHeader = extern struct {
    magic: u32,
    size: u32, // Payload size in bytes (multiple of 16)
    in_use: u32,
    reserved: u32,
};

comptime {
    std.debug.assert(@sizeOf(BlockHeader) == BLOCK_ALIGN);
}

pub const AllocatorStats = struct {
    capacity: usize,
    allocated_bytes: usize,
    active_blocks: u32,
    total_allocs: u32,
    total_frees: u32,
};

var g_pool_lock: SpinLock = .{};
var g_pool_initialized: bool = false;
var g_pool_mem: [POOL_CAPACITY]u8 align(BLOCK_ALIGN) = @splat(0);
var g_pool_allocated_bytes: usize = 0;
var g_pool_active_blocks: u32 = 0;
var g_pool_total_allocs: u32 = 0;
var g_pool_total_frees: u32 = 0;

fn poolInitLocked() void {
    if (g_pool_initialized) return;
    const hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[0]));
    hdr.* = .{
        .magic = BLOCK_MAGIC,
        .size = @intCast(POOL_CAPACITY - @sizeOf(BlockHeader)),
        .in_use = 0,
        .reserved = 0,
    };
    g_pool_allocated_bytes = 0;
    g_pool_active_blocks = 0;
    g_pool_initialized = true;
}

inline fn alignUp16(n: usize) usize {
    const req: usize = if (n == 0) BLOCK_ALIGN else n;
    return (req + (BLOCK_ALIGN - 1)) & ~@as(usize, BLOCK_ALIGN - 1);
}

fn coalesceFreeBlocksLocked() void {
    var offset: usize = 0;
    while (offset + @sizeOf(BlockHeader) <= POOL_CAPACITY) {
        const hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[offset]));
        if (hdr.magic != BLOCK_MAGIC) break;
        const step: usize = @sizeOf(BlockHeader) + @as(usize, hdr.size);
        const next_off: usize = offset + step;
        if (hdr.in_use == 0 and next_off + @sizeOf(BlockHeader) <= POOL_CAPACITY) {
            const next_hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[next_off]));
            if (next_hdr.magic == BLOCK_MAGIC and next_hdr.in_use == 0) {
                hdr.size += @as(u32, @intCast(@sizeOf(BlockHeader))) + next_hdr.size;
                next_hdr.magic = 0;
                continue;
            }
        }
        if (step == 0) break;
        offset = next_off;
    }
}

pub fn concrtAlloc(num_bytes: usize) callconv(.c) ?*anyopaque {
    if (num_bytes > POOL_CAPACITY - @sizeOf(BlockHeader)) return null;
    const aligned_req: usize = alignUp16(num_bytes);
    if (aligned_req > POOL_CAPACITY - @sizeOf(BlockHeader)) return null;

    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    poolInitLocked();

    var offset: usize = 0;
    while (offset + @sizeOf(BlockHeader) <= POOL_CAPACITY) {
        const hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[offset]));
        if (hdr.magic != BLOCK_MAGIC) break;
        const blk_size: usize = hdr.size;
        if (hdr.in_use == 0 and blk_size >= aligned_req) {
            const leftover: usize = blk_size - aligned_req;
            if (leftover >= @sizeOf(BlockHeader) + BLOCK_ALIGN) {
                const split_off: usize = offset + @sizeOf(BlockHeader) + aligned_req;
                const split_hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[split_off]));
                split_hdr.* = .{
                    .magic = BLOCK_MAGIC,
                    .size = @intCast(leftover - @sizeOf(BlockHeader)),
                    .in_use = 0,
                    .reserved = 0,
                };
                hdr.size = @intCast(aligned_req);
            }
            hdr.in_use = 1;
            g_pool_allocated_bytes += hdr.size;
            g_pool_active_blocks += 1;
            g_pool_total_allocs +%= 1;
            const payload_off: usize = offset + @sizeOf(BlockHeader);
            return @ptrCast(&g_pool_mem[payload_off]);
        }
        offset += @sizeOf(BlockHeader) + blk_size;
    }
    return null;
}

pub fn concrtFree(ptr: ?*anyopaque) callconv(.c) void {
    const raw = ptr orelse return;
    const addr: usize = @intFromPtr(raw);
    const base: usize = @intFromPtr(&g_pool_mem[0]);
    const limit: usize = base + POOL_CAPACITY;
    if (addr < base + @sizeOf(BlockHeader) or addr >= limit) return;

    const rel: usize = addr - base;
    if ((rel & (BLOCK_ALIGN - 1)) != 0) return;

    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    if (!g_pool_initialized) return;

    const hdr_off: usize = rel - @sizeOf(BlockHeader);
    const hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[hdr_off]));
    if (hdr.magic != BLOCK_MAGIC or hdr.in_use == 0) return;

    hdr.in_use = 0;
    if (g_pool_allocated_bytes >= hdr.size) {
        g_pool_allocated_bytes -= hdr.size;
    } else {
        g_pool_allocated_bytes = 0;
    }
    if (g_pool_active_blocks > 0) g_pool_active_blocks -= 1;
    g_pool_total_frees +%= 1;
    coalesceFreeBlocksLocked();
}

pub fn getAllocatorStats() AllocatorStats {
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    poolInitLocked();
    return .{
        .capacity = POOL_CAPACITY,
        .allocated_bytes = g_pool_allocated_bytes,
        .active_blocks = g_pool_active_blocks,
        .total_allocs = g_pool_total_allocs,
        .total_frees = g_pool_total_frees,
    };
}

// ============================================================================
// ConcRT SchedulerPolicy Key/Value Store
// ============================================================================

pub const PolicyElementKey = enum(u32) {
    MinConcurrency = 0,
    MaxConcurrency = 1,
    TargetOversubscriptionFactor = 2,
    LocalContextCacheSize = 3,
    ContextStackSize = 4,
    ContextPriority = 5,
    SchedulingProtocol = 6,
    DynamicProgressFeedback = 7,
    WinRTInitialization = 8,
    MaxPolicyElementKey = 9,
};

pub const MAX_POLICY_ELEMENT_KEY: usize = @intFromEnum(PolicyElementKey.MaxPolicyElementKey);
pub const POLICY_INVALID_VALUE: u32 = 0xFFFF_FFFE;
pub const MAX_EXECUTION_RESOURCES: u32 = 0xFFFF_FFFF;
pub const INHERIT_THREAD_PRIORITY: u32 = 0xFFFF_FFFF;

pub const ENHANCE_SCHEDULE_GROUP_LOCALITY: u32 = 0;
pub const ENHANCE_FORWARD_PROGRESS: u32 = 1;
pub const DYNAMIC_PROGRESS_FEEDBACK_DISABLED: u32 = 0;
pub const DYNAMIC_PROGRESS_FEEDBACK_ENABLED: u32 = 1;
pub const DO_NOT_INITIALIZE_WINRT: u32 = 0;
pub const INITIALIZE_WINRT_AS_MTA: u32 = 1;

pub const SchedulerPolicy = extern struct {
    values: [MAX_POLICY_ELEMENT_KEY]u32 = .{
        1, // MinConcurrency
        DEFAULT_PROCESSOR_COUNT, // MaxConcurrency
        1, // TargetOversubscriptionFactor
        8, // LocalContextCacheSize
        0, // ContextStackSize (OS default)
        INHERIT_THREAD_PRIORITY, // ContextPriority
        ENHANCE_SCHEDULE_GROUP_LOCALITY, // SchedulingProtocol
        DYNAMIC_PROGRESS_FEEDBACK_ENABLED, // DynamicProgressFeedback
        DO_NOT_INITIALIZE_WINRT, // WinRTInitialization
    },
    set_mask: u32 = 0,

    pub fn initDefault() SchedulerPolicy {
        var p: SchedulerPolicy = .{};
        p.values[@intFromEnum(PolicyElementKey.MaxConcurrency)] = getProcessorCount();
        return p;
    }

    pub fn getValue(self: *const SchedulerPolicy, key: u32) u32 {
        if (key >= MAX_POLICY_ELEMENT_KEY) return POLICY_INVALID_VALUE;
        return self.values[key];
    }

    pub fn setValue(self: *SchedulerPolicy, key: u32, value: u32) u32 {
        if (key >= MAX_POLICY_ELEMENT_KEY) return POLICY_INVALID_VALUE;
        switch (key) {
            @intFromEnum(PolicyElementKey.TargetOversubscriptionFactor) => {
                if (value == 0) return POLICY_INVALID_VALUE;
            },
            @intFromEnum(PolicyElementKey.SchedulingProtocol) => {
                if (value > ENHANCE_FORWARD_PROGRESS) return POLICY_INVALID_VALUE;
            },
            @intFromEnum(PolicyElementKey.DynamicProgressFeedback) => {
                if (value > DYNAMIC_PROGRESS_FEEDBACK_ENABLED) return POLICY_INVALID_VALUE;
            },
            @intFromEnum(PolicyElementKey.WinRTInitialization) => {
                if (value > INITIALIZE_WINRT_AS_MTA) return POLICY_INVALID_VALUE;
            },
            else => {},
        }
        const prev: u32 = self.values[key];
        self.values[key] = value;
        self.set_mask |= (@as(u32, 1) << @as(u5, @intCast(key)));
        return prev;
    }

    pub fn setConcurrencyLimits(self: *SchedulerPolicy, min_conc: u32, max_conc: u32) bool {
        if (max_conc == 0) return false;
        if (max_conc != MAX_EXECUTION_RESOURCES and min_conc > max_conc) return false;
        self.values[@intFromEnum(PolicyElementKey.MinConcurrency)] = min_conc;
        self.values[@intFromEnum(PolicyElementKey.MaxConcurrency)] = max_conc;
        self.set_mask |= (@as(u32, 1) << @intFromEnum(PolicyElementKey.MinConcurrency));
        self.set_mask |= (@as(u32, 1) << @intFromEnum(PolicyElementKey.MaxConcurrency));
        return true;
    }

    pub fn eql(self: *const SchedulerPolicy, other: *const SchedulerPolicy) bool {
        for (0..MAX_POLICY_ELEMENT_KEY) |i| {
            if (self.values[i] != other.values[i]) return false;
        }
        return true;
    }
};

pub fn schedulerPolicyInit(policy: ?*SchedulerPolicy) callconv(.c) void {
    const p = policy orelse return;
    p.* = SchedulerPolicy.initDefault();
}

pub fn schedulerPolicyGetValue(policy: ?*const SchedulerPolicy, key: u32) callconv(.c) u32 {
    const p = policy orelse return POLICY_INVALID_VALUE;
    return p.getValue(key);
}

pub fn schedulerPolicySetValue(policy: ?*SchedulerPolicy, key: u32, value: u32) callconv(.c) u32 {
    const p = policy orelse return POLICY_INVALID_VALUE;
    return p.setValue(key, value);
}

pub fn schedulerPolicySetConcurrencyLimits(policy: ?*SchedulerPolicy, min_conc: u32, max_conc: u32) callconv(.c) i32 {
    const p = policy orelse return 0;
    return if (p.setConcurrencyLimits(min_conc, max_conc)) 1 else 0;
}

// ============================================================================
// ConcRT Resource Manager, Topology, Tracing & Cooperative Wait
// ============================================================================

pub const OSVersion = enum(u32) {
    UnsupportedOS = 0,
    XP = 1,
    WIN2K3 = 2,
    VISTA = 3,
    WIN7 = 4,
    WIN8 = 5,
};

pub const DEFAULT_PROCESSOR_COUNT: u32 = 8;
pub const MAX_VIRTUAL_PROCESSORS: u32 = 64;

pub const ResourceManager = extern struct {
    ref_count: u32 = 0,
    os_version: u32 = @intFromEnum(OSVersion.WIN8),
    processor_count: u32 = DEFAULT_PROCESSOR_COUNT,
    node_count: u32 = 1,
    scheduler_registrations: u32 = 0,
};

var g_processor_count: u32 = DEFAULT_PROCESSOR_COUNT;
var g_node_count: u32 = 1;
var g_next_scheduler_id: u32 = 1;
var g_next_context_id: u32 = 1;
var g_resource_manager: ResourceManager = .{};
var g_shared_timer_queue: u32 = 0x5449_4D51; // "TIMQ"
var g_tracing_enabled: u32 = 0;
var g_trace_count: u32 = 0;
var g_last_trace_event: u32 = 0;

pub fn getProcessorCount() callconv(.c) u32 {
    const cnt = @atomicLoad(u32, &g_processor_count, .acquire);
    return if (cnt == 0) 1 else cnt;
}

pub fn getProcessorNodeCount() callconv(.c) u32 {
    const cnt = @atomicLoad(u32, &g_node_count, .acquire);
    return if (cnt == 0) 1 else cnt;
}

pub fn getOSVersion() callconv(.c) u32 {
    return @intFromEnum(OSVersion.WIN8);
}

pub fn createResourceManager() callconv(.c) *ResourceManager {
    _ = @atomicRmw(u32, &g_resource_manager.ref_count, .Add, 1, .acq_rel);
    g_resource_manager.processor_count = getProcessorCount();
    g_resource_manager.node_count = getProcessorNodeCount();
    return &g_resource_manager;
}

pub fn getExecutionContextId() callconv(.c) u32 {
    return @atomicRmw(u32, &g_next_context_id, .Add, 1, .acq_rel);
}

pub fn getSchedulerId() callconv(.c) u32 {
    return @atomicRmw(u32, &g_next_scheduler_id, .Add, 1, .acq_rel);
}

pub fn getSharedTimerQueue() callconv(.c) ?*anyopaque {
    return @ptrCast(&g_shared_timer_queue);
}

pub fn enableTracing() callconv(.c) i32 {
    @atomicStore(u32, &g_tracing_enabled, 1, .release);
    return S_OK;
}

pub fn disableTracing() callconv(.c) i32 {
    @atomicStore(u32, &g_tracing_enabled, 0, .release);
    return S_OK;
}

pub fn concrtTrace(event_type: i32, level: u8) callconv(.c) void {
    if (@atomicLoad(u32, &g_tracing_enabled, .acquire) == 0) return;
    const encoded: u32 = (@as(u32, @bitCast(event_type)) & 0x00FF_FFFF) | (@as(u32, level) << 24);
    @atomicStore(u32, &g_last_trace_event, encoded, .release);
    _ = @atomicRmw(u32, &g_trace_count, .Add, 1, .acq_rel);
}

pub fn isTracingEnabled() bool {
    return @atomicLoad(u32, &g_tracing_enabled, .acquire) != 0;
}

pub fn getTraceCount() u32 {
    return @atomicLoad(u32, &g_trace_count, .acquire);
}

pub fn concrtWait(milliseconds: u32) callconv(.c) void {
    if (milliseconds == 0) {
        contextYield();
        return;
    }
    _ = clockAdvanceMicros(@as(u64, milliseconds) * 1000);
    const spins: u32 = @min(milliseconds, 64);
    for (0..spins) |_| {
        std.atomic.spinLoopHint();
    }
}

// ============================================================================
// ConcRT Scheduler & CurrentScheduler Lifecycle
// ============================================================================

pub const TaskProc = *const fn (?*anyopaque) callconv(.c) void;

pub const MAX_SCHEDULERS: usize = 64;
pub const MAX_SHUTDOWN_EVENTS: usize = 16;
pub const MAX_ATTACH_STACK: usize = 32;

pub const Scheduler = extern struct {
    id: u32 = 0,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    attached_count: u32 = 0,
    virtual_processors: u32 = DEFAULT_PROCESSOR_COUNT,
    default_schedule_group_id: u32 = 1,
    tasks_scheduled: u32 = 0,
    tasks_executed: u32 = 0,
    shutdown_event_count: u32 = 0,
    shutdown_signaled_count: u32 = 0,
    policy: SchedulerPolicy = .{},
    shutdown_events: [MAX_SHUTDOWN_EVENTS]?*anyopaque = @splat(null),
};

var g_sched_lock: SpinLock = .{};
var g_default_policy: SchedulerPolicy = .{};
var g_default_policy_set: bool = false;
var g_schedulers: [MAX_SCHEDULERS]Scheduler = @splat(.{});
var g_default_scheduler: ?*Scheduler = null;
var g_current_scheduler: ?*Scheduler = null;
var g_attach_stack: [MAX_ATTACH_STACK]?*Scheduler = @splat(null);
var g_attach_depth: usize = 0;

fn effectiveVProcs(policy: *const SchedulerPolicy) u32 {
    const hw: u32 = getProcessorCount();
    const max_c: u32 = policy.getValue(@intFromEnum(PolicyElementKey.MaxConcurrency));
    if (max_c == MAX_EXECUTION_RESOURCES or max_c == 0) return hw;
    return @min(max_c, MAX_VIRTUAL_PROCESSORS);
}

fn ensureDefaultPolicyLocked() void {
    if (!g_default_policy_set) {
        g_default_policy = SchedulerPolicy.initDefault();
        g_default_policy_set = true;
    }
}

fn createSchedulerLocked(policy: *const SchedulerPolicy) ?*Scheduler {
    for (&g_schedulers) |*slot| {
        if (slot.in_use == 0) {
            const sid: u32 = getSchedulerId();
            slot.* = .{
                .id = sid,
                .in_use = 1,
                .ref_count = 1,
                .attached_count = 0,
                .virtual_processors = effectiveVProcs(policy),
                .default_schedule_group_id = sid * 16 + 1,
                .tasks_scheduled = 0,
                .tasks_executed = 0,
                .shutdown_event_count = 0,
                .shutdown_signaled_count = 0,
                .policy = policy.*,
                .shutdown_events = @splat(null),
            };
            _ = @atomicRmw(u32, &g_resource_manager.scheduler_registrations, .Add, 1, .acq_rel);
            return slot;
        }
    }
    return null;
}

fn ensureCurrentSchedulerLocked() ?*Scheduler {
    if (g_current_scheduler) |cur| return cur;
    if (g_default_scheduler) |def| {
        g_current_scheduler = def;
        return def;
    }
    ensureDefaultPolicyLocked();
    const created = createSchedulerLocked(&g_default_policy) orelse return null;
    created.attached_count = 1;
    g_default_scheduler = created;
    g_current_scheduler = created;
    return created;
}

pub fn schedulerSetDefaultPolicy(policy: ?*const SchedulerPolicy) callconv(.c) void {
    const p = policy orelse return;
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    g_default_policy = p.*;
    g_default_policy_set = true;
}

pub fn schedulerResetDefaultPolicy() callconv(.c) void {
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    g_default_policy = SchedulerPolicy.initDefault();
    g_default_policy_set = true;
}

pub fn schedulerCreate(policy: ?*const SchedulerPolicy) callconv(.c) ?*Scheduler {
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    ensureDefaultPolicyLocked();
    const effective = if (policy) |p| p else &g_default_policy;
    return createSchedulerLocked(effective);
}

pub fn schedulerReference(sched: ?*Scheduler) callconv(.c) u32 {
    const s = sched orelse return 0;
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    if (s.in_use == 0) return 0;
    s.ref_count += 1;
    return s.ref_count;
}

pub fn schedulerRelease(sched: ?*Scheduler) callconv(.c) u32 {
    const s = sched orelse return 0;
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    if (s.in_use == 0 or s.ref_count == 0) return 0;
    s.ref_count -= 1;
    if (s.ref_count == 0) {
        s.shutdown_signaled_count = s.shutdown_event_count;
        if (g_current_scheduler == s) g_current_scheduler = g_default_scheduler;
        if (g_default_scheduler == s) g_default_scheduler = null;
        s.in_use = 0;
        return 0;
    }
    return s.ref_count;
}

pub fn schedulerAttach(sched: ?*Scheduler) callconv(.c) void {
    const s = sched orelse return;
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    if (s.in_use == 0) return;
    if (g_attach_depth < MAX_ATTACH_STACK) {
        g_attach_stack[g_attach_depth] = g_current_scheduler;
        g_attach_depth += 1;
    }
    s.attached_count += 1;
    s.ref_count += 1;
    g_current_scheduler = s;
    syncCurrentContextScheduler(s);
}

pub fn currentSchedulerCreate(policy: ?*const SchedulerPolicy) callconv(.c) void {
    const created = schedulerCreate(policy) orelse return;
    schedulerAttach(created);
}

pub fn currentSchedulerDetach() callconv(.c) void {
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    const cur = g_current_scheduler orelse return;
    if (cur.attached_count > 0) cur.attached_count -= 1;
    if (cur.ref_count > 0) {
        cur.ref_count -= 1;
        if (cur.ref_count == 0) {
            cur.shutdown_signaled_count = cur.shutdown_event_count;
            if (g_default_scheduler == cur) g_default_scheduler = null;
            cur.in_use = 0;
        }
    }
    if (g_attach_depth > 0) {
        g_attach_depth -= 1;
        g_current_scheduler = g_attach_stack[g_attach_depth];
        g_attach_stack[g_attach_depth] = null;
    } else {
        g_current_scheduler = g_default_scheduler;
    }
    if (g_current_scheduler) |restored| {
        syncCurrentContextScheduler(restored);
    }
}

pub fn currentSchedulerGet() callconv(.c) ?*Scheduler {
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    return ensureCurrentSchedulerLocked();
}

pub fn schedulerId(sched: ?*const Scheduler) callconv(.c) u32 {
    const s = sched orelse return 0xFFFF_FFFF;
    return if (s.in_use != 0) s.id else 0xFFFF_FFFF;
}

pub fn currentSchedulerId() callconv(.c) u32 {
    const cur = currentSchedulerGet() orelse return 0xFFFF_FFFF;
    return cur.id;
}

pub fn schedulerGetNumberOfVirtualProcessors(sched: ?*const Scheduler) callconv(.c) u32 {
    const s = sched orelse return 0xFFFF_FFFF;
    return if (s.in_use != 0) s.virtual_processors else 0xFFFF_FFFF;
}

pub fn currentSchedulerGetNumberOfVirtualProcessors() callconv(.c) u32 {
    const cur = currentSchedulerGet() orelse return 0xFFFF_FFFF;
    return cur.virtual_processors;
}

pub fn schedulerRegisterShutdownEvent(sched: ?*Scheduler, event_handle: ?*anyopaque) callconv(.c) void {
    const s = sched orelse return;
    g_sched_lock.lock();
    defer g_sched_lock.unlock();
    if (s.in_use == 0) return;
    if (s.shutdown_event_count < MAX_SHUTDOWN_EVENTS) {
        s.shutdown_events[s.shutdown_event_count] = event_handle;
        s.shutdown_event_count += 1;
    }
}

pub fn currentSchedulerRegisterShutdownEvent(event_handle: ?*anyopaque) callconv(.c) void {
    const cur = currentSchedulerGet() orelse return;
    schedulerRegisterShutdownEvent(cur, event_handle);
}

pub fn currentSchedulerGetPolicy(out_policy: ?*SchedulerPolicy) callconv(.c) void {
    const dst = out_policy orelse return;
    const cur = currentSchedulerGet() orelse {
        dst.* = SchedulerPolicy.initDefault();
        return;
    };
    dst.* = cur.policy;
}

pub fn schedulerScheduleTask(sched: ?*Scheduler, proc: ?TaskProc, data: ?*anyopaque) callconv(.c) void {
    const s = sched orelse return;
    const f = proc orelse return;
    _ = @atomicRmw(u32, &s.tasks_scheduled, .Add, 1, .acq_rel);
    f(data);
    _ = @atomicRmw(u32, &s.tasks_executed, .Add, 1, .acq_rel);
}

pub fn currentSchedulerScheduleTask(proc: ?TaskProc, data: ?*anyopaque) callconv(.c) void {
    const cur = currentSchedulerGet() orelse return;
    schedulerScheduleTask(cur, proc, data);
}

// ============================================================================
// ConcRT Context Lifecycle
// ============================================================================

pub const Context = extern struct {
    id: u32 = 0,
    scheduler_id: u32 = 0,
    schedule_group_id: u32 = 0,
    virtual_processor_id: u32 = 0,
    blocked: u32 = 0,
    unblock_pending: u32 = 0,
    block_count: u32 = 0,
    yield_count: u32 = 0,
    oversubscribe_depth: u32 = 0,
    canceling: u32 = 0,
    in_use: u32 = 0,
};

var g_ctx_lock: SpinLock = .{};
var g_default_context: Context = .{};
var g_ctx_initialized: bool = false;

fn ensureCurrentContextLocked() *Context {
    if (!g_ctx_initialized) {
        g_default_context = .{
            .id = getExecutionContextId(),
            .scheduler_id = if (g_current_scheduler) |s| s.id else 1,
            .schedule_group_id = if (g_current_scheduler) |s| s.default_schedule_group_id else 17,
            .virtual_processor_id = 0,
            .blocked = 0,
            .unblock_pending = 0,
            .block_count = 0,
            .yield_count = 0,
            .oversubscribe_depth = 0,
            .canceling = 0,
            .in_use = 1,
        };
        g_ctx_initialized = true;
    }
    return &g_default_context;
}

fn syncCurrentContextScheduler(sched: *const Scheduler) void {
    g_ctx_lock.lock();
    defer g_ctx_lock.unlock();
    const ctx = ensureCurrentContextLocked();
    ctx.scheduler_id = sched.id;
    ctx.schedule_group_id = sched.default_schedule_group_id;
}

pub fn contextCurrentContext() callconv(.c) *Context {
    g_ctx_lock.lock();
    defer g_ctx_lock.unlock();
    return ensureCurrentContextLocked();
}

pub fn contextBlock() callconv(.c) void {
    const ctx = contextCurrentContext();
    _ = @atomicRmw(u32, &ctx.block_count, .Add, 1, .acq_rel);
    // Preserve ConcRT pre-unblock semantics (lost-wakeup prevention).
    const pending = @atomicLoad(u32, &ctx.unblock_pending, .acquire);
    if (pending > 0) {
        _ = @atomicRmw(u32, &ctx.unblock_pending, .Sub, 1, .acq_rel);
        return;
    }
    @atomicStore(u32, &ctx.blocked, 1, .release);
    std.atomic.spinLoopHint();
    @atomicStore(u32, &ctx.blocked, 0, .release);
}

pub fn contextUnblock(ctx: ?*Context) callconv(.c) void {
    const c = ctx orelse return;
    if (@atomicLoad(u32, &c.blocked, .acquire) != 0) {
        @atomicStore(u32, &c.blocked, 0, .release);
    } else {
        _ = @atomicRmw(u32, &c.unblock_pending, .Add, 1, .acq_rel);
    }
}

pub fn contextYield() callconv(.c) void {
    const ctx = contextCurrentContext();
    _ = @atomicRmw(u32, &ctx.yield_count, .Add, 1, .acq_rel);
    std.atomic.spinLoopHint();
}

pub fn contextOversubscribe(begin_oversubscription: i32) callconv(.c) void {
    const ctx = contextCurrentContext();
    if (begin_oversubscription != 0) {
        _ = @atomicRmw(u32, &ctx.oversubscribe_depth, .Add, 1, .acq_rel);
    } else {
        g_ctx_lock.lock();
        defer g_ctx_lock.unlock();
        if (ctx.oversubscribe_depth > 0) ctx.oversubscribe_depth -= 1;
    }
}

pub fn contextId() callconv(.c) u32 {
    return contextCurrentContext().id;
}

pub fn contextScheduleGroupId() callconv(.c) u32 {
    return contextCurrentContext().schedule_group_id;
}

pub fn contextVirtualProcessorId() callconv(.c) u32 {
    return contextCurrentContext().virtual_processor_id;
}

pub fn contextIsCurrentTaskCollectionCanceling() callconv(.c) i32 {
    const ctx = contextCurrentContext();
    return if (@atomicLoad(u32, &ctx.canceling, .acquire) != 0) 1 else 0;
}

pub fn contextIsSynchronouslyBlocked(ctx: ?*const Context) callconv(.c) i32 {
    const c = ctx orelse return 0;
    return if (@atomicLoad(u32, &c.blocked, .acquire) != 0) 1 else 0;
}

// ============================================================================
// ConcRT Synchronization Primitives: critical_section, reader_writer_lock, event
// ============================================================================

pub const ConcRtCriticalSection = extern struct {
    locked: u32 = 0,
    owner_context_id: u32 = 0,
    acquire_count: u32 = 0,
    magic: u32 = 0x4352_4353, // "CRCS"

    pub fn init(self: *ConcRtCriticalSection) void {
        self.* = .{};
    }

    pub fn lock(self: *ConcRtCriticalSection) void {
        while (@cmpxchgWeak(u32, &self.locked, 0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
        self.owner_context_id = contextId();
        self.acquire_count +%= 1;
    }

    pub fn tryLock(self: *ConcRtCriticalSection) bool {
        if (@cmpxchgStrong(u32, &self.locked, 0, 1, .acquire, .monotonic) == null) {
            self.owner_context_id = contextId();
            self.acquire_count +%= 1;
            return true;
        }
        return false;
    }

    pub fn tryLockFor(self: *ConcRtCriticalSection, timeout_ms: u32) bool {
        if (self.tryLock()) return true;
        if (timeout_ms == 0) return false;
        const max_spins: u32 = @min(timeout_ms * 4, 256);
        for (0..max_spins) |_| {
            std.atomic.spinLoopHint();
            if (self.tryLock()) return true;
        }
        _ = clockAdvanceMicros(@as(u64, timeout_ms) * 1000);
        return false;
    }

    pub fn unlock(self: *ConcRtCriticalSection) void {
        self.owner_context_id = 0;
        @atomicStore(u32, &self.locked, 0, .release);
    }
};

pub fn criticalSectionInit(cs: ?*ConcRtCriticalSection) callconv(.c) void {
    const c = cs orelse return;
    c.init();
}

pub fn criticalSectionDestroy(cs: ?*ConcRtCriticalSection) callconv(.c) void {
    const c = cs orelse return;
    c.unlock();
    c.magic = 0;
}

pub fn criticalSectionLock(cs: ?*ConcRtCriticalSection) callconv(.c) void {
    const c = cs orelse return;
    c.lock();
}

pub fn criticalSectionTryLock(cs: ?*ConcRtCriticalSection) callconv(.c) i32 {
    const c = cs orelse return 0;
    return if (c.tryLock()) 1 else 0;
}

pub fn criticalSectionTryLockFor(cs: ?*ConcRtCriticalSection, timeout_ms: u32) callconv(.c) i32 {
    const c = cs orelse return 0;
    return if (c.tryLockFor(timeout_ms)) 1 else 0;
}

pub fn criticalSectionUnlock(cs: ?*ConcRtCriticalSection) callconv(.c) void {
    const c = cs orelse return;
    c.unlock();
}

pub const RW_WRITER_BIT: u32 = 0x8000_0000;
pub const RW_READER_MASK: u32 = 0x7FFF_FFFF;

pub const ConcRtReaderWriterLock = extern struct {
    state: u32 = 0, // bit 31 = writer active; bits 0..30 = reader count
    owner_context_id: u32 = 0,
    magic: u32 = 0x4352_5257, // "CRRW"

    pub fn init(self: *ConcRtReaderWriterLock) void {
        self.* = .{};
    }

    pub fn tryLock(self: *ConcRtReaderWriterLock) bool {
        if (@cmpxchgStrong(u32, &self.state, 0, RW_WRITER_BIT, .acquire, .monotonic) == null) {
            self.owner_context_id = contextId();
            return true;
        }
        return false;
    }

    pub fn lock(self: *ConcRtReaderWriterLock) void {
        while (!self.tryLock()) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn tryLockRead(self: *ConcRtReaderWriterLock) bool {
        var cur: u32 = @atomicLoad(u32, &self.state, .monotonic);
        while (true) {
            if ((cur & RW_WRITER_BIT) != 0) return false;
            if ((cur & RW_READER_MASK) == RW_READER_MASK) return false;
            if (@cmpxchgWeak(u32, &self.state, cur, cur + 1, .acquire, .monotonic)) |actual| {
                cur = actual;
            } else {
                return true;
            }
        }
    }

    pub fn lockRead(self: *ConcRtReaderWriterLock) void {
        while (!self.tryLockRead()) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *ConcRtReaderWriterLock) void {
        const cur: u32 = @atomicLoad(u32, &self.state, .acquire);
        if ((cur & RW_WRITER_BIT) != 0) {
            self.owner_context_id = 0;
            @atomicStore(u32, &self.state, 0, .release);
        } else if ((cur & RW_READER_MASK) > 0) {
            _ = @atomicRmw(u32, &self.state, .Sub, 1, .release);
        }
    }
};

pub fn rwLockInit(rw: ?*ConcRtReaderWriterLock) callconv(.c) void {
    const r = rw orelse return;
    r.init();
}

pub fn rwLockDestroy(rw: ?*ConcRtReaderWriterLock) callconv(.c) void {
    const r = rw orelse return;
    @atomicStore(u32, &r.state, 0, .release);
    r.magic = 0;
}

pub fn rwLockLock(rw: ?*ConcRtReaderWriterLock) callconv(.c) void {
    const r = rw orelse return;
    r.lock();
}

pub fn rwLockLockRead(rw: ?*ConcRtReaderWriterLock) callconv(.c) void {
    const r = rw orelse return;
    r.lockRead();
}

pub fn rwLockTryLock(rw: ?*ConcRtReaderWriterLock) callconv(.c) i32 {
    const r = rw orelse return 0;
    return if (r.tryLock()) 1 else 0;
}

pub fn rwLockTryLockRead(rw: ?*ConcRtReaderWriterLock) callconv(.c) i32 {
    const r = rw orelse return 0;
    return if (r.tryLockRead()) 1 else 0;
}

pub fn rwLockUnlock(rw: ?*ConcRtReaderWriterLock) callconv(.c) void {
    const r = rw orelse return;
    r.unlock();
}

pub const COOPERATIVE_TIMEOUT_INFINITE: u32 = 0xFFFF_FFFF;
pub const COOPERATIVE_WAIT_TIMEOUT: usize = std.math.maxInt(usize);

pub const ConcRtEvent = extern struct {
    signaled: u32 = 0,
    wait_count: u32 = 0,
    magic: u32 = 0x4352_4556, // "CREV"

    pub fn init(self: *ConcRtEvent) void {
        self.* = .{};
    }

    pub fn set(self: *ConcRtEvent) void {
        @atomicStore(u32, &self.signaled, 1, .release);
    }

    pub fn reset(self: *ConcRtEvent) void {
        @atomicStore(u32, &self.signaled, 0, .release);
    }

    pub fn wait(self: *ConcRtEvent, timeout_ms: u32) usize {
        _ = @atomicRmw(u32, &self.wait_count, .Add, 1, .acq_rel);
        if (@atomicLoad(u32, &self.signaled, .acquire) != 0) return 0;
        if (timeout_ms == 0) return COOPERATIVE_WAIT_TIMEOUT;
        const max_spins: u32 = if (timeout_ms == COOPERATIVE_TIMEOUT_INFINITE) 64 else @min(timeout_ms * 4, 256);
        for (0..max_spins) |_| {
            std.atomic.spinLoopHint();
            if (@atomicLoad(u32, &self.signaled, .acquire) != 0) return 0;
        }
        if (timeout_ms != COOPERATIVE_TIMEOUT_INFINITE) {
            _ = clockAdvanceMicros(@as(u64, timeout_ms) * 1000);
        }
        return COOPERATIVE_WAIT_TIMEOUT;
    }
};

pub fn eventInit(ev: ?*ConcRtEvent) callconv(.c) void {
    const e = ev orelse return;
    e.init();
}

pub fn eventDestroy(ev: ?*ConcRtEvent) callconv(.c) void {
    const e = ev orelse return;
    e.reset();
    e.magic = 0;
}

pub fn eventSet(ev: ?*ConcRtEvent) callconv(.c) void {
    const e = ev orelse return;
    e.set();
}

pub fn eventReset(ev: ?*ConcRtEvent) callconv(.c) void {
    const e = ev orelse return;
    e.reset();
}

pub fn eventWait(ev: ?*ConcRtEvent, timeout_ms: u32) callconv(.c) usize {
    const e = ev orelse return COOPERATIVE_WAIT_TIMEOUT;
    return e.wait(timeout_ms);
}

pub fn eventWaitForMultiple(
    events: ?[*]?*ConcRtEvent,
    count: usize,
    wait_all: i32,
    timeout_ms: u32,
) callconv(.c) usize {
    if (count == 0) return 0;
    const ev_list = events orelse return COOPERATIVE_WAIT_TIMEOUT;
    const max_polls: u32 = if (timeout_ms == 0) 1 else if (timeout_ms == COOPERATIVE_TIMEOUT_INFINITE) 64 else @min(timeout_ms * 4, 256);

    for (0..max_polls) |_| {
        if (wait_all != 0) {
            var all_set: bool = true;
            for (0..count) |i| {
                if (ev_list[i]) |ev| {
                    if (@atomicLoad(u32, &ev.signaled, .acquire) == 0) {
                        all_set = false;
                        break;
                    }
                }
            }
            if (all_set) return 0;
        } else {
            for (0..count) |i| {
                if (ev_list[i]) |ev| {
                    if (@atomicLoad(u32, &ev.signaled, .acquire) != 0) {
                        return i;
                    }
                }
            }
        }
        if (max_polls > 1) std.atomic.spinLoopHint();
    }
    if (timeout_ms != 0 and timeout_ms != COOPERATIVE_TIMEOUT_INFINITE) {
        _ = clockAdvanceMicros(@as(u64, timeout_ms) * 1000);
    }
    return COOPERATIVE_WAIT_TIMEOUT;
}

// ============================================================================
// OpenMP 2.0 / 3.0 Runtime (`vcomp*`) — User API & Lock Pools
// ============================================================================

pub const MAX_OMP_THREADS: c_int = 64;
const MAX_OMP_LOCKS: usize = 256;
const MAX_OMP_CRITSECTS: usize = 128;

const OmpLockSlot = extern struct {
    in_use: u32 = 0,
    is_nested: u32 = 0,
    locked: u32 = 0,
    owner_id: u32 = 0,
    nest_count: u32 = 0,
    magic: u32 = 0x4F4D_504C, // "OMPL"
};

var g_omp_lock_pool_guard: SpinLock = .{};
var g_omp_lock_pool: [MAX_OMP_LOCKS]OmpLockSlot = @splat(.{});

var g_omp_cs_guard: SpinLock = .{};
var g_omp_critsects: [MAX_OMP_CRITSECTS]SpinLock = @splat(.{});
var g_omp_critsects_used: usize = 0;

// OpenMP control & active team state
var g_omp_num_threads: u32 = DEFAULT_PROCESSOR_COUNT;
var g_omp_next_num_threads: u32 = 0;
var g_omp_active_threads: u32 = 1;
var g_omp_thread_num: u32 = 0;
var g_omp_parallel_depth: u32 = 0;
var g_omp_dynamic: u32 = 0;
var g_omp_nested: u32 = 0;
var g_omp_barrier_count: u32 = 0;
var g_omp_flush_count: u32 = 0;
var g_omp_ordered_depth: u32 = 0;
var g_omp_copyprivate_ptr: ?*anyopaque = null;

// Per-team cooperative construct trackers (single, sections, dynamic loops)
const MAX_TEAM_SLOTS: usize = 16;

const DynamicLoopState = struct {
    lock: SpinLock = .{},
    first_val: i128 = 0,
    step_val: i128 = 1,
    total_iters: u64 = 0,
    next_iter: u64 = 0,
    chunk_size: u64 = 1,
    is_guided: bool = false,
    is_unsigned: bool = false,
    is_64bit: bool = false,
    active: bool = false,
};

const SectionsState = struct {
    lock: SpinLock = .{},
    next_idx: i32 = 0,
    total: i32 = 0,
};

var g_team_single_claimed: u32 = 0;
var g_thread_single_seq: u32 = 0;

var g_team_dyn_initialized: u32 = 0;
var g_thread_dyn_seq: u32 = 0;
var g_current_dyn_slot: usize = 0;
var g_dyn_loops: [MAX_TEAM_SLOTS]DynamicLoopState = @splat(.{});

var g_team_sec_initialized: u32 = 0;
var g_thread_sec_seq: u32 = 0;
var g_current_sec_slot: usize = 0;
var g_sections: [MAX_TEAM_SLOTS]SectionsState = @splat(.{});

fn currentOmpOwnerId() u32 {
    return @atomicLoad(u32, &g_omp_thread_num, .acquire) + 1;
}

pub fn ompSetNumThreads(num_threads: c_int) callconv(.c) void {
    if (num_threads <= 0) return;
    const clamped: u32 = @intCast(@min(num_threads, MAX_OMP_THREADS));
    @atomicStore(u32, &g_omp_num_threads, clamped, .release);
}

pub fn ompGetNumThreads() callconv(.c) c_int {
    return @intCast(@atomicLoad(u32, &g_omp_active_threads, .acquire));
}

pub fn ompGetMaxThreads() callconv(.c) c_int {
    return @intCast(@atomicLoad(u32, &g_omp_num_threads, .acquire));
}

pub fn ompGetThreadNum() callconv(.c) c_int {
    return @intCast(@atomicLoad(u32, &g_omp_thread_num, .acquire));
}

pub fn ompGetNumProcs() callconv(.c) c_int {
    return @intCast(getProcessorCount());
}

pub fn ompInParallel() callconv(.c) c_int {
    const depth = @atomicLoad(u32, &g_omp_parallel_depth, .acquire);
    const active = @atomicLoad(u32, &g_omp_active_threads, .acquire);
    return if (depth > 0 and active > 1) 1 else 0;
}

pub fn ompSetDynamic(dynamic_threads: c_int) callconv(.c) void {
    @atomicStore(u32, &g_omp_dynamic, if (dynamic_threads != 0) 1 else 0, .release);
}

pub fn ompGetDynamic() callconv(.c) c_int {
    return @intCast(@atomicLoad(u32, &g_omp_dynamic, .acquire));
}

pub fn ompSetNested(nested: c_int) callconv(.c) void {
    @atomicStore(u32, &g_omp_nested, if (nested != 0) 1 else 0, .release);
}

pub fn ompGetNested() callconv(.c) c_int {
    return @intCast(@atomicLoad(u32, &g_omp_nested, .acquire));
}

fn allocOmpLockSlot(is_nested: bool) ?*OmpLockSlot {
    g_omp_lock_pool_guard.lock();
    defer g_omp_lock_pool_guard.unlock();
    for (&g_omp_lock_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{
                .in_use = 1,
                .is_nested = if (is_nested) 1 else 0,
                .locked = 0,
                .owner_id = 0,
                .nest_count = 0,
                .magic = 0x4F4D_504C,
            };
            return slot;
        }
    }
    return null;
}

fn resolveOmpLockSlot(lock: ?*?*anyopaque) ?*OmpLockSlot {
    const cell = lock orelse return null;
    const raw = cell.* orelse return null;
    const slot: *OmpLockSlot = @ptrCast(@alignCast(raw));
    if (slot.magic != 0x4F4D_504C or slot.in_use == 0) return null;
    return slot;
}

pub fn ompInitLock(lock: ?*?*anyopaque) callconv(.c) void {
    const cell = lock orelse return;
    cell.* = if (allocOmpLockSlot(false)) |s| @ptrCast(s) else null;
}

pub fn ompDestroyLock(lock: ?*?*anyopaque) callconv(.c) void {
    const cell = lock orelse return;
    if (resolveOmpLockSlot(lock)) |slot| {
        g_omp_lock_pool_guard.lock();
        slot.in_use = 0;
        slot.locked = 0;
        slot.owner_id = 0;
        slot.nest_count = 0;
        g_omp_lock_pool_guard.unlock();
    }
    cell.* = null;
}

pub fn ompSetLock(lock: ?*?*anyopaque) callconv(.c) void {
    const slot = resolveOmpLockSlot(lock) orelse return;
    while (@cmpxchgWeak(u32, &slot.locked, 0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
    slot.owner_id = currentOmpOwnerId();
    slot.nest_count = 1;
}

pub fn ompUnsetLock(lock: ?*?*anyopaque) callconv(.c) void {
    const slot = resolveOmpLockSlot(lock) orelse return;
    slot.owner_id = 0;
    slot.nest_count = 0;
    @atomicStore(u32, &slot.locked, 0, .release);
}

pub fn ompTestLock(lock: ?*?*anyopaque) callconv(.c) c_int {
    const slot = resolveOmpLockSlot(lock) orelse return 0;
    if (@cmpxchgStrong(u32, &slot.locked, 0, 1, .acquire, .monotonic) == null) {
        slot.owner_id = currentOmpOwnerId();
        slot.nest_count = 1;
        return 1;
    }
    return 0;
}

pub fn ompInitNestLock(lock: ?*?*anyopaque) callconv(.c) void {
    const cell = lock orelse return;
    cell.* = if (allocOmpLockSlot(true)) |s| @ptrCast(s) else null;
}

pub fn ompDestroyNestLock(lock: ?*?*anyopaque) callconv(.c) void {
    ompDestroyLock(lock);
}

pub fn ompSetNestLock(lock: ?*?*anyopaque) callconv(.c) void {
    const slot = resolveOmpLockSlot(lock) orelse return;
    const me = currentOmpOwnerId();
    if (@atomicLoad(u32, &slot.locked, .acquire) != 0 and slot.owner_id == me) {
        slot.nest_count += 1;
        return;
    }
    while (@cmpxchgWeak(u32, &slot.locked, 0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
    slot.owner_id = me;
    slot.nest_count = 1;
}

pub fn ompUnsetNestLock(lock: ?*?*anyopaque) callconv(.c) void {
    const slot = resolveOmpLockSlot(lock) orelse return;
    if (slot.nest_count > 1) {
        slot.nest_count -= 1;
        return;
    }
    slot.nest_count = 0;
    slot.owner_id = 0;
    @atomicStore(u32, &slot.locked, 0, .release);
}

pub fn ompTestNestLock(lock: ?*?*anyopaque) callconv(.c) c_int {
    const slot = resolveOmpLockSlot(lock) orelse return 0;
    const me = currentOmpOwnerId();
    if (@atomicLoad(u32, &slot.locked, .acquire) != 0 and slot.owner_id == me) {
        slot.nest_count += 1;
        return @intCast(slot.nest_count);
    }
    if (@cmpxchgStrong(u32, &slot.locked, 0, 1, .acquire, .monotonic) == null) {
        slot.owner_id = me;
        slot.nest_count = 1;
        return 1;
    }
    return 0;
}

pub fn ompGetWtime() callconv(.c) f64 {
    const us: u64 = clockReadMicros();
    return @as(f64, @floatFromInt(us)) * 1.0e-6;
}

pub fn ompGetWtick() callconv(.c) f64 {
    return 1.0e-6;
}

// ============================================================================
// MSVC Compiler OpenMP Runtime ABI (`_vcomp_*`) — Regions, Barriers, Critsect
// ============================================================================

pub fn vcompForkCallWrapper(wrapper: ?*const anyopaque, nargs: c_int, args: ?[*]const usize) callconv(.c) void {
    const w = wrapper orelse return;
    const count: usize = if (nargs <= 0) 0 else @min(@as(usize, @intCast(nargs)), 12);
    const a = args orelse {
        const Fn0 = *const fn () callconv(.c) void;
        @as(Fn0, @ptrCast(@alignCast(w)))();
        return;
    };
    switch (count) {
        0 => {
            const Fn = *const fn () callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))();
        },
        1 => {
            const Fn = *const fn (usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0]);
        },
        2 => {
            const Fn = *const fn (usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1]);
        },
        3 => {
            const Fn = *const fn (usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2]);
        },
        4 => {
            const Fn = *const fn (usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3]);
        },
        5 => {
            const Fn = *const fn (usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4]);
        },
        6 => {
            const Fn = *const fn (usize, usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4], a[5]);
        },
        7 => {
            const Fn = *const fn (usize, usize, usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4], a[5], a[6]);
        },
        8 => {
            const Fn = *const fn (usize, usize, usize, usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
        },
        9 => {
            const Fn = *const fn (usize, usize, usize, usize, usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8]);
        },
        10 => {
            const Fn = *const fn (usize, usize, usize, usize, usize, usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9]);
        },
        11 => {
            const Fn = *const fn (usize, usize, usize, usize, usize, usize, usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10]);
        },
        else => {
            const Fn = *const fn (usize, usize, usize, usize, usize, usize, usize, usize, usize, usize, usize, usize) callconv(.c) void;
            @as(Fn, @ptrCast(@alignCast(w)))(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11]);
        },
    }
}

pub fn vcompForkImpl(ifval: c_int, nargs: c_int, wrapper: ?*const anyopaque, args: ?[*]const usize) callconv(.c) void {
    const w = wrapper orelse return;
    const count: usize = if (nargs <= 0) 0 else @min(@as(usize, @intCast(nargs)), 12);

    const prev_active = @atomicLoad(u32, &g_omp_active_threads, .acquire);
    const prev_tid = @atomicLoad(u32, &g_omp_thread_num, .acquire);
    const prev_depth = @atomicLoad(u32, &g_omp_parallel_depth, .acquire);
    const prev_single = g_team_single_claimed;
    const prev_dyn = g_team_dyn_initialized;
    const prev_sec = g_team_sec_initialized;
    const prev_copyprivate = g_omp_copyprivate_ptr;

    // Consume any one-shot _vcomp_set_num_threads override.
    const next_override = @atomicRmw(u32, &g_omp_next_num_threads, .Xchg, 0, .acq_rel);
    var team_size: u32 = 1;
    if (ifval != 0) {
        if (prev_depth == 0 or @atomicLoad(u32, &g_omp_nested, .acquire) != 0) {
            const req: u32 = if (next_override > 0) next_override else @atomicLoad(u32, &g_omp_num_threads, .acquire);
            team_size = if (req == 0) 1 else @min(req, @as(u32, @intCast(MAX_OMP_THREADS)));
        }
    }

    @atomicStore(u32, &g_omp_parallel_depth, prev_depth + 1, .release);
    @atomicStore(u32, &g_omp_active_threads, team_size, .release);
    g_team_single_claimed = 0;
    g_team_dyn_initialized = 0;
    g_team_sec_initialized = 0;
    g_omp_copyprivate_ptr = null;

    // Rock and Stone! Cooperative team dispatch across all logical team threads.
    for (0..team_size) |tid| {
        @atomicStore(u32, &g_omp_thread_num, @intCast(tid), .release);
        g_thread_single_seq = 0;
        g_thread_dyn_seq = 0;
        g_thread_sec_seq = 0;
        vcompForkCallWrapper(w, @intCast(count), args);
    }

    // Restore outer team state.
    g_omp_copyprivate_ptr = prev_copyprivate;
    g_team_sec_initialized = prev_sec;
    g_team_dyn_initialized = prev_dyn;
    g_team_single_claimed = prev_single;
    @atomicStore(u32, &g_omp_thread_num, prev_tid, .release);
    @atomicStore(u32, &g_omp_active_threads, prev_active, .release);
    @atomicStore(u32, &g_omp_parallel_depth, prev_depth, .release);
}

// ABI-compatible with MSVC cdecl variadic `_vcomp_fork(ifval, nargs, wrapper, ...)`
// across x86_64-windows, x86-windows, and aarch64-windows (caller-cleaned stack,
// trailing arguments only read up to `nargs`).
pub fn vcompFork(
    ifval: c_int,
    nargs: c_int,
    wrapper: ?*const anyopaque,
    a0: usize,
    a1: usize,
    a2: usize,
    a3: usize,
    a4: usize,
    a5: usize,
    a6: usize,
    a7: usize,
    a8: usize,
    a9: usize,
    a10: usize,
    a11: usize,
) callconv(.c) void {
    const count: usize = if (nargs <= 0) 0 else @min(@as(usize, @intCast(nargs)), 12);
    var arg_buf: [12]usize = @splat(0);
    if (count >= 1) arg_buf[0] = a0;
    if (count >= 2) arg_buf[1] = a1;
    if (count >= 3) arg_buf[2] = a2;
    if (count >= 4) arg_buf[3] = a3;
    if (count >= 5) arg_buf[4] = a4;
    if (count >= 6) arg_buf[5] = a5;
    if (count >= 7) arg_buf[6] = a6;
    if (count >= 8) arg_buf[7] = a7;
    if (count >= 9) arg_buf[8] = a8;
    if (count >= 10) arg_buf[9] = a9;
    if (count >= 11) arg_buf[10] = a10;
    if (count >= 12) arg_buf[11] = a11;
    vcompForkImpl(ifval, @intCast(count), wrapper, if (count > 0) &arg_buf else null);
}

pub fn vcompBarrier() callconv(.c) void {
    _ = @atomicRmw(u32, &g_omp_barrier_count, .Add, 1, .seq_cst);
}

pub fn vcompFlush() callconv(.c) void {
    _ = @atomicRmw(u32, &g_omp_flush_count, .Add, 1, .seq_cst);
}

pub fn vcompSingleBegin(_: c_int) callconv(.c) c_int {
    if (@atomicLoad(u32, &g_omp_parallel_depth, .acquire) == 0) return 1;
    const seq = g_thread_single_seq;
    g_thread_single_seq += 1;
    if (seq >= g_team_single_claimed) {
        g_team_single_claimed = seq + 1;
        return 1;
    }
    return 0;
}

pub fn vcompSingleEnd() callconv(.c) void {
    vcompFlush();
}

pub fn vcompMasterBegin() callconv(.c) c_int {
    return if (ompGetThreadNum() == 0) 1 else 0;
}

pub fn vcompMasterEnd() callconv(.c) void {}

pub fn vcompEnterCritsect(critsect: ?*?*anyopaque) callconv(.c) void {
    const cell = critsect orelse return;
    if (cell.* == null) {
        g_omp_cs_guard.lock();
        if (cell.* == null and g_omp_critsects_used < MAX_OMP_CRITSECTS) {
            const slot = &g_omp_critsects[g_omp_critsects_used];
            g_omp_critsects_used += 1;
            slot.* = .{};
            cell.* = @ptrCast(slot);
        }
        g_omp_cs_guard.unlock();
    }
    if (cell.*) |raw| {
        const lock: *SpinLock = @ptrCast(@alignCast(raw));
        lock.lock();
    }
}

pub fn vcompLeaveCritsect(critsect: ?*?*anyopaque) callconv(.c) void {
    const cell = critsect orelse return;
    if (cell.*) |raw| {
        const lock: *SpinLock = @ptrCast(@alignCast(raw));
        lock.unlock();
    }
}

pub fn vcompOrderedBegin() callconv(.c) void {
    _ = @atomicRmw(u32, &g_omp_ordered_depth, .Add, 1, .acq_rel);
}

pub fn vcompOrderedEnd() callconv(.c) void {
    const cur = @atomicLoad(u32, &g_omp_ordered_depth, .acquire);
    if (cur > 0) _ = @atomicRmw(u32, &g_omp_ordered_depth, .Sub, 1, .acq_rel);
}

pub fn vcompOrderedLoopEnd() callconv(.c) void {
    vcompFlush();
}

pub fn vcompCopyprivateBroadcast(src: ?*anyopaque) callconv(.c) void {
    g_omp_copyprivate_ptr = src;
}

pub fn vcompCopyprivateReceive() callconv(.c) ?*anyopaque {
    return g_omp_copyprivate_ptr;
}

pub fn vcompSetNumThreads(num_threads: c_int) callconv(.c) void {
    if (num_threads <= 0) return;
    const clamped: u32 = @intCast(@min(num_threads, MAX_OMP_THREADS));
    @atomicStore(u32, &g_omp_next_num_threads, clamped, .release);
}

pub fn vcompGetThreadNum() callconv(.c) c_int {
    return ompGetThreadNum();
}

pub fn vcompGetNumProcs() callconv(.c) c_int {
    return ompGetNumProcs();
}

// ============================================================================
// MSVC OpenMP Loop Schedulers (Static 32/64-Bit, Dynamic/Guided 32/64-Bit, Sections)
// ============================================================================

fn computeTotalIterationsSigned(first: i128, last: i128, step: i128, ascending: bool) u64 {
    if (step == 0) return 0;
    if (ascending) {
        if (step < 0 or first > last) return 0;
        const span: i128 = last - first;
        return @intCast(@divTrunc(span, step) + 1);
    } else {
        if (step > 0 or first < last) return 0;
        const span: i128 = first - last;
        const abs_step: i128 = -step;
        return @intCast(@divTrunc(span, abs_step) + 1);
    }
}

fn staticSimplePartition(
    first: i128,
    last: i128,
    step: i128,
    ascending: bool,
    tid: u64,
    num_threads: u64,
) struct { valid: bool, begin: i128, end: i128 } {
    const n: u64 = computeTotalIterationsSigned(first, last, step, ascending);
    if (n == 0 or num_threads == 0) return .{ .valid = false, .begin = 1, .end = 0 };
    const base: u64 = n / num_threads;
    const rem: u64 = n % num_threads;
    const my_count: u64 = if (tid < rem) base + 1 else base;
    if (my_count == 0) return .{ .valid = false, .begin = 1, .end = 0 };
    const start_iter: u64 = if (tid < rem)
        tid * (base + 1)
    else
        rem * (base + 1) + (tid - rem) * base;
    const b: i128 = first + @as(i128, @intCast(start_iter)) * step;
    const e: i128 = first + @as(i128, @intCast(start_iter + my_count - 1)) * step;
    return .{ .valid = true, .begin = b, .end = e };
}

pub fn vcompForStaticSimpleInit(
    first: c_int,
    last: c_int,
    step: c_int,
    increment: c_int,
    begin: ?*c_int,
    end: ?*c_int,
) callconv(.c) void {
    const b_out = begin orelse return;
    const e_out = end orelse return;
    const ascending: bool = increment != 0;
    const tid: u64 = @intCast(@max(ompGetThreadNum(), 0));
    const nthreads: u64 = @intCast(@max(ompGetNumThreads(), 1));
    const part = staticSimplePartition(first, last, step, ascending, tid, nthreads);
    if (!part.valid) {
        if (ascending) {
            b_out.* = 1;
            e_out.* = 0;
        } else {
            b_out.* = 0;
            e_out.* = 1;
        }
        return;
    }
    b_out.* = @intCast(part.begin);
    e_out.* = @intCast(part.end);
}

pub fn vcompForStaticSimpleInitI8(
    first: i64,
    last: i64,
    step: i64,
    increment: c_int,
    begin: ?*i64,
    end: ?*i64,
) callconv(.c) void {
    const b_out = begin orelse return;
    const e_out = end orelse return;
    const ascending: bool = increment != 0;
    const tid: u64 = @intCast(@max(ompGetThreadNum(), 0));
    const nthreads: u64 = @intCast(@max(ompGetNumThreads(), 1));
    const part = staticSimplePartition(first, last, step, ascending, tid, nthreads);
    if (!part.valid) {
        if (ascending) {
            b_out.* = 1;
            e_out.* = 0;
        } else {
            b_out.* = 0;
            e_out.* = 1;
        }
        return;
    }
    b_out.* = @intCast(part.begin);
    e_out.* = @intCast(part.end);
}

const StaticChunkResult = struct {
    loops: u32,
    begin: i128,
    end: i128,
    last_chunk: i128,
    stride: i128,
};

fn staticChunkedPartition(
    first: i128,
    last: i128,
    step: i128,
    chunk_raw: i128,
    tid: u64,
    num_threads: u64,
) StaticChunkResult {
    const ascending: bool = step > 0;
    const n: u64 = computeTotalIterationsSigned(first, last, step, ascending);
    if (n == 0 or num_threads == 0) {
        return .{
            .loops = 0,
            .begin = if (ascending) 1 else 0,
            .end = if (ascending) 0 else 1,
            .last_chunk = if (ascending) 0 else 1,
            .stride = 0,
        };
    }
    const c_size: u64 = if (chunk_raw > 0) @intCast(chunk_raw) else 1;
    const num_chunks: u64 = (n + c_size - 1) / c_size;
    if (tid >= num_chunks) {
        return .{
            .loops = 0,
            .begin = if (ascending) 1 else 0,
            .end = if (ascending) 0 else 1,
            .last_chunk = if (ascending) 0 else 1,
            .stride = @as(i128, @intCast(num_threads * c_size)) * step,
        };
    }
    const my_chunks: u64 = ((num_chunks - 1 - tid) / num_threads) + 1;
    const first_iter_idx: u64 = tid * c_size;
    const first_end_idx: u64 = @min(first_iter_idx + c_size - 1, n - 1);
    const last_chunk_idx: u64 = tid + (my_chunks - 1) * num_threads;
    const last_end_idx: u64 = @min((last_chunk_idx + 1) * c_size - 1, n - 1);

    return .{
        .loops = @intCast(my_chunks),
        .begin = first + @as(i128, @intCast(first_iter_idx)) * step,
        .end = first + @as(i128, @intCast(first_end_idx)) * step,
        .last_chunk = first + @as(i128, @intCast(last_end_idx)) * step,
        .stride = @as(i128, @intCast(num_threads * c_size)) * step,
    };
}

pub fn vcompForStaticInit(
    first: c_int,
    last: c_int,
    step: c_int,
    chunk: c_int,
    loops: ?*u32,
    begin: ?*c_int,
    end: ?*c_int,
    last_chunk: ?*c_int,
    stride: ?*c_int,
) callconv(.c) void {
    const tid: u64 = @intCast(@max(ompGetThreadNum(), 0));
    const nthreads: u64 = @intCast(@max(ompGetNumThreads(), 1));
    const res = staticChunkedPartition(first, last, step, chunk, tid, nthreads);
    if (loops) |p| p.* = res.loops;
    if (begin) |p| p.* = @intCast(res.begin);
    if (end) |p| p.* = @intCast(res.end);
    if (last_chunk) |p| p.* = @intCast(res.last_chunk);
    if (stride) |p| p.* = @intCast(res.stride);
}

pub fn vcompForStaticInitI8(
    first: i64,
    last: i64,
    step: i64,
    chunk: i64,
    loops: ?*u32,
    begin: ?*i64,
    end: ?*i64,
    last_chunk: ?*i64,
    stride: ?*i64,
) callconv(.c) void {
    const tid: u64 = @intCast(@max(ompGetThreadNum(), 0));
    const nthreads: u64 = @intCast(@max(ompGetNumThreads(), 1));
    const res = staticChunkedPartition(first, last, step, chunk, tid, nthreads);
    if (loops) |p| p.* = res.loops;
    if (begin) |p| p.* = @intCast(res.begin);
    if (end) |p| p.* = @intCast(res.end);
    if (last_chunk) |p| p.* = @intCast(res.last_chunk);
    if (stride) |p| p.* = @intCast(res.stride);
}

pub fn vcompForStaticEnd() callconv(.c) void {}

pub const VCOMP_DYNAMIC_FLAG_INCREMENT: u32 = 0x01;
pub const VCOMP_DYNAMIC_FLAG_UNSIGNED: u32 = 0x02;
pub const VCOMP_DYNAMIC_FLAG_GUIDED: u32 = 0x20;
pub const VCOMP_DYNAMIC_FLAG_DYNAMIC: u32 = 0x40;

fn initDynamicLoopCommon(
    flags: u32,
    first_val: i128,
    last_val: i128,
    step_val: i128,
    chunk_raw: u64,
    is_64bit: bool,
) void {
    const in_team = @atomicLoad(u32, &g_omp_parallel_depth, .acquire) > 0;
    var slot_idx: usize = 0;
    var should_init: bool = true;

    if (in_team) {
        const seq = g_thread_dyn_seq;
        g_thread_dyn_seq += 1;
        slot_idx = @as(usize, seq) % MAX_TEAM_SLOTS;
        if (seq < g_team_dyn_initialized) {
            should_init = false;
        } else {
            g_team_dyn_initialized = seq + 1;
        }
    }
    g_current_dyn_slot = slot_idx;
    if (!should_init) return;

    const ascending: bool = if (step_val != 0) (step_val > 0) else ((flags & VCOMP_DYNAMIC_FLAG_INCREMENT) != 0);
    const total: u64 = computeTotalIterationsSigned(first_val, last_val, step_val, ascending);

    const slot = &g_dyn_loops[slot_idx];
    slot.lock.lock();
    defer slot.lock.unlock();
    slot.first_val = first_val;
    slot.step_val = step_val;
    slot.total_iters = total;
    slot.next_iter = 0;
    slot.chunk_size = if (chunk_raw == 0) 1 else chunk_raw;
    slot.is_guided = (flags & VCOMP_DYNAMIC_FLAG_GUIDED) != 0;
    slot.is_unsigned = (flags & VCOMP_DYNAMIC_FLAG_UNSIGNED) != 0;
    slot.is_64bit = is_64bit;
    slot.active = true;
}

pub fn vcompForDynamicInit(flags: u32, first: u32, last: u32, step: i32, chunk: u32) callconv(.c) void {
    const is_unsigned = (flags & VCOMP_DYNAMIC_FLAG_UNSIGNED) != 0;
    const f_val: i128 = if (is_unsigned) @as(i128, first) else @as(i128, @as(i32, @bitCast(first)));
    const l_val: i128 = if (is_unsigned) @as(i128, last) else @as(i128, @as(i32, @bitCast(last)));
    initDynamicLoopCommon(flags, f_val, l_val, step, chunk, false);
}

pub fn vcompForDynamicInitI8(flags: u32, first: u64, last: u64, step: i64, chunk: u64) callconv(.c) void {
    const is_unsigned = (flags & VCOMP_DYNAMIC_FLAG_UNSIGNED) != 0;
    const f_val: i128 = if (is_unsigned) @as(i128, first) else @as(i128, @as(i64, @bitCast(first)));
    const l_val: i128 = if (is_unsigned) @as(i128, last) else @as(i128, @as(i64, @bitCast(last)));
    initDynamicLoopCommon(flags, f_val, l_val, step, chunk, true);
}

fn nextDynamicChunkCommon() ?struct { begin: i128, end: i128 } {
    const slot = &g_dyn_loops[g_current_dyn_slot];
    slot.lock.lock();
    defer slot.lock.unlock();
    if (!slot.active or slot.next_iter >= slot.total_iters) return null;

    const remaining: u64 = slot.total_iters - slot.next_iter;
    var take: u64 = slot.chunk_size;
    if (slot.is_guided) {
        const nthreads: u64 = @intCast(@max(ompGetNumThreads(), 1));
        const denom: u64 = 2 * nthreads;
        const guided_chunk: u64 = (remaining + denom - 1) / denom;
        take = @max(slot.chunk_size, guided_chunk);
    }
    const actual_take: u64 = @min(remaining, take);
    const start_idx: u64 = slot.next_iter;
    const end_idx: u64 = start_idx + actual_take - 1;
    slot.next_iter += actual_take;

    return .{
        .begin = slot.first_val + @as(i128, @intCast(start_idx)) * slot.step_val,
        .end = slot.first_val + @as(i128, @intCast(end_idx)) * slot.step_val,
    };
}

pub fn vcompForDynamicNext(begin: ?*u32, end: ?*u32) callconv(.c) c_int {
    const chunk = nextDynamicChunkCommon() orelse return 0;
    const b_low: u32 = @truncate(@as(u128, @bitCast(chunk.begin)));
    const e_low: u32 = @truncate(@as(u128, @bitCast(chunk.end)));
    if (begin) |p| p.* = b_low;
    if (end) |p| p.* = e_low;
    return 1;
}

pub fn vcompForDynamicNextI8(begin: ?*u64, end: ?*u64) callconv(.c) c_int {
    const chunk = nextDynamicChunkCommon() orelse return 0;
    const b_low: u64 = @truncate(@as(u128, @bitCast(chunk.begin)));
    const e_low: u64 = @truncate(@as(u128, @bitCast(chunk.end)));
    if (begin) |p| p.* = b_low;
    if (end) |p| p.* = e_low;
    return 1;
}

pub fn vcompSectionsInit(n: c_int) callconv(.c) void {
    const in_team = @atomicLoad(u32, &g_omp_parallel_depth, .acquire) > 0;
    var slot_idx: usize = 0;
    var should_init: bool = true;

    if (in_team) {
        const seq = g_thread_sec_seq;
        g_thread_sec_seq += 1;
        slot_idx = @as(usize, seq) % MAX_TEAM_SLOTS;
        if (seq < g_team_sec_initialized) {
            should_init = false;
        } else {
            g_team_sec_initialized = seq + 1;
        }
    }
    g_current_sec_slot = slot_idx;
    if (!should_init) return;

    const slot = &g_sections[slot_idx];
    slot.lock.lock();
    defer slot.lock.unlock();
    slot.next_idx = 0;
    slot.total = if (n > 0) n else 0;
}

pub fn vcompSectionsNext() callconv(.c) c_int {
    const slot = &g_sections[g_current_sec_slot];
    slot.lock.lock();
    defer slot.lock.unlock();
    if (slot.next_idx >= slot.total) return -1;
    const idx = slot.next_idx;
    slot.next_idx += 1;
    return idx;
}

// ============================================================================
// MSVC OpenMP Atomic RMW Operations (52 Functions: i1/i2/i4/i8/u1/u2/u4/u8/r4/r8)
// All protected via 32-bit striped spinlocks (100% 32-bit x86 safe, zero 64-bit atomics).
// ============================================================================

inline fn atomicIntAdd(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* +%= val;
}

inline fn atomicFloatAdd(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* += val;
}

inline fn atomicIntSub(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* -%= val;
}

inline fn atomicFloatSub(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* -= val;
}

inline fn atomicIntMul(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* *%= val;
}

inline fn atomicFloatMul(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* *= val;
}

inline fn atomicSignedDiv(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    if (val == 0) return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    if (p.* == std.math.minInt(T) and val == -1) {
        p.* = std.math.minInt(T);
    } else {
        p.* = @divTrunc(p.*, val);
    }
}

inline fn atomicUnsignedDiv(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    if (val == 0) return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* = p.* / val;
}

inline fn atomicFloatDiv(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* /= val;
}

inline fn atomicBitAnd(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* &= val;
}

inline fn atomicBitOr(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* |= val;
}

inline fn atomicBitXor(comptime T: type, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    p.* ^= val;
}

inline fn atomicShl(comptime T: type, dst: ?*T, shift: u32) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    const s: std.math.Log2Int(T) = @truncate(shift);
    p.* = p.* << s;
}

inline fn atomicShr(comptime T: type, dst: ?*T, shift: u32) void {
    const p = dst orelse return;
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    const s: std.math.Log2Int(T) = @truncate(shift);
    p.* = p.* >> s;
}

// Add (6)
pub fn vcompAtomicAddI1(dst: ?*i8, val: i8) callconv(.c) void { atomicIntAdd(i8, dst, val); }
pub fn vcompAtomicAddI2(dst: ?*i16, val: i16) callconv(.c) void { atomicIntAdd(i16, dst, val); }
pub fn vcompAtomicAddI4(dst: ?*i32, val: i32) callconv(.c) void { atomicIntAdd(i32, dst, val); }
pub fn vcompAtomicAddI8(dst: ?*i64, val: i64) callconv(.c) void { atomicIntAdd(i64, dst, val); }
pub fn vcompAtomicAddR4(dst: ?*f32, val: f32) callconv(.c) void { atomicFloatAdd(f32, dst, val); }
pub fn vcompAtomicAddR8(dst: ?*f64, val: f64) callconv(.c) void { atomicFloatAdd(f64, dst, val); }

// Sub (6)
pub fn vcompAtomicSubI1(dst: ?*i8, val: i8) callconv(.c) void { atomicIntSub(i8, dst, val); }
pub fn vcompAtomicSubI2(dst: ?*i16, val: i16) callconv(.c) void { atomicIntSub(i16, dst, val); }
pub fn vcompAtomicSubI4(dst: ?*i32, val: i32) callconv(.c) void { atomicIntSub(i32, dst, val); }
pub fn vcompAtomicSubI8(dst: ?*i64, val: i64) callconv(.c) void { atomicIntSub(i64, dst, val); }
pub fn vcompAtomicSubR4(dst: ?*f32, val: f32) callconv(.c) void { atomicFloatSub(f32, dst, val); }
pub fn vcompAtomicSubR8(dst: ?*f64, val: f64) callconv(.c) void { atomicFloatSub(f64, dst, val); }

// Mul (6)
pub fn vcompAtomicMulI1(dst: ?*i8, val: i8) callconv(.c) void { atomicIntMul(i8, dst, val); }
pub fn vcompAtomicMulI2(dst: ?*i16, val: i16) callconv(.c) void { atomicIntMul(i16, dst, val); }
pub fn vcompAtomicMulI4(dst: ?*i32, val: i32) callconv(.c) void { atomicIntMul(i32, dst, val); }
pub fn vcompAtomicMulI8(dst: ?*i64, val: i64) callconv(.c) void { atomicIntMul(i64, dst, val); }
pub fn vcompAtomicMulR4(dst: ?*f32, val: f32) callconv(.c) void { atomicFloatMul(f32, dst, val); }
pub fn vcompAtomicMulR8(dst: ?*f64, val: f64) callconv(.c) void { atomicFloatMul(f64, dst, val); }

// Div (10)
pub fn vcompAtomicDivI1(dst: ?*i8, val: i8) callconv(.c) void { atomicSignedDiv(i8, dst, val); }
pub fn vcompAtomicDivI2(dst: ?*i16, val: i16) callconv(.c) void { atomicSignedDiv(i16, dst, val); }
pub fn vcompAtomicDivI4(dst: ?*i32, val: i32) callconv(.c) void { atomicSignedDiv(i32, dst, val); }
pub fn vcompAtomicDivI8(dst: ?*i64, val: i64) callconv(.c) void { atomicSignedDiv(i64, dst, val); }
pub fn vcompAtomicDivU1(dst: ?*u8, val: u8) callconv(.c) void { atomicUnsignedDiv(u8, dst, val); }
pub fn vcompAtomicDivU2(dst: ?*u16, val: u16) callconv(.c) void { atomicUnsignedDiv(u16, dst, val); }
pub fn vcompAtomicDivU4(dst: ?*u32, val: u32) callconv(.c) void { atomicUnsignedDiv(u32, dst, val); }
pub fn vcompAtomicDivU8(dst: ?*u64, val: u64) callconv(.c) void { atomicUnsignedDiv(u64, dst, val); }
pub fn vcompAtomicDivR4(dst: ?*f32, val: f32) callconv(.c) void { atomicFloatDiv(f32, dst, val); }
pub fn vcompAtomicDivR8(dst: ?*f64, val: f64) callconv(.c) void { atomicFloatDiv(f64, dst, val); }

// Bitwise And (4)
pub fn vcompAtomicAndI1(dst: ?*i8, val: i8) callconv(.c) void { atomicBitAnd(i8, dst, val); }
pub fn vcompAtomicAndI2(dst: ?*i16, val: i16) callconv(.c) void { atomicBitAnd(i16, dst, val); }
pub fn vcompAtomicAndI4(dst: ?*i32, val: i32) callconv(.c) void { atomicBitAnd(i32, dst, val); }
pub fn vcompAtomicAndI8(dst: ?*i64, val: i64) callconv(.c) void { atomicBitAnd(i64, dst, val); }

// Bitwise Or (4)
pub fn vcompAtomicOrI1(dst: ?*i8, val: i8) callconv(.c) void { atomicBitOr(i8, dst, val); }
pub fn vcompAtomicOrI2(dst: ?*i16, val: i16) callconv(.c) void { atomicBitOr(i16, dst, val); }
pub fn vcompAtomicOrI4(dst: ?*i32, val: i32) callconv(.c) void { atomicBitOr(i32, dst, val); }
pub fn vcompAtomicOrI8(dst: ?*i64, val: i64) callconv(.c) void { atomicBitOr(i64, dst, val); }

// Bitwise Xor (4)
pub fn vcompAtomicXorI1(dst: ?*i8, val: i8) callconv(.c) void { atomicBitXor(i8, dst, val); }
pub fn vcompAtomicXorI2(dst: ?*i16, val: i16) callconv(.c) void { atomicBitXor(i16, dst, val); }
pub fn vcompAtomicXorI4(dst: ?*i32, val: i32) callconv(.c) void { atomicBitXor(i32, dst, val); }
pub fn vcompAtomicXorI8(dst: ?*i64, val: i64) callconv(.c) void { atomicBitXor(i64, dst, val); }

// Shift Left (4)
pub fn vcompAtomicShlI1(dst: ?*i8, shift: u32) callconv(.c) void { atomicShl(i8, dst, shift); }
pub fn vcompAtomicShlI2(dst: ?*i16, shift: u32) callconv(.c) void { atomicShl(i16, dst, shift); }
pub fn vcompAtomicShlI4(dst: ?*i32, shift: u32) callconv(.c) void { atomicShl(i32, dst, shift); }
pub fn vcompAtomicShlI8(dst: ?*i64, shift: u32) callconv(.c) void { atomicShl(i64, dst, shift); }

// Shift Right (8)
pub fn vcompAtomicShrI1(dst: ?*i8, shift: u32) callconv(.c) void { atomicShr(i8, dst, shift); }
pub fn vcompAtomicShrI2(dst: ?*i16, shift: u32) callconv(.c) void { atomicShr(i16, dst, shift); }
pub fn vcompAtomicShrI4(dst: ?*i32, shift: u32) callconv(.c) void { atomicShr(i32, dst, shift); }
pub fn vcompAtomicShrI8(dst: ?*i64, shift: u32) callconv(.c) void { atomicShr(i64, dst, shift); }
pub fn vcompAtomicShrU1(dst: ?*u8, shift: u32) callconv(.c) void { atomicShr(u8, dst, shift); }
pub fn vcompAtomicShrU2(dst: ?*u16, shift: u32) callconv(.c) void { atomicShr(u16, dst, shift); }
pub fn vcompAtomicShrU4(dst: ?*u32, shift: u32) callconv(.c) void { atomicShr(u32, dst, shift); }
pub fn vcompAtomicShrU8(dst: ?*u64, shift: u32) callconv(.c) void { atomicShr(u64, dst, shift); }

// ============================================================================
// MSVC OpenMP Reductions (10 Functions) & Auto-Parallelizer (`C2VectParallel`)
// ============================================================================

pub const ReductionOp = enum(u32) {
    ADD = 1,
    SUB = 2,
    MUL = 3,
    BIT_AND = 4,
    BIT_OR = 5,
    BIT_XOR = 6,
    LOG_AND = 7,
    LOG_OR = 8,
};

inline fn decodeReductionOp(flags: u32) u32 {
    const high: u32 = (flags >> 8) & 0xF;
    return if (high != 0) high else (flags & 0xF);
}

inline fn reductionInt(comptime T: type, flags: u32, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const op = decodeReductionOp(flags);
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    switch (op) {
        @intFromEnum(ReductionOp.ADD) => p.* +%= val,
        @intFromEnum(ReductionOp.SUB) => p.* -%= val,
        @intFromEnum(ReductionOp.MUL) => p.* *%= val,
        @intFromEnum(ReductionOp.BIT_AND) => p.* &= val,
        @intFromEnum(ReductionOp.BIT_OR) => p.* |= val,
        @intFromEnum(ReductionOp.BIT_XOR) => p.* ^= val,
        @intFromEnum(ReductionOp.LOG_AND) => p.* = if (p.* != 0 and val != 0) 1 else 0,
        @intFromEnum(ReductionOp.LOG_OR) => p.* = if (p.* != 0 or val != 0) 1 else 0,
        else => {},
    }
}

inline fn reductionFloat(comptime T: type, flags: u32, dst: ?*T, val: T) void {
    const p = dst orelse return;
    const op = decodeReductionOp(flags);
    const lk = stripeForPtr(@intFromPtr(p));
    lk.lock();
    defer lk.unlock();
    switch (op) {
        @intFromEnum(ReductionOp.ADD) => p.* += val,
        @intFromEnum(ReductionOp.SUB) => p.* -= val,
        @intFromEnum(ReductionOp.MUL) => p.* *= val,
        @intFromEnum(ReductionOp.LOG_AND) => p.* = if (p.* != 0.0 and val != 0.0) 1.0 else 0.0,
        @intFromEnum(ReductionOp.LOG_OR) => p.* = if (p.* != 0.0 or val != 0.0) 1.0 else 0.0,
        else => {},
    }
}

pub fn vcompReductionI1(flags: u32, dst: ?*i8, val: i8) callconv(.c) void { reductionInt(i8, flags, dst, val); }
pub fn vcompReductionI2(flags: u32, dst: ?*i16, val: i16) callconv(.c) void { reductionInt(i16, flags, dst, val); }
pub fn vcompReductionI4(flags: u32, dst: ?*i32, val: i32) callconv(.c) void { reductionInt(i32, flags, dst, val); }
pub fn vcompReductionI8(flags: u32, dst: ?*i64, val: i64) callconv(.c) void { reductionInt(i64, flags, dst, val); }
pub fn vcompReductionU1(flags: u32, dst: ?*u8, val: u8) callconv(.c) void { reductionInt(u8, flags, dst, val); }
pub fn vcompReductionU2(flags: u32, dst: ?*u16, val: u16) callconv(.c) void { reductionInt(u16, flags, dst, val); }
pub fn vcompReductionU4(flags: u32, dst: ?*u32, val: u32) callconv(.c) void { reductionInt(u32, flags, dst, val); }
pub fn vcompReductionU8(flags: u32, dst: ?*u64, val: u64) callconv(.c) void { reductionInt(u64, flags, dst, val); }
pub fn vcompReductionR4(flags: u32, dst: ?*f32, val: f32) callconv(.c) void { reductionFloat(f32, flags, dst, val); }
pub fn vcompReductionR8(flags: u32, dst: ?*f64, val: f64) callconv(.c) void { reductionFloat(f64, flags, dst, val); }

pub const VectParallelFn = *const fn (usize, usize, ?*anyopaque) callconv(.c) void;

pub fn c2VectParallel(
    start: usize,
    end: usize,
    step: usize,
    _: u32,
    func: ?VectParallelFn,
    ctx: ?*anyopaque,
) callconv(.c) void {
    const f = func orelse return;
    if (start >= end) return;
    _ = step;
    f(start, end, ctx);
}

// ============================================================================
// Comptime Export Helper for All Five `vcomp*.dll` Modules
// ============================================================================

pub fn exportVcompRuntime() void {
    // OpenMP 2.0 / 3.0 User API (22 exports)
    @export(&ompSetNumThreads, .{ .name = "omp_set_num_threads" });
    @export(&ompGetNumThreads, .{ .name = "omp_get_num_threads" });
    @export(&ompGetMaxThreads, .{ .name = "omp_get_max_threads" });
    @export(&ompGetThreadNum, .{ .name = "omp_get_thread_num" });
    @export(&ompGetNumProcs, .{ .name = "omp_get_num_procs" });
    @export(&ompInParallel, .{ .name = "omp_in_parallel" });
    @export(&ompSetDynamic, .{ .name = "omp_set_dynamic" });
    @export(&ompGetDynamic, .{ .name = "omp_get_dynamic" });
    @export(&ompSetNested, .{ .name = "omp_set_nested" });
    @export(&ompGetNested, .{ .name = "omp_get_nested" });
    @export(&ompInitLock, .{ .name = "omp_init_lock" });
    @export(&ompDestroyLock, .{ .name = "omp_destroy_lock" });
    @export(&ompSetLock, .{ .name = "omp_set_lock" });
    @export(&ompUnsetLock, .{ .name = "omp_unset_lock" });
    @export(&ompTestLock, .{ .name = "omp_test_lock" });
    @export(&ompInitNestLock, .{ .name = "omp_init_nest_lock" });
    @export(&ompDestroyNestLock, .{ .name = "omp_destroy_nest_lock" });
    @export(&ompSetNestLock, .{ .name = "omp_set_nest_lock" });
    @export(&ompUnsetNestLock, .{ .name = "omp_unset_nest_lock" });
    @export(&ompTestNestLock, .{ .name = "omp_test_nest_lock" });
    @export(&ompGetWtime, .{ .name = "omp_get_wtime" });
    @export(&ompGetWtick, .{ .name = "omp_get_wtick" });

    // Region & Barrier ABI (18 exports)
    @export(&vcompFork, .{ .name = "_vcomp_fork" });
    @export(&vcompForkCallWrapper, .{ .name = "_vcomp_fork_call_wrapper" });
    @export(&vcompBarrier, .{ .name = "_vcomp_barrier" });
    @export(&vcompFlush, .{ .name = "_vcomp_flush" });
    @export(&vcompSingleBegin, .{ .name = "_vcomp_single_begin" });
    @export(&vcompSingleEnd, .{ .name = "_vcomp_single_end" });
    @export(&vcompMasterBegin, .{ .name = "_vcomp_master_begin" });
    @export(&vcompMasterEnd, .{ .name = "_vcomp_master_end" });
    @export(&vcompEnterCritsect, .{ .name = "_vcomp_enter_critsect" });
    @export(&vcompLeaveCritsect, .{ .name = "_vcomp_leave_critsect" });
    @export(&vcompOrderedBegin, .{ .name = "_vcomp_ordered_begin" });
    @export(&vcompOrderedEnd, .{ .name = "_vcomp_ordered_end" });
    @export(&vcompOrderedLoopEnd, .{ .name = "_vcomp_ordered_loop_end" });
    @export(&vcompCopyprivateBroadcast, .{ .name = "_vcomp_copyprivate_broadcast" });
    @export(&vcompCopyprivateReceive, .{ .name = "_vcomp_copyprivate_receive" });
    @export(&vcompSetNumThreads, .{ .name = "_vcomp_set_num_threads" });
    @export(&vcompGetThreadNum, .{ .name = "_vcomp_get_thread_num" });
    @export(&vcompGetNumProcs, .{ .name = "_vcomp_get_num_procs" });

    // Loop Schedulers & Sections (11 exports)
    @export(&vcompForStaticSimpleInit, .{ .name = "_vcomp_for_static_simple_init" });
    @export(&vcompForStaticSimpleInitI8, .{ .name = "_vcomp_for_static_simple_init_i8" });
    @export(&vcompForStaticInit, .{ .name = "_vcomp_for_static_init" });
    @export(&vcompForStaticInitI8, .{ .name = "_vcomp_for_static_init_i8" });
    @export(&vcompForStaticEnd, .{ .name = "_vcomp_for_static_end" });
    @export(&vcompForDynamicInit, .{ .name = "_vcomp_for_dynamic_init" });
    @export(&vcompForDynamicInitI8, .{ .name = "_vcomp_for_dynamic_init_i8" });
    @export(&vcompForDynamicNext, .{ .name = "_vcomp_for_dynamic_next" });
    @export(&vcompForDynamicNextI8, .{ .name = "_vcomp_for_dynamic_next_i8" });
    @export(&vcompSectionsInit, .{ .name = "_vcomp_sections_init" });
    @export(&vcompSectionsNext, .{ .name = "_vcomp_sections_next" });

    // Atomic RMW Operations (52 exports)
    @export(&vcompAtomicAddI1, .{ .name = "_vcomp_atomic_add_i1" });
    @export(&vcompAtomicAddI2, .{ .name = "_vcomp_atomic_add_i2" });
    @export(&vcompAtomicAddI4, .{ .name = "_vcomp_atomic_add_i4" });
    @export(&vcompAtomicAddI8, .{ .name = "_vcomp_atomic_add_i8" });
    @export(&vcompAtomicAddR4, .{ .name = "_vcomp_atomic_add_r4" });
    @export(&vcompAtomicAddR8, .{ .name = "_vcomp_atomic_add_r8" });

    @export(&vcompAtomicSubI1, .{ .name = "_vcomp_atomic_sub_i1" });
    @export(&vcompAtomicSubI2, .{ .name = "_vcomp_atomic_sub_i2" });
    @export(&vcompAtomicSubI4, .{ .name = "_vcomp_atomic_sub_i4" });
    @export(&vcompAtomicSubI8, .{ .name = "_vcomp_atomic_sub_i8" });
    @export(&vcompAtomicSubR4, .{ .name = "_vcomp_atomic_sub_r4" });
    @export(&vcompAtomicSubR8, .{ .name = "_vcomp_atomic_sub_r8" });

    @export(&vcompAtomicMulI1, .{ .name = "_vcomp_atomic_mul_i1" });
    @export(&vcompAtomicMulI2, .{ .name = "_vcomp_atomic_mul_i2" });
    @export(&vcompAtomicMulI4, .{ .name = "_vcomp_atomic_mul_i4" });
    @export(&vcompAtomicMulI8, .{ .name = "_vcomp_atomic_mul_i8" });
    @export(&vcompAtomicMulR4, .{ .name = "_vcomp_atomic_mul_r4" });
    @export(&vcompAtomicMulR8, .{ .name = "_vcomp_atomic_mul_r8" });

    @export(&vcompAtomicDivI1, .{ .name = "_vcomp_atomic_div_i1" });
    @export(&vcompAtomicDivI2, .{ .name = "_vcomp_atomic_div_i2" });
    @export(&vcompAtomicDivI4, .{ .name = "_vcomp_atomic_div_i4" });
    @export(&vcompAtomicDivI8, .{ .name = "_vcomp_atomic_div_i8" });
    @export(&vcompAtomicDivU1, .{ .name = "_vcomp_atomic_div_u1" });
    @export(&vcompAtomicDivU2, .{ .name = "_vcomp_atomic_div_u2" });
    @export(&vcompAtomicDivU4, .{ .name = "_vcomp_atomic_div_u4" });
    @export(&vcompAtomicDivU8, .{ .name = "_vcomp_atomic_div_u8" });
    @export(&vcompAtomicDivR4, .{ .name = "_vcomp_atomic_div_r4" });
    @export(&vcompAtomicDivR8, .{ .name = "_vcomp_atomic_div_r8" });

    @export(&vcompAtomicAndI1, .{ .name = "_vcomp_atomic_and_i1" });
    @export(&vcompAtomicAndI2, .{ .name = "_vcomp_atomic_and_i2" });
    @export(&vcompAtomicAndI4, .{ .name = "_vcomp_atomic_and_i4" });
    @export(&vcompAtomicAndI8, .{ .name = "_vcomp_atomic_and_i8" });

    @export(&vcompAtomicOrI1, .{ .name = "_vcomp_atomic_or_i1" });
    @export(&vcompAtomicOrI2, .{ .name = "_vcomp_atomic_or_i2" });
    @export(&vcompAtomicOrI4, .{ .name = "_vcomp_atomic_or_i4" });
    @export(&vcompAtomicOrI8, .{ .name = "_vcomp_atomic_or_i8" });

    @export(&vcompAtomicXorI1, .{ .name = "_vcomp_atomic_xor_i1" });
    @export(&vcompAtomicXorI2, .{ .name = "_vcomp_atomic_xor_i2" });
    @export(&vcompAtomicXorI4, .{ .name = "_vcomp_atomic_xor_i4" });
    @export(&vcompAtomicXorI8, .{ .name = "_vcomp_atomic_xor_i8" });

    @export(&vcompAtomicShlI1, .{ .name = "_vcomp_atomic_shl_i1" });
    @export(&vcompAtomicShlI2, .{ .name = "_vcomp_atomic_shl_i2" });
    @export(&vcompAtomicShlI4, .{ .name = "_vcomp_atomic_shl_i4" });
    @export(&vcompAtomicShlI8, .{ .name = "_vcomp_atomic_shl_i8" });

    @export(&vcompAtomicShrI1, .{ .name = "_vcomp_atomic_shr_i1" });
    @export(&vcompAtomicShrI2, .{ .name = "_vcomp_atomic_shr_i2" });
    @export(&vcompAtomicShrI4, .{ .name = "_vcomp_atomic_shr_i4" });
    @export(&vcompAtomicShrI8, .{ .name = "_vcomp_atomic_shr_i8" });
    @export(&vcompAtomicShrU1, .{ .name = "_vcomp_atomic_shr_u1" });
    @export(&vcompAtomicShrU2, .{ .name = "_vcomp_atomic_shr_u2" });
    @export(&vcompAtomicShrU4, .{ .name = "_vcomp_atomic_shr_u4" });
    @export(&vcompAtomicShrU8, .{ .name = "_vcomp_atomic_shr_u8" });

    // Reductions & Auto-Parallelizer (11 exports)
    @export(&vcompReductionI1, .{ .name = "_vcomp_reduction_i1" });
    @export(&vcompReductionI2, .{ .name = "_vcomp_reduction_i2" });
    @export(&vcompReductionI4, .{ .name = "_vcomp_reduction_i4" });
    @export(&vcompReductionI8, .{ .name = "_vcomp_reduction_i8" });
    @export(&vcompReductionU1, .{ .name = "_vcomp_reduction_u1" });
    @export(&vcompReductionU2, .{ .name = "_vcomp_reduction_u2" });
    @export(&vcompReductionU4, .{ .name = "_vcomp_reduction_u4" });
    @export(&vcompReductionU8, .{ .name = "_vcomp_reduction_u8" });
    @export(&vcompReductionR4, .{ .name = "_vcomp_reduction_r4" });
    @export(&vcompReductionR8, .{ .name = "_vcomp_reduction_r8" });
    @export(&c2VectParallel, .{ .name = "C2VectParallel" });
}

// ============================================================================
// Unit Tests
// ============================================================================

test "ConcRT suballocator alignment, splitting, and coalescing" {
    const p1 = concrtAlloc(24) orelse return error.TestUnexpectedResult;
    const p2 = concrtAlloc(128) orelse return error.TestUnexpectedResult;
    const p3 = concrtAlloc(0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p1) % 16);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p2) % 16);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p3) % 16);
    try std.testing.expect(@intFromPtr(p1) != @intFromPtr(p2));

    const stats_mid = getAllocatorStats();
    try std.testing.expect(stats_mid.active_blocks >= 3);

    concrtFree(p2);
    concrtFree(p1);
    concrtFree(p3);
    concrtFree(null);

    const stats_end = getAllocatorStats();
    try std.testing.expectEqual(@as(u32, 0), stats_end.active_blocks);
    try std.testing.expectEqual(@as(usize, 0), stats_end.allocated_bytes);

    // Coalesced pool should allow a large single allocation after freeing.
    const big = concrtAlloc(256 * 1024) orelse return error.TestUnexpectedResult;
    concrtFree(big);
}

test "ConcRT SchedulerPolicy, Scheduler, CurrentScheduler, and Context lifecycle" {
    var policy = SchedulerPolicy.initDefault();
    try std.testing.expectEqual(@as(u32, 1), policy.getValue(@intFromEnum(PolicyElementKey.MinConcurrency)));
    try std.testing.expect(policy.setConcurrencyLimits(2, 4));
    try std.testing.expect(!policy.setConcurrencyLimits(6, 4));
    try std.testing.expectEqual(@as(u32, 4), policy.getValue(@intFromEnum(PolicyElementKey.MaxConcurrency)));
    try std.testing.expectEqual(POLICY_INVALID_VALUE, policy.setValue(@intFromEnum(PolicyElementKey.SchedulingProtocol), 99));

    schedulerSetDefaultPolicy(&policy);
    const custom = schedulerCreate(&policy) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u32, 4), schedulerGetNumberOfVirtualProcessors(custom));

    var shutdown_marker: u32 = 0x1234;
    schedulerRegisterShutdownEvent(custom, @ptrCast(&shutdown_marker));
    schedulerAttach(custom);
    try std.testing.expectEqual(custom.id, currentSchedulerId());
    try std.testing.expectEqual(@as(u32, 4), currentSchedulerGetNumberOfVirtualProcessors());

    // ScheduleTask execution test
    const TaskBox = struct {
        var total: u32 = 0;
        fn run(arg: ?*anyopaque) callconv(.c) void {
            const p: *u32 = @ptrCast(@alignCast(arg.?));
            total += p.*;
        }
    };
    var payload: u32 = 42;
    currentSchedulerScheduleTask(TaskBox.run, @ptrCast(&payload));
    try std.testing.expectEqual(@as(u32, 42), TaskBox.total);
    try std.testing.expectEqual(@as(u32, 1), custom.tasks_executed);

    // Context lifecycle
    const ctx = contextCurrentContext();
    try std.testing.expect(contextId() > 0);
    try std.testing.expectEqual(custom.default_schedule_group_id, contextScheduleGroupId());
    contextYield();
    contextOversubscribe(1);
    try std.testing.expectEqual(@as(u32, 1), ctx.oversubscribe_depth);
    contextOversubscribe(0);
    try std.testing.expectEqual(@as(u32, 0), ctx.oversubscribe_depth);
    contextUnblock(ctx);
    contextBlock();
    try std.testing.expectEqual(@as(i32, 0), contextIsSynchronouslyBlocked(ctx));
    try std.testing.expectEqual(@as(i32, 0), contextIsCurrentTaskCollectionCanceling());

    currentSchedulerDetach();
    _ = schedulerRelease(custom);
    try std.testing.expectEqual(@as(u32, 1), custom.shutdown_signaled_count);
    schedulerResetDefaultPolicy();
}

test "ConcRT critical_section, reader_writer_lock, event, and topology" {
    var cs: ConcRtCriticalSection = .{};
    cs.init();
    try std.testing.expect(cs.tryLock());
    try std.testing.expect(!cs.tryLock());
    try std.testing.expect(!cs.tryLockFor(2));
    cs.unlock();
    try std.testing.expect(cs.tryLockFor(1));
    cs.unlock();

    var rw: ConcRtReaderWriterLock = .{};
    rw.init();
    try std.testing.expect(rw.tryLockRead());
    try std.testing.expect(rw.tryLockRead());
    try std.testing.expect(!rw.tryLock());
    rw.unlock();
    rw.unlock();
    try std.testing.expect(rw.tryLock());
    try std.testing.expect(!rw.tryLockRead());
    rw.unlock();

    var e0: ConcRtEvent = .{};
    var e1: ConcRtEvent = .{};
    e0.init();
    e1.init();
    try std.testing.expectEqual(COOPERATIVE_WAIT_TIMEOUT, e0.wait(0));
    e1.set();
    var arr = [_]?*ConcRtEvent{ &e0, &e1 };
    try std.testing.expectEqual(@as(usize, 1), eventWaitForMultiple(&arr, 2, 0, 0));
    try std.testing.expectEqual(COOPERATIVE_WAIT_TIMEOUT, eventWaitForMultiple(&arr, 2, 1, 0));
    e0.set();
    try std.testing.expectEqual(@as(usize, 0), eventWaitForMultiple(&arr, 2, 1, 0));
    e0.reset();
    try std.testing.expectEqual(COOPERATIVE_WAIT_TIMEOUT, e0.wait(0));

    // Topology, resource manager, tracing, wait
    try std.testing.expect(getProcessorCount() >= 1);
    try std.testing.expect(getProcessorNodeCount() >= 1);
    try std.testing.expectEqual(@intFromEnum(OSVersion.WIN8), getOSVersion());
    const rm = createResourceManager();
    try std.testing.expect(rm.ref_count >= 1);
    try std.testing.expect(getSharedTimerQueue() != null);
    try std.testing.expectEqual(S_OK, enableTracing());
    const before_trace = getTraceCount();
    concrtTrace(7, 2);
    try std.testing.expectEqual(before_trace + 1, getTraceCount());
    try std.testing.expectEqual(S_OK, disableTracing());
    concrtWait(1);
}

test "OpenMP user API, locks, fork, static/dynamic loops, sections, atomics, and reductions" {
    ompSetNumThreads(4);
    try std.testing.expectEqual(@as(c_int, 4), ompGetMaxThreads());
    try std.testing.expectEqual(@as(c_int, 0), ompInParallel());
    try std.testing.expect(ompGetWtime() > 0.0);
    try std.testing.expect(ompGetWtick() > 0.0);

    // Simple & nested locks
    var lk: ?*anyopaque = null;
    ompInitLock(&lk);
    try std.testing.expect(lk != null);
    try std.testing.expectEqual(@as(c_int, 1), ompTestLock(&lk));
    try std.testing.expectEqual(@as(c_int, 0), ompTestLock(&lk));
    ompUnsetLock(&lk);
    ompDestroyLock(&lk);
    try std.testing.expect(lk == null);

    var nlk: ?*anyopaque = null;
    ompInitNestLock(&nlk);
    try std.testing.expectEqual(@as(c_int, 1), ompTestNestLock(&nlk));
    try std.testing.expectEqual(@as(c_int, 2), ompTestNestLock(&nlk));
    ompUnsetNestLock(&nlk);
    ompUnsetNestLock(&nlk);
    ompDestroyNestLock(&nlk);

    // Parallel fork with static loop, master, single, copyprivate, dynamic loop & sections
    // Going Merry crew tally across 4 OpenMP worker lanes.
    const ForkFixture = struct {
        var static_sum: i32 = 0;
        var master_hits: i32 = 0;
        var single_hits: i32 = 0;
        var copy_received: i32 = 0;
        var dynamic_sum: i32 = 0;
        var sections_mask: u32 = 0;
        var broadcast_val: i32 = 777;

        fn body(arg_ptr: usize) callconv(.c) void {
            const mult: *const i32 = @ptrFromInt(arg_ptr);
            if (vcompMasterBegin() != 0) {
                master_hits += 1;
                vcompMasterEnd();
            }
            if (vcompSingleBegin(0) != 0) {
                single_hits += 1;
                vcompCopyprivateBroadcast(@ptrCast(&broadcast_val));
                vcompSingleEnd();
            }
            if (vcompCopyprivateReceive()) |p| {
                const v: *const i32 = @ptrCast(@alignCast(p));
                if (v.* == 777) copy_received += 1;
            }
            var b: c_int = 0;
            var e: c_int = 0;
            vcompForStaticSimpleInit(1, 10, 1, 1, &b, &e);
            var i: c_int = b;
            while (i <= e) : (i += 1) {
                vcompAtomicAddI4(&static_sum, i * mult.*);
            }
            vcompForStaticEnd();
            vcompBarrier();

            vcompForDynamicInit(VCOMP_DYNAMIC_FLAG_DYNAMIC, 1, 8, 1, 2);
            var db: u32 = 0;
            var de: u32 = 0;
            while (vcompForDynamicNext(&db, &de) != 0) {
                var j: u32 = db;
                while (j <= de) : (j += 1) {
                    vcompAtomicAddI4(&dynamic_sum, @intCast(j));
                }
            }

            vcompSectionsInit(3);
            while (true) {
                const sec = vcompSectionsNext();
                if (sec < 0) break;
                sections_mask |= (@as(u32, 1) << @as(u5, @intCast(sec)));
            }
        }
    };

    var mult: i32 = 2;
    var fork_args = [_]usize{@intFromPtr(&mult)};
    vcompSetNumThreads(4);
    vcompForkImpl(1, 1, @ptrCast(&ForkFixture.body), &fork_args);

    // Sum(1..10) * 2 = 55 * 2 = 110; Sum(1..8) = 36
    try std.testing.expectEqual(@as(i32, 110), ForkFixture.static_sum);
    try std.testing.expectEqual(@as(i32, 1), ForkFixture.master_hits);
    try std.testing.expectEqual(@as(i32, 1), ForkFixture.single_hits);
    try std.testing.expectEqual(@as(i32, 4), ForkFixture.copy_received);
    try std.testing.expectEqual(@as(i32, 36), ForkFixture.dynamic_sum);
    try std.testing.expectEqual(@as(u32, 0b111), ForkFixture.sections_mask);

    // 64-bit static chunked & guided dynamic loop tests
    var loops: u32 = 0;
    var sb64: i64 = 0;
    var se64: i64 = 0;
    var slast64: i64 = 0;
    var sstride64: i64 = 0;
    vcompForStaticInitI8(100, 109, 1, 3, &loops, &sb64, &se64, &slast64, &sstride64);
    try std.testing.expectEqual(@as(u32, 4), loops);
    try std.testing.expectEqual(@as(i64, 100), sb64);
    try std.testing.expectEqual(@as(i64, 102), se64);
    try std.testing.expectEqual(@as(i64, 109), slast64);

    vcompForDynamicInitI8(VCOMP_DYNAMIC_FLAG_GUIDED, 10, 19, 1, 2);
    var sum64: u64 = 0;
    var db64: u64 = 0;
    var de64: u64 = 0;
    while (vcompForDynamicNextI8(&db64, &de64) != 0) {
        var k: u64 = db64;
        while (k <= de64) : (k += 1) sum64 += k;
    }
    try std.testing.expectEqual(@as(u64, 145), sum64);

    // Atomic RMW & Reductions coverage
    var ai8: i64 = 10;
    vcompAtomicAddI8(&ai8, 5);
    vcompAtomicMulI8(&ai8, 4);
    vcompAtomicSubI8(&ai8, 12);
    vcompAtomicDivI8(&ai8, 6);
    try std.testing.expectEqual(@as(i64, 8), ai8);
    vcompAtomicShlI8(&ai8, 2);
    vcompAtomicShrI8(&ai8, 1);
    try std.testing.expectEqual(@as(i64, 16), ai8);

    var af8: f64 = 2.5;
    vcompAtomicAddR8(&af8, 1.5);
    vcompAtomicMulR8(&af8, 3.0);
    vcompAtomicDivR8(&af8, 2.0);
    try std.testing.expectApproxEqAbs(@as(f64, 6.0), af8, 1e-9);

    var red_u4: u32 = 0x0F;
    vcompReductionU4(@intFromEnum(ReductionOp.BIT_XOR) << 8, &red_u4, 0xFF);
    try std.testing.expectEqual(@as(u32, 0xF0), red_u4);

    var red_r4: f32 = 1.5;
    vcompReductionR4(@intFromEnum(ReductionOp.ADD) << 8, &red_r4, 2.25);
    try std.testing.expectApproxEqAbs(@as(f32, 3.75), red_r4, 1e-6);

    // C2VectParallel auto-parallelizer check
    const VectBox = struct {
        var covered: usize = 0;
        fn run(s: usize, e: usize, _: ?*anyopaque) callconv(.c) void {
            covered = e - s;
        }
    };
    c2VectParallel(4, 20, 1, 0, VectBox.run, null);
    try std.testing.expectEqual(@as(usize, 16), VectBox.covered);
}
