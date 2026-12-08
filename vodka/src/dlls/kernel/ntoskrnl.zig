// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch ntoskrnl.exe — NT Kernel Executive PE module implementing
// Io*, Ex*, Ke*, Mm*, Ob*, Ps*, Se*, Po*, Rtl*, Zw*, and Dbg* exports backed
// by kernel_drv_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("kernel_drv_core.zig");

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;
const NTSTATUS = core.NTSTATUS;
const KIRQL = core.KIRQL;
const POOL_TYPE = core.POOL_TYPE;
const KSPIN_LOCK = core.KSPIN_LOCK;
const HANDLE = core.HANDLE;
const LARGE_INTEGER = core.LARGE_INTEGER;
const PHYSICAL_ADDRESS = core.PHYSICAL_ADDRESS;
const UNICODE_STRING = core.UNICODE_STRING;
const ANSI_STRING = core.ANSI_STRING;
const IO_STATUS_BLOCK = core.IO_STATUS_BLOCK;
const OBJECT_ATTRIBUTES = core.OBJECT_ATTRIBUTES;
const RTL_OSVERSIONINFOW = core.RTL_OSVERSIONINFOW;
const RTL_OSVERSIONINFOEXW = core.RTL_OSVERSIONINFOEXW;
const KEVENT = core.KEVENT;
const KMUTEX = core.KMUTEX;
const KSEMAPHORE = core.KSEMAPHORE;
const KTIMER = core.KTIMER;
const KDPC = core.KDPC;
const ERESOURCE = core.ERESOURCE;
const NPAGED_LOOKASIDE_LIST = core.NPAGED_LOOKASIDE_LIST;
const PAGED_LOOKASIDE_LIST = core.PAGED_LOOKASIDE_LIST;
const MDL = core.MDL;
const IRP = core.IRP;
const DEVICE_OBJECT = core.DEVICE_OBJECT;
const DRIVER_OBJECT = core.DRIVER_OBJECT;
const IO_WORKITEM = core.IO_WORKITEM;
const IO_WORKITEM_ROUTINE = core.IO_WORKITEM_ROUTINE;
const CALLBACK_OBJECT = core.CALLBACK_OBJECT;
const CALLBACK_FUNCTION = core.CALLBACK_FUNCTION;
const KAPC_STATE = core.KAPC_STATE;
const SECURITY_SUBJECT_CONTEXT = core.SECURITY_SUBJECT_CONTEXT;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// Internal Executive State (Callbacks, Notifications, BugCheck, Threads, Dbg)
// ---------------------------------------------------------------------------

const MAX_CALLBACK_REGS: usize = 32;
const MAX_PNP_NOTIFY: usize = 16;

var g_cb_lock: KSPIN_LOCK = 0;
var g_cb_regs: [MAX_CALLBACK_REGS]core.CALLBACK_REGISTRATION = @splat(.{});
var g_pnp_notify_slots: [MAX_PNP_NOTIFY]usize = @splat(0);
var g_uuid_counter: std.atomic.Value(u32) = .init(0x0001_0000);
var g_bugcheck_code: std.atomic.Value(u32) = .init(0);
var g_dbg_print_count: std.atomic.Value(u32) = .init(0);
var g_last_dbg_buf: [256]u8 = @splat(0);
var g_current_process_sentinel: [64]u8 align(16) = @splat(0);
var g_current_thread_sentinel: [64]u8 align(16) = @splat(0);
var g_thread_priority: std.atomic.Value(i32) = .init(8);
var g_proc_notify_count: std.atomic.Value(u32) = .init(0);
var g_thread_notify_count: std.atomic.Value(u32) = .init(0);
var g_image_notify_count: std.atomic.Value(u32) = .init(0);
var g_next_sys_thread_handle: std.atomic.Value(HANDLE) = .init(0x9000_0100);

// ---------------------------------------------------------------------------
// DllMain
// ---------------------------------------------------------------------------

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ---------------------------------------------------------------------------
// Io* — I/O Manager Exports (32)
// ---------------------------------------------------------------------------

pub export fn IoCreateDevice(
    driver_object: ?*DRIVER_OBJECT,
    device_extension_size: u32,
    device_name: ?*const UNICODE_STRING,
    device_type: u32,
    device_characteristics: u32,
    exclusive: u8,
    device_object: ?*?*DEVICE_OBJECT,
) callconv(win_cc) NTSTATUS {
    const out = device_object orelse return core.STATUS_INVALID_PARAMETER;
    return core.ioCreateDevice(driver_object, device_extension_size, device_name, device_type, device_characteristics, exclusive, out);
}

pub export fn IoCreateDeviceSecure(
    driver_object: ?*DRIVER_OBJECT,
    device_extension_size: u32,
    device_name: ?*const UNICODE_STRING,
    device_type: u32,
    device_characteristics: u32,
    exclusive: u8,
    default_sddl: ?*const UNICODE_STRING,
    device_class_guid: ?*const abi.Guid,
    device_object: ?*?*DEVICE_OBJECT,
) callconv(win_cc) NTSTATUS {
    _ = default_sddl;
    _ = device_class_guid;
    return IoCreateDevice(driver_object, device_extension_size, device_name, device_type, device_characteristics, exclusive, device_object);
}

pub export fn IoDeleteDevice(device_object: ?*DEVICE_OBJECT) callconv(win_cc) void {
    core.ioDeleteDevice(device_object);
}

pub export fn IoCreateSymbolicLink(
    symbolic_link_name: ?*const UNICODE_STRING,
    device_name: ?*const UNICODE_STRING,
) callconv(win_cc) NTSTATUS {
    const sym = symbolic_link_name orelse return core.STATUS_INVALID_PARAMETER;
    const dev = device_name orelse return core.STATUS_INVALID_PARAMETER;
    return core.ioCreateSymbolicLink(sym, dev);
}

pub export fn IoDeleteSymbolicLink(symbolic_link_name: ?*const UNICODE_STRING) callconv(win_cc) NTSTATUS {
    const sym = symbolic_link_name orelse return core.STATUS_INVALID_PARAMETER;
    return core.ioDeleteSymbolicLink(sym);
}

pub export fn IoGetDeviceObjectPointer(
    object_name: ?*const UNICODE_STRING,
    desired_access: u32,
    file_object: ?*?*anyopaque,
    device_object: ?*?*DEVICE_OBJECT,
) callconv(win_cc) NTSTATUS {
    const name = object_name orelse return core.STATUS_INVALID_PARAMETER;
    const out = device_object orelse return core.STATUS_INVALID_PARAMETER;
    return core.ioGetDeviceObjectPointer(name, desired_access, file_object, out);
}

pub export fn IoAttachDeviceToDeviceStack(
    source_device: ?*DEVICE_OBJECT,
    target_device: ?*DEVICE_OBJECT,
) callconv(win_cc) ?*DEVICE_OBJECT {
    const src = source_device orelse return null;
    const tgt = target_device orelse return null;
    return core.ioAttachDeviceToDeviceStack(src, tgt);
}

pub export fn IoDetachDevice(target_device: ?*DEVICE_OBJECT) callconv(win_cc) void {
    const tgt = target_device orelse return;
    core.ioDetachDevice(tgt);
}

pub export fn IoAllocateIrp(stack_size: i8, charge_quota: u8) callconv(win_cc) ?*IRP {
    return core.ioAllocateIrp(stack_size, charge_quota);
}

pub export fn IoFreeIrp(irp: ?*IRP) callconv(win_cc) void {
    core.ioFreeIrp(irp);
}

pub export fn IoInitializeIrp(irp: ?*IRP, packet_size: u16, stack_size: i8) callconv(win_cc) void {
    const pkt = irp orelse return;
    core.ioInitializeIrp(pkt, packet_size, stack_size);
}

pub export fn IoBuildDeviceIoControlRequest(
    io_control_code: u32,
    device_object: ?*DEVICE_OBJECT,
    input_buffer: ?*anyopaque,
    input_buffer_length: u32,
    output_buffer: ?*anyopaque,
    output_buffer_length: u32,
    internal_device_io_control: u8,
    event: ?*KEVENT,
    io_status_block: ?*IO_STATUS_BLOCK,
) callconv(win_cc) ?*IRP {
    const stack_size: i8 = if (device_object) |dev| dev.stack_size else 1;
    const irp = core.ioAllocateIrp(stack_size, 0) orelse return null;
    irp.user_event = event;
    irp.user_iosb = io_status_block;
    irp.system_buffer = input_buffer orelse output_buffer;
    irp.user_buffer = output_buffer;
    if (core.ioGetNextIrpStackLocation(irp)) |loc| {
        loc.major_function = if (internal_device_io_control != 0) core.IRP_MJ_INTERNAL_DEVICE_CONTROL else core.IRP_MJ_DEVICE_CONTROL;
        loc.param_ioctl_code = io_control_code;
        loc.param_input_buffer_length = input_buffer_length;
        loc.param_output_buffer_length = output_buffer_length;
    }
    return irp;
}

