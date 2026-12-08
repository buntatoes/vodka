// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wow64.dll — PE32 <-> PE64 thunking, per-thread temp arena,
// WOW64_CONTEXT marshaling, FS redirection state, exception bridging, and
// NT system service dispatch.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const NTSTATUS = i32;
pub const STATUS_SUCCESS: NTSTATUS = abi.STATUS_SUCCESS;
pub const STATUS_NOT_IMPLEMENTED: NTSTATUS = abi.STATUS_NOT_IMPLEMENTED;
pub const STATUS_INVALID_PARAMETER: NTSTATUS = abi.STATUS_INVALID_PARAMETER;
pub const STATUS_NO_MEMORY: NTSTATUS = abi.STATUS_NO_MEMORY;
pub const STATUS_ACCESS_DENIED: NTSTATUS = abi.STATUS_ACCESS_DENIED;
pub const STATUS_BUFFER_TOO_SMALL: NTSTATUS = abi.STATUS_BUFFER_TOO_SMALL;
pub const STATUS_INFO_LENGTH_MISMATCH: NTSTATUS = @bitCast(@as(u32, 0xC0000004));
pub const STATUS_INVALID_SYSTEM_SERVICE: NTSTATUS = @bitCast(@as(u32, 0xC000001C));
pub const STATUS_INVALID_HANDLE: NTSTATUS = @bitCast(@as(u32, 0xC0000008));

pub const WOW64_CONTEXT_i386: u32 = 0x00010000;
pub const WOW64_CONTEXT_CONTROL: u32 = WOW64_CONTEXT_i386 | 0x00000001;
pub const WOW64_CONTEXT_INTEGER: u32 = WOW64_CONTEXT_i386 | 0x00000002;
pub const WOW64_CONTEXT_SEGMENTS: u32 = WOW64_CONTEXT_i386 | 0x00000004;
pub const WOW64_CONTEXT_FLOATING_POINT: u32 = WOW64_CONTEXT_i386 | 0x00000008;
pub const WOW64_CONTEXT_DEBUG_REGISTERS: u32 = WOW64_CONTEXT_i386 | 0x00000010;
pub const WOW64_CONTEXT_EXTENDED_REGISTERS: u32 = WOW64_CONTEXT_i386 | 0x00000020;
pub const WOW64_CONTEXT_FULL: u32 = WOW64_CONTEXT_CONTROL | WOW64_CONTEXT_INTEGER | WOW64_CONTEXT_SEGMENTS;
pub const WOW64_CONTEXT_ALL: u32 = WOW64_CONTEXT_FULL | WOW64_CONTEXT_FLOATING_POINT | WOW64_CONTEXT_DEBUG_REGISTERS | WOW64_CONTEXT_EXTENDED_REGISTERS;

pub const UNICODE_STRING32 = extern struct {
    length: u16 = 0,
    maximum_length: u16 = 0,
    buffer: u32 = 0,
};

pub const UNICODE_STRING64 = extern struct {
    length: u16 = 0,
    maximum_length: u16 = 0,
    _pad: u32 = 0,
    buffer: u64 = 0,
};

pub const OBJECT_ATTRIBUTES32 = extern struct {
    length: u32 = @sizeOf(OBJECT_ATTRIBUTES32),
    root_directory: u32 = 0,
    object_name: u32 = 0,
    attributes: u32 = 0,
    security_descriptor: u32 = 0,
    security_quality_of_service: u32 = 0,
};

pub const OBJECT_ATTRIBUTES64 = extern struct {
    length: u32 = @sizeOf(OBJECT_ATTRIBUTES64),
    _pad0: u32 = 0,
    root_directory: u64 = 0,
    object_name: u64 = 0,
    attributes: u32 = 0,
    _pad1: u32 = 0,
    security_descriptor: u64 = 0,
    security_quality_of_service: u64 = 0,
};

pub const SECURITY_QUALITY_OF_SERVICE = extern struct {
    length: u32 = @sizeOf(SECURITY_QUALITY_OF_SERVICE),
    impersonation_level: u32 = 0,
    context_tracking_mode: u8 = 0,
    effective_only: u8 = 0,
    _pad: [2]u8 = .{ 0, 0 },
};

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

pub const EXCEPTION_RECORD32 = extern struct {
    exception_code: u32 = 0,
    exception_flags: u32 = 0,
    exception_record: u32 = 0,
    exception_address: u32 = 0,
    number_parameters: u32 = 0,
    exception_information: [15]u32 = @splat(0),
};

