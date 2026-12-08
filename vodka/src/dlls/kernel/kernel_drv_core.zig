// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch WDM / NT Kernel Driver runtime core.
// Shared by ntoskrnl.exe and hal.dll across x86_64, x86, aarch64 Windows PE
// and host Zig test builds (zero OS syscalls / zero libc dependency).

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;

pub const NTSTATUS = i32;
pub const KIRQL = u8;
pub const POOL_TYPE = u32;
pub const KSPIN_LOCK = usize;
pub const HANDLE = usize;
pub const BOOLEAN = u8;
pub const CCHAR = i8;
pub const KPRIORITY = i32;
pub const KAFFINITY = usize;

// NTSTATUS codes
pub const STATUS_SUCCESS: NTSTATUS = 0;
pub const STATUS_WAIT_0: NTSTATUS = 0;
pub const STATUS_ALERTED: NTSTATUS = 0x00000101;
pub const STATUS_TIMEOUT: NTSTATUS = 0x00000102;
pub const STATUS_PENDING: NTSTATUS = 0x00000103;
pub const STATUS_USER_APC: NTSTATUS = 0x000000C0;
pub const STATUS_BUFFER_OVERFLOW: NTSTATUS = @bitCast(@as(u32, 0x80000005));
pub const STATUS_NO_MORE_ENTRIES: NTSTATUS = @bitCast(@as(u32, 0x8000001A));
pub const STATUS_UNSUCCESSFUL: NTSTATUS = @bitCast(@as(u32, 0xC0000001));
pub const STATUS_NOT_IMPLEMENTED: NTSTATUS = @bitCast(@as(u32, 0xC0000002));
pub const STATUS_INVALID_INFO_CLASS: NTSTATUS = @bitCast(@as(u32, 0xC0000003));
pub const STATUS_INFO_LENGTH_MISMATCH: NTSTATUS = @bitCast(@as(u32, 0xC0000004));
pub const STATUS_ACCESS_VIOLATION: NTSTATUS = @bitCast(@as(u32, 0xC0000005));
pub const STATUS_INVALID_HANDLE: NTSTATUS = @bitCast(@as(u32, 0xC0000008));
pub const STATUS_INVALID_PARAMETER: NTSTATUS = @bitCast(@as(u32, 0xC000000D));
pub const STATUS_NO_SUCH_DEVICE: NTSTATUS = @bitCast(@as(u32, 0xC000000E));
pub const STATUS_NO_SUCH_FILE: NTSTATUS = @bitCast(@as(u32, 0xC000000F));
pub const STATUS_INVALID_DEVICE_REQUEST: NTSTATUS = @bitCast(@as(u32, 0xC0000010));
pub const STATUS_END_OF_FILE: NTSTATUS = @bitCast(@as(u32, 0xC0000011));
pub const STATUS_NO_MEMORY: NTSTATUS = @bitCast(@as(u32, 0xC0000017));
pub const STATUS_CONFLICTING_ADDRESSES: NTSTATUS = @bitCast(@as(u32, 0xC0000018));
pub const STATUS_ACCESS_DENIED: NTSTATUS = @bitCast(@as(u32, 0xC0000022));
pub const STATUS_BUFFER_TOO_SMALL: NTSTATUS = @bitCast(@as(u32, 0xC0000023));
pub const STATUS_OBJECT_TYPE_MISMATCH: NTSTATUS = @bitCast(@as(u32, 0xC0000024));
pub const STATUS_OBJECT_NAME_INVALID: NTSTATUS = @bitCast(@as(u32, 0xC0000033));
pub const STATUS_OBJECT_NAME_NOT_FOUND: NTSTATUS = @bitCast(@as(u32, 0xC0000034));
pub const STATUS_OBJECT_NAME_COLLISION: NTSTATUS = @bitCast(@as(u32, 0xC0000035));
pub const STATUS_OBJECT_PATH_NOT_FOUND: NTSTATUS = @bitCast(@as(u32, 0xC000003A));
pub const STATUS_INSUFFICIENT_RESOURCES: NTSTATUS = @bitCast(@as(u32, 0xC000009A));
pub const STATUS_DEVICE_NOT_READY: NTSTATUS = @bitCast(@as(u32, 0xC00000A3));
pub const STATUS_NOT_SUPPORTED: NTSTATUS = @bitCast(@as(u32, 0xC00000BB));
pub const STATUS_CANCELLED: NTSTATUS = @bitCast(@as(u32, 0xC0000120));

// IRQL levels
pub const PASSIVE_LEVEL: KIRQL = 0;
pub const APC_LEVEL: KIRQL = 1;
pub const DISPATCH_LEVEL: KIRQL = 2;
pub const PROFILE_LEVEL: KIRQL = 27;
pub const CLOCK_LEVEL: KIRQL = 28;
pub const IPI_LEVEL: KIRQL = 29;
pub const POWER_LEVEL: KIRQL = 30;
pub const HIGH_LEVEL: KIRQL = 31;

// Dispatcher header types
pub const DISP_NOTIFICATION_EVENT: u8 = 0;
pub const DISP_SYNCHRONIZATION_EVENT: u8 = 1;
pub const DISP_MUTANT: u8 = 2;
pub const DISP_SEMAPHORE: u8 = 5;
pub const DISP_TIMER_NOTIFICATION: u8 = 8;
pub const DISP_TIMER_SYNCHRONIZATION: u8 = 9;

// IRP major function codes
pub const IRP_MJ_CREATE: u8 = 0x00;
pub const IRP_MJ_CLOSE: u8 = 0x02;
pub const IRP_MJ_READ: u8 = 0x03;
pub const IRP_MJ_WRITE: u8 = 0x04;
pub const IRP_MJ_DEVICE_CONTROL: u8 = 0x0E;
pub const IRP_MJ_INTERNAL_DEVICE_CONTROL: u8 = 0x0F;
pub const IRP_MJ_POWER: u8 = 0x16;
pub const IRP_MJ_PNP: u8 = 0x1B;
pub const IRP_MJ_MAXIMUM_FUNCTION: usize = 0x1B;

// ---------------------------------------------------------------------------
// Exact NT / WDM ABI Structs
// ---------------------------------------------------------------------------

pub const LARGE_INTEGER = extern struct {
    quad_part: i64 = 0,
};

pub const PHYSICAL_ADDRESS = LARGE_INTEGER;

pub const UNICODE_STRING = extern struct {
    length: u16 = 0,
    maximum_length: u16 = 0,
    buffer: ?[*]u16 = null,
};

pub const ANSI_STRING = extern struct {
    length: u16 = 0,
    maximum_length: u16 = 0,
    buffer: ?[*]u8 = null,
};

pub const LIST_ENTRY = extern struct {
    flink: ?*LIST_ENTRY = null,
    blink: ?*LIST_ENTRY = null,
};

pub const IO_STATUS_BLOCK = extern struct {
    status: NTSTATUS = STATUS_SUCCESS,
    information: usize = 0,
};

pub const CLIENT_ID = extern struct {
    unique_process: HANDLE = 0,
    unique_thread: HANDLE = 0,
};

pub const OBJECT_ATTRIBUTES = extern struct {
    length: u32 = @sizeOf(OBJECT_ATTRIBUTES),
    root_directory: HANDLE = 0,
    object_name: ?*UNICODE_STRING = null,
    attributes: u32 = 0,
    security_descriptor: ?*anyopaque = null,
    security_quality_of_service: ?*anyopaque = null,
};

pub const RTL_OSVERSIONINFOW = extern struct {
    dwOSVersionInfoSize: u32 = @sizeOf(RTL_OSVERSIONINFOW),
    dwMajorVersion: u32 = 10,
    dwMinorVersion: u32 = 0,
    dwBuildNumber: u32 = 19045,
    dwPlatformId: u32 = 2,
    szCSDVersion: [128]u16 = @splat(0),
};

pub const RTL_OSVERSIONINFOEXW = extern struct {
    dwOSVersionInfoSize: u32 = @sizeOf(RTL_OSVERSIONINFOEXW),
    dwMajorVersion: u32 = 10,
    dwMinorVersion: u32 = 0,
    dwBuildNumber: u32 = 19045,
    dwPlatformId: u32 = 2,
    szCSDVersion: [128]u16 = @splat(0),
    wServicePackMajor: u16 = 0,
    wServicePackMinor: u16 = 0,
    wSuiteMask: u16 = 0x0100,
    wProductType: u8 = 1,
    wReserved: u8 = 0,
};

pub const DISPATCHER_HEADER = extern struct {
    obj_type: u8 = 0,
    flags: u8 = 0,
    size: u8 = 0,
    reserved: u8 = 0,
    signal_state: i32 = 0,
    wait_list_head: LIST_ENTRY = .{},
};

pub const KEVENT = extern struct {
    header: DISPATCHER_HEADER = .{},
};