pub export fn IoBuildSynchronousFsdRequest(
    major_function: u32,
    device_object: ?*DEVICE_OBJECT,
    buffer: ?*anyopaque,
    length: u32,
    starting_offset: ?*const LARGE_INTEGER,
    event: ?*KEVENT,
    io_status_block: ?*IO_STATUS_BLOCK,
) callconv(win_cc) ?*IRP {
    _ = starting_offset;
    const stack_size: i8 = if (device_object) |dev| dev.stack_size else 1;
    const irp = core.ioAllocateIrp(stack_size, 0) orelse return null;
    irp.user_event = event;
    irp.user_iosb = io_status_block;
    irp.system_buffer = buffer;
    irp.user_buffer = buffer;
    if (core.ioGetNextIrpStackLocation(irp)) |loc| {
        loc.major_function = @truncate(major_function);
        loc.param_output_buffer_length = length;
    }
    return irp;
}

pub export fn IoCallDriver(device_object: ?*DEVICE_OBJECT, irp: ?*IRP) callconv(win_cc) NTSTATUS {
    return core.ioCallDriver(device_object, irp);
}

pub export fn IofCallDriver(device_object: ?*DEVICE_OBJECT, irp: ?*IRP) callconv(win_cc) NTSTATUS {
    return core.ioCallDriver(device_object, irp);
}

pub export fn IoCompleteRequest(irp: ?*IRP, priority_boost: i8) callconv(win_cc) void {
    core.ioCompleteRequest(irp, priority_boost);
}

pub export fn IofCompleteRequest(irp: ?*IRP, priority_boost: i8) callconv(win_cc) void {
    core.ioCompleteRequest(irp, priority_boost);
}

pub export fn IoAllocateMdl(
    virtual_address: ?*anyopaque,
    length: u32,
    secondary_buffer: u8,
    charge_quota: u8,
    irp: ?*IRP,
) callconv(win_cc) ?*MDL {
    return core.ioAllocateMdl(virtual_address, length, secondary_buffer, charge_quota, irp);
}

pub export fn IoFreeMdl(mdl: ?*MDL) callconv(win_cc) void {
    core.ioFreeMdl(mdl);
}

pub export fn IoRegisterDeviceInterface(
    pdo: ?*DEVICE_OBJECT,
    interface_class_guid: ?*const abi.Guid,
    ref_string: ?*const UNICODE_STRING,
    symbolic_link_name: ?*UNICODE_STRING,
) callconv(win_cc) NTSTATUS {
    const guid = interface_class_guid orelse return core.STATUS_INVALID_PARAMETER;
    const out = symbolic_link_name orelse return core.STATUS_INVALID_PARAMETER;
    return core.ioRegisterDeviceInterface(pdo, guid, ref_string, out);
}

pub export fn IoSetDeviceInterfaceState(
    symbolic_link_name: ?*const UNICODE_STRING,
    enable: u8,
) callconv(win_cc) NTSTATUS {
    const sym = symbolic_link_name orelse return core.STATUS_INVALID_PARAMETER;
    return core.ioSetDeviceInterfaceState(sym, enable);
}

pub export fn IoGetDeviceInterfaces(
    interface_class_guid: ?*const abi.Guid,
    pdo: ?*DEVICE_OBJECT,
    flags: u32,
    symlink_list: ?*?[*]u16,
) callconv(win_cc) NTSTATUS {
    const guid = interface_class_guid orelse return core.STATUS_INVALID_PARAMETER;
    const out = symlink_list orelse return core.STATUS_INVALID_PARAMETER;
    return core.ioGetDeviceInterfaces(guid, pdo, flags, out);
}

pub export fn IoGetDeviceProperty(
    device_object: ?*DEVICE_OBJECT,
    device_property: u32,
    buffer_length: u32,
    property_buffer: ?[*]u8,
    result_length: ?*u32,
) callconv(win_cc) NTSTATUS {
    _ = device_object;
    _ = device_property;
    const label = "VodkaDevice";
    const needed: u32 = @intCast((label.len + 1) * 2);
    if (result_length) |rl| rl.* = needed;
    if (property_buffer == null or buffer_length < needed) return core.STATUS_BUFFER_TOO_SMALL;
    const out_w: [*]u16 = @ptrCast(@alignCast(property_buffer.?));
    _ = common.utf16.asciiToUtf16Buf(label, out_w[0 .. label.len + 1]);
    return core.STATUS_SUCCESS;
}

pub export fn IoOpenDeviceRegistryKey(
    device_object: ?*DEVICE_OBJECT,
    devinst_key_type: u32,
    desired_access: u32,
    devreg_key: ?*HANDLE,
) callconv(win_cc) NTSTATUS {
    _ = device_object;
    _ = devinst_key_type;
    _ = desired_access;
    const out = devreg_key orelse return core.STATUS_INVALID_PARAMETER;
    var key_w: [32]u16 = undefined;
    const len = common.utf16.asciiToUtf16Buf("\\Registry\\Machine\\VodkaDev", &key_w);
    const us = UNICODE_STRING{
        .length = @intCast(len * 2),
        .maximum_length = @intCast((len + 1) * 2),
        .buffer = &key_w,
    };
    return core.zwCreateOrOpenKey(out, &us, true);
}

pub export fn IoAllocateWorkItem(device_object: ?*DEVICE_OBJECT) callconv(win_cc) ?*IO_WORKITEM {
    const raw = core.exAllocatePoolWithTag(0, @sizeOf(IO_WORKITEM), 0x4957_6F49) orelse return null; // 'IoWI'
    const wi: *IO_WORKITEM = @ptrCast(@alignCast(raw));
    wi.* = .{ .device_object = device_object };
    return wi;
}

pub export fn IoQueueWorkItem(
    io_work_item: ?*IO_WORKITEM,
    worker_routine: ?IO_WORKITEM_ROUTINE,
    queue_type: u32,
    context: ?*anyopaque,
) callconv(win_cc) void {
    _ = queue_type;
    const wi = io_work_item orelse return;
    wi.routine = worker_routine;
    wi.context = context;
    wi.queued = 1;
    // Execute synchronously in from-scratch user-space driver runtime
    if (worker_routine) |cb| {
        cb(wi.device_object, context);
    }
    wi.queued = 0;
}

pub export fn IoFreeWorkItem(io_work_item: ?*IO_WORKITEM) callconv(win_cc) void {
    core.exFreePoolWithTag(io_work_item, 0x4957_6F49);
}

pub export fn IoGetCurrentProcess() callconv(win_cc) ?*anyopaque {
    return @ptrCast(&g_current_process_sentinel);
}