pub const EXCEPTION_RECORD64 = extern struct {
    exception_code: u32 = 0,
    exception_flags: u32 = 0,
    exception_record: u64 = 0,
    exception_address: u64 = 0,
    number_parameters: u32 = 0,
    _pad0: u32 = 0,
    exception_information: [15]u64 = @splat(0),
};

pub const CLIENT_ID = extern struct {
    unique_process: usize = 0,
    unique_thread: usize = 0,
};

pub const THREAD_BASIC_INFORMATION = extern struct {
    exit_status: NTSTATUS = 0,
    teb_base_address: usize = 0,
    client_id: CLIENT_ID = .{},
    affinity_mask: usize = 1,
    priority: i32 = 8,
    base_priority: i32 = 8,
};

// ---------------------------------------------------------------------------
// Per-thread temp arena & heap allocators (zero OS/libc dependency)
// ---------------------------------------------------------------------------

const TEMP_ARENA_SIZE: usize = 64 * 1024;
const THREAD_HEAP_SIZE: usize = 64 * 1024;
const THREAD_HEAP_SLOTS: usize = 64;
const GLOBAL_HEAP_SIZE: usize = 256 * 1024;
const GLOBAL_HEAP_SLOTS: usize = 128;

const HeapSlot = struct {
    in_use: bool = false,
    offset: usize = 0,
    size: usize = 0,
};

const ThreadState = struct {
    initialized: bool = false,
    temp_buf: [TEMP_ARENA_SIZE]u8 align(16) = @splat(0),
    temp_offset: usize = 0,
    thread_heap_buf: [THREAD_HEAP_SIZE]u8 align(16) = @splat(0),
    thread_heap_cursor: usize = 0,
    thread_heap_slots: [THREAD_HEAP_SLOTS]HeapSlot = @splat(.{}),
    guest_context: WOW64_CONTEXT = .{},
    suspend_count: u32 = 0,
    fs_redirection_disabled: bool = false,
    fs_redirection_depth: u32 = 0,
    last_exception: EXCEPTION_RECORD64 = .{},
    exception_prepared: bool = false,
    pending_apc_count: u32 = 0,
    pending_cross_process_items: u32 = 0,
    unsimulate_completed: u32 = 0,
    callback_count: u32 = 0,
    syscall_count: u64 = 0,
    last_syscall_num: u32 = 0,
    atl_thunks_emulated: u32 = 0,
};

threadlocal var tls_state: ThreadState = .{};

var g_heap_lock: std.atomic.Value(u32) = .init(0);
var g_heap_buf: [GLOBAL_HEAP_SIZE]u8 align(16) = @splat(0);
var g_heap_cursor: usize = 0;
var g_heap_slots: [GLOBAL_HEAP_SLOTS]HeapSlot = @splat(.{});
var g_nx_enabled: std.atomic.Value(u32) = .init(1);
var g_cfg_enforced: std.atomic.Value(u32) = .init(0);
var g_stack_extents_enforced: std.atomic.Value(u32) = .init(1);
var g_image_options: std.atomic.Value(u32) = .init(0);
var g_log_count: std.atomic.Value(u32) = .init(0);
var g_last_log_buf: [256]u8 = @splat(0);
var g_last_log_len: std.atomic.Value(u32) = .init(0);
var g_monotonic_clock: std.atomic.Value(u32) = .init(1_000_000);