pub const KMUTEX = extern struct {
    header: DISPATCHER_HEADER = .{},
    mutant_list_entry: LIST_ENTRY = .{},
    owner_thread: ?*anyopaque = null,
    abandoned: u8 = 0,
    apc_disable: u8 = 0,
};

pub const KSEMAPHORE = extern struct {
    header: DISPATCHER_HEADER = .{},
    limit: i32 = 1,
};

pub const KLOCK_QUEUE_HANDLE = extern struct {
    lock_queue_next: ?*anyopaque = null,
    lock_queue_lock: ?*KSPIN_LOCK = null,
    old_irql: KIRQL = PASSIVE_LEVEL,
};

pub const FAST_MUTEX = extern struct {
    count: i32 = 1,
    owner: ?*anyopaque = null,
    contention: u32 = 0,
    event: KEVENT = .{},
    old_irql: u32 = PASSIVE_LEVEL,
};

pub const KDPC = extern struct {
    obj_type: u8 = 19,
    importance: u8 = 1,
    number: u16 = 0,
    dpc_list_entry: LIST_ENTRY = .{},
    deferred_routine: ?*const fn (dpc: *KDPC, deferred_ctx: ?*anyopaque, sys_arg1: ?*anyopaque, sys_arg2: ?*anyopaque) callconv(win_cc) void = null,
    deferred_context: ?*anyopaque = null,
    system_argument1: ?*anyopaque = null,
    system_argument2: ?*anyopaque = null,
    dpc_data: ?*anyopaque = null,
};

pub const KTIMER = extern struct {
    header: DISPATCHER_HEADER = .{},
    due_time: u64 = 0,
    timer_list_entry: LIST_ENTRY = .{},
    dpc: ?*KDPC = null,
    period: u32 = 0,
    inserted: u8 = 0,
};

pub const ERESOURCE = extern struct {
    system_resources_list: LIST_ENTRY = .{},
    owner_table: ?*anyopaque = null,
    active_count: i16 = 0,
    flag: u16 = 0,
    shared_waiters: ?*KSEMAPHORE = null,
    exclusive_waiters: ?*KEVENT = null,
    active_entries: i32 = 0,
    number_of_shared_waiters: u32 = 0,
    number_of_exclusive_waiters: u32 = 0,
    spin_lock: KSPIN_LOCK = 0,
};

pub const LOOKASIDE_SLOTS: usize = 32;

pub const NPAGED_LOOKASIDE_LIST = extern struct {
    depth: u16 = 16,
    maximum_depth: u16 = LOOKASIDE_SLOTS,
    total_allocates: u32 = 0,
    allocate_misses: u32 = 0,
    total_frees: u32 = 0,
    free_misses: u32 = 0,
    pool_type: POOL_TYPE = 0,
    tag: u32 = 0,
    size: usize = 0,
    allocate_fn: ?*const anyopaque = null,
    free_fn: ?*const anyopaque = null,
    list_entry: LIST_ENTRY = .{},
    lock: KSPIN_LOCK = 0,
    free_count: u32 = 0,
    free_slots: [LOOKASIDE_SLOTS]?*anyopaque = @splat(null),
};

pub const PAGED_LOOKASIDE_LIST = NPAGED_LOOKASIDE_LIST;

pub const MDL = extern struct {
    next: ?*MDL = null,
    size: i16 = @sizeOf(MDL),
    mdl_flags: i16 = 0,
    process: ?*anyopaque = null,
    mapped_system_va: ?*anyopaque = null,
    start_va: ?*anyopaque = null,
    byte_count: u32 = 0,
    byte_offset: u32 = 0,
};

pub const IO_COMPLETION_ROUTINE = *const fn (
    device_object: ?*DEVICE_OBJECT,
    irp: *IRP,
    context: ?*anyopaque,
) callconv(win_cc) NTSTATUS;

pub const IO_STACK_LOCATION = extern struct {
    major_function: u8 = 0,
    minor_function: u8 = 0,
    flags: u8 = 0,
    control: u8 = 0,
    param_output_buffer_length: u32 = 0,
    param_input_buffer_length: u32 = 0,
    param_ioctl_code: u32 = 0,
    param_extra: usize = 0,
    device_object: ?*DEVICE_OBJECT = null,
    file_object: ?*anyopaque = null,
    completion_routine: ?IO_COMPLETION_ROUTINE = null,
    context: ?*anyopaque = null,
};

pub const IRP_MAX_STACK_LOCATIONS: usize = 8;

pub const IRP = extern struct {
    obj_type: i16 = 6, // IO_TYPE_IRP
    size: u16 = @sizeOf(IRP),
    mdl_address: ?*MDL = null,
    flags: u32 = 0,
    system_buffer: ?*anyopaque = null,
    thread_list_entry: LIST_ENTRY = .{},
    io_status: IO_STATUS_BLOCK = .{},
    requestor_mode: i8 = 0,
    pending_returned: u8 = 0,
    stack_count: i8 = 0,
    current_location: i8 = 0,
    cancel: u8 = 0,
    cancel_irql: KIRQL = 0,
    apc_environment: i8 = 0,
    allocation_flags: u8 = 0,
    user_iosb: ?*IO_STATUS_BLOCK = null,
    user_event: ?*KEVENT = null,
    user_buffer: ?*anyopaque = null,
    current_stack_location: ?*IO_STACK_LOCATION = null,
    stack_locations: [IRP_MAX_STACK_LOCATIONS]IO_STACK_LOCATION = @splat(.{}),
};

pub const DRIVER_DISPATCH = *const fn (
    device_object: *DEVICE_OBJECT,
    irp: *IRP,
) callconv(win_cc) NTSTATUS;

pub const DEVICE_OBJECT = extern struct {
    obj_type: i16 = 3, // IO_TYPE_DEVICE
    size: u16 = @sizeOf(DEVICE_OBJECT),
    reference_count: i32 = 1,
    driver_object: ?*DRIVER_OBJECT = null,
    next_device: ?*DEVICE_OBJECT = null,
    attached_device: ?*DEVICE_OBJECT = null,
    current_irp: ?*IRP = null,
    flags: u32 = 0,
    characteristics: u32 = 0,
    device_extension: ?*anyopaque = null,
    device_type: u32 = 0,
    stack_size: i8 = 1,
    alignment_requirement: u32 = 0,
    active_thread_count: u32 = 0,
};

pub const DRIVER_OBJECT = extern struct {
    obj_type: i16 = 4, // IO_TYPE_DRIVER
    size: u16 = @sizeOf(DRIVER_OBJECT),
    device_object: ?*DEVICE_OBJECT = null,
    flags: u32 = 0,
    driver_start: ?*anyopaque = null,
    driver_size: u32 = 0,
    driver_section: ?*anyopaque = null,
    driver_extension: ?*anyopaque = null,
    driver_name: UNICODE_STRING = .{},
    hardware_database: ?*UNICODE_STRING = null,
    fast_io_dispatch: ?*anyopaque = null,
    driver_init: ?*const anyopaque = null,
    driver_start_io: ?*const anyopaque = null,
    driver_unload: ?*const fn (*DRIVER_OBJECT) callconv(win_cc) void = null,
    major_function: [IRP_MJ_MAXIMUM_FUNCTION + 1]?DRIVER_DISPATCH = @splat(null),
};

pub const IO_WORKITEM_ROUTINE = *const fn (
    device_object: ?*DEVICE_OBJECT,
    context: ?*anyopaque,
) callconv(win_cc) void;

pub const IO_WORKITEM = extern struct {
    device_object: ?*DEVICE_OBJECT = null,
    routine: ?IO_WORKITEM_ROUTINE = null,
    context: ?*anyopaque = null,
    queued: u8 = 0,
};

pub const CALLBACK_FUNCTION = *const fn (
    callback_context: ?*anyopaque,
    argument1: ?*anyopaque,
    argument2: ?*anyopaque,
) callconv(win_cc) void;

pub const CALLBACK_REGISTRATION = struct {
    in_use: bool = false,
    callback_object: ?*CALLBACK_OBJECT = null,
    func: ?CALLBACK_FUNCTION = null,
    context: ?*anyopaque = null,
};

pub const CALLBACK_OBJECT = extern struct {
    signature: u32 = 0x4342_4B4F,
    allow_multiple: u8 = 1,
    lock: KSPIN_LOCK = 0,
    registration_count: u32 = 0,
};

pub const KAPC_STATE = extern struct {
    apc_list_head: [2]LIST_ENTRY = @splat(.{}),
    process: ?*anyopaque = null,
    kernel_apc_in_progress: u8 = 0,
    kernel_apc_pending: u8 = 0,
    user_apc_pending: u8 = 0,
};

pub const SECURITY_SUBJECT_CONTEXT = extern struct {
    client_token: ?*anyopaque = null,
    impersonation_level: u32 = 2,
    primary_token: ?*anyopaque = null,
    process_audit_id: ?*anyopaque = null,
};