pub export fn IoRegisterPlugPlayNotification(
    event_category: u32,
    event_category_flags: u32,
    event_category_data: ?*anyopaque,
    driver_object: ?*DRIVER_OBJECT,
    callback_routine: ?*const anyopaque,
    context: ?*anyopaque,
    notification_entry: ?*?*anyopaque,
) callconv(win_cc) NTSTATUS {
    _ = event_category;
    _ = event_category_flags;
    _ = event_category_data;
    _ = driver_object;
    _ = context;
    const out = notification_entry orelse return core.STATUS_INVALID_PARAMETER;
    for (&g_pnp_notify_slots, 0..) |*slot, i| {
        if (slot.* == 0) {
            slot.* = if (callback_routine) |cb| @intFromPtr(cb) else 1;
            out.* = @ptrFromInt(0x7000 + i + 1);
            return core.STATUS_SUCCESS;
        }
    }
    return core.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn IoUnregisterPlugPlayNotification(notification_entry: ?*anyopaque) callconv(win_cc) NTSTATUS {
    const p = notification_entry orelse return core.STATUS_INVALID_PARAMETER;
    const id = @intFromPtr(p);
    if (id > 0x7000 and id <= 0x7000 + MAX_PNP_NOTIFY) {
        g_pnp_notify_slots[id - 0x7001] = 0;
        return core.STATUS_SUCCESS;
    }
    return core.STATUS_INVALID_PARAMETER;
}

pub export fn IoInvalidateDeviceRelations(device_object: ?*DEVICE_OBJECT, relation_type: u32) callconv(win_cc) void {
    _ = device_object;
    _ = relation_type;
}

pub export fn IoWMIRegistrationControl(device_object: ?*DEVICE_OBJECT, action: u32) callconv(win_cc) NTSTATUS {
    _ = device_object;
    _ = action;
    return core.STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Ex* — Executive Pool, Lookaside, Resource, Callback, Time, UUID Exports (21)
// ---------------------------------------------------------------------------

pub export fn ExAllocatePool(pool_type: POOL_TYPE, number_of_bytes: usize) callconv(win_cc) ?*anyopaque {
    return core.exAllocatePoolWithTag(pool_type, number_of_bytes, 0x656E_6F4E); // 'None'
}

pub export fn ExAllocatePoolWithTag(pool_type: POOL_TYPE, number_of_bytes: usize, tag: u32) callconv(win_cc) ?*anyopaque {
    return core.exAllocatePoolWithTag(pool_type, number_of_bytes, tag);
}

pub export fn ExAllocatePool2(flags: u64, number_of_bytes: usize, tag: u32) callconv(win_cc) ?*anyopaque {
    const pt: POOL_TYPE = if ((flags & 0x100) != 0) 1 else 0;
    return core.exAllocatePoolWithTag(pt, number_of_bytes, tag);
}

pub export fn ExFreePool(ptr: ?*anyopaque) callconv(win_cc) void {
    core.exFreePoolWithTag(ptr, 0);
}

pub export fn ExFreePoolWithTag(ptr: ?*anyopaque, tag: u32) callconv(win_cc) void {
    core.exFreePoolWithTag(ptr, tag);
}

pub export fn ExInitializeNPagedLookasideList(
    lookaside: ?*NPAGED_LOOKASIDE_LIST,
    alloc_fn: ?*const anyopaque,
    free_fn: ?*const anyopaque,
    flags: u32,
    size: usize,
    tag: u32,
    depth: u16,
) callconv(win_cc) void {
    const la = lookaside orelse return;
    core.exInitializeNPagedLookasideList(la, alloc_fn, free_fn, flags, size, tag, depth);
}

pub export fn ExDeleteNPagedLookasideList(lookaside: ?*NPAGED_LOOKASIDE_LIST) callconv(win_cc) void {
    const la = lookaside orelse return;
    core.exDeleteNPagedLookasideList(la);
}

pub export fn ExInitializePagedLookasideList(
    lookaside: ?*PAGED_LOOKASIDE_LIST,
    alloc_fn: ?*const anyopaque,
    free_fn: ?*const anyopaque,
    flags: u32,
    size: usize,
    tag: u32,
    depth: u16,
) callconv(win_cc) void {
    const la = lookaside orelse return;
    core.exInitializePagedLookasideList(la, alloc_fn, free_fn, flags, size, tag, depth);
}

pub export fn ExDeletePagedLookasideList(lookaside: ?*PAGED_LOOKASIDE_LIST) callconv(win_cc) void {
    const la = lookaside orelse return;
    core.exDeletePagedLookasideList(la);
}

pub export fn ExInitializeResourceLite(resource: ?*ERESOURCE) callconv(win_cc) NTSTATUS {
    const res = resource orelse return core.STATUS_INVALID_PARAMETER;
    res.* = .{};
    return core.STATUS_SUCCESS;
}

pub export fn ExDeleteResourceLite(resource: ?*ERESOURCE) callconv(win_cc) NTSTATUS {
    const res = resource orelse return core.STATUS_INVALID_PARAMETER;
    res.* = .{};
    return core.STATUS_SUCCESS;
}

pub export fn ExAcquireResourceExclusiveLite(resource: ?*ERESOURCE, wait: u8) callconv(win_cc) u8 {
    const res = resource orelse return 0;
    var old_irql: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&res.spin_lock, &old_irql);
    defer core.keReleaseSpinLock(&res.spin_lock, old_irql);

    if (res.active_count == 0 or (res.flag & 0x0080) != 0) {
        res.active_count += 1;
        res.flag |= 0x0080; // ResourceOwnedExclusive
        return 1;
    }
    _ = wait;
    return 0;
}

pub export fn ExAcquireResourceSharedLite(resource: ?*ERESOURCE, wait: u8) callconv(win_cc) u8 {
    const res = resource orelse return 0;
    var old_irql: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&res.spin_lock, &old_irql);
    defer core.keReleaseSpinLock(&res.spin_lock, old_irql);

    if ((res.flag & 0x0080) == 0) {
        res.active_count += 1;
        return 1;
    }
    _ = wait;
    return 0;
}

pub export fn ExReleaseResourceLite(resource: ?*ERESOURCE) callconv(win_cc) void {
    const res = resource orelse return;
    var old_irql: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&res.spin_lock, &old_irql);
    defer core.keReleaseSpinLock(&res.spin_lock, old_irql);

    if (res.active_count > 0) {
        res.active_count -= 1;
    }
    if (res.active_count == 0) {
        res.flag &= ~@as(u16, 0x0080);
    }
}

pub export fn ExCreateCallback(
    callback_object: ?*?*CALLBACK_OBJECT,
    object_attributes: ?*const OBJECT_ATTRIBUTES,
    create: u8,
    allow_multiple_callbacks: u8,
) callconv(win_cc) NTSTATUS {
    _ = object_attributes;
    _ = create;
    const out = callback_object orelse return core.STATUS_INVALID_PARAMETER;
    const raw = core.exAllocatePoolWithTag(0, @sizeOf(CALLBACK_OBJECT), 0x6B62_4345) orelse return core.STATUS_INSUFFICIENT_RESOURCES;
    const obj: *CALLBACK_OBJECT = @ptrCast(@alignCast(raw));
    obj.* = .{ .allow_multiple = allow_multiple_callbacks };
    out.* = obj;
    return core.STATUS_SUCCESS;
}

pub export fn ExRegisterCallback(
    callback_object: ?*CALLBACK_OBJECT,
    callback_function: ?CALLBACK_FUNCTION,
    callback_context: ?*anyopaque,
) callconv(win_cc) ?*anyopaque {
    const obj = callback_object orelse return null;
    const func = callback_function orelse return null;
    var old_irql: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&g_cb_lock, &old_irql);
    defer core.keReleaseSpinLock(&g_cb_lock, old_irql);

    for (&g_cb_regs) |*reg| {
        if (!reg.in_use) {
            reg.* = .{
                .in_use = true,
                .callback_object = obj,
                .func = func,
                .context = callback_context,
            };
            obj.registration_count += 1;
            return @ptrCast(reg);
        }
    }
    return null;
}

pub export fn ExUnregisterCallback(cb_registration: ?*anyopaque) callconv(win_cc) void {
    const p = cb_registration orelse return;
    var old_irql: KIRQL = core.PASSIVE_LEVEL;
    core.keAcquireSpinLock(&g_cb_lock, &old_irql);
    defer core.keReleaseSpinLock(&g_cb_lock, old_irql);

    for (&g_cb_regs) |*reg| {
        if (reg.in_use and @intFromPtr(reg) == @intFromPtr(p)) {
            if (reg.callback_object) |obj| {
                if (obj.registration_count > 0) obj.registration_count -= 1;
            }
            reg.in_use = false;
            return;
        }
    }
}

pub export fn ExNotifyCallback(
    callback_object: ?*CALLBACK_OBJECT,
    argument1: ?*anyopaque,
    argument2: ?*anyopaque,
) callconv(win_cc) void {
    const obj = callback_object orelse return;
    for (&g_cb_regs) |*reg| {
        if (reg.in_use and reg.callback_object == obj) {
            if (reg.func) |cb| cb(reg.context, argument1, argument2);
        }
    }
}

pub export fn ExSystemTimeToLocalTime(
    system_time: ?*const LARGE_INTEGER,
    local_time: ?*LARGE_INTEGER,
) callconv(win_cc) void {
    const s = system_time orelse return;
    const l = local_time orelse return;
    l.quad_part = s.quad_part; // UTC default timezone bias = 0
}

pub export fn ExLocalTimeToSystemTime(
    local_time: ?*const LARGE_INTEGER,
    system_time: ?*LARGE_INTEGER,
) callconv(win_cc) void {
    const l = local_time orelse return;
    const s = system_time orelse return;
    s.quad_part = l.quad_part;
}