fn acquireLock(lock: *std.atomic.Value(u32)) void {
    while (lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}

fn releaseLock(lock: *std.atomic.Value(u32)) void {
    lock.store(0, .release);
}

fn alignUp16(val: usize) usize {
    return (val + 15) & ~@as(usize, 15);
}

fn ptrInTempOrHeap(addr: usize) bool {
    const t_base = @intFromPtr(&tls_state.temp_buf);
    if (addr >= t_base and addr < t_base + TEMP_ARENA_SIZE) return true;
    const th_base = @intFromPtr(&tls_state.thread_heap_buf);
    if (addr >= th_base and addr < th_base + THREAD_HEAP_SIZE) return true;
    const g_base = @intFromPtr(&g_heap_buf);
    if (addr >= g_base and addr < g_base + GLOBAL_HEAP_SIZE) return true;
    return false;
}

pub fn resetThreadTempArena() void {
    tls_state.temp_offset = 0;
}

pub fn thunkUnicodeString32To64(src: *const UNICODE_STRING32) ?*UNICODE_STRING64 {
    const raw = Wow64AllocateTemp(@sizeOf(UNICODE_STRING64)) orelse return null;
    const dst: *UNICODE_STRING64 = @ptrCast(@alignCast(raw));
    dst.* = .{
        .length = src.length,
        .maximum_length = src.maximum_length,
        ._pad = 0,
        .buffer = @as(u64, src.buffer),
    };
    return dst;
}

// ---------------------------------------------------------------------------
// Thunk dispatch table for Wow64SystemServiceEx
// ---------------------------------------------------------------------------

const SyscallThunkFn = *const fn (args32: ?[*]const u32) NTSTATUS;

fn thunkNtClose(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_HANDLE;
    return STATUS_SUCCESS;
}

fn thunkNtYieldExecution(_: ?[*]const u32) NTSTATUS {
    std.atomic.spinLoopHint();
    return STATUS_SUCCESS;
}

fn thunkNtQuerySystemTime(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_PARAMETER;
    _ = g_monotonic_clock.fetchAdd(10_000, .monotonic);
    return STATUS_SUCCESS;
}

fn thunkNtQueryPerformanceCounter(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_PARAMETER;
    _ = g_monotonic_clock.fetchAdd(100, .monotonic);
    return STATUS_SUCCESS;
}

fn thunkNtDelayExecution(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    _ = args[0];
    std.atomic.spinLoopHint();
    return STATUS_SUCCESS;
}

fn thunkNtAllocateVirtualMemory(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0 or args[1] == 0) return STATUS_INVALID_PARAMETER;
    return STATUS_SUCCESS;
}

fn thunkNtFreeVirtualMemory(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0 or args[1] == 0) return STATUS_INVALID_PARAMETER;
    return STATUS_SUCCESS;
}

fn thunkNtQueryVirtualMemory(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_HANDLE;
    return STATUS_SUCCESS;
}

const nt_thunk_table = [_]SyscallThunkFn{
    &thunkNtClose, // 0x00
    &thunkNtYieldExecution, // 0x01
    &thunkNtQuerySystemTime, // 0x02
    &thunkNtQueryPerformanceCounter, // 0x03
    &thunkNtDelayExecution, // 0x04
    &thunkNtAllocateVirtualMemory, // 0x05
    &thunkNtFreeVirtualMemory, // 0x06
    &thunkNtQueryVirtualMemory, // 0x07
};

// ---------------------------------------------------------------------------
// Exported wow64.dll ABI
// ---------------------------------------------------------------------------

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn Wow64LdrpInitialize(context: ?*anyopaque) callconv(win_cc) void {
    tls_state.initialized = true;
    tls_state.temp_offset = 0;
    tls_state.guest_context = .{};
    if (context) |ctx_ptr| {
        const src: *const WOW64_CONTEXT = @ptrCast(@alignCast(ctx_ptr));
        if ((src.context_flags & WOW64_CONTEXT_i386) != 0) {
            tls_state.guest_context = src.*;
        }
    }
}

pub export fn Wow64SystemServiceEx(syscall_num: u32, args32: ?[*]const u32) callconv(win_cc) NTSTATUS {
    tls_state.syscall_count += 1;
    tls_state.last_syscall_num = syscall_num;

    const table_idx = (syscall_num >> 12) & 0x3;
    const service_idx: usize = @intCast(syscall_num & 0xFFF);

    if (table_idx == 0 and service_idx < nt_thunk_table.len) {
        return nt_thunk_table[service_idx](args32);
    }
    if (table_idx == 1) {
        // Win32k service space (forwarded to wow64win in full loader).
        return STATUS_SUCCESS;
    }
    return STATUS_INVALID_SYSTEM_SERVICE;
}

pub export fn Wow64AllocateTemp(size: usize) callconv(win_cc) ?*anyopaque {
    if (size == 0) return null;
    const aligned = alignUp16(size);
    if (aligned > TEMP_ARENA_SIZE) return null;
    if (tls_state.temp_offset + aligned > TEMP_ARENA_SIZE) {
        tls_state.temp_offset = 0;
    }
    const offset = tls_state.temp_offset;
    tls_state.temp_offset += aligned;
    const slice = tls_state.temp_buf[offset .. offset + aligned];
    @memset(slice, 0);
    return @ptrCast(slice.ptr);
}

