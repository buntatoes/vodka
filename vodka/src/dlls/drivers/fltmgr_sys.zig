// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows kernel Filter Manager driver (fltmgr.sys).
// Implements in-memory minifilter registration, reference-counted contexts,
// volume/instance context attachment, file name parsing, virtual file I/O,
// communication ports, push locks, and aligned tagged pool allocation.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// ABI Types & Constants
// ---------------------------------------------------------------------------
pub const FLT_VOLUME_CONTEXT: u16 = 0x0001;
pub const FLT_INSTANCE_CONTEXT: u16 = 0x0002;
pub const FLT_FILE_CONTEXT: u16 = 0x0004;
pub const FLT_STREAM_CONTEXT: u16 = 0x0008;
pub const FLT_STREAMHANDLE_CONTEXT: u16 = 0x0010;

pub const FLT_REGISTRATION = extern struct {
    size: u16 = @sizeOf(FLT_REGISTRATION),
    version: u16 = 0x0203,
    flags: u32 = 0,
    context_registration: ?*const anyopaque = null,
    operation_registration: ?*const anyopaque = null,
    filter_unload_callback: ?*const anyopaque = null,
    instance_setup_callback: ?*const anyopaque = null,
    instance_query_teardown_callback: ?*const anyopaque = null,
    instance_teardown_start_callback: ?*const anyopaque = null,
    instance_teardown_complete_callback: ?*const anyopaque = null,
};

pub const FLT_FILE_NAME_INFORMATION = extern struct {
    size: u16 = @sizeOf(FLT_FILE_NAME_INFORMATION),
    names_parsed: u16 = 0,
    format: u32 = 0,
    name: drv.UNICODE_STRING = .{},
    volume: drv.UNICODE_STRING = .{},
    share: drv.UNICODE_STRING = .{},
    extension: drv.UNICODE_STRING = .{},
    stream: drv.UNICODE_STRING = .{},
    final_component: drv.UNICODE_STRING = .{},
    parent_dir: drv.UNICODE_STRING = .{},
};

// ---------------------------------------------------------------------------
// Internal Registries
// ---------------------------------------------------------------------------
const MAX_FILTERS: usize = 32;
const MAX_CONTEXTS: usize = 64;
const MAX_PORTS: usize = 32;
const MAX_FILES: usize = 32;
const MAX_FILE_DATA: usize = 512;
const MAX_VOLUMES: usize = 4;
const MAX_NAME_INFOS: usize = 32;

const FilterEntry = struct {
    in_use: bool = false,
    filtering: bool = false,
    ref_count: i32 = 1,
    driver: ?*anyopaque = null,
    flags: u32 = 0,
    version: u16 = 0,
};

const ContextEntry = struct {
    in_use: bool = false,
    context_type: u16 = 0,
    ref_count: i32 = 0,
    size: usize = 0,
    owner_filter: ?*anyopaque = null,
    attached_target: ?*anyopaque = null,
    data: [256]u8 align(16) = @splat(0),
};

const CommPortEntry = struct {
    in_use: bool = false,
    closed: bool = false,
    filter: ?*anyopaque = null,
    name_len: usize = 0,
    name: [64]u16 = @splat(0),
    messages_sent: u32 = 0,
    last_msg_len: u32 = 0,
};

const VirtualFileEntry = struct {
    in_use: bool = false,
    path_len: usize = 0,
    path: [128]u16 = @splat(0),
    data_len: usize = 0,
    data: [MAX_FILE_DATA]u8 = @splat(0),
};

const NameInfoSlot = struct {
    in_use: bool = false,
    ref_count: i32 = 0,
    info: FLT_FILE_NAME_INFORMATION = .{},
    buf: [128]u16 = @splat(0),
};

var g_lock: drv.SpinLock = .{};
var g_filters: [MAX_FILTERS]FilterEntry = @splat(.{});
var g_contexts: [MAX_CONTEXTS]ContextEntry = @splat(.{});
var g_ports: [MAX_PORTS]CommPortEntry = @splat(.{});
var g_files: [MAX_FILES]VirtualFileEntry = @splat(.{});
var g_name_infos: [MAX_NAME_INFOS]NameInfoSlot = @splat(.{});
var g_pool: drv.FixedPool(4096, 32) = .{};