pub export fn ExUuidCreate(uuid: ?*abi.Guid) callconv(win_cc) NTSTATUS {
    const out = uuid orelse return core.STATUS_INVALID_PARAMETER;
    const low = g_uuid_counter.fetchAdd(1, .monotonic);
    const seq: u64 = (@as(u64, 0x564F_444B) << 32) | @as(u64, low);
    out.data1 = @truncate(seq);
    out.data2 = @truncate(seq >> 32);
    out.data3 = 0x4000 | (@as(u16, @truncate(seq >> 48)) & 0x0FFF); // RFC 4122 v4
    out.data4 = .{
        0x80 | (@as(u8, @truncate(seq >> 8)) & 0x3F),
        @truncate(seq >> 16),
        0x56,
        0x4F,
        0x44,
        0x4B,
        @truncate(seq),
        @truncate(seq >> 24),
    };
    return core.STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Ke* — Kernel Synchronization, Timers, DPCs, Time, Processor Exports (36)
// ---------------------------------------------------------------------------

pub export fn KeInitializeEvent(event: ?*KEVENT, event_type: u32, state: u8) callconv(win_cc) void {
    const ev = event orelse return;
    core.keInitializeEvent(ev, event_type, state);
}

pub export fn KeSetEvent(event: ?*KEVENT, increment: i32, wait: u8) callconv(win_cc) i32 {
    const ev = event orelse return 0;
    return core.keSetEvent(ev, increment, wait);
}

pub export fn KeResetEvent(event: ?*KEVENT) callconv(win_cc) i32 {
    const ev = event orelse return 0;
    return core.keResetEvent(ev);
}

pub export fn KeClearEvent(event: ?*KEVENT) callconv(win_cc) void {
    const ev = event orelse return;
    _ = core.keResetEvent(ev);
}

pub export fn KeReadStateEvent(event: ?*const KEVENT) callconv(win_cc) i32 {
    const ev = event orelse return 0;
    return core.keReadStateEvent(ev);
}

pub export fn KeInitializeMutex(mutex: ?*KMUTEX, level: u32) callconv(win_cc) void {
    const mut = mutex orelse return;
    core.keInitializeMutex(mut, level);
}

pub export fn KeReleaseMutex(mutex: ?*KMUTEX, wait: u8) callconv(win_cc) i32 {
    const mut = mutex orelse return 0;
    return core.keReleaseMutex(mut, wait);
}

pub export fn KeInitializeSemaphore(sem: ?*KSEMAPHORE, count: i32, limit: i32) callconv(win_cc) void {
    const s = sem orelse return;
    core.keInitializeSemaphore(s, count, limit);
}

pub export fn KeReleaseSemaphore(sem: ?*KSEMAPHORE, increment: i32, adjustment: i32, wait: u8) callconv(win_cc) i32 {
    const s = sem orelse return 0;
    return core.keReleaseSemaphore(s, increment, adjustment, wait);
}

pub export fn KeInitializeSpinLock(spin_lock: ?*KSPIN_LOCK) callconv(win_cc) void {
    const lock = spin_lock orelse return;
    core.keInitializeSpinLock(lock);
}

pub export fn KeAcquireSpinLockAtDpcLevel(spin_lock: ?*KSPIN_LOCK) callconv(win_cc) void {
    const lock = spin_lock orelse return;
    core.keAcquireSpinLockAtDpcLevel(lock);
}

pub export fn KeReleaseSpinLockFromDpcLevel(spin_lock: ?*KSPIN_LOCK) callconv(win_cc) void {
    const lock = spin_lock orelse return;
    core.keReleaseSpinLockFromDpcLevel(lock);
}

pub export fn KeInitializeTimerEx(timer: ?*KTIMER, timer_type: u32) callconv(win_cc) void {
    const t = timer orelse return;
    t.* = .{
        .header = .{
            .obj_type = if (timer_type == 0) core.DISP_TIMER_NOTIFICATION else core.DISP_TIMER_SYNCHRONIZATION,
            .size = @sizeOf(KTIMER) / 4,
            .signal_state = 0,
        },
    };
}

pub export fn KeInitializeTimer(timer: ?*KTIMER) callconv(win_cc) void {
    KeInitializeTimerEx(timer, 0);
}

pub export fn KeSetTimerEx(
    timer: ?*KTIMER,
    due_time: LARGE_INTEGER,
    period: u32,
    dpc: ?*KDPC,
) callconv(win_cc) u8 {
    const t = timer orelse return 0;
    const was_inserted = t.inserted;
    t.due_time = @bitCast(due_time.quad_part);
    t.period = period;
    t.dpc = dpc;
    t.inserted = 1;
    t.header.signal_state = 1;
    if (dpc) |d| {
        if (d.deferred_routine) |cb| {
            cb(d, d.deferred_context, d.system_argument1, d.system_argument2);
        }
    }
    return was_inserted;
}

pub export fn KeSetTimer(timer: ?*KTIMER, due_time: LARGE_INTEGER, dpc: ?*KDPC) callconv(win_cc) u8 {
    return KeSetTimerEx(timer, due_time, 0, dpc);
}

pub export fn KeCancelTimer(timer: ?*KTIMER) callconv(win_cc) u8 {
    const t = timer orelse return 0;
    const was_inserted = t.inserted;
    t.inserted = 0;
    t.header.signal_state = 0;
    return was_inserted;
}

pub export fn KeInitializeDpc(
    dpc: ?*KDPC,
    deferred_routine: ?*const fn (*KDPC, ?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    deferred_context: ?*anyopaque,
) callconv(win_cc) void {
    const d = dpc orelse return;
    d.* = .{
        .deferred_routine = deferred_routine,
        .deferred_context = deferred_context,
    };
}

pub export fn KeInsertQueueDpc(
    dpc: ?*KDPC,
    sys_arg1: ?*anyopaque,
    sys_arg2: ?*anyopaque,
) callconv(win_cc) u8 {
    const d = dpc orelse return 0;
    d.system_argument1 = sys_arg1;
    d.system_argument2 = sys_arg2;
    if (d.deferred_routine) |cb| {
        cb(d, d.deferred_context, sys_arg1, sys_arg2);
    }
    return 1;
}

pub export fn KeRemoveQueueDpc(dpc: ?*KDPC) callconv(win_cc) u8 {
    _ = dpc;
    return 0;
}

pub export fn KeWaitForSingleObject(
    object: ?*anyopaque,
    wait_reason: u32,
    wait_mode: i8,
    alertable: u8,
    timeout: ?*const LARGE_INTEGER,
) callconv(win_cc) NTSTATUS {
    return core.keWaitForSingleObject(object, wait_reason, wait_mode, alertable, timeout);
}

pub export fn KeWaitForMultipleObjects(
    count: u32,
    objects: ?[*]const ?*anyopaque,
    wait_type: u32,
    wait_reason: u32,
    wait_mode: i8,
    alertable: u8,
    timeout: ?*const LARGE_INTEGER,
    wait_block_array: ?*anyopaque,
) callconv(win_cc) NTSTATUS {
    _ = wait_block_array;
    const objs = objects orelse return core.STATUS_INVALID_PARAMETER;
    if (count == 0 or count > 64) return core.STATUS_INVALID_PARAMETER;

    const zero_timeout = LARGE_INTEGER{ .quad_part = 0 };
    if (wait_type == 1) {
        // WaitAny
        for (0..count) |i| {
            if (core.keWaitForSingleObject(objs[i], wait_reason, wait_mode, alertable, &zero_timeout) == core.STATUS_WAIT_0) {
                return @intCast(i);
            }
        }
        return core.STATUS_TIMEOUT;
    }
    // WaitAll
    for (0..count) |i| {
        const st = core.keWaitForSingleObject(objs[i], wait_reason, wait_mode, alertable, timeout);
        if (st != core.STATUS_WAIT_0) return st;
    }
    return core.STATUS_WAIT_0;
}

pub export fn KeDelayExecutionThread(
    wait_mode: i8,
    alertable: u8,
    interval: ?*const LARGE_INTEGER,
) callconv(win_cc) NTSTATUS {
    return core.keDelayExecutionThread(wait_mode, alertable, interval);
}

pub export fn KeQueryPerformanceCounter(perf_freq: ?*LARGE_INTEGER) callconv(win_cc) LARGE_INTEGER {
    return core.keQueryPerformanceCounter(perf_freq);
}

pub export fn KeQuerySystemTime(current_time: ?*LARGE_INTEGER) callconv(win_cc) void {
    const out = current_time orelse return;
    core.keQuerySystemTime(out);
}

pub export fn KeQuerySystemTimePrecise(current_time: ?*LARGE_INTEGER) callconv(win_cc) void {
    const out = current_time orelse return;
    core.keQuerySystemTime(out);
}

pub export fn KeQueryInterruptTime() callconv(win_cc) u64 {
    var t: LARGE_INTEGER = .{};
    core.keQueryTickCount(&t);
    return @as(u64, @bitCast(t.quad_part)) * 156_250;
}

pub export fn KeQueryTimeIncrement() callconv(win_cc) u32 {
    return 156_250; // 15.625 ms in 100ns units
}

pub export fn KeGetCurrentProcessorNumber() callconv(win_cc) u32 {
    return 0;
}

pub export fn KeQueryActiveProcessorCount(active_processors: ?*usize) callconv(win_cc) u32 {
    if (active_processors) |mask| mask.* = 0x0F;
    return 4;
}

pub export fn KeBugCheck(bug_check_code: u32) callconv(win_cc) void {
    g_bugcheck_code.store(bug_check_code, .release);
}

pub export fn KeBugCheckEx(
    bug_check_code: u32,
    param1: usize,
    param2: usize,
    param3: usize,
    param4: usize,
) callconv(win_cc) void {
    _ = param1;
    _ = param2;
    _ = param3;
    _ = param4;
    g_bugcheck_code.store(bug_check_code, .release);
}

pub export fn KeSetPriorityThread(thread: ?*anyopaque, priority: i32) callconv(win_cc) i32 {
    _ = thread;
    return g_thread_priority.swap(priority, .acq_rel);
}

pub export fn KeGetCurrentThread() callconv(win_cc) ?*anyopaque {
    return @ptrCast(&g_current_thread_sentinel);
}

pub export fn KeStackAttachProcess(process: ?*anyopaque, apc_state: ?*KAPC_STATE) callconv(win_cc) void {
    if (apc_state) |st| {
        st.* = .{ .process = process };
    }
}

pub export fn KeUnstackDetachProcess(apc_state: ?*KAPC_STATE) callconv(win_cc) void {
    if (apc_state) |st| {
        st.process = null;
    }
}

// ---------------------------------------------------------------------------
// Mm* — Memory Manager Exports (16)
// ---------------------------------------------------------------------------

pub export fn MmAllocateContiguousMemory(
    number_of_bytes: usize,
    highest_acceptable_address: LARGE_INTEGER,
) callconv(win_cc) ?*anyopaque {
    return core.mmAllocateContiguousMemory(number_of_bytes, highest_acceptable_address);
}

pub export fn MmFreeContiguousMemory(base_address: ?*anyopaque) callconv(win_cc) void {
    core.mmFreeContiguousMemory(base_address);
}

pub export fn MmAllocateNonCachedMemory(number_of_bytes: usize) callconv(win_cc) ?*anyopaque {
    return core.exAllocatePoolWithTag(0, number_of_bytes, 0x636E_4D4D); // 'MMnc'
}

pub export fn MmFreeNonCachedMemory(base_address: ?*anyopaque, number_of_bytes: usize) callconv(win_cc) void {
    _ = number_of_bytes;
    core.exFreePoolWithTag(base_address, 0x636E_4D4D);
}

pub export fn MmGetPhysicalAddress(base_address: ?*const anyopaque) callconv(win_cc) PHYSICAL_ADDRESS {
    return core.mmGetPhysicalAddress(base_address);
}

pub export fn MmMapIoSpace(
    physical_address: PHYSICAL_ADDRESS,
    number_of_bytes: usize,
    cache_type: u32,
) callconv(win_cc) ?*anyopaque {
    return core.mmMapIoSpace(physical_address, number_of_bytes, cache_type);
}

pub export fn MmUnmapIoSpace(base_address: ?*anyopaque, number_of_bytes: usize) callconv(win_cc) void {
    core.mmUnmapIoSpace(base_address, number_of_bytes);
}

pub export fn MmMapLockedPagesSpecifyCache(
    mdl: ?*MDL,
    access_mode: i8,
    cache_type: u32,
    requested_address: ?*anyopaque,
    bug_check_on_failure: u32,
    priority: u32,
) callconv(win_cc) ?*anyopaque {
    _ = access_mode;
    _ = cache_type;
    _ = requested_address;
    _ = bug_check_on_failure;
    _ = priority;
    const m = mdl orelse return null;
    m.mdl_flags |= 0x0001; // MDL_MAPPED_TO_SYSTEM_VA
    if (m.mapped_system_va != null) return m.mapped_system_va;
    if (m.start_va) |sva| {
        m.mapped_system_va = @ptrFromInt(@intFromPtr(sva) + m.byte_offset);
    }
    return m.mapped_system_va;
}

pub export fn MmUnmapLockedPages(base_address: ?*anyopaque, mdl: ?*MDL) callconv(win_cc) void {
    _ = base_address;
    if (mdl) |m| {
        m.mdl_flags &= ~@as(i16, 0x0001);
    }
}

pub export fn MmProbeAndLockPages(mdl: ?*MDL, access_mode: i8, operation: u32) callconv(win_cc) void {
    _ = access_mode;
    _ = operation;
    if (mdl) |m| {
        m.mdl_flags |= 0x0002; // MDL_PAGES_LOCKED
    }
}

pub export fn MmUnlockPages(mdl: ?*MDL) callconv(win_cc) void {
    if (mdl) |m| {
        m.mdl_flags &= ~@as(i16, 0x0002);
    }
}

pub export fn MmBuildMdlForNonPagedPool(mdl: ?*MDL) callconv(win_cc) void {
    if (mdl) |m| {
        m.mdl_flags |= 0x0004; // MDL_SOURCE_IS_NONPAGED_POOL
    }
}

pub export fn MmIsAddressValid(virtual_address: ?*const anyopaque) callconv(win_cc) u8 {
    return core.mmIsAddressValid(virtual_address);
}

pub export fn MmGetSystemRoutineAddress(system_routine_name: ?*const UNICODE_STRING) callconv(win_cc) ?*const anyopaque {
    const us = system_routine_name orelse return null;
    const buf = us.buffer orelse return null;
    const chars: usize = @intCast(us.length / 2);
    const w = buf[0..chars];

    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "ExAllocatePool2")) return @ptrCast(&ExAllocatePool2);
    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "ExAllocatePoolWithTag")) return @ptrCast(&ExAllocatePoolWithTag);
    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "ExFreePoolWithTag")) return @ptrCast(&ExFreePoolWithTag);
    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "IoCreateDevice")) return @ptrCast(&IoCreateDevice);
    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "IoCreateDeviceSecure")) return @ptrCast(&IoCreateDeviceSecure);
    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "KeQuerySystemTimePrecise")) return @ptrCast(&KeQuerySystemTimePrecise);
    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "RtlGetVersion")) return @ptrCast(&RtlGetVersion);
    if (common.utf16.eqlUtf16IgnoreCaseAscii(w, "MmIsAddressValid")) return @ptrCast(&MmIsAddressValid);
    return null;
}