pub const PoolUsageStats = struct {
    allocated_bytes: usize = 0,
    allocation_count: usize = 0,
    total_pool_bytes: usize = 0,
    free_bytes: usize = 0,
};

// ---------------------------------------------------------------------------
// Internal Spinlock & IRQL Engine
// ---------------------------------------------------------------------------

threadlocal var tls_irql: KIRQL = PASSIVE_LEVEL;
threadlocal var tls_thread_id: usize = 0x1004;
var g_time_lock: KSPIN_LOCK = 0;
var g_perf_counter: i64 = 10_000_000;
var g_system_time: i64 = 133_500_000_000_000_000;
var g_tick_count: i64 = 1000;

fn spinPause() void {
    switch (builtin.cpu.arch) {
        .x86_64, .x86 => asm volatile ("pause"),
        .aarch64 => asm volatile ("yield"),
        else => std.atomic.spinLoopHint(),
    }
}

pub fn keGetCurrentIrql() KIRQL {
    return tls_irql;
}

pub fn keRaiseIrql(new_irql: KIRQL, old_irql: *KIRQL) void {
    old_irql.* = tls_irql;
    if (new_irql > tls_irql) {
        tls_irql = new_irql;
    }
}

pub fn kfRaiseIrql(new_irql: KIRQL) KIRQL {
    const prev = tls_irql;
    if (new_irql > tls_irql) {
        tls_irql = new_irql;
    }
    return prev;
}

pub fn keLowerIrql(new_irql: KIRQL) void {
    tls_irql = new_irql;
}

pub fn keInitializeSpinLock(spin_lock: *KSPIN_LOCK) void {
    @atomicStore(KSPIN_LOCK, spin_lock, 0, .release);
}

pub fn keAcquireSpinLockAtDpcLevel(spin_lock: *KSPIN_LOCK) void {
    while (@cmpxchgWeak(KSPIN_LOCK, spin_lock, 0, 1, .acquire, .monotonic) != null) {
        spinPause();
    }
}

pub fn keReleaseSpinLockFromDpcLevel(spin_lock: *KSPIN_LOCK) void {
    @atomicStore(KSPIN_LOCK, spin_lock, 0, .release);
}

pub fn keAcquireSpinLock(spin_lock: *KSPIN_LOCK, old_irql: *KIRQL) void {
    keRaiseIrql(DISPATCH_LEVEL, old_irql);
    keAcquireSpinLockAtDpcLevel(spin_lock);
}

pub fn keReleaseSpinLock(spin_lock: *KSPIN_LOCK, new_irql: KIRQL) void {
    keReleaseSpinLockFromDpcLevel(spin_lock);
    keLowerIrql(new_irql);
}

pub fn keTryToAcquireSpinLock(spin_lock: *KSPIN_LOCK) bool {
    return @cmpxchgStrong(KSPIN_LOCK, spin_lock, 0, 1, .acquire, .monotonic) == null;
}

// ---------------------------------------------------------------------------
// Kernel Dispatcher Objects (Event / Mutex / Semaphore / Wait / Time)
// ---------------------------------------------------------------------------

pub fn keInitializeEvent(event: *KEVENT, event_type: u32, state: u8) void {
    event.header = .{
        .obj_type = if (event_type == 0) DISP_NOTIFICATION_EVENT else DISP_SYNCHRONIZATION_EVENT,
        .size = @sizeOf(KEVENT) / 4,
        .signal_state = if (state != 0) 1 else 0,
    };
}

pub fn keSetEvent(event: *KEVENT, increment: i32, wait: u8) i32 {
    _ = increment;
    _ = wait;
    return @atomicRmw(i32, &event.header.signal_state, .Xchg, 1, .acq_rel);
}

pub fn keResetEvent(event: *KEVENT) i32 {
    return @atomicRmw(i32, &event.header.signal_state, .Xchg, 0, .acq_rel);
}

pub fn keReadStateEvent(event: *const KEVENT) i32 {
    return @atomicLoad(i32, &event.header.signal_state, .acquire);
}

pub fn keInitializeMutex(mutex: *KMUTEX, level: u32) void {
    _ = level;
    mutex.* = .{
        .header = .{
            .obj_type = DISP_MUTANT,
            .size = @sizeOf(KMUTEX) / 4,
            .signal_state = 1, // signaled == unowned
        },
        .owner_thread = null,
        .abandoned = 0,
        .apc_disable = 1,
    };
}

pub fn keReleaseMutex(mutex: *KMUTEX, wait: u8) i32 {
    _ = wait;
    const prev = @atomicLoad(i32, &mutex.header.signal_state, .acquire);
    const next = prev + 1;
    if (next >= 1) {
        mutex.owner_thread = null;
        @atomicStore(i32, &mutex.header.signal_state, 1, .release);
    } else {
        @atomicStore(i32, &mutex.header.signal_state, next, .release);
    }
    return prev;
}

pub fn keInitializeSemaphore(sem: *KSEMAPHORE, count: i32, limit: i32) void {
    sem.* = .{
        .header = .{
            .obj_type = DISP_SEMAPHORE,
            .size = @sizeOf(KSEMAPHORE) / 4,
            .signal_state = count,
        },
        .limit = limit,
    };
}

pub fn keReleaseSemaphore(sem: *KSEMAPHORE, increment: i32, adjustment: i32, wait: u8) i32 {
    _ = increment;
    _ = wait;
    const prev = @atomicLoad(i32, &sem.header.signal_state, .acquire);
    const next = @min(prev + adjustment, sem.limit);
    @atomicStore(i32, &sem.header.signal_state, next, .release);
    return prev;
}

pub fn keWaitForSingleObject(
    object: ?*anyopaque,
    wait_reason: u32,
    wait_mode: i8,
    alertable: u8,
    timeout: ?*const LARGE_INTEGER,
) NTSTATUS {
    _ = wait_reason;
    _ = wait_mode;
    _ = alertable;
    const obj = object orelse return STATUS_INVALID_PARAMETER;
    const hdr: *DISPATCHER_HEADER = @ptrCast(@alignCast(obj));

    const max_spins: usize = if (timeout) |t| (if (t.quad_part == 0) 1 else 64) else 64;
    for (0..max_spins) |_| {
        const st = @atomicLoad(i32, &hdr.signal_state, .acquire);
        switch (hdr.obj_type) {
            DISP_NOTIFICATION_EVENT, DISP_TIMER_NOTIFICATION => {
                if (st > 0) return STATUS_WAIT_0;
            },
            DISP_SYNCHRONIZATION_EVENT, DISP_TIMER_SYNCHRONIZATION => {
                if (st > 0) {
                    if (@cmpxchgStrong(i32, &hdr.signal_state, st, 0, .acq_rel, .monotonic) == null) {
                        return STATUS_WAIT_0;
                    }
                }
            },
            DISP_MUTANT => {
                const mut: *KMUTEX = @ptrCast(@alignCast(obj));
                const self_ptr: *anyopaque = @ptrFromInt(tls_thread_id);
                if (st > 0) {
                    if (@cmpxchgStrong(i32, &hdr.signal_state, st, 0, .acq_rel, .monotonic) == null) {
                        mut.owner_thread = self_ptr;
                        return STATUS_WAIT_0;
                    }
                } else if (mut.owner_thread == self_ptr) {
                    _ = @atomicRmw(i32, &hdr.signal_state, .Sub, 1, .acq_rel);
                    return STATUS_WAIT_0;
                }
            },
            DISP_SEMAPHORE => {
                if (st > 0) {
                    if (@cmpxchgStrong(i32, &hdr.signal_state, st, st - 1, .acq_rel, .monotonic) == null) {
                        return STATUS_WAIT_0;
                    }
                }
            },
            else => {
                if (st > 0) return STATUS_WAIT_0;
            },
        }
        spinPause();
    }
    return STATUS_TIMEOUT;
}

pub fn keQueryPerformanceCounter(perf_freq: ?*LARGE_INTEGER) LARGE_INTEGER {
    if (perf_freq) |freq| {
        freq.quad_part = 10_000_000; // 10 MHz QPC frequency
    }
    keAcquireSpinLockAtDpcLevel(&g_time_lock);
    const val = g_perf_counter;
    g_perf_counter += 100;
    keReleaseSpinLockFromDpcLevel(&g_time_lock);
    return .{ .quad_part = val };
}

pub fn keQuerySystemTime(current_time: *LARGE_INTEGER) void {
    keAcquireSpinLockAtDpcLevel(&g_time_lock);
    current_time.quad_part = g_system_time;
    g_system_time += 10_000;
    keReleaseSpinLockFromDpcLevel(&g_time_lock);
}

pub fn keQueryTickCount(tick_count: *LARGE_INTEGER) void {
    keAcquireSpinLockAtDpcLevel(&g_time_lock);
    tick_count.quad_part = g_tick_count;
    g_tick_count += 1;
    keReleaseSpinLockFromDpcLevel(&g_time_lock);
}