pub export fn Wow64AllocateHeap(size: usize) callconv(win_cc) ?*anyopaque {
    if (size == 0) return null;
    const aligned = alignUp16(size);
    acquireLock(&g_heap_lock);
    defer releaseLock(&g_heap_lock);

    // Try reusing a freed slot of adequate size first.
    for (&g_heap_slots) |*slot| {
        if (!slot.in_use and slot.size >= aligned) {
            slot.in_use = true;
            const slice = g_heap_buf[slot.offset .. slot.offset + aligned];
            @memset(slice, 0);
            return @ptrCast(slice.ptr);
        }
    }

    if (g_heap_cursor + aligned > GLOBAL_HEAP_SIZE) return null;
    for (&g_heap_slots) |*slot| {
        if (!slot.in_use and slot.size == 0) {
            slot.in_use = true;
            slot.offset = g_heap_cursor;
            slot.size = aligned;
            g_heap_cursor += aligned;
            const slice = g_heap_buf[slot.offset .. slot.offset + aligned];
            @memset(slice, 0);
            return @ptrCast(slice.ptr);
        }
    }
    return null;
}

pub export fn Wow64FreeHeap(ptr: ?*anyopaque) callconv(win_cc) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_heap_buf);
    if (addr < base or addr >= base + GLOBAL_HEAP_SIZE) return;
    const rel = addr - base;

    acquireLock(&g_heap_lock);
    defer releaseLock(&g_heap_lock);
    for (&g_heap_slots) |*slot| {
        if (slot.in_use and slot.offset == rel) {
            slot.in_use = false;
            return;
        }
    }
}

pub export fn Wow64AllocThreadHeap(size: usize) callconv(win_cc) ?*anyopaque {
    if (size == 0) return null;
    const aligned = alignUp16(size);

    for (&tls_state.thread_heap_slots) |*slot| {
        if (!slot.in_use and slot.size >= aligned) {
            slot.in_use = true;
            const slice = tls_state.thread_heap_buf[slot.offset .. slot.offset + aligned];
            @memset(slice, 0);
            return @ptrCast(slice.ptr);
        }
    }

    if (tls_state.thread_heap_cursor + aligned > THREAD_HEAP_SIZE) return null;
    for (&tls_state.thread_heap_slots) |*slot| {
        if (!slot.in_use and slot.size == 0) {
            slot.in_use = true;
            slot.offset = tls_state.thread_heap_cursor;
            slot.size = aligned;
            tls_state.thread_heap_cursor += aligned;
            const slice = tls_state.thread_heap_buf[slot.offset .. slot.offset + aligned];
            @memset(slice, 0);
            return @ptrCast(slice.ptr);
        }
    }
    return null;
}

pub export fn Wow64FreeThreadHeap(ptr: ?*anyopaque) callconv(win_cc) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&tls_state.thread_heap_buf);
    if (addr < base or addr >= base + THREAD_HEAP_SIZE) return;
    const rel = addr - base;
    for (&tls_state.thread_heap_slots) |*slot| {
        if (slot.in_use and slot.offset == rel) {
            slot.in_use = false;
            return;
        }
    }
}

pub export fn Wow64ApcRoutine(
    arg1: usize,
    arg2: usize,
    arg3: usize,
    context: ?*WOW64_CONTEXT,
) callconv(win_cc) void {
    tls_state.pending_apc_count += 1;
    if (context) |ctx| {
        // Marshal APC arguments onto guest context registers for 32-bit KiUserApcDispatcher.
        ctx.eax = @truncate(arg1);
        ctx.ecx = @truncate(arg2);
        ctx.edx = @truncate(arg3);
        tls_state.guest_context = ctx.*;
    }
}

pub export fn Wow64KiUserCallbackDispatcher(
    api_number: u32,
    input_buffer: ?*anyopaque,
    input_length: u32,
) callconv(win_cc) NTSTATUS {
    _ = input_buffer;
    _ = input_length;
    tls_state.callback_count += 1;
    tls_state.guest_context.eax = api_number;
    return STATUS_SUCCESS;
}

pub export fn Wow64PassExceptionToGuest(
    exception_record: ?*const EXCEPTION_RECORD64,
    context: ?*WOW64_CONTEXT,
) callconv(win_cc) NTSTATUS {
    const rec = exception_record orelse return STATUS_INVALID_PARAMETER;
    tls_state.last_exception = rec.*;
    if (context) |ctx| {
        ctx.eip = @truncate(rec.exception_address);
        ctx.eax = rec.exception_code;
        tls_state.guest_context = ctx.*;
    }
    return STATUS_SUCCESS;
}