// Synthetic volume handles: HarddiskVolume1 (C:) and VodkaUnixRoot (Z:)
var g_volumes: [MAX_VOLUMES]u32 = .{ 0x564F4C01, 0x564F4C02, 0, 0 };
const g_volume_count: usize = 2;

// Synthetic default security descriptor
var g_default_sd: [32]u8 align(8) = .{
    0x01, 0x00, 0x04, 0x80, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x14, 0x00, 0x00, 0x00, 0x02, 0x00, 0x08, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};

fn findContextByDataPtr(ptr: ?*anyopaque) ?*ContextEntry {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    for (&g_contexts) |*ctx| {
        if (ctx.in_use and @intFromPtr(&ctx.data[0]) == addr) return ctx;
    }
    return null;
}

fn findFilterByPtr(ptr: ?*anyopaque) ?*FilterEntry {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    for (&g_filters) |*f| {
        if (f.in_use and @intFromPtr(f) == addr) return f;
    }
    return null;
}

fn findPortByPtr(ptr: ?*anyopaque) ?*CommPortEntry {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    for (&g_ports) |*port| {
        if (port.in_use and @intFromPtr(port) == addr) return port;
    }
    return null;
}

fn findFileByHandle(handle: ?*anyopaque) ?*VirtualFileEntry {
    const h = handle orelse return null;
    const raw = @intFromPtr(h);
    if (raw < 0x46490001) return null;
    const idx = raw - 0x46490001;
    if (idx >= MAX_FILES) return null;
    if (!g_files[idx].in_use) return null;
    return &g_files[idx];
}

// ---------------------------------------------------------------------------
// Exported Driver Entry & Filter Manager API (38 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn DllInitialize(_: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn DllUnload() callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn FltRegisterFilter(
    driver: ?*anyopaque,
    registration: ?*const FLT_REGISTRATION,
    ret_filter: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const reg = registration orelse return drv.STATUS_INVALID_PARAMETER;
    const out = ret_filter orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_filters) |*f| {
        if (!f.in_use) {
            f.* = .{
                .in_use = true,
                .filtering = false,
                .ref_count = 1,
                .driver = driver,
                .flags = reg.flags,
                .version = reg.version,
            };
            out.* = @ptrCast(f);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn FltUnregisterFilter(filter: ?*anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findFilterByPtr(filter)) |f| {
        f.filtering = false;
        f.in_use = false;
        f.ref_count = 0;
    }
}

pub export fn FltStartFiltering(filter: ?*anyopaque) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const f = findFilterByPtr(filter) orelse return drv.STATUS_INVALID_HANDLE;
    f.filtering = true;
    return drv.STATUS_SUCCESS;
}

pub export fn FltAllocateContext(
    filter: ?*anyopaque,
    context_type: u16,
    context_size: usize,
    _: u32,
    returned_context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = returned_context orelse return drv.STATUS_INVALID_PARAMETER;
    if (context_size == 0 or context_size > 256) return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_contexts) |*ctx| {
        if (!ctx.in_use) {
            ctx.* = .{
                .in_use = true,
                .context_type = context_type,
                .ref_count = 1,
                .size = context_size,
                .owner_filter = filter,
                .attached_target = null,
            };
            out.* = @ptrCast(&ctx.data[0]);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn FltReferenceContext(context: ?*anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findContextByDataPtr(context)) |ctx| {
        ctx.ref_count += 1;
    }
}

pub export fn FltReleaseContext(context: ?*anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findContextByDataPtr(context)) |ctx| {
        ctx.ref_count -= 1;
        if (ctx.ref_count <= 0) {
            ctx.in_use = false;
            ctx.attached_target = null;
            ctx.ref_count = 0;
        }
    }
}