pub fn keDelayExecutionThread(wait_mode: i8, alertable: u8, interval: ?*const LARGE_INTEGER) NTSTATUS {
    _ = wait_mode;
    _ = alertable;
    if (interval) |iv| {
        const delta: i64 = if (iv.quad_part < 0) -iv.quad_part else 1000;
        keAcquireSpinLockAtDpcLevel(&g_time_lock);
        g_system_time += delta;
        keReleaseSpinLockFromDpcLevel(&g_time_lock);
    }
    spinPause();
    return STATUS_SUCCESS;
}

pub fn keStallExecutionProcessor(microseconds: u32) void {
    const iters: usize = @min(@as(usize, microseconds), 256);
    for (0..iters) |_| spinPause();
    keAcquireSpinLockAtDpcLevel(&g_time_lock);
    g_perf_counter += @as(i64, microseconds) * 10;
    keReleaseSpinLockFromDpcLevel(&g_time_lock);
}

// ---------------------------------------------------------------------------
// Tagged Kernel Pool Allocator + Lookaside Lists
// ---------------------------------------------------------------------------

const KERNEL_POOL_BYTES: usize = 2 * 1024 * 1024;
const KERNEL_POOL_SLOTS: usize = 512;

const PoolAllocation = struct {
    in_use: bool = false,
    offset: usize = 0,
    size: usize = 0,
    capacity: usize = 0,
    tag: u32 = 0,
    pool_type: POOL_TYPE = 0,
};

var g_pool_lock: KSPIN_LOCK = 0;
var g_pool_memory: [KERNEL_POOL_BYTES]u8 align(16) = @splat(0);
var g_pool_cursor: usize = 0;
var g_pool_slots: [KERNEL_POOL_SLOTS]PoolAllocation = @splat(.{});

fn alignUp16(n: usize) usize {
    return (n + 15) & ~@as(usize, 15);
}

pub fn exAllocatePoolWithTag(pool_type: POOL_TYPE, number_of_bytes: usize, tag: u32) ?*anyopaque {
    if (number_of_bytes == 0) return null;
    const aligned = alignUp16(number_of_bytes);

    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_pool_lock, &old_irql);
    defer keReleaseSpinLock(&g_pool_lock, old_irql);

    // Best-fit reuse from freed slots
    var best_idx: ?usize = null;
    var best_cap: usize = std.math.maxInt(usize);
    for (&g_pool_slots, 0..) |*slot, i| {
        if (!slot.in_use and slot.capacity >= aligned and slot.capacity < best_cap) {
            best_idx = i;
            best_cap = slot.capacity;
        }
    }
    if (best_idx) |idx| {
        var slot = &g_pool_slots[idx];
        slot.in_use = true;
        slot.size = number_of_bytes;
        slot.tag = tag;
        slot.pool_type = pool_type;
        const slice = g_pool_memory[slot.offset .. slot.offset + aligned];
        @memset(slice, 0);
        return @ptrCast(slice.ptr);
    }

    if (g_pool_cursor + aligned > KERNEL_POOL_BYTES) return null;
    for (&g_pool_slots) |*slot| {
        if (!slot.in_use and slot.capacity == 0) {
            slot.in_use = true;
            slot.offset = g_pool_cursor;
            slot.size = number_of_bytes;
            slot.capacity = aligned;
            slot.tag = tag;
            slot.pool_type = pool_type;
            g_pool_cursor += aligned;
            const slice = g_pool_memory[slot.offset .. slot.offset + aligned];
            @memset(slice, 0);
            return @ptrCast(slice.ptr);
        }
    }
    return null;
}

pub fn exFreePoolWithTag(ptr: ?*anyopaque, tag: u32) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_pool_memory);
    if (addr < base or addr >= base + KERNEL_POOL_BYTES) return;
    const rel = addr - base;

    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_pool_lock, &old_irql);
    defer keReleaseSpinLock(&g_pool_lock, old_irql);

    for (&g_pool_slots) |*slot| {
        if (slot.in_use and slot.offset == rel) {
            if (tag != 0 and slot.tag != 0 and slot.tag != tag) {
                // Still free safely in from-scratch mode while preserving integrity.
            }
            slot.in_use = false;
            slot.size = 0;
            return;
        }
    }
}

pub fn exQueryPoolUsage(tag: u32) PoolUsageStats {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_pool_lock, &old_irql);
    defer keReleaseSpinLock(&g_pool_lock, old_irql);

    var stats = PoolUsageStats{
        .total_pool_bytes = KERNEL_POOL_BYTES,
    };
    var used_all: usize = 0;
    for (&g_pool_slots) |*slot| {
        if (slot.in_use) {
            used_all += slot.capacity;
            if (tag == 0 or slot.tag == tag) {
                stats.allocated_bytes += slot.size;
                stats.allocation_count += 1;
            }
        }
    }
    stats.free_bytes = KERNEL_POOL_BYTES -| used_all;
    return stats;
}

pub fn exInitializeNPagedLookasideList(
    lookaside: *NPAGED_LOOKASIDE_LIST,
    alloc_fn: ?*const anyopaque,
    free_fn: ?*const anyopaque,
    flags: u32,
    size: usize,
    tag: u32,
    depth: u16,
) void {
    _ = flags;
    lookaside.* = .{
        .depth = if (depth == 0) 16 else @min(depth, @as(u16, LOOKASIDE_SLOTS)),
        .maximum_depth = LOOKASIDE_SLOTS,
        .pool_type = 0,
        .tag = tag,
        .size = size,
        .allocate_fn = alloc_fn,
        .free_fn = free_fn,
        .lock = 0,
        .free_count = 0,
        .free_slots = @splat(null),
    };
}

pub fn exDeleteNPagedLookasideList(lookaside: *NPAGED_LOOKASIDE_LIST) void {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&lookaside.lock, &old_irql);
    defer keReleaseSpinLock(&lookaside.lock, old_irql);

    while (lookaside.free_count > 0) {
        lookaside.free_count -= 1;
        const entry = lookaside.free_slots[lookaside.free_count];
        lookaside.free_slots[lookaside.free_count] = null;
        exFreePoolWithTag(entry, lookaside.tag);
    }
}

pub fn exAllocateFromNPagedLookasideList(lookaside: *NPAGED_LOOKASIDE_LIST) ?*anyopaque {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&lookaside.lock, &old_irql);
    lookaside.total_allocates += 1;
    if (lookaside.free_count > 0) {
        lookaside.free_count -= 1;
        const entry = lookaside.free_slots[lookaside.free_count];
        lookaside.free_slots[lookaside.free_count] = null;
        keReleaseSpinLock(&lookaside.lock, old_irql);
        return entry;
    }
    lookaside.allocate_misses += 1;
    keReleaseSpinLock(&lookaside.lock, old_irql);
    return exAllocatePoolWithTag(lookaside.pool_type, lookaside.size, lookaside.tag);
}

pub fn exFreeToNPagedLookasideList(lookaside: *NPAGED_LOOKASIDE_LIST, entry: ?*anyopaque) void {
    const p = entry orelse return;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&lookaside.lock, &old_irql);
    lookaside.total_frees += 1;
    if (lookaside.free_count < lookaside.depth and lookaside.free_count < LOOKASIDE_SLOTS) {
        lookaside.free_slots[lookaside.free_count] = p;
        lookaside.free_count += 1;
        keReleaseSpinLock(&lookaside.lock, old_irql);
        return;
    }
    lookaside.free_misses += 1;
    keReleaseSpinLock(&lookaside.lock, old_irql);
    exFreePoolWithTag(p, lookaside.tag);
}

pub fn exInitializePagedLookasideList(
    lookaside: *PAGED_LOOKASIDE_LIST,
    alloc_fn: ?*const anyopaque,
    free_fn: ?*const anyopaque,
    flags: u32,
    size: usize,
    tag: u32,
    depth: u16,
) void {
    exInitializeNPagedLookasideList(lookaside, alloc_fn, free_fn, flags, size, tag, depth);
    lookaside.pool_type = 1; // PagedPool
}

pub fn exDeletePagedLookasideList(lookaside: *PAGED_LOOKASIDE_LIST) void {
    exDeleteNPagedLookasideList(lookaside);
}

// ---------------------------------------------------------------------------
// Object Reference Counter
// ---------------------------------------------------------------------------

const MAX_REF_ENTRIES: usize = 256;

const RefEntry = struct {
    in_use: bool = false,
    ptr: usize = 0,
    count: i32 = 0,
};

var g_ref_lock: KSPIN_LOCK = 0;
var g_ref_table: [MAX_REF_ENTRIES]RefEntry = @splat(.{});