pub export fn Wow64RaiseException(
    interrupt_num: u32,
    exception_record: ?*const EXCEPTION_RECORD64,
) callconv(win_cc) NTSTATUS {
    if (exception_record) |rec| {
        tls_state.last_exception = rec.*;
    } else {
        tls_state.last_exception = .{
            .exception_code = interrupt_num,
            .exception_flags = 0,
            .exception_address = @as(u64, tls_state.guest_context.eip),
        };
    }
    return STATUS_SUCCESS;
}

pub export fn Wow64PrepareForException(exception_record: ?*const EXCEPTION_RECORD64) callconv(win_cc) void {
    tls_state.exception_prepared = true;
    if (exception_record) |rec| {
        tls_state.last_exception = rec.*;
    }
}

pub export fn Wow64ProcessPendingCrossProcessItems() callconv(win_cc) void {
    tls_state.pending_cross_process_items = 0;
}

pub export fn Wow64SuspendLocalThread(
    thread_handle: usize,
    previous_suspend_count: ?*u32,
) callconv(win_cc) NTSTATUS {
    if (thread_handle == 0) return STATUS_INVALID_HANDLE;
    const prev = tls_state.suspend_count;
    tls_state.suspend_count +|= 1;
    if (previous_suspend_count) |out| out.* = prev;
    return STATUS_SUCCESS;
}

pub export fn Wow64QueryBasicInformationThread(
    thread_handle: usize,
    info: ?*THREAD_BASIC_INFORMATION,
) callconv(win_cc) NTSTATUS {
    if (thread_handle == 0) return STATUS_INVALID_HANDLE;
    const out = info orelse return STATUS_INVALID_PARAMETER;
    out.* = .{
        .exit_status = STATUS_SUCCESS,
        .teb_base_address = @intFromPtr(&tls_state),
        .client_id = .{
            .unique_process = 0x1000,
            .unique_thread = thread_handle,
        },
        .affinity_mask = 1,
        .priority = 8,
        .base_priority = 8,
    };
    return STATUS_SUCCESS;
}