fn setTargetContext(target: ?*anyopaque, ctx_type: u16, set_operation: u32, new_ctx: ?*anyopaque, old_ctx_out: ?*?*anyopaque) i32 {
    const tgt = target orelse return drv.STATUS_INVALID_PARAMETER;
    const nptr = new_ctx orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const nc = findContextByDataPtr(nptr) orelse return drv.STATUS_INVALID_HANDLE;

    var existing: ?*ContextEntry = null;
    for (&g_contexts) |*c| {
        if (c.in_use and c.context_type == ctx_type and c.attached_target == tgt) {
            existing = c;
            break;
        }
    }
    if (existing) |old| {
        if (old_ctx_out) |out| {
            old.ref_count += 1;
            out.* = @ptrCast(&old.data[0]);
        }
        // FLT_SET_CONTEXT_KEEP_IF_EXISTS == 1
        if (set_operation == 1) {
            return drv.STATUS_OBJECT_NAME_COLLISION;
        }
        old.attached_target = null;
        old.ref_count -= 1;
        if (old.ref_count <= 0) old.in_use = false;
    } else if (old_ctx_out) |out| {
        out.* = null;
    }

    nc.context_type = ctx_type;
    nc.attached_target = tgt;
    nc.ref_count += 1;
    return drv.STATUS_SUCCESS;
}

fn getTargetContext(target: ?*anyopaque, ctx_type: u16, out_ctx: ?*?*anyopaque) i32 {
    const tgt = target orelse return drv.STATUS_INVALID_PARAMETER;
    const out = out_ctx orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_contexts) |*c| {
        if (c.in_use and c.context_type == ctx_type and c.attached_target == tgt) {
            c.ref_count += 1;
            out.* = @ptrCast(&c.data[0]);
            return drv.STATUS_SUCCESS;
        }
    }
    out.* = null;
    return drv.STATUS_NOT_FOUND;
}

pub export fn FltSetVolumeContext(
    volume: ?*anyopaque,
    set_operation: u32,
    new_context: ?*anyopaque,
    old_context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return setTargetContext(volume, FLT_VOLUME_CONTEXT, set_operation, new_context, old_context);
}

pub export fn FltGetVolumeContext(
    _: ?*anyopaque,
    volume: ?*anyopaque,
    context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return getTargetContext(volume, FLT_VOLUME_CONTEXT, context);
}

pub export fn FltSetInstanceContext(
    instance: ?*anyopaque,
    set_operation: u32,
    new_context: ?*anyopaque,
    old_context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return setTargetContext(instance, FLT_INSTANCE_CONTEXT, set_operation, new_context, old_context);
}

pub export fn FltGetInstanceContext(
    instance: ?*anyopaque,
    context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return getTargetContext(instance, FLT_INSTANCE_CONTEXT, context);
}

pub export fn FltGetFileNameInformation(
    _: ?*anyopaque,
    name_options: u32,
    file_name_info: ?*?*FLT_FILE_NAME_INFORMATION,
) callconv(win_cc) i32 {
    const out = file_name_info orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_name_infos) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .ref_count = 1 };
            const sample = "\\Device\\HarddiskVolume1\\Vodka\\minifilter.dat";
            const n = utf16.asciiToUtf16Buf(sample, &slot.buf);
            slot.info.size = @sizeOf(FLT_FILE_NAME_INFORMATION);
            slot.info.format = name_options & 0x00FF;
            slot.info.name = drv.UNICODE_STRING.fromSlice(&slot.buf, n);
            out.* = &slot.info;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn FltParseFileNameInformation(file_name_info: ?*FLT_FILE_NAME_INFORMATION) callconv(win_cc) i32 {
    const info = file_name_info orelse return drv.STATUS_INVALID_PARAMETER;
    const units = info.name.units();
    if (units.len == 0) return drv.STATUS_INVALID_PARAMETER;
    const base_ptr = info.name.buffer orelse return drv.STATUS_INVALID_PARAMETER;

    // Parse volume (\Device\<vol>), parent dir, final component, and extension.
    var slash_count: usize = 0;
    var vol_end: usize = 0;
    var last_slash: usize = 0;
    var last_dot: ?usize = null;

    for (units, 0..) |ch, idx| {
        if (ch == '\\') {
            slash_count += 1;
            if (slash_count == 3 and vol_end == 0) {
                vol_end = idx;
            }
            last_slash = idx;
            last_dot = null;
        } else if (ch == '.') {
            last_dot = idx;
        }
    }

    if (vol_end > 0) {
        info.volume = .{
            .length = @intCast(vol_end * 2),
            .maximum_length = @intCast(vol_end * 2),
            .buffer = base_ptr,
        };
    }
    if (last_slash >= vol_end and last_slash < units.len) {
        const parent_len: usize = (last_slash + 1) - vol_end;
        info.parent_dir = .{
            .length = @intCast(parent_len * 2),
            .maximum_length = @intCast(parent_len * 2),
            .buffer = base_ptr + vol_end,
        };
        const comp_start: usize = last_slash + 1;
        const comp_len: usize = units.len - comp_start;
        info.final_component = .{
            .length = @intCast(comp_len * 2),
            .maximum_length = @intCast(comp_len * 2),
            .buffer = base_ptr + comp_start,
        };
    }
    if (last_dot) |dot_idx| {
        if (dot_idx + 1 < units.len) {
            const ext_start: usize = dot_idx + 1;
            const ext_len: usize = units.len - ext_start;
            info.extension = .{
                .length = @intCast(ext_len * 2),
                .maximum_length = @intCast(ext_len * 2),
                .buffer = base_ptr + ext_start,
            };
        }
    }
    info.names_parsed = 0x000F;
    return drv.STATUS_SUCCESS;
}