pub fn obReferenceObject(object: ?*anyopaque) i32 {
    const p = object orelse return 0;
    const key = @intFromPtr(p);
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_ref_lock, &old_irql);
    defer keReleaseSpinLock(&g_ref_lock, old_irql);

    for (&g_ref_table) |*e| {
        if (e.in_use and e.ptr == key) {
            e.count += 1;
            return e.count;
        }
    }
    for (&g_ref_table) |*e| {
        if (!e.in_use) {
            e.in_use = true;
            e.ptr = key;
            e.count = 2; // implicit initial ref + new ref
            return e.count;
        }
    }
    return 1;
}

pub fn obDereferenceObject(object: ?*anyopaque) i32 {
    const p = object orelse return 0;
    const key = @intFromPtr(p);
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_ref_lock, &old_irql);
    defer keReleaseSpinLock(&g_ref_lock, old_irql);

    for (&g_ref_table) |*e| {
        if (e.in_use and e.ptr == key) {
            e.count -= 1;
            const res = e.count;
            if (e.count <= 0) {
                e.in_use = false;
                e.ptr = 0;
                e.count = 0;
            }
            return res;
        }
    }
    return 0;
}

pub fn obGetRefCount(object: ?*anyopaque) i32 {
    const p = object orelse return 0;
    const key = @intFromPtr(p);
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_ref_lock, &old_irql);
    defer keReleaseSpinLock(&g_ref_lock, old_irql);

    for (&g_ref_table) |*e| {
        if (e.in_use and e.ptr == key) return e.count;
    }
    return 0;
}

// ---------------------------------------------------------------------------
// Device, Symbolic Link, Interface, IRP, and MDL Object Manager
// ---------------------------------------------------------------------------

const MAX_DEVICES: usize = 64;
const MAX_SYMLINKS: usize = 64;
const MAX_INTERFACES: usize = 64;
const MAX_NAME_CHARS: usize = 128;

const DeviceEntry = struct {
    in_use: bool = false,
    device: DEVICE_OBJECT = .{},
    name_buf: [MAX_NAME_CHARS]u16 = @splat(0),
    name_len: usize = 0,
};

const SymlinkEntry = struct {
    in_use: bool = false,
    link_buf: [MAX_NAME_CHARS]u16 = @splat(0),
    link_len: usize = 0,
    target_buf: [MAX_NAME_CHARS]u16 = @splat(0),
    target_len: usize = 0,
};

const InterfaceEntry = struct {
    in_use: bool = false,
    enabled: bool = false,
    guid: abi.Guid = abi.IID_IUnknown,
    pdo: ?*DEVICE_OBJECT = null,
    name_buf: [MAX_NAME_CHARS]u16 = @splat(0),
    name_len: usize = 0,
};

var g_io_lock: KSPIN_LOCK = 0;
var g_devices: [MAX_DEVICES]DeviceEntry = @splat(.{});
var g_symlinks: [MAX_SYMLINKS]SymlinkEntry = @splat(.{});
var g_interfaces: [MAX_INTERFACES]InterfaceEntry = @splat(.{});
var g_interface_seq: std.atomic.Value(u32) = .init(1);

fn copyUnicodeToFixed(src: ?*const UNICODE_STRING, dst: []u16) usize {
    const s = src orelse return 0;
    const buf = s.buffer orelse return 0;
    const chars: usize = @intCast(s.length / 2);
    const n: usize = @min(chars, dst.len - 1);
    for (0..n) |i| dst[i] = buf[i];
    dst[n] = 0;
    return n;
}

fn eqlU16IgnoreCase(a: []const u16, b: []const u16) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la: u16 = if (ca >= 'A' and ca <= 'Z') ca + ('a' - 'A') else ca;
        const lb: u16 = if (cb >= 'A' and cb <= 'Z') cb + ('a' - 'A') else cb;
        if (la != lb) return false;
    }
    return true;
}