pub export fn Wow64GetThreadContext(
    thread_handle: usize,
    context: ?*WOW64_CONTEXT,
) callconv(win_cc) NTSTATUS {
    if (thread_handle == 0) return STATUS_INVALID_HANDLE;
    const dst = context orelse return STATUS_INVALID_PARAMETER;
    const flags = dst.context_flags;
    const src = &tls_state.guest_context;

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

pub export fn Wow64SetThreadContext(
    thread_handle: usize,
    context: ?*const WOW64_CONTEXT,
) callconv(win_cc) NTSTATUS {
    if (thread_handle == 0) return STATUS_INVALID_HANDLE;
    const src = context orelse return STATUS_INVALID_PARAMETER;
    const flags = src.context_flags;
    const dst = &tls_state.guest_context;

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

pub export fn Wow64GetWow64ImageOption(option_mask: u32) callconv(win_cc) u32 {
    return g_image_options.load(.acquire) & option_mask;
}

pub export fn Wow64CheckIfNXEnabled() callconv(win_cc) u8 {
    return if (g_nx_enabled.load(.acquire) != 0) 1 else 0;
}

pub export fn Wow64IsControlFlowGuardEnforced() callconv(win_cc) u8 {
    return if (g_cfg_enforced.load(.acquire) != 0) 1 else 0;
}

pub export fn Wow64IsStackExtentsCheckEnforced() callconv(win_cc) u8 {
    return if (g_stack_extents_enforced.load(.acquire) != 0) 1 else 0;
}

/// Emulates standard 32-bit x86 ATL window-procedure thunks:
///   Pattern A (13 bytes): C7 44 24 04 <imm32> E9 <rel32>  (MOV DWORD [ESP+4], imm32; JMP rel32)
///   Pattern B (10 bytes): B9 <imm32> E9 <rel32>           (MOV ECX, imm32; JMP rel32)
pub export fn Wow64EmulateAtlThunk(
    thunk_bytes: ?[*]const u8,
    context: ?*WOW64_CONTEXT,
) callconv(win_cc) u8 {
    const code = thunk_bytes orelse return 0;
    const ctx = context orelse return 0;

    // Pattern A: MOV DWORD PTR [ESP+4], imm32; JMP rel32
    if (code[0] == 0xC7 and code[1] == 0x44 and code[2] == 0x24 and code[3] == 0x04 and code[8] == 0xE9) {
        const imm = std.mem.readInt(u32, code[4..8], .little);
        const rel = std.mem.readInt(i32, code[9..13], .little);
        const next_eip: u32 = ctx.eip +% 13;
        ctx.eax = imm;
        ctx.eip = @bitCast(@as(i32, @bitCast(next_eip)) +% rel);
        tls_state.atl_thunks_emulated += 1;
        return 1;
    }

    // Pattern B: MOV ECX, imm32; JMP rel32
    if (code[0] == 0xB9 and code[5] == 0xE9) {
        const imm = std.mem.readInt(u32, code[1..5], .little);
        const rel = std.mem.readInt(i32, code[6..10], .little);
        const next_eip: u32 = ctx.eip +% 10;
        ctx.ecx = imm;
        ctx.eip = @bitCast(@as(i32, @bitCast(next_eip)) +% rel);
        tls_state.atl_thunks_emulated += 1;
        return 1;
    }

    return 0;
}

pub export fn Wow64LogPrint(flags: u32, message: ?[*:0]const u8) callconv(win_cc) NTSTATUS {
    _ = flags;
    _ = g_log_count.fetchAdd(1, .monotonic);
    if (message) |msg| {
        const msg_len = common.utf16.lenA(msg);
        const n: usize = @min(msg_len, g_last_log_buf.len - 1);
        for (0..n) |i| g_last_log_buf[i] = msg[i];
        g_last_log_buf[n] = 0;
        g_last_log_len.store(@intCast(n), .release);
    }
    return STATUS_SUCCESS;
}

pub export fn Wow64NotifyUnsimulateComplete() callconv(win_cc) void {
    tls_state.unsimulate_completed += 1;
}

pub export fn Wow64ShallowThunkAllocObjectAttributes32To64_FNC(
    src: ?*const OBJECT_ATTRIBUTES32,
) callconv(win_cc) ?*OBJECT_ATTRIBUTES64 {
    const oa32 = src orelse return null;
    if (oa32.length != 0 and oa32.length < @sizeOf(OBJECT_ATTRIBUTES32)) return null;

    const raw = Wow64AllocateTemp(@sizeOf(OBJECT_ATTRIBUTES64)) orelse return null;
    const oa64: *OBJECT_ATTRIBUTES64 = @ptrCast(@alignCast(raw));

    // Preserve NT pseudo-handle sign extension for 0xFFFFFFFF (-1) while zero-extending normal handles.
    const root64: u64 = if (oa32.root_directory == 0xFFFF_FFFF)
        0xFFFF_FFFF_FFFF_FFFF
    else
        @as(u64, oa32.root_directory);

    var name64: u64 = @as(u64, oa32.object_name);
    if (oa32.object_name != 0) {
        const addr: usize = @intCast(oa32.object_name);
        if (ptrInTempOrHeap(addr)) {
            const us32: *const UNICODE_STRING32 = @ptrFromInt(addr);
            if (thunkUnicodeString32To64(us32)) |us64| {
                name64 = @intFromPtr(us64);
            }
        }
    }

    var qos64: u64 = @as(u64, oa32.security_quality_of_service);
    if (oa32.security_quality_of_service != 0) {
        const qos_addr: usize = @intCast(oa32.security_quality_of_service);
        if (ptrInTempOrHeap(qos_addr)) {
            const qos_src: *const SECURITY_QUALITY_OF_SERVICE = @ptrFromInt(qos_addr);
            if (Wow64ShallowThunkAllocSecurityQualityOfService32To64_FNC(qos_src)) |qos_dst| {
                qos64 = @intFromPtr(qos_dst);
            }
        }
    }

    oa64.* = .{
        .length = @sizeOf(OBJECT_ATTRIBUTES64),
        ._pad0 = 0,
        .root_directory = root64,
        .object_name = name64,
        .attributes = oa32.attributes,
        ._pad1 = 0,
        .security_descriptor = @as(u64, oa32.security_descriptor),
        .security_quality_of_service = qos64,
    };
    return oa64;
}

pub export fn Wow64ShallowThunkAllocSecurityQualityOfService32To64_FNC(
    src: ?*const SECURITY_QUALITY_OF_SERVICE,
) callconv(win_cc) ?*SECURITY_QUALITY_OF_SERVICE {
    const qos = src orelse return null;
    if (qos.length != 0 and qos.length < @sizeOf(SECURITY_QUALITY_OF_SERVICE)) return null;
    const raw = Wow64AllocateTemp(@sizeOf(SECURITY_QUALITY_OF_SERVICE)) orelse return null;
    const dst: *SECURITY_QUALITY_OF_SERVICE = @ptrCast(@alignCast(raw));
    dst.* = .{
        .length = @sizeOf(SECURITY_QUALITY_OF_SERVICE),
        .impersonation_level = qos.impersonation_level,
        .context_tracking_mode = qos.context_tracking_mode,
        .effective_only = qos.effective_only,
        ._pad = .{ 0, 0 },
    };
    return dst;
}

pub export fn Wow64ShallowThunkSIZE_T32TO64(src: ?*const u32) callconv(win_cc) ?*u64 {
    const val32 = src orelse return null;
    const raw = Wow64AllocateTemp(@sizeOf(u64)) orelse return null;
    const dst: *u64 = @ptrCast(@alignCast(raw));
    dst.* = @as(u64, val32.*);
    return dst;
}

pub export fn Wow64ShallowThunkSIZE_T64TO32(src: ?*const u64) callconv(win_cc) ?*u32 {
    const val64 = src orelse return null;
    const raw = Wow64AllocateTemp(@sizeOf(u32)) orelse return null;
    const dst: *u32 = @ptrCast(@alignCast(raw));
    dst.* = if (val64.* > 0xFFFF_FFFF) 0xFFFF_FFFF else @intCast(val64.*);
    return dst;
}

pub export fn Wow64DisableWow64FsRedirection(old_value: ?*?[*]u8) callconv(win_cc) u8 {
    const out = old_value orelse return 0;
    const prev_cookie: usize = if (tls_state.fs_redirection_disabled)
        0x1000 + tls_state.fs_redirection_depth
    else
        0;
    out.* = if (prev_cookie != 0) @ptrFromInt(prev_cookie) else null;
    tls_state.fs_redirection_disabled = true;
    tls_state.fs_redirection_depth += 1;
    return 1;
}

pub export fn Wow64RevertWow64FsRedirection(old_value: ?[*]u8) callconv(win_cc) u8 {
    if (old_value == null) {
        tls_state.fs_redirection_disabled = false;
        tls_state.fs_redirection_depth = 0;
    } else {
        if (tls_state.fs_redirection_depth > 0) {
            tls_state.fs_redirection_depth -= 1;
        }
        tls_state.fs_redirection_disabled = (tls_state.fs_redirection_depth > 0);
    }
    return 1;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

test "wow64 PE32<->PE64 thunking, temp arena, heaps, and FS redirection" {
    Wow64LdrpInitialize(null);
    resetThreadTempArena();

    // Object attributes 32 -> 64 thunking
    const oa32 = OBJECT_ATTRIBUTES32{
        .length = @sizeOf(OBJECT_ATTRIBUTES32),
        .root_directory = 0x00000124,
        .object_name = 0x00402000,
        .attributes = 0x40,
        .security_descriptor = 0x00403000,
        .security_quality_of_service = 0,
    };
    const oa64 = Wow64ShallowThunkAllocObjectAttributes32To64_FNC(&oa32).?;
    try std.testing.expectEqual(@as(u32, @sizeOf(OBJECT_ATTRIBUTES64)), oa64.length);
    try std.testing.expectEqual(@as(u64, 0x00000124), oa64.root_directory);
    try std.testing.expectEqual(@as(u64, 0x00402000), oa64.object_name);
    try std.testing.expectEqual(@as(u32, 0x40), oa64.attributes);

    // UNICODE_STRING32 -> UNICODE_STRING64 helper
    const us32 = UNICODE_STRING32{ .length = 12, .maximum_length = 14, .buffer = 0x00408000 };
    const us64 = thunkUnicodeString32To64(&us32).?;
    try std.testing.expectEqual(@as(u16, 12), us64.length);
    try std.testing.expectEqual(@as(u64, 0x00408000), us64.buffer);

    // Security QoS thunking
    const qos_in = SECURITY_QUALITY_OF_SERVICE{
        .length = @sizeOf(SECURITY_QUALITY_OF_SERVICE),
        .impersonation_level = 2,
        .context_tracking_mode = 1,
        .effective_only = 1,
    };
    const qos_out = Wow64ShallowThunkAllocSecurityQualityOfService32To64_FNC(&qos_in).?;
    try std.testing.expectEqual(@as(u32, 2), qos_out.impersonation_level);
    try std.testing.expectEqual(@as(u8, 1), qos_out.effective_only);

    // SIZE_T thunking with saturation
    const s32_in: u32 = 0x12345678;
    const s64_out = Wow64ShallowThunkSIZE_T32TO64(&s32_in).?;
    try std.testing.expectEqual(@as(u64, 0x12345678), s64_out.*);

    const big64: u64 = 0x0000_0002_0000_0001;
    const sat32 = Wow64ShallowThunkSIZE_T64TO32(&big64).?;
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), sat32.*);

    // Global & thread heaps
    const h1 = Wow64AllocateHeap(128).?;
    Wow64FreeHeap(h1);
    const h2 = Wow64AllocateHeap(64).?;
    try std.testing.expectEqual(@intFromPtr(h1), @intFromPtr(h2));
    Wow64FreeHeap(h2);

    const th1 = Wow64AllocThreadHeap(96).?;
    Wow64FreeThreadHeap(th1);

    // FS redirection toggle
    var old_fs: ?[*]u8 = null;
    try std.testing.expectEqual(@as(u8, 1), Wow64DisableWow64FsRedirection(&old_fs));
    try std.testing.expect(tls_state.fs_redirection_disabled);
    try std.testing.expectEqual(@as(u8, 1), Wow64RevertWow64FsRedirection(old_fs));
    try std.testing.expect(!tls_state.fs_redirection_disabled);
}

test "wow64 context, syscall dispatch, ATL thunk emulation, and security checks" {
    Wow64LdrpInitialize(null);

    // Context set/get
    var set_ctx = WOW64_CONTEXT{
        .context_flags = WOW64_CONTEXT_CONTROL | WOW64_CONTEXT_INTEGER,
        .eax = 0xCAFEBABE,
        .ecx = 0x1337,
        .eip = 0x00401000,
        .esp = 0x0019FF00,
    };
    try std.testing.expectEqual(STATUS_SUCCESS, Wow64SetThreadContext(1, &set_ctx));

    var get_ctx = WOW64_CONTEXT{ .context_flags = WOW64_CONTEXT_CONTROL | WOW64_CONTEXT_INTEGER };
    try std.testing.expectEqual(STATUS_SUCCESS, Wow64GetThreadContext(1, &get_ctx));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), get_ctx.eax);
    try std.testing.expectEqual(@as(u32, 0x00401000), get_ctx.eip);

    // ATL thunk emulation: MOV ECX, 0x10203040; JMP +0x20
    const atl_code = [_]u8{ 0xB9, 0x40, 0x30, 0x20, 0x10, 0xE9, 0x20, 0x00, 0x00, 0x00 };
    try std.testing.expectEqual(@as(u8, 1), Wow64EmulateAtlThunk(&atl_code, &get_ctx));
    try std.testing.expectEqual(@as(u32, 0x10203040), get_ctx.ecx);
    try std.testing.expectEqual(@as(u32, 0x0040102A), get_ctx.eip);

    // Syscall dispatch
    const args = [_]u32{ 0x40, 0x1000 };
    try std.testing.expectEqual(STATUS_SUCCESS, Wow64SystemServiceEx(0x0000, &args));
    try std.testing.expectEqual(STATUS_SUCCESS, Wow64SystemServiceEx(0x0002, &args));
    try std.testing.expectEqual(STATUS_INVALID_SYSTEM_SERVICE, Wow64SystemServiceEx(0x0FFF, &args));

    // Thread basic info & suspend
    var tbi: THREAD_BASIC_INFORMATION = .{};
    try std.testing.expectEqual(STATUS_SUCCESS, Wow64QueryBasicInformationThread(7, &tbi));
    try std.testing.expectEqual(@as(usize, 7), tbi.client_id.unique_thread);

    var prev_susp: u32 = 99;
    try std.testing.expectEqual(STATUS_SUCCESS, Wow64SuspendLocalThread(7, &prev_susp));
    try std.testing.expectEqual(@as(u32, 0), prev_susp);

    // Mitigations and log print
    try std.testing.expectEqual(@as(u8, 1), Wow64CheckIfNXEnabled());
    try std.testing.expectEqual(@as(u8, 1), Wow64IsStackExtentsCheckEnforced());
    try std.testing.expectEqual(STATUS_SUCCESS, Wow64LogPrint(1, "Tenno, the WoW64 relay is online."));
    Wow64NotifyUnsimulateComplete();
    try std.testing.expect(tls_state.unsimulate_completed >= 1);
}