pub export fn FltReleaseFileNameInformation(file_name_info: ?*FLT_FILE_NAME_INFORMATION) callconv(win_cc) void {
    const info = file_name_info orelse return;
    const addr = @intFromPtr(info);
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_name_infos) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.info) == addr) {
            slot.ref_count -= 1;
            if (slot.ref_count <= 0) {
                slot.in_use = false;
                slot.ref_count = 0;
            }
            return;
        }
    }
}

pub export fn FltCreateFile(
    _: ?*anyopaque,
    _: ?*anyopaque,
    file_handle: ?*?*anyopaque,
    _: u32,
    object_attributes: ?*drv.OBJECT_ATTRIBUTES,
    io_status_block: ?*drv.IO_STATUS_BLOCK,
    _: ?*i64,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    _: u32,
    _: u32,
) callconv(win_cc) i32 {
    return FltCreateFileEx(null, null, file_handle, null, 0, object_attributes, io_status_block, null, 0, 0, 0, 0, null, 0, 0);
}

pub export fn FltCreateFileEx(
    _: ?*anyopaque,
    _: ?*anyopaque,
    file_handle: ?*?*anyopaque,
    file_object: ?*?*anyopaque,
    _: u32,
    object_attributes: ?*drv.OBJECT_ATTRIBUTES,
    io_status_block: ?*drv.IO_STATUS_BLOCK,
    _: ?*i64,
    _: u32,
    _: u32,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    _: u32,
    _: u32,
) callconv(win_cc) i32 {
    const out_h = file_handle orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_files, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            if (object_attributes) |oa| {
                if (oa.object_name) |uname| {
                    const src = uname.units();
                    const n: usize = @min(src.len, slot.path.len);
                    for (0..n) |i| slot.path[i] = src[i];
                    slot.path_len = n;
                }
            }
            const h_val: usize = 0x46490001 + idx;
            out_h.* = @ptrFromInt(h_val);
            if (file_object) |fo| fo.* = @ptrCast(slot);
            if (io_status_block) |iosb| {
                iosb.u.status = drv.STATUS_SUCCESS;
                iosb.information = 1; // FILE_OPENED
            }
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn FltClose(file_handle: ?*anyopaque) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const f = findFileByHandle(file_handle) orelse return drv.STATUS_INVALID_HANDLE;
    f.in_use = false;
    f.data_len = 0;
    return drv.STATUS_SUCCESS;
}