pub fn ioCreateDevice(
    driver_object: ?*DRIVER_OBJECT,
    device_extension_size: u32,
    device_name: ?*const UNICODE_STRING,
    device_type: u32,
    device_characteristics: u32,
    exclusive: u8,
    device_object: *?*DEVICE_OBJECT,
) NTSTATUS {
    _ = exclusive;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    var tmp_name: [MAX_NAME_CHARS]u16 = @splat(0);
    const tmp_len = copyUnicodeToFixed(device_name, &tmp_name);
    if (tmp_len > 0) {
        for (&g_devices) |*entry| {
            if (entry.in_use and eqlU16IgnoreCase(entry.name_buf[0..entry.name_len], tmp_name[0..tmp_len])) {
                return STATUS_OBJECT_NAME_COLLISION;
            }
        }
    }

    for (&g_devices) |*entry| {
        if (!entry.in_use) {
            var ext: ?*anyopaque = null;
            if (device_extension_size > 0) {
                ext = exAllocatePoolWithTag(0, device_extension_size, 0x7665_4456); // 'VDev'
                if (ext == null) return STATUS_INSUFFICIENT_RESOURCES;
            }
            entry.in_use = true;
            entry.name_buf = tmp_name;
            entry.name_len = tmp_len;
            entry.device = .{
                .obj_type = 3,
                .size = @sizeOf(DEVICE_OBJECT),
                .reference_count = 1,
                .driver_object = driver_object,
                .next_device = if (driver_object) |drv| drv.device_object else null,
                .attached_device = null,
                .flags = 0x00000080, // DO_DEVICE_INITIALIZING
                .characteristics = device_characteristics,
                .device_extension = ext,
                .device_type = device_type,
                .stack_size = 1,
            };
            if (driver_object) |drv| {
                drv.device_object = &entry.device;
            }
            device_object.* = &entry.device;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn ioDeleteDevice(device_object: ?*DEVICE_OBJECT) void {
    const dev = device_object orelse return;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    for (&g_devices) |*entry| {
        if (entry.in_use and &entry.device == dev) {
            if (entry.device.device_extension) |ext| {
                exFreePoolWithTag(ext, 0x7665_4456);
            }
            entry.in_use = false;
            entry.name_len = 0;
            return;
        }
    }
}

pub fn ioCreateSymbolicLink(
    symbolic_link_name: *const UNICODE_STRING,
    device_name: *const UNICODE_STRING,
) NTSTATUS {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    var link_tmp: [MAX_NAME_CHARS]u16 = @splat(0);
    const link_len = copyUnicodeToFixed(symbolic_link_name, &link_tmp);
    var tgt_tmp: [MAX_NAME_CHARS]u16 = @splat(0);
    const tgt_len = copyUnicodeToFixed(device_name, &tgt_tmp);
    if (link_len == 0 or tgt_len == 0) return STATUS_OBJECT_NAME_INVALID;

    for (&g_symlinks) |*s| {
        if (s.in_use and eqlU16IgnoreCase(s.link_buf[0..s.link_len], link_tmp[0..link_len])) {
            return STATUS_OBJECT_NAME_COLLISION;
        }
    }
    for (&g_symlinks) |*s| {
        if (!s.in_use) {
            s.in_use = true;
            s.link_buf = link_tmp;
            s.link_len = link_len;
            s.target_buf = tgt_tmp;
            s.target_len = tgt_len;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn ioDeleteSymbolicLink(symbolic_link_name: *const UNICODE_STRING) NTSTATUS {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    var link_tmp: [MAX_NAME_CHARS]u16 = @splat(0);
    const link_len = copyUnicodeToFixed(symbolic_link_name, &link_tmp);
    for (&g_symlinks) |*s| {
        if (s.in_use and eqlU16IgnoreCase(s.link_buf[0..s.link_len], link_tmp[0..link_len])) {
            s.in_use = false;
            s.link_len = 0;
            s.target_len = 0;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_OBJECT_NAME_NOT_FOUND;
}

pub fn ioGetDeviceObjectPointer(
    object_name: *const UNICODE_STRING,
    desired_access: u32,
    file_object: ?*?*anyopaque,
    device_object: *?*DEVICE_OBJECT,
) NTSTATUS {
    _ = desired_access;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    var query: [MAX_NAME_CHARS]u16 = @splat(0);
    var query_len = copyUnicodeToFixed(object_name, &query);
    if (query_len == 0) return STATUS_OBJECT_NAME_INVALID;

    // Resolve symbolic link if present
    for (&g_symlinks) |*s| {
        if (s.in_use and eqlU16IgnoreCase(s.link_buf[0..s.link_len], query[0..query_len])) {
            query = s.target_buf;
            query_len = s.target_len;
            break;
        }
    }

    for (&g_devices) |*entry| {
        if (entry.in_use and eqlU16IgnoreCase(entry.name_buf[0..entry.name_len], query[0..query_len])) {
            entry.device.reference_count += 1;
            device_object.* = &entry.device;
            if (file_object) |fo| fo.* = @ptrCast(&entry.device);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_OBJECT_NAME_NOT_FOUND;
}

pub fn ioAttachDeviceToDeviceStack(
    source_device: *DEVICE_OBJECT,
    target_device: *DEVICE_OBJECT,
) ?*DEVICE_OBJECT {
    var top = target_device;
    while (top.attached_device) |next| {
        top = next;
    }
    top.attached_device = source_device;
    source_device.stack_size = top.stack_size + 1;
    return top;
}

pub fn ioDetachDevice(target_device: *DEVICE_OBJECT) void {
    target_device.attached_device = null;
}

pub fn ioAllocateIrp(stack_size: i8, charge_quota: u8) ?*IRP {
    _ = charge_quota;
    const raw = exAllocatePoolWithTag(0, @sizeOf(IRP), 0x7072_4956) orelse return null; // 'VIrp'
    const irp: *IRP = @ptrCast(@alignCast(raw));
    ioInitializeIrp(irp, @sizeOf(IRP), stack_size);
    return irp;
}

pub fn ioInitializeIrp(irp: *IRP, packet_size: u16, stack_size: i8) void {
    const clamped: i8 = @intCast(@min(@max(@as(i32, stack_size), 1), @as(i32, IRP_MAX_STACK_LOCATIONS)));
    irp.* = .{
        .obj_type = 6,
        .size = packet_size,
        .stack_count = clamped,
        .current_location = clamped + 1,
        .current_stack_location = null,
    };
}

pub fn ioFreeIrp(irp: ?*IRP) void {
    exFreePoolWithTag(irp, 0x7072_4956);
}

pub fn ioGetCurrentIrpStackLocation(irp: *IRP) ?*IO_STACK_LOCATION {
    if (irp.current_location <= 0 or irp.current_location > irp.stack_count) return null;
    const idx: usize = @intCast(irp.current_location - 1);
    return &irp.stack_locations[idx];
}

pub fn ioGetNextIrpStackLocation(irp: *IRP) ?*IO_STACK_LOCATION {
    const next_loc = irp.current_location - 1;
    if (next_loc <= 0 or next_loc > irp.stack_count) return null;
    const idx: usize = @intCast(next_loc - 1);
    return &irp.stack_locations[idx];
}

pub fn ioCallDriver(device_object: ?*DEVICE_OBJECT, irp: ?*IRP) NTSTATUS {
    const dev = device_object orelse return STATUS_INVALID_PARAMETER;
    const pkt = irp orelse return STATUS_INVALID_PARAMETER;

    pkt.current_location -= 1;
    const loc = ioGetCurrentIrpStackLocation(pkt) orelse return STATUS_INVALID_PARAMETER;
    pkt.current_stack_location = loc;
    loc.device_object = dev;

    const drv = dev.driver_object orelse return STATUS_INVALID_DEVICE_REQUEST;
    const mj: usize = @intCast(loc.major_function);
    if (mj > IRP_MJ_MAXIMUM_FUNCTION) return STATUS_INVALID_DEVICE_REQUEST;
    if (drv.major_function[mj]) |handler| {
        return handler(dev, pkt);
    }
    return STATUS_INVALID_DEVICE_REQUEST;
}

pub fn ioCompleteRequest(irp: ?*IRP, priority_boost: i8) void {
    _ = priority_boost;
    const pkt = irp orelse return;
    while (pkt.current_location <= pkt.stack_count) {
        if (ioGetCurrentIrpStackLocation(pkt)) |loc| {
            if (loc.completion_routine) |cb| {
                const status = cb(loc.device_object, pkt, loc.context);
                if (status == @as(NTSTATUS, @bitCast(@as(u32, 0xC0000016)))) {
                    // STATUS_MORE_PROCESSING_REQUIRED
                    return;
                }
            }
        }
        pkt.current_location += 1;
    }
    if (pkt.user_iosb) |iosb| {
        iosb.* = pkt.io_status;
    }
    if (pkt.user_event) |ev| {
        _ = keSetEvent(ev, 0, 0);
    }
}

pub fn ioRegisterDeviceInterface(
    pdo: ?*DEVICE_OBJECT,
    interface_class_guid: *const abi.Guid,
    ref_string: ?*const UNICODE_STRING,
    symbolic_link_name: *UNICODE_STRING,
) NTSTATUS {
    _ = ref_string;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    for (&g_interfaces) |*iface| {
        if (!iface.in_use) {
            iface.in_use = true;
            iface.enabled = false;
            iface.guid = interface_class_guid.*;
            iface.pdo = pdo;

            const seq = g_interface_seq.fetchAdd(1, .monotonic);
            var ascii_buf: [64]u8 = @splat(0);
            const written = std.fmt.bufPrint(&ascii_buf, "\\??\\VodkaIf#{d}", .{seq}) catch return STATUS_INSUFFICIENT_RESOURCES;
            iface.name_len = common.utf16.asciiToUtf16Buf(written, &iface.name_buf);

            const byte_len: usize = (iface.name_len + 1) * 2;
            const out_raw = exAllocatePoolWithTag(1, byte_len, 0x6649_6F49) orelse return STATUS_INSUFFICIENT_RESOURCES;
            const out_w: [*]u16 = @ptrCast(@alignCast(out_raw));
            for (0..iface.name_len + 1) |i| out_w[i] = iface.name_buf[i];
            symbolic_link_name.* = .{
                .length = @intCast(iface.name_len * 2),
                .maximum_length = @intCast(byte_len),
                .buffer = out_w,
            };
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn ioSetDeviceInterfaceState(symbolic_link_name: *const UNICODE_STRING, enable: u8) NTSTATUS {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    var name_tmp: [MAX_NAME_CHARS]u16 = @splat(0);
    const name_len = copyUnicodeToFixed(symbolic_link_name, &name_tmp);
    for (&g_interfaces) |*iface| {
        if (iface.in_use and eqlU16IgnoreCase(iface.name_buf[0..iface.name_len], name_tmp[0..name_len])) {
            iface.enabled = (enable != 0);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_OBJECT_NAME_NOT_FOUND;
}

pub fn ioGetDeviceInterfaces(
    interface_class_guid: *const abi.Guid,
    pdo: ?*DEVICE_OBJECT,
    flags: u32,
    symlink_list: *?[*]u16,
) NTSTATUS {
    _ = flags;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_io_lock, &old_irql);
    defer keReleaseSpinLock(&g_io_lock, old_irql);

    var total_chars: usize = 1; // double-null terminator
    for (&g_interfaces) |*iface| {
        if (iface.in_use and iface.guid.eql(interface_class_guid.*) and (pdo == null or iface.pdo == pdo)) {
            total_chars += iface.name_len + 1;
        }
    }
    const raw = exAllocatePoolWithTag(1, total_chars * 2, 0x6649_6F49) orelse return STATUS_INSUFFICIENT_RESOURCES;
    const out: [*]u16 = @ptrCast(@alignCast(raw));
    var cursor: usize = 0;
    for (&g_interfaces) |*iface| {
        if (iface.in_use and iface.guid.eql(interface_class_guid.*) and (pdo == null or iface.pdo == pdo)) {
            for (0..iface.name_len) |i| {
                out[cursor] = iface.name_buf[i];
                cursor += 1;
            }
            out[cursor] = 0;
            cursor += 1;
        }
    }
    out[cursor] = 0;
    symlink_list.* = out;
    return STATUS_SUCCESS;
}

pub fn ioAllocateMdl(
    virtual_address: ?*anyopaque,
    length: u32,
    secondary_buffer: u8,
    charge_quota: u8,
    irp: ?*IRP,
) ?*MDL {
    _ = charge_quota;
    const raw = exAllocatePoolWithTag(0, @sizeOf(MDL), 0x6C64_4D56) orelse return null; // 'VMdl'
    const mdl: *MDL = @ptrCast(@alignCast(raw));
    const va_int: usize = if (virtual_address) |va| @intFromPtr(va) else 0;
    const page_base: usize = va_int & ~@as(usize, 0xFFF);
    const page_off: u32 = @intCast(va_int & 0xFFF);
    mdl.* = .{
        .next = null,
        .size = @sizeOf(MDL),
        .mdl_flags = 0,
        .mapped_system_va = virtual_address,
        .start_va = if (page_base != 0) @ptrFromInt(page_base) else null,
        .byte_count = length,
        .byte_offset = page_off,
    };
    if (irp) |pkt| {
        if (secondary_buffer != 0 and pkt.mdl_address != null) {
            var tail = pkt.mdl_address.?;
            while (tail.next) |n| tail = n;
            tail.next = mdl;
        } else {
            pkt.mdl_address = mdl;
        }
    }
    return mdl;
}

pub fn ioFreeMdl(mdl: ?*MDL) void {
    exFreePoolWithTag(mdl, 0x6C64_4D56);
}

// ---------------------------------------------------------------------------
// In-Memory Kernel Registry & File Handle Manager (Zw*)
// ---------------------------------------------------------------------------

const MAX_REG_KEYS: usize = 32;
const MAX_REG_VALUES: usize = 64;
const MAX_REG_DATA: usize = 128;
const MAX_FILES: usize = 32;
const MAX_FILE_DATA: usize = 512;

const RegKeyEntry = struct {
    in_use: bool = false,
    handle: HANDLE = 0,
    name_buf: [MAX_NAME_CHARS]u16 = @splat(0),
    name_len: usize = 0,
};

const RegValueEntry = struct {
    in_use: bool = false,
    key_index: usize = 0,
    name_buf: [64]u16 = @splat(0),
    name_len: usize = 0,
    value_type: u32 = 0,
    data: [MAX_REG_DATA]u8 = @splat(0),
    data_len: usize = 0,
};

const FileEntry = struct {
    in_use: bool = false,
    handle: HANDLE = 0,
    name_buf: [MAX_NAME_CHARS]u16 = @splat(0),
    name_len: usize = 0,
    data: [MAX_FILE_DATA]u8 = @splat(0),
    data_len: usize = 0,
    read_pos: usize = 0,
};

var g_zw_lock: KSPIN_LOCK = 0;
var g_reg_keys: [MAX_REG_KEYS]RegKeyEntry = @splat(.{});
var g_reg_values: [MAX_REG_VALUES]RegValueEntry = @splat(.{});
var g_files: [MAX_FILES]FileEntry = @splat(.{});
var g_next_zw_handle: std.atomic.Value(usize) = .init(0x8000_0100);

pub fn zwCreateOrOpenKey(
    key_handle: *HANDLE,
    name: ?*const UNICODE_STRING,
    create: bool,
) NTSTATUS {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_zw_lock, &old_irql);
    defer keReleaseSpinLock(&g_zw_lock, old_irql);

    var key_name: [MAX_NAME_CHARS]u16 = @splat(0);
    const key_len = copyUnicodeToFixed(name, &key_name);
    if (key_len == 0) return STATUS_OBJECT_NAME_INVALID;

    for (&g_reg_keys) |*k| {
        if (k.in_use and eqlU16IgnoreCase(k.name_buf[0..k.name_len], key_name[0..key_len])) {
            key_handle.* = k.handle;
            return STATUS_SUCCESS;
        }
    }
    if (!create) return STATUS_OBJECT_NAME_NOT_FOUND;

    for (&g_reg_keys) |*k| {
        if (!k.in_use) {
            k.in_use = true;
            k.handle = g_next_zw_handle.fetchAdd(4, .monotonic);
            k.name_buf = key_name;
            k.name_len = key_len;
            key_handle.* = k.handle;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn zwSetValueKey(
    key_handle: HANDLE,
    value_name: *const UNICODE_STRING,
    value_type: u32,
    data: ?[*]const u8,
    data_size: u32,
) NTSTATUS {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_zw_lock, &old_irql);
    defer keReleaseSpinLock(&g_zw_lock, old_irql);

    var key_idx: ?usize = null;
    for (&g_reg_keys, 0..) |*k, i| {
        if (k.in_use and k.handle == key_handle) {
            key_idx = i;
            break;
        }
    }
    const ki = key_idx orelse return STATUS_INVALID_HANDLE;

    var vname: [64]u16 = @splat(0);
    const vlen = copyUnicodeToFixed(value_name, &vname);
    const copy_len: usize = @min(@as(usize, data_size), MAX_REG_DATA);

    for (&g_reg_values) |*v| {
        if (v.in_use and v.key_index == ki and eqlU16IgnoreCase(v.name_buf[0..v.name_len], vname[0..vlen])) {
            v.value_type = value_type;
            v.data_len = copy_len;
            if (data) |src| {
                for (0..copy_len) |i| v.data[i] = src[i];
            }
            return STATUS_SUCCESS;
        }
    }
    for (&g_reg_values) |*v| {
        if (!v.in_use) {
            v.in_use = true;
            v.key_index = ki;
            v.name_buf = vname;
            v.name_len = vlen;
            v.value_type = value_type;
            v.data_len = copy_len;
            if (data) |src| {
                for (0..copy_len) |i| v.data[i] = src[i];
            }
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub const KEY_VALUE_PARTIAL_INFORMATION = extern struct {
    title_index: u32 = 0,
    value_type: u32 = 0,
    data_length: u32 = 0,
    data: [1]u8 = .{0},
};

pub fn zwQueryValueKey(
    key_handle: HANDLE,
    value_name: *const UNICODE_STRING,
    info_class: u32,
    buf: ?[*]u8,
    buf_len: u32,
    result_len: *u32,
) NTSTATUS {
    _ = info_class;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_zw_lock, &old_irql);
    defer keReleaseSpinLock(&g_zw_lock, old_irql);

    var key_idx: ?usize = null;
    for (&g_reg_keys, 0..) |*k, i| {
        if (k.in_use and k.handle == key_handle) {
            key_idx = i;
            break;
        }
    }
    const ki = key_idx orelse return STATUS_INVALID_HANDLE;

    var vname: [64]u16 = @splat(0);
    const vlen = copyUnicodeToFixed(value_name, &vname);

    for (&g_reg_values) |*v| {
        if (v.in_use and v.key_index == ki and eqlU16IgnoreCase(v.name_buf[0..v.name_len], vname[0..vlen])) {
            const needed: usize = 12 + v.data_len;
            result_len.* = @intCast(needed);
            if (buf == null or buf_len < needed) return STATUS_BUFFER_TOO_SMALL;
            const out = buf.?;
            std.mem.writeInt(u32, out[0..4], 0, .little);
            std.mem.writeInt(u32, out[4..8], v.value_type, .little);
            std.mem.writeInt(u32, out[8..12], @intCast(v.data_len), .little);
            for (0..v.data_len) |i| out[12 + i] = v.data[i];
            return STATUS_SUCCESS;
        }
    }
    return STATUS_OBJECT_NAME_NOT_FOUND;
}

pub fn zwCreateFile(file_handle: *HANDLE, name: ?*const UNICODE_STRING) NTSTATUS {
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_zw_lock, &old_irql);
    defer keReleaseSpinLock(&g_zw_lock, old_irql);

    var fname: [MAX_NAME_CHARS]u16 = @splat(0);
    const flen = copyUnicodeToFixed(name, &fname);
    for (&g_files) |*f| {
        if (!f.in_use) {
            f.in_use = true;
            f.handle = g_next_zw_handle.fetchAdd(4, .monotonic);
            f.name_buf = fname;
            f.name_len = flen;
            f.data_len = 0;
            f.read_pos = 0;
            file_handle.* = f.handle;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn zwWriteFile(
    file_handle: HANDLE,
    buf: ?[*]const u8,
    length: u32,
    iosb: ?*IO_STATUS_BLOCK,
) NTSTATUS {
    const src = buf orelse return STATUS_INVALID_PARAMETER;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_zw_lock, &old_irql);
    defer keReleaseSpinLock(&g_zw_lock, old_irql);

    for (&g_files) |*f| {
        if (f.in_use and f.handle == file_handle) {
            const avail: usize = MAX_FILE_DATA -| f.data_len;
            const n: usize = @min(@as(usize, length), avail);
            for (0..n) |i| f.data[f.data_len + i] = src[i];
            f.data_len += n;
            if (iosb) |sb| sb.* = .{ .status = STATUS_SUCCESS, .information = n };
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INVALID_HANDLE;
}

pub fn zwReadFile(
    file_handle: HANDLE,
    buf: ?[*]u8,
    length: u32,
    iosb: ?*IO_STATUS_BLOCK,
) NTSTATUS {
    const dst = buf orelse return STATUS_INVALID_PARAMETER;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_zw_lock, &old_irql);
    defer keReleaseSpinLock(&g_zw_lock, old_irql);

    for (&g_files) |*f| {
        if (f.in_use and f.handle == file_handle) {
            if (f.read_pos >= f.data_len) {
                if (iosb) |sb| sb.* = .{ .status = STATUS_END_OF_FILE, .information = 0 };
                return STATUS_END_OF_FILE;
            }
            const rem: usize = f.data_len - f.read_pos;
            const n: usize = @min(@as(usize, length), rem);
            for (0..n) |i| dst[i] = f.data[f.read_pos + i];
            f.read_pos += n;
            if (iosb) |sb| sb.* = .{ .status = STATUS_SUCCESS, .information = n };
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INVALID_HANDLE;
}

pub fn zwClose(handle: HANDLE) NTSTATUS {
    if (handle == 0) return STATUS_INVALID_HANDLE;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_zw_lock, &old_irql);
    defer keReleaseSpinLock(&g_zw_lock, old_irql);

    for (&g_files) |*f| {
        if (f.in_use and f.handle == handle) {
            f.in_use = false;
            return STATUS_SUCCESS;
        }
    }
    for (&g_reg_keys) |*k| {
        if (k.in_use and k.handle == handle) {
            // Keep key metadata accessible only while open; close handle cleanly.
            k.in_use = false;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Kernel Memory Manager (Contiguous, Physical, IO Space, Probing)
// ---------------------------------------------------------------------------

const MAX_IO_MAPPINGS: usize = 32;

const IoSpaceMapping = struct {
    in_use: bool = false,
    phys: i64 = 0,
    virt: ?*anyopaque = null,
    size: usize = 0,
};

var g_mm_lock: KSPIN_LOCK = 0;
var g_io_mappings: [MAX_IO_MAPPINGS]IoSpaceMapping = @splat(.{});

pub fn mmAllocateContiguousMemory(number_of_bytes: usize, highest_acceptable_address: LARGE_INTEGER) ?*anyopaque {
    _ = highest_acceptable_address;
    return exAllocatePoolWithTag(0, number_of_bytes, 0x6774_6E43); // 'Cntg'
}

pub fn mmFreeContiguousMemory(base_address: ?*anyopaque) void {
    exFreePoolWithTag(base_address, 0x6774_6E43);
}

pub fn mmGetPhysicalAddress(base_address: ?*const anyopaque) LARGE_INTEGER {
    const p = base_address orelse return .{ .quad_part = 0 };
    const va: u64 = @intFromPtr(p);
    // Deterministic from-scratch physical address projection within 48-bit physical space
    return .{ .quad_part = @bitCast(va & 0x0000_FFFF_FFFF_FFFF) };
}

pub fn mmMapIoSpace(physical_address: LARGE_INTEGER, number_of_bytes: usize, cache_type: u32) ?*anyopaque {
    _ = cache_type;
    if (number_of_bytes == 0) return null;
    const buf = exAllocatePoolWithTag(0, number_of_bytes, 0x7053_6F49) orelse return null; // 'IoSp'
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_mm_lock, &old_irql);
    defer keReleaseSpinLock(&g_mm_lock, old_irql);

    for (&g_io_mappings) |*m| {
        if (!m.in_use) {
            m.in_use = true;
            m.phys = physical_address.quad_part;
            m.virt = buf;
            m.size = number_of_bytes;
            return buf;
        }
    }
    exFreePoolWithTag(buf, 0x7053_6F49);
    return null;
}

pub fn mmUnmapIoSpace(base_address: ?*anyopaque, number_of_bytes: usize) void {
    _ = number_of_bytes;
    const p = base_address orelse return;
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&g_mm_lock, &old_irql);
    defer keReleaseSpinLock(&g_mm_lock, old_irql);

    for (&g_io_mappings) |*m| {
        if (m.in_use and m.virt == p) {
            m.in_use = false;
            m.virt = null;
            exFreePoolWithTag(p, 0x7053_6F49);
            return;
        }
    }
}

pub fn mmIsAddressValid(virtual_address: ?*const anyopaque) u8 {
    const p = virtual_address orelse return 0;
    const addr = @intFromPtr(p);
    return if (addr >= 0x10000) 1 else 0;
}

pub fn probeForRead(address: ?*const anyopaque, length: usize, alignment: u32) bool {
    if (length == 0) return true;
    const p = address orelse return false;
    const addr = @intFromPtr(p);
    if (addr < 0x10000) return false;
    if (alignment > 1 and (addr & (alignment - 1)) != 0) return false;
    return true;
}

pub fn probeForWrite(address: ?*anyopaque, length: usize, alignment: u32) bool {
    return probeForRead(address, length, alignment);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

fn testDeviceDispatch(dev: *DEVICE_OBJECT, irp: *IRP) callconv(win_cc) NTSTATUS {
    _ = dev;
    irp.io_status.status = STATUS_SUCCESS;
    irp.io_status.information = 42;
    ioCompleteRequest(irp, 0);
    return STATUS_SUCCESS;
}

test "kernel_drv_core pool, lookaside, device/symlink, IRP dispatch, sync, and registry" {
    // Tagged pool & usage stats
    const tag: u32 = 0x5244_4B56; // 'VKDR'
    const mem = exAllocatePoolWithTag(0, 256, tag).?;
    const stats_before = exQueryPoolUsage(tag);
    try std.testing.expectEqual(@as(usize, 256), stats_before.allocated_bytes);
    try std.testing.expectEqual(@as(usize, 1), stats_before.allocation_count);
    exFreePoolWithTag(mem, tag);
    const stats_after = exQueryPoolUsage(tag);
    try std.testing.expectEqual(@as(usize, 0), stats_after.allocation_count);

    // Lookaside list
    var la: NPAGED_LOOKASIDE_LIST = .{};
    exInitializeNPagedLookasideList(&la, null, null, 0, 64, tag, 4);
    const a1 = exAllocateFromNPagedLookasideList(&la).?;
    exFreeToNPagedLookasideList(&la, a1);
    const a2 = exAllocateFromNPagedLookasideList(&la).?;
    try std.testing.expectEqual(@intFromPtr(a1), @intFromPtr(a2));
    exFreeToNPagedLookasideList(&la, a2);
    exDeleteNPagedLookasideList(&la);

    // Device & symbolic link (Rock and Stone! Hoxxes IV drill driver fixture)
    var drv = DRIVER_OBJECT{};
    drv.major_function[IRP_MJ_DEVICE_CONTROL] = &testDeviceDispatch;

    var dev_name_w: [32]u16 = undefined;
    const dn_len = common.utf16.asciiToUtf16Buf("\\Device\\HoxxesDrill0", &dev_name_w);
    const dev_name = UNICODE_STRING{
        .length = @intCast(dn_len * 2),
        .maximum_length = @intCast((dn_len + 1) * 2),
        .buffer = &dev_name_w,
    };
    var sym_name_w: [32]u16 = undefined;
    const sn_len = common.utf16.asciiToUtf16Buf("\\DosDevices\\Hoxxes0", &sym_name_w);
    const sym_name = UNICODE_STRING{
        .length = @intCast(sn_len * 2),
        .maximum_length = @intCast((sn_len + 1) * 2),
        .buffer = &sym_name_w,
    };

    var dev_ptr: ?*DEVICE_OBJECT = null;
    try std.testing.expectEqual(STATUS_SUCCESS, ioCreateDevice(&drv, 64, &dev_name, 0x22, 0, 0, &dev_ptr));
    try std.testing.expect(dev_ptr != null);
    try std.testing.expectEqual(STATUS_SUCCESS, ioCreateSymbolicLink(&sym_name, &dev_name));

    var resolved: ?*DEVICE_OBJECT = null;
    try std.testing.expectEqual(STATUS_SUCCESS, ioGetDeviceObjectPointer(&sym_name, 0x80000000, null, &resolved));
    try std.testing.expectEqual(dev_ptr, resolved);

    // IRP allocation & call driver
    const irp = ioAllocateIrp(2, 0).?;
    var ev: KEVENT = .{};
    keInitializeEvent(&ev, 0, 0);
    irp.user_event = &ev;
    const next_loc = ioGetNextIrpStackLocation(irp).?;
    next_loc.major_function = IRP_MJ_DEVICE_CONTROL;
    try std.testing.expectEqual(STATUS_SUCCESS, ioCallDriver(dev_ptr, irp));
    try std.testing.expectEqual(@as(usize, 42), irp.io_status.information);
    try std.testing.expectEqual(@as(i32, 1), keReadStateEvent(&ev));
    try std.testing.expectEqual(STATUS_WAIT_0, keWaitForSingleObject(&ev, 0, 0, 0, null));
    ioFreeIrp(irp);

    try std.testing.expectEqual(STATUS_SUCCESS, ioDeleteSymbolicLink(&sym_name));
    ioDeleteDevice(dev_ptr);

    // IRQL & Spinlock
    var lock: KSPIN_LOCK = 0;
    keInitializeSpinLock(&lock);
    var old_irql: KIRQL = PASSIVE_LEVEL;
    keAcquireSpinLock(&lock, &old_irql);
    try std.testing.expectEqual(DISPATCH_LEVEL, keGetCurrentIrql());
    keReleaseSpinLock(&lock, old_irql);
    try std.testing.expectEqual(PASSIVE_LEVEL, keGetCurrentIrql());

    // Registry create / set / query
    var kh: HANDLE = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, zwCreateOrOpenKey(&kh, &dev_name, true));
    const val_bytes = [_]u8{ 0x01, 0x02, 0x03, 0x04 };
    try std.testing.expectEqual(STATUS_SUCCESS, zwSetValueKey(kh, &sym_name, 4, &val_bytes, 4));
    var out_buf: [64]u8 = @splat(0);
    var res_len: u32 = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, zwQueryValueKey(kh, &sym_name, 2, &out_buf, 64, &res_len));
    try std.testing.expectEqual(@as(u32, 16), res_len);
    try std.testing.expectEqual(STATUS_SUCCESS, zwClose(kh));
}