pub export fn ProbeForRead(address: ?*const anyopaque, length: usize, alignment: u32) callconv(win_cc) void {
    _ = core.probeForRead(address, length, alignment);
}

pub export fn ProbeForWrite(address: ?*anyopaque, length: usize, alignment: u32) callconv(win_cc) void {
    _ = core.probeForWrite(address, length, alignment);
}

// ---------------------------------------------------------------------------
// Ob*, Ps*, Se*, Po* — Object, Process, Security, Power Exports (22)
// ---------------------------------------------------------------------------

pub export fn ObReferenceObjectByHandle(
    handle: HANDLE,
    desired_access: u32,
    object_type: ?*anyopaque,
    access_mode: i8,
    object: ?*?*anyopaque,
    handle_info: ?*anyopaque,
) callconv(win_cc) NTSTATUS {
    _ = desired_access;
    _ = object_type;
    _ = access_mode;
    _ = handle_info;
    if (handle == 0) return core.STATUS_INVALID_HANDLE;
    const out = object orelse return core.STATUS_INVALID_PARAMETER;
    const ptr: *anyopaque = @ptrFromInt(handle);
    _ = core.obReferenceObject(ptr);
    out.* = ptr;
    return core.STATUS_SUCCESS;
}

pub export fn ObReferenceObjectByPointer(
    object: ?*anyopaque,
    desired_access: u32,
    object_type: ?*anyopaque,
    access_mode: i8,
) callconv(win_cc) NTSTATUS {
    _ = desired_access;
    _ = object_type;
    _ = access_mode;
    const p = object orelse return core.STATUS_INVALID_PARAMETER;
    _ = core.obReferenceObject(p);
    return core.STATUS_SUCCESS;
}

pub export fn ObfReferenceObject(object: ?*anyopaque) callconv(win_cc) i32 {
    return core.obReferenceObject(object);
}

pub export fn ObfDereferenceObject(object: ?*anyopaque) callconv(win_cc) i32 {
    return core.obDereferenceObject(object);
}

pub export fn ObDereferenceObject(object: ?*anyopaque) callconv(win_cc) void {
    _ = core.obDereferenceObject(object);
}

pub export fn PsCreateSystemThread(
    thread_handle: ?*HANDLE,
    desired_access: u32,
    object_attributes: ?*const OBJECT_ATTRIBUTES,
    process_handle: HANDLE,
    client_id: ?*core.CLIENT_ID,
    start_routine: ?*const fn (?*anyopaque) callconv(win_cc) void,
    start_context: ?*anyopaque,
) callconv(win_cc) NTSTATUS {
    _ = desired_access;
    _ = object_attributes;
    _ = process_handle;
    const out = thread_handle orelse return core.STATUS_INVALID_PARAMETER;
    const h = g_next_sys_thread_handle.fetchAdd(4, .monotonic);
    out.* = h;
    if (client_id) |cid| {
        cid.unique_process = 4;
        cid.unique_thread = h;
    }
    if (start_routine) |cb| {
        cb(start_context);
    }
    return core.STATUS_SUCCESS;
}

pub export fn PsTerminateSystemThread(exit_status: NTSTATUS) callconv(win_cc) NTSTATUS {
    return exit_status;
}

pub export fn PsGetCurrentProcessId() callconv(win_cc) HANDLE {
    return 4; // System process PID
}

pub export fn PsGetCurrentThreadId() callconv(win_cc) HANDLE {
    return 0x1004;
}

pub export fn PsGetVersion(
    major_version: ?*u32,
    minor_version: ?*u32,
    build_number: ?*u32,
    csd_version: ?*UNICODE_STRING,
) callconv(win_cc) u8 {
    if (major_version) |m| m.* = 10;
    if (minor_version) |m| m.* = 0;
    if (build_number) |b| b.* = 19045;
    if (csd_version) |c| c.length = 0;
    return 0; // Free build (non-checked)
}

pub export fn PsLookupProcessByProcessId(process_id: HANDLE, process: ?*?*anyopaque) callconv(win_cc) NTSTATUS {
    if (process_id == 0) return core.STATUS_INVALID_PARAMETER;
    const out = process orelse return core.STATUS_INVALID_PARAMETER;
    out.* = @ptrCast(&g_current_process_sentinel);
    _ = core.obReferenceObject(out.*);
    return core.STATUS_SUCCESS;
}