pub export fn FltReadFile(
    _: ?*anyopaque,
    file_object: ?*anyopaque,
    byte_offset: ?*const i64,
    length: u32,
    buffer: ?[*]u8,
    _: u32,
    bytes_read: ?*u32,
    _: ?*const anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    const dst = buffer orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    var entry: ?*VirtualFileEntry = findFileByHandle(file_object);
    if (entry == null) {
        const addr = @intFromPtr(file_object orelse return drv.STATUS_INVALID_HANDLE);
        for (&g_files) |*slot| {
            if (slot.in_use and @intFromPtr(slot) == addr) {
                entry = slot;
                break;
            }
        }
    }
    const f = entry orelse return drv.STATUS_INVALID_HANDLE;
    const off: usize = if (byte_offset) |bo| (if (bo.* > 0) @intCast(bo.*) else 0) else 0;
    if (off >= f.data_len) {
        if (bytes_read) |br| br.* = 0;
        return drv.STATUS_END_OF_FILE;
    }
    const avail: usize = f.data_len - off;
    const n: usize = @min(avail, @as(usize, length));
    @memcpy(dst[0..n], f.data[off .. off + n]);
    if (bytes_read) |br| br.* = @intCast(n);
    return drv.STATUS_SUCCESS;
}

pub export fn FltWriteFile(
    _: ?*anyopaque,
    file_object: ?*anyopaque,
    byte_offset: ?*const i64,
    length: u32,
    buffer: ?[*]const u8,
    _: u32,
    bytes_written: ?*u32,
    _: ?*const anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    const src = buffer orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    var entry: ?*VirtualFileEntry = findFileByHandle(file_object);
    if (entry == null) {
        const addr = @intFromPtr(file_object orelse return drv.STATUS_INVALID_HANDLE);
        for (&g_files) |*slot| {
            if (slot.in_use and @intFromPtr(slot) == addr) {
                entry = slot;
                break;
            }
        }
    }
    const f = entry orelse return drv.STATUS_INVALID_HANDLE;
    const off: usize = if (byte_offset) |bo| (if (bo.* > 0) @intCast(bo.*) else 0) else 0;
    if (off >= MAX_FILE_DATA) return drv.STATUS_BUFFER_OVERFLOW;
    const cap: usize = MAX_FILE_DATA - off;
    const n: usize = @min(cap, @as(usize, length));
    @memcpy(f.data[off .. off + n], src[0..n]);
    if (off + n > f.data_len) f.data_len = off + n;
    if (bytes_written) |bw| bw.* = @intCast(n);
    return drv.STATUS_SUCCESS;
}

pub export fn FltQueryInformationFile(
    _: ?*anyopaque,
    file_object: ?*anyopaque,
    file_information: ?[*]u8,
    length: u32,
    _: u32,
    length_returned: ?*u32,
) callconv(win_cc) i32 {
    const dst = file_information orelse return drv.STATUS_INVALID_PARAMETER;
    if (length < 24) return drv.STATUS_BUFFER_TOO_SMALL;
    g_lock.lock();
    defer g_lock.unlock();
    var fsize: u64 = 0;
    if (findFileByHandle(file_object)) |f| {
        fsize = f.data_len;
    } else if (file_object) |fo| {
        const addr = @intFromPtr(fo);
        for (&g_files) |*slot| {
            if (slot.in_use and @intFromPtr(slot) == addr) {
                fsize = slot.data_len;
                break;
            }
        }
    }
    @memset(dst[0..24], 0);
    std.mem.writeInt(u64, dst[0..8], fsize, .little); // AllocationSize
    std.mem.writeInt(u64, dst[8..16], fsize, .little); // EndOfFile
    std.mem.writeInt(u32, dst[16..20], 1, .little); // NumberOfLinks
    if (length_returned) |lr| lr.* = 24;
    return drv.STATUS_SUCCESS;
}