pub export fn PsLookupThreadByThreadId(thread_id: HANDLE, thread: ?*?*anyopaque) callconv(win_cc) NTSTATUS {
    if (thread_id == 0) return core.STATUS_INVALID_PARAMETER;
    const out = thread orelse return core.STATUS_INVALID_PARAMETER;
    out.* = @ptrCast(&g_current_thread_sentinel);
    _ = core.obReferenceObject(out.*);
    return core.STATUS_SUCCESS;
}

pub export fn PsSetCreateProcessNotifyRoutine(notify_routine: ?*const anyopaque, remove: u8) callconv(win_cc) NTSTATUS {
    if (notify_routine == null) return core.STATUS_INVALID_PARAMETER;
    if (remove == 0) {
        _ = g_proc_notify_count.fetchAdd(1, .monotonic);
    } else if (g_proc_notify_count.load(.acquire) > 0) {
        _ = g_proc_notify_count.fetchSub(1, .monotonic);
    }
    return core.STATUS_SUCCESS;
}

pub export fn PsSetCreateThreadNotifyRoutine(notify_routine: ?*const anyopaque) callconv(win_cc) NTSTATUS {
    if (notify_routine == null) return core.STATUS_INVALID_PARAMETER;
    _ = g_thread_notify_count.fetchAdd(1, .monotonic);
    return core.STATUS_SUCCESS;
}

pub export fn PsSetLoadImageNotifyRoutine(notify_routine: ?*const anyopaque) callconv(win_cc) NTSTATUS {
    if (notify_routine == null) return core.STATUS_INVALID_PARAMETER;
    _ = g_image_notify_count.fetchAdd(1, .monotonic);
    return core.STATUS_SUCCESS;
}

pub export fn SeSinglePrivilegeCheck(privilege_value: LARGE_INTEGER, previous_mode: i8) callconv(win_cc) u8 {
    _ = privilege_value;
    _ = previous_mode;
    return 1;
}

pub export fn SeCaptureSubjectContext(subject_context: ?*SECURITY_SUBJECT_CONTEXT) callconv(win_cc) void {
    if (subject_context) |sc| {
        sc.* = .{
            .client_token = null,
            .impersonation_level = 2,
            .primary_token = @ptrCast(&g_current_process_sentinel),
            .process_audit_id = @ptrFromInt(4),
        };
    }
}

pub export fn SeReleaseSubjectContext(subject_context: ?*SECURITY_SUBJECT_CONTEXT) callconv(win_cc) void {
    if (subject_context) |sc| {
        sc.* = .{};
    }
}

pub export fn PoStartNextPowerIrp(irp: ?*IRP) callconv(win_cc) void {
    _ = irp;
}

pub export fn PoCallDriver(device_object: ?*DEVICE_OBJECT, irp: ?*IRP) callconv(win_cc) NTSTATUS {
    return core.ioCallDriver(device_object, irp);
}

pub export fn PoSetPowerState(device_object: ?*DEVICE_OBJECT, power_type: u32, state: u32) callconv(win_cc) u32 {
    _ = device_object;
    _ = power_type;
    return state;
}

pub export fn PoRequestPowerIrp(
    device_object: ?*DEVICE_OBJECT,
    minor_function: u8,
    power_state: u32,
    completion_function: ?*const anyopaque,
    context: ?*anyopaque,
    irp_out: ?*?*IRP,
) callconv(win_cc) NTSTATUS {
    _ = power_state;
    _ = completion_function;
    _ = context;
    const dev = device_object orelse return core.STATUS_INVALID_PARAMETER;
    const irp = core.ioAllocateIrp(dev.stack_size, 0) orelse return core.STATUS_INSUFFICIENT_RESOURCES;
    if (core.ioGetNextIrpStackLocation(irp)) |loc| {
        loc.major_function = core.IRP_MJ_POWER;
        loc.minor_function = minor_function;
    }
    if (irp_out) |out| out.* = irp;
    return core.STATUS_PENDING;
}

// ---------------------------------------------------------------------------
// Rtl*, Zw*, Dbg* — Runtime Library, Registry/File Syscalls, Debug Exports (30)
// ---------------------------------------------------------------------------

pub export fn RtlInitUnicodeString(dest: ?*UNICODE_STRING, source: ?[*:0]const u16) callconv(win_cc) void {
    const d = dest orelse return;
    if (source) |src| {
        const len = @min(common.utf16.lenW(src), 32766);
        d.length = @intCast(len * 2);
        d.maximum_length = @intCast((len + 1) * 2);
        d.buffer = @constCast(src);
    } else {
        d.* = .{};
    }
}

pub export fn RtlInitAnsiString(dest: ?*ANSI_STRING, source: ?[*:0]const u8) callconv(win_cc) void {
    const d = dest orelse return;
    if (source) |src| {
        const len = @min(common.utf16.lenA(src), 65534);
        d.length = @intCast(len);
        d.maximum_length = @intCast(len + 1);
        d.buffer = @constCast(src);
    } else {
        d.* = .{};
    }
}

pub export fn RtlCopyUnicodeString(dest: ?*UNICODE_STRING, source: ?*const UNICODE_STRING) callconv(win_cc) void {
    const d = dest orelse return;
    const s = source orelse {
        d.length = 0;
        return;
    };
    const dbuf = d.buffer orelse return;
    const sbuf = s.buffer orelse {
        d.length = 0;
        return;
    };
    const max_chars: usize = @intCast(d.maximum_length / 2);
    const src_chars: usize = @intCast(s.length / 2);
    const n: usize = @min(src_chars, max_chars);
    for (0..n) |i| dbuf[i] = sbuf[i];
    d.length = @intCast(n * 2);
    if (n < max_chars) dbuf[n] = 0;
}

pub export fn RtlCompareUnicodeString(
    a: ?*const UNICODE_STRING,
    b: ?*const UNICODE_STRING,
    case_insensitive: u8,
) callconv(win_cc) i32 {
    const sa = a orelse return if (b == null) 0 else -1;
    const sb = b orelse return 1;
    const la: usize = @intCast(sa.length / 2);
    const lb: usize = @intCast(sb.length / 2);
    const n: usize = @min(la, lb);
    const ba = sa.buffer;
    const bb = sb.buffer;
    if (ba != null and bb != null) {
        for (0..n) |i| {
            var ca = ba.?[i];
            var cb = bb.?[i];
            if (case_insensitive != 0) {
                if (ca >= 'A' and ca <= 'Z') ca += ('a' - 'A');
                if (cb >= 'A' and cb <= 'Z') cb += ('a' - 'A');
            }
            if (ca != cb) return if (ca < cb) -1 else 1;
        }
    }
    if (la < lb) return -1;
    if (la > lb) return 1;
    return 0;
}

pub export fn RtlEqualUnicodeString(
    a: ?*const UNICODE_STRING,
    b: ?*const UNICODE_STRING,
    case_insensitive: u8,
) callconv(win_cc) u8 {
    return if (RtlCompareUnicodeString(a, b, case_insensitive) == 0) 1 else 0;
}

pub export fn RtlFreeUnicodeString(str: ?*UNICODE_STRING) callconv(win_cc) void {
    const s = str orelse return;
    if (s.buffer) |buf| {
        core.exFreePoolWithTag(@ptrCast(buf), 0);
    }
    s.* = .{};
}

pub export fn RtlAnsiStringToUnicodeString(
    dest: ?*UNICODE_STRING,
    src: ?*const ANSI_STRING,
    allocate_destination: u8,
) callconv(win_cc) NTSTATUS {
    const d = dest orelse return core.STATUS_INVALID_PARAMETER;
    const s = src orelse return core.STATUS_INVALID_PARAMETER;
    const slen: usize = @intCast(s.length);
    const needed_bytes: usize = (slen + 1) * 2;

    if (allocate_destination != 0) {
        const raw = core.exAllocatePoolWithTag(1, needed_bytes, 0x7453_7452) orelse return core.STATUS_NO_MEMORY;
        d.buffer = @ptrCast(@alignCast(raw));
        d.maximum_length = @intCast(needed_bytes);
    } else if (d.buffer == null or d.maximum_length < needed_bytes) {
        return core.STATUS_BUFFER_OVERFLOW;
    }

    const dst = d.buffer.?;
    if (s.buffer) |sbuf| {
        for (0..slen) |i| dst[i] = sbuf[i];
    }
    dst[slen] = 0;
    d.length = @intCast(slen * 2);
    return core.STATUS_SUCCESS;
}