pub export fn FltCreateCommunicationPort(
    filter: ?*anyopaque,
    server_port: ?*?*anyopaque,
    object_attributes: ?*drv.OBJECT_ATTRIBUTES,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: i32,
) callconv(win_cc) i32 {
    const out = server_port orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_ports) |*p| {
        if (!p.in_use) {
            p.* = .{ .in_use = true, .filter = filter };
            if (object_attributes) |oa| {
                if (oa.object_name) |uname| {
                    const u = uname.units();
                    const n: usize = @min(u.len, p.name.len);
                    for (0..n) |i| p.name[i] = u[i];
                    p.name_len = n;
                }
            }
            out.* = @ptrCast(p);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn FltCloseCommunicationPort(server_port: ?*anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findPortByPtr(server_port)) |p| {
        p.closed = true;
        p.in_use = false;
    }
}

pub export fn FltCloseClientPort(_: ?*anyopaque, client_port: ?*?*anyopaque) callconv(win_cc) void {
    if (client_port) |cp| {
        FltCloseCommunicationPort(cp.*);
        cp.* = null;
    }
}

pub export fn FltSendMessage(
    _: ?*anyopaque,
    client_port: ?*?*anyopaque,
    sender_buffer: ?*const anyopaque,
    sender_buffer_length: u32,
    reply_buffer: ?[*]u8,
    reply_length: ?*u32,
    _: ?*const i64,
) callconv(win_cc) i32 {
    const cp = client_port orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const port = findPortByPtr(cp.*) orelse return drv.STATUS_INVALID_HANDLE;
    port.messages_sent += 1;
    port.last_msg_len = sender_buffer_length;
    if (reply_buffer) |rb| {
        if (reply_length) |rl| {
            if (sender_buffer) |sb| {
                const src: [*]const u8 = @ptrCast(sb);
                const n: usize = @min(@as(usize, sender_buffer_length), @as(usize, rl.*));
                @memcpy(rb[0..n], src[0..n]);
                rl.* = @intCast(n);
            } else {
                rl.* = 0;
            }
        }
    }
    return drv.STATUS_SUCCESS;
}

pub export fn FltAcquirePushLockExclusive(push_lock: ?*usize) callconv(win_cc) void {
    const pl = push_lock orelse return;
    pl.* = 1;
}

pub export fn FltAcquirePushLockShared(push_lock: ?*usize) callconv(win_cc) void {
    const pl = push_lock orelse return;
    pl.* +|= 2;
}

pub export fn FltReleasePushLock(push_lock: ?*usize) callconv(win_cc) void {
    const pl = push_lock orelse return;
    pl.* = 0;
}

pub export fn FltBuildDefaultSecurityDescriptor(
    security_descriptor: ?*?*anyopaque,
    _: u32,
) callconv(win_cc) i32 {
    const out = security_descriptor orelse return drv.STATUS_INVALID_PARAMETER;
    out.* = @ptrCast(&g_default_sd[0]);
    return drv.STATUS_SUCCESS;
}

pub export fn FltFreeSecurityDescriptor(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn FltAllocatePoolAlignedWithTag(
    _: ?*anyopaque,
    _: u32,
    number_of_bytes: usize,
    tag: u32,
) callconv(win_cc) ?*anyopaque {
    return @ptrCast(g_pool.alloc(number_of_bytes, tag) orelse return null);
}

pub export fn FltFreePoolAlignedWithTag(_: ?*anyopaque, buffer: ?*anyopaque, _: u32) callconv(win_cc) void {
    _ = g_pool.free(buffer);
}

pub export fn FltGetRoutineAddress(routine_name: ?[*:0]const u8) callconv(win_cc) ?*const anyopaque {
    const name = routine_name orelse return null;
    const len = utf16.lenA(name);
    const s = name[0..len];
    if (std.mem.eql(u8, s, "FltRegisterFilter")) return @ptrCast(&FltRegisterFilter);
    if (std.mem.eql(u8, s, "FltStartFiltering")) return @ptrCast(&FltStartFiltering);
    if (std.mem.eql(u8, s, "FltAllocateContext")) return @ptrCast(&FltAllocateContext);
    if (std.mem.eql(u8, s, "FltCreateFileEx")) return @ptrCast(&FltCreateFileEx);
    if (std.mem.eql(u8, s, "FltCreateCommunicationPort")) return @ptrCast(&FltCreateCommunicationPort);
    if (std.mem.eql(u8, s, "FltEnumerateVolumes")) return @ptrCast(&FltEnumerateVolumes);
    return null;
}

pub export fn FltEnumerateVolumes(
    _: ?*anyopaque,
    volume_list: ?[*]?*anyopaque,
    volume_list_size: u32,
    number_volumes_returned: ?*u32,
) callconv(win_cc) i32 {
    const out_n = number_volumes_returned orelse return drv.STATUS_INVALID_PARAMETER;
    out_n.* = @intCast(g_volume_count);
    if (volume_list == null or volume_list_size < g_volume_count) {
        return drv.STATUS_BUFFER_TOO_SMALL;
    }
    const list = volume_list.?;
    for (0..g_volume_count) |i| {
        list[i] = @ptrCast(&g_volumes[i]);
    }
    return drv.STATUS_SUCCESS;
}

pub export fn FltObjectReference(flt_object: ?*anyopaque) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (findFilterByPtr(flt_object)) |f| {
        f.ref_count += 1;
        return drv.STATUS_SUCCESS;
    }
    if (findContextByDataPtr(flt_object)) |c| {
        c.ref_count += 1;
        return drv.STATUS_SUCCESS;
    }
    return if (flt_object != null) drv.STATUS_SUCCESS else drv.STATUS_INVALID_HANDLE;
}

pub export fn FltObjectDereference(flt_object: ?*anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findFilterByPtr(flt_object)) |f| {
        if (f.ref_count > 0) f.ref_count -= 1;
        return;
    }
    if (findContextByDataPtr(flt_object)) |c| {
        if (c.ref_count > 0) c.ref_count -= 1;
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "fltmgr filter registration, contexts, file I/O, and name parsing" {
    var reg: FLT_REGISTRATION = .{};
    var flt: ?*anyopaque = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltRegisterFilter(null, &reg, &flt));
    try std.testing.expect(flt != null);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltStartFiltering(flt));

    // Volume enumeration & volume context
    var vols: [4]?*anyopaque = @splat(null);
    var vcount: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltEnumerateVolumes(flt, &vols, 4, &vcount));
    try std.testing.expectEqual(@as(u32, 2), vcount);

    var ctx: ?*anyopaque = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltAllocateContext(flt, FLT_VOLUME_CONTEXT, 32, 0, &ctx));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltSetVolumeContext(vols[0], 0, ctx, null));
    var got_ctx: ?*anyopaque = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltGetVolumeContext(flt, vols[0], &got_ctx));
    try std.testing.expectEqual(ctx, got_ctx);
    FltReleaseContext(got_ctx);
    FltReleaseContext(ctx);

    // File name info parsing
    var name_info: ?*FLT_FILE_NAME_INFORMATION = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltGetFileNameInformation(null, 1, &name_info));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltParseFileNameInformation(name_info));
    try std.testing.expect(name_info.?.extension.eqlAsciiIgnoreCase("dat"));
    try std.testing.expect(name_info.?.final_component.eqlAsciiIgnoreCase("minifilter.dat"));
    FltReleaseFileNameInformation(name_info);

    // Virtual file create/write/read/close
    var fh: ?*anyopaque = null;
    var fo: ?*anyopaque = null;
    var iosb: drv.IO_STATUS_BLOCK = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltCreateFileEx(flt, null, &fh, &fo, 0, null, &iosb, null, 0, 0, 0, 0, null, 0, 0));
    const msg = "Rock and Stone!";
    var written: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltWriteFile(null, fo, null, msg.len, msg.ptr, 0, &written, null, null));
    try std.testing.expectEqual(@as(u32, msg.len), written);
    var rbuf: [32]u8 = @splat(0);
    var rlen: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltReadFile(null, fo, null, 32, &rbuf, 0, &rlen, null, null));
    try std.testing.expectEqualStrings(msg, rbuf[0..rlen]);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltClose(fh));

    // Communication port + routine lookup + pool
    var port: ?*anyopaque = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltCreateCommunicationPort(flt, &port, null, null, null, null, null, 4));
    var reply: [16]u8 = @splat(0);
    var reply_len: u32 = 16;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, FltSendMessage(flt, &port, msg.ptr, msg.len, &reply, &reply_len, null));
    try std.testing.expectEqualStrings(msg, reply[0..reply_len]);
    FltCloseCommunicationPort(port);

    try std.testing.expect(FltGetRoutineAddress("FltRegisterFilter") != null);
    const mem = FltAllocatePoolAlignedWithTag(null, 0, 64, 0x544C4656);
    try std.testing.expect(mem != null);
    FltFreePoolAlignedWithTag(null, mem, 0x544C4656);

    FltUnregisterFilter(flt);
}