pub export fn RtlUnicodeStringToAnsiString(
    dest: ?*ANSI_STRING,
    src: ?*const UNICODE_STRING,
    allocate_destination: u8,
) callconv(win_cc) NTSTATUS {
    const d = dest orelse return core.STATUS_INVALID_PARAMETER;
    const s = src orelse return core.STATUS_INVALID_PARAMETER;
    const slen: usize = @intCast(s.length / 2);
    const needed_bytes: usize = slen + 1;

    if (allocate_destination != 0) {
        const raw = core.exAllocatePoolWithTag(1, needed_bytes, 0x7453_7452) orelse return core.STATUS_NO_MEMORY;
        d.buffer = @ptrCast(raw);
        d.maximum_length = @intCast(needed_bytes);
    } else if (d.buffer == null or d.maximum_length < needed_bytes) {
        return core.STATUS_BUFFER_OVERFLOW;
    }

    const dst = d.buffer.?;
    if (s.buffer) |sbuf| {
        for (0..slen) |i| dst[i] = if (sbuf[i] < 0x80) @truncate(sbuf[i]) else '?';
    }
    dst[slen] = 0;
    d.length = @intCast(slen);
    return core.STATUS_SUCCESS;
}

pub export fn RtlZeroMemory(dst: ?[*]u8, len: usize) callconv(win_cc) void {
    const d = dst orelse return;
    for (0..len) |i| d[i] = 0;
}

pub export fn RtlCopyMemory(dst: ?[*]u8, src: ?[*]const u8, len: usize) callconv(win_cc) void {
    const d = dst orelse return;
    const s = src orelse return;
    for (0..len) |i| d[i] = s[i];
}

pub export fn RtlMoveMemory(dst: ?[*]u8, src: ?[*]const u8, len: usize) callconv(win_cc) void {
    const d = dst orelse return;
    const s = src orelse return;
    const d_addr = @intFromPtr(d);
    const s_addr = @intFromPtr(s);
    if (d_addr < s_addr or d_addr >= s_addr + len) {
        for (0..len) |i| d[i] = s[i];
    } else {
        var i = len;
        while (i > 0) {
            i -= 1;
            d[i] = s[i];
        }
    }
}

pub export fn RtlFillMemory(dst: ?[*]u8, len: usize, fill: u8) callconv(win_cc) void {
    const d = dst orelse return;
    for (0..len) |i| d[i] = fill;
}

pub export fn RtlCompareMemory(a: ?[*]const u8, b: ?[*]const u8, len: usize) callconv(win_cc) usize {
    const pa = a orelse return 0;
    const pb = b orelse return 0;
    var i: usize = 0;
    while (i < len and pa[i] == pb[i]) : (i += 1) {}
    return i;
}

pub export fn RtlGetVersion(info: ?*RTL_OSVERSIONINFOW) callconv(win_cc) NTSTATUS {
    const out = info orelse return core.STATUS_INVALID_PARAMETER;
    if (out.dwOSVersionInfoSize < @sizeOf(RTL_OSVERSIONINFOW)) return core.STATUS_INVALID_PARAMETER;
    out.dwMajorVersion = 10;
    out.dwMinorVersion = 0;
    out.dwBuildNumber = 19045;
    out.dwPlatformId = 2;
    out.szCSDVersion = @splat(0);
    return core.STATUS_SUCCESS;
}

pub export fn RtlVerifyVersionInfo(
    version_info: ?*const RTL_OSVERSIONINFOEXW,
    type_mask: u32,
    condition_mask: u64,
) callconv(win_cc) NTSTATUS {
    _ = condition_mask;
    const vi = version_info orelse return core.STATUS_INVALID_PARAMETER;
    if ((type_mask & 0x02) != 0 and vi.dwMajorVersion > 10) return core.STATUS_UNSUCCESSFUL;
    return core.STATUS_SUCCESS;
}

pub export fn RtlNtStatusToDosError(status: NTSTATUS) callconv(win_cc) u32 {
    return switch (status) {
        core.STATUS_SUCCESS => abi.ERROR_SUCCESS,
        core.STATUS_INVALID_HANDLE => abi.ERROR_INVALID_HANDLE,
        core.STATUS_INVALID_PARAMETER => abi.ERROR_INVALID_PARAMETER,
        core.STATUS_NO_MEMORY, core.STATUS_INSUFFICIENT_RESOURCES => abi.ERROR_NOT_ENOUGH_MEMORY,
        core.STATUS_ACCESS_DENIED => abi.ERROR_ACCESS_DENIED,
        core.STATUS_BUFFER_TOO_SMALL, core.STATUS_BUFFER_OVERFLOW => abi.ERROR_INSUFFICIENT_BUFFER,
        core.STATUS_OBJECT_NAME_NOT_FOUND, core.STATUS_OBJECT_PATH_NOT_FOUND => abi.ERROR_FILE_NOT_FOUND,
        core.STATUS_NOT_IMPLEMENTED => abi.ERROR_CALL_NOT_IMPLEMENTED,
        core.STATUS_NOT_SUPPORTED => abi.ERROR_NOT_SUPPORTED,
        else => 317,
    };
}

pub export fn RtlQueryRegistryValues(
    relative_to: u32,
    path: ?[*:0]const u16,
    query_table: ?*anyopaque,
    context: ?*anyopaque,
    environment: ?*anyopaque,
) callconv(win_cc) NTSTATUS {
    _ = relative_to;
    _ = path;
    _ = query_table;
    _ = context;
    _ = environment;
    return core.STATUS_SUCCESS;
}

pub export fn RtlWriteRegistryValue(
    relative_to: u32,
    path: ?[*:0]const u16,
    value_name: ?[*:0]const u16,
    value_type: u32,
    value_data: ?[*]const u8,
    value_length: u32,
) callconv(win_cc) NTSTATUS {
    _ = relative_to;
    const p = path orelse return core.STATUS_INVALID_PARAMETER;
    const vn = value_name orelse return core.STATUS_INVALID_PARAMETER;
    var key_us: UNICODE_STRING = .{};
    var val_us: UNICODE_STRING = .{};
    RtlInitUnicodeString(&key_us, p);
    RtlInitUnicodeString(&val_us, vn);
    var kh: HANDLE = 0;
    const st = core.zwCreateOrOpenKey(&kh, &key_us, true);
    if (st != core.STATUS_SUCCESS) return st;
    return core.zwSetValueKey(kh, &val_us, value_type, value_data, value_length);
}

pub export fn ZwClose(handle: HANDLE) callconv(win_cc) NTSTATUS {
    return core.zwClose(handle);
}

pub export fn ZwOpenKey(
    key_handle: ?*HANDLE,
    desired_access: u32,
    object_attributes: ?*const OBJECT_ATTRIBUTES,
) callconv(win_cc) NTSTATUS {
    _ = desired_access;
    const out = key_handle orelse return core.STATUS_INVALID_PARAMETER;
    const oa = object_attributes orelse return core.STATUS_INVALID_PARAMETER;
    return core.zwCreateOrOpenKey(out, oa.object_name, false);
}

pub export fn ZwCreateKey(
    key_handle: ?*HANDLE,
    desired_access: u32,
    object_attributes: ?*const OBJECT_ATTRIBUTES,
    title_index: u32,
    class_name: ?*const UNICODE_STRING,
    create_options: u32,
    disposition: ?*u32,
) callconv(win_cc) NTSTATUS {
    _ = desired_access;
    _ = title_index;
    _ = class_name;
    _ = create_options;
    const out = key_handle orelse return core.STATUS_INVALID_PARAMETER;
    const oa = object_attributes orelse return core.STATUS_INVALID_PARAMETER;
    const st = core.zwCreateOrOpenKey(out, oa.object_name, true);
    if (st == core.STATUS_SUCCESS) {
        if (disposition) |d| d.* = 1; // REG_CREATED_NEW_KEY
    }
    return st;
}

pub export fn ZwQueryValueKey(
    key_handle: HANDLE,
    value_name: ?*const UNICODE_STRING,
    key_value_info_class: u32,
    key_value_info: ?[*]u8,
    length: u32,
    result_length: ?*u32,
) callconv(win_cc) NTSTATUS {
    const vn = value_name orelse return core.STATUS_INVALID_PARAMETER;
    const rl = result_length orelse return core.STATUS_INVALID_PARAMETER;
    return core.zwQueryValueKey(key_handle, vn, key_value_info_class, key_value_info, length, rl);
}

pub export fn ZwSetValueKey(
    key_handle: HANDLE,
    value_name: ?*const UNICODE_STRING,
    title_index: u32,
    value_type: u32,
    data: ?[*]const u8,
    data_size: u32,
) callconv(win_cc) NTSTATUS {
    _ = title_index;
    const vn = value_name orelse return core.STATUS_INVALID_PARAMETER;
    return core.zwSetValueKey(key_handle, vn, value_type, data, data_size);
}

pub export fn ZwCreateFile(
    file_handle: ?*HANDLE,
    desired_access: u32,
    object_attributes: ?*const OBJECT_ATTRIBUTES,
    io_status_block: ?*IO_STATUS_BLOCK,
    allocation_size: ?*const LARGE_INTEGER,
    file_attributes: u32,
    share_access: u32,
    create_disposition: u32,
    create_options: u32,
    ea_buffer: ?*anyopaque,
    ea_length: u32,
) callconv(win_cc) NTSTATUS {
    _ = desired_access;
    _ = allocation_size;
    _ = file_attributes;
    _ = share_access;
    _ = create_disposition;
    _ = create_options;
    _ = ea_buffer;
    _ = ea_length;
    const out = file_handle orelse return core.STATUS_INVALID_PARAMETER;
    const name = if (object_attributes) |oa| oa.object_name else null;
    const st = core.zwCreateFile(out, name);
    if (io_status_block) |sb| sb.* = .{ .status = st, .information = 1 };
    return st;
}

pub export fn ZwReadFile(
    file_handle: HANDLE,
    event: HANDLE,
    apc_routine: ?*const anyopaque,
    apc_context: ?*anyopaque,
    io_status_block: ?*IO_STATUS_BLOCK,
    buffer: ?[*]u8,
    length: u32,
    byte_offset: ?*const LARGE_INTEGER,
    key: ?*const u32,
) callconv(win_cc) NTSTATUS {
    _ = event;
    _ = apc_routine;
    _ = apc_context;
    _ = byte_offset;
    _ = key;
    return core.zwReadFile(file_handle, buffer, length, io_status_block);
}

pub export fn ZwWriteFile(
    file_handle: HANDLE,
    event: HANDLE,
    apc_routine: ?*const anyopaque,
    apc_context: ?*anyopaque,
    io_status_block: ?*IO_STATUS_BLOCK,
    buffer: ?[*]const u8,
    length: u32,
    byte_offset: ?*const LARGE_INTEGER,
    key: ?*const u32,
) callconv(win_cc) NTSTATUS {
    _ = event;
    _ = apc_routine;
    _ = apc_context;
    _ = byte_offset;
    _ = key;
    return core.zwWriteFile(file_handle, buffer, length, io_status_block);
}

pub export fn ZwQuerySystemInformation(
    system_info_class: u32,
    system_info: ?[*]u8,
    system_info_length: u32,
    return_length: ?*u32,
) callconv(win_cc) NTSTATUS {
    _ = system_info_class;
    const needed: u32 = 44;
    if (return_length) |rl| rl.* = needed;
    if (system_info == null or system_info_length < needed) return core.STATUS_INFO_LENGTH_MISMATCH;
    const out = system_info.?;
    for (0..needed) |i| out[i] = 0;
    std.mem.writeInt(u32, out[8..12], 4096, .little); // PageSize = 4096
    out[40] = 4; // NumberOfProcessors = 4
    return core.STATUS_SUCCESS;
}

pub export fn DbgPrint(fmt: ?[*:0]const u8) callconv(win_cc) u32 {
    _ = g_dbg_print_count.fetchAdd(1, .monotonic);
    if (fmt) |msg| {
        const len = common.utf16.lenA(msg);
        const n: usize = @min(len, g_last_dbg_buf.len - 1);
        for (0..n) |i| g_last_dbg_buf[i] = msg[i];
        g_last_dbg_buf[n] = 0;
    }
    return 0;
}

pub export fn DbgPrintEx(component_id: u32, level: u32, fmt: ?[*:0]const u8) callconv(win_cc) u32 {
    _ = component_id;
    _ = level;
    return DbgPrint(fmt);
}

pub export fn vDbgPrintEx(
    component_id: u32,
    level: u32,
    fmt: ?[*:0]const u8,
    arglist: ?*anyopaque,
) callconv(win_cc) u32 {
    _ = arglist;
    return DbgPrintEx(component_id, level, fmt);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

var test_cb_fired: u32 = 0;

fn testCallbackFn(ctx: ?*anyopaque, arg1: ?*anyopaque, arg2: ?*anyopaque) callconv(win_cc) void {
    _ = ctx;
    _ = arg1;
    _ = arg2;
    test_cb_fired += 1;
}

fn testWorkItemFn(dev: ?*DEVICE_OBJECT, ctx: ?*anyopaque) callconv(win_cc) void {
    _ = dev;
    if (ctx) |c| {
        const counter: *u32 = @ptrCast(@alignCast(c));
        counter.* += 1;
    }
}

test "ntoskrnl Io, Ex, Ke, Mm, Ob, Ps, Rtl, Zw, and Dbg exports" {
    // Executive pool, resource, callback, UUID
    const blk = ExAllocatePool2(0, 128, 0x5453_5456).?;
    ExFreePoolWithTag(blk, 0x5453_5456);

    var res: ERESOURCE = .{};
    try std.testing.expectEqual(core.STATUS_SUCCESS, ExInitializeResourceLite(&res));
    try std.testing.expectEqual(@as(u8, 1), ExAcquireResourceExclusiveLite(&res, 1));
    ExReleaseResourceLite(&res);
    try std.testing.expectEqual(core.STATUS_SUCCESS, ExDeleteResourceLite(&res));

    var cb_obj: ?*CALLBACK_OBJECT = null;
    try std.testing.expectEqual(core.STATUS_SUCCESS, ExCreateCallback(&cb_obj, null, 1, 1));
    const reg = ExRegisterCallback(cb_obj, &testCallbackFn, null).?;
    ExNotifyCallback(cb_obj, null, null);
    try std.testing.expectEqual(@as(u32, 1), test_cb_fired);
    ExUnregisterCallback(reg);

    var uuid1: abi.Guid = undefined;
    var uuid2: abi.Guid = undefined;
    try std.testing.expectEqual(core.STATUS_SUCCESS, ExUuidCreate(&uuid1));
    try std.testing.expectEqual(core.STATUS_SUCCESS, ExUuidCreate(&uuid2));
    try std.testing.expect(!uuid1.eql(uuid2));

    // Work item & device interface
    const wi = IoAllocateWorkItem(null).?;
    var wi_hits: u32 = 0;
    IoQueueWorkItem(wi, &testWorkItemFn, 0, &wi_hits);
    try std.testing.expectEqual(@as(u32, 1), wi_hits);
    IoFreeWorkItem(wi);

    var iface_sym: UNICODE_STRING = .{};
    try std.testing.expectEqual(core.STATUS_SUCCESS, IoRegisterDeviceInterface(null, &abi.IID_IUnknown, null, &iface_sym));
    try std.testing.expectEqual(core.STATUS_SUCCESS, IoSetDeviceInterfaceState(&iface_sym, 1));
    RtlFreeUnicodeString(&iface_sym);

    // Ke timer & wait
    var timer: KTIMER = .{};
    KeInitializeTimer(&timer);
    _ = KeSetTimer(&timer, .{ .quad_part = -1000 }, null);
    try std.testing.expectEqual(core.STATUS_WAIT_0, KeWaitForSingleObject(&timer, 0, 0, 0, null));
    _ = KeCancelTimer(&timer);

    // MmGetSystemRoutineAddress & IO space
    const fn_name = [_:0]u16{ 'R', 't', 'l', 'G', 'e', 't', 'V', 'e', 'r', 's', 'i', 'o', 'n' };
    var fn_us: UNICODE_STRING = .{};
    RtlInitUnicodeString(&fn_us, &fn_name);
    try std.testing.expect(MmGetSystemRoutineAddress(&fn_us) != null);

    const mapped = MmMapIoSpace(.{ .quad_part = 0xFED0_0000 }, 256, 0).?;
    try std.testing.expectEqual(@as(u8, 1), MmIsAddressValid(mapped));
    MmUnmapIoSpace(mapped, 256);

    // Rtl string conversions, version, and Zw file I/O
    const ansi_lit = "GoingMerry";
    var ansi_str = ANSI_STRING{ .length = ansi_lit.len, .maximum_length = ansi_lit.len + 1, .buffer = @constCast(ansi_lit.ptr) };
    var uni_str: UNICODE_STRING = .{};
    try std.testing.expectEqual(core.STATUS_SUCCESS, RtlAnsiStringToUnicodeString(&uni_str, &ansi_str, 1));
    try std.testing.expectEqual(@as(u16, ansi_lit.len * 2), uni_str.length);
    RtlFreeUnicodeString(&uni_str);

    var ver: RTL_OSVERSIONINFOW = .{};
    try std.testing.expectEqual(core.STATUS_SUCCESS, RtlGetVersion(&ver));
    try std.testing.expectEqual(@as(u32, 19045), ver.dwBuildNumber);

    var fh: HANDLE = 0;
    var iosb: IO_STATUS_BLOCK = .{};
    try std.testing.expectEqual(core.STATUS_SUCCESS, ZwCreateFile(&fh, 0, null, &iosb, null, 0, 0, 0, 0, null, 0));
    const payload = "VodkaKernelOK";
    try std.testing.expectEqual(core.STATUS_SUCCESS, ZwWriteFile(fh, 0, null, null, &iosb, payload.ptr, payload.len, null, null));
    var read_buf: [32]u8 = @splat(0);
    try std.testing.expectEqual(core.STATUS_SUCCESS, ZwReadFile(fh, 0, null, null, &iosb, &read_buf, payload.len, null, null));
    try std.testing.expectEqualStrings(payload, read_buf[0..payload.len]);
    try std.testing.expectEqual(core.STATUS_SUCCESS, ZwClose(fh));

    // DbgPrint
    try std.testing.expectEqual(@as(u32, 0), DbgPrint("ntoskrnl self-test complete"));
}
