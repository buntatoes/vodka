// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE wmi.dll — ETW / WMI Event Tracing stateful session manager.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

const ERROR_ALREADY_EXISTS: u32 = 183;
const ERROR_WMI_INSTANCE_NOT_FOUND: u32 = 4201;

pub const EVENT_TRACE_CONTROL_QUERY: u32 = 0;
pub const EVENT_TRACE_CONTROL_STOP: u32 = 1;
pub const EVENT_TRACE_CONTROL_UPDATE: u32 = 2;
pub const EVENT_TRACE_CONTROL_FLUSH: u32 = 3;

pub const WnodeHeader = extern struct {
    buffer_size: u32,
    provider_id: u32,
    historical_context: u64,
    timestamp: i64,
    guid: abi.Guid,
    client_context: u32,
    flags: u32,
};

pub const EventTraceProperties = extern struct {
    wnode: WnodeHeader,
    buffer_size: u32,
    minimum_buffers: u32,
    maximum_buffers: u32,
    maximum_file_size: u32,
    log_file_mode: u32,
    flush_timer: u32,
    enable_flags: u32,
    age_limit: i32,
    number_of_buffers: u32,
    free_buffers: u32,
    events_lost: u32,
    buffers_written: u32,
    log_buffers_lost: u32,
    real_time_buffers_lost: u32,
    logger_thread_id: usize,
    log_file_name_offset: u32,
    logger_name_offset: u32,
};

const MAX_SESSIONS: usize = 16;
const MAX_REGS: usize = 16;
const MAX_BLOCKS: usize = 16;

const TraceSession = struct {
    active: bool = false,
    handle: u64 = 0,
    name: [64]u8 = @splat(0),
    name_len: usize = 0,
    enable_level: u8 = 0,
    enable_flags: u32 = 0,
    events_logged: u32 = 0,
};

const TraceReg = struct {
    active: bool = false,
    handle: u64 = 0,
    control_guid: abi.Guid = std.mem.zeroes(abi.Guid),
};

const WmiBlock = struct {
    active: bool = false,
    guid: abi.Guid = std.mem.zeroes(abi.Guid),
};

var g_sessions: [MAX_SESSIONS]TraceSession = @splat(.{});
var g_regs: [MAX_REGS]TraceReg = @splat(.{});
var g_blocks: [MAX_BLOCKS]WmiBlock = @splat(.{});
var g_next_session_id: u64 = 0x1001;
var g_next_reg_id: u64 = 0x2001;

fn findSessionByHandle(h: u64) ?*TraceSession {
    for (&g_sessions) |*s| {
        if (s.active and s.handle == h) return s;
    }
    return null;
}

fn findSessionByName(name: []const u8) ?*TraceSession {
    for (&g_sessions) |*s| {
        if (s.active and utf16.eqlAsciiIgnoreCase(s.name[0..s.name_len], name)) return s;
    }
    return null;
}

fn startTraceCommon(name: []const u8, out_handle: ?*u64, props: ?*EventTraceProperties) u32 {
    const h_ptr = out_handle orelse return abi.ERROR_INVALID_PARAMETER;
    const p = props orelse return abi.ERROR_INVALID_PARAMETER;
    if (name.len == 0 or p.wnode.buffer_size < @sizeOf(EventTraceProperties)) {
        return abi.ERROR_INVALID_PARAMETER;
    }
    if (findSessionByName(name) != null) return ERROR_ALREADY_EXISTS;

    for (&g_sessions) |*s| {
        if (!s.active) {
            const h = g_next_session_id;
            g_next_session_id += 1;
            const n = @min(name.len, s.name.len - 1);
            s.* = .{
                .active = true,
                .handle = h,
                .name_len = n,
                .enable_flags = p.enable_flags,
            };
            @memcpy(s.name[0..n], name[0..n]);
            s.name[n] = 0;
            p.wnode.historical_context = h;
            h_ptr.* = h;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn StartTraceA(
    session_handle: ?*u64,
    instance_name: ?[*:0]const u8,
    properties: ?*EventTraceProperties,
) callconv(abi.win_cc) u32 {
    const name_ptr = instance_name orelse return abi.ERROR_INVALID_PARAMETER;
    return startTraceCommon(name_ptr[0..utf16.lenA(name_ptr)], session_handle, properties);
}

pub export fn StartTraceW(
    session_handle: ?*u64,
    instance_name: ?[*:0]const u16,
    properties: ?*EventTraceProperties,
) callconv(abi.win_cc) u32 {
    const wptr = instance_name orelse return abi.ERROR_INVALID_PARAMETER;
    var abuf: [64]u8 = @splat(0);
    const n = utf16.utf16ToAsciiBuf(wptr[0..utf16.lenW(wptr)], &abuf);
    return startTraceCommon(abuf[0..n], session_handle, properties);
}

fn controlTraceCommon(h: u64, name: ?[]const u8, props: ?*EventTraceProperties, code: u32) u32 {
    const p = props orelse return abi.ERROR_INVALID_PARAMETER;
    if (p.wnode.buffer_size < @sizeOf(EventTraceProperties)) return abi.ERROR_INVALID_PARAMETER;

    const session = (if (h != 0) findSessionByHandle(h) else null) orelse
        (if (name) |n| findSessionByName(n) else null) orelse
        return ERROR_WMI_INSTANCE_NOT_FOUND;

    switch (code) {
        EVENT_TRACE_CONTROL_QUERY, EVENT_TRACE_CONTROL_FLUSH => {
            p.wnode.historical_context = session.handle;
            p.enable_flags = session.enable_flags;
            p.buffers_written = session.events_logged;
            return abi.ERROR_SUCCESS;
        },
        EVENT_TRACE_CONTROL_UPDATE => {
            session.enable_flags = p.enable_flags;
            return abi.ERROR_SUCCESS;
        },
        EVENT_TRACE_CONTROL_STOP => {
            p.buffers_written = session.events_logged;
            session.active = false;
            return abi.ERROR_SUCCESS;
        },
        else => return abi.ERROR_INVALID_PARAMETER,
    }
}

pub export fn ControlTraceA(
    session_handle: u64,
    instance_name: ?[*:0]const u8,
    properties: ?*EventTraceProperties,
    control_code: u32,
) callconv(abi.win_cc) u32 {
    const name_opt: ?[]const u8 = if (instance_name) |p| p[0..utf16.lenA(p)] else null;
    return controlTraceCommon(session_handle, name_opt, properties, control_code);
}

pub export fn ControlTraceW(
    session_handle: u64,
    instance_name: ?[*:0]const u16,
    properties: ?*EventTraceProperties,
    control_code: u32,
) callconv(abi.win_cc) u32 {
    var abuf: [64]u8 = @splat(0);
    const name_opt: ?[]const u8 = if (instance_name) |w| blk: {
        const n = utf16.utf16ToAsciiBuf(w[0..utf16.lenW(w)], &abuf);
        break :blk abuf[0..n];
    } else null;
    return controlTraceCommon(session_handle, name_opt, properties, control_code);
}

pub export fn StopTraceA(
    session_handle: u64,
    instance_name: ?[*:0]const u8,
    properties: ?*EventTraceProperties,
) callconv(abi.win_cc) u32 {
    return ControlTraceA(session_handle, instance_name, properties, EVENT_TRACE_CONTROL_STOP);
}

pub export fn StopTraceW(
    session_handle: u64,
    instance_name: ?[*:0]const u16,
    properties: ?*EventTraceProperties,
) callconv(abi.win_cc) u32 {
    return ControlTraceW(session_handle, instance_name, properties, EVENT_TRACE_CONTROL_STOP);
}

pub export fn EnableTrace(
    enable: u32,
    enable_flag: u32,
    enable_level: u32,
    _: ?*const abi.Guid,
    session_handle: u64,
) callconv(abi.win_cc) u32 {
    const session = findSessionByHandle(session_handle) orelse return abi.ERROR_INVALID_HANDLE;
    if (enable != 0) {
        session.enable_flags = enable_flag;
        session.enable_level = @truncate(enable_level);
    } else {
        session.enable_flags = 0;
        session.enable_level = 0;
    }
    return abi.ERROR_SUCCESS;
}

fn registerTraceCommon(control_guid: ?*const abi.Guid, reg_handle: ?*u64) u32 {
    const guid = control_guid orelse return abi.ERROR_INVALID_PARAMETER;
    const out = reg_handle orelse return abi.ERROR_INVALID_PARAMETER;
    for (&g_regs) |*r| {
        if (!r.active) {
            const h = g_next_reg_id;
            g_next_reg_id += 1;
            r.* = .{ .active = true, .handle = h, .control_guid = guid.* };
            out.* = h;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn RegisterTraceGuidsA(
    _: ?*const anyopaque,
    _: ?*anyopaque,
    control_guid: ?*const abi.Guid,
    _: u32,
    _: ?*const anyopaque,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    registration_handle: ?*u64,
) callconv(abi.win_cc) u32 {
    return registerTraceCommon(control_guid, registration_handle);
}

pub export fn RegisterTraceGuidsW(
    _: ?*const anyopaque,
    _: ?*anyopaque,
    control_guid: ?*const abi.Guid,
    _: u32,
    _: ?*const anyopaque,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    registration_handle: ?*u64,
) callconv(abi.win_cc) u32 {
    return registerTraceCommon(control_guid, registration_handle);
}

pub export fn UnregisterTraceGuids(registration_handle: u64) callconv(abi.win_cc) u32 {
    for (&g_regs) |*r| {
        if (r.active and r.handle == registration_handle) {
            r.active = false;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_INVALID_HANDLE;
}

pub export fn TraceEvent(session_handle: u64, event_trace: ?*const anyopaque) callconv(abi.win_cc) u32 {
    if (event_trace == null) return abi.ERROR_INVALID_PARAMETER;
    const session = findSessionByHandle(session_handle) orelse return abi.ERROR_INVALID_HANDLE;
    session.events_logged += 1;
    return abi.ERROR_SUCCESS;
}

pub export fn GetTraceLoggerHandle(buffer: ?*const anyopaque) callconv(abi.win_cc) u64 {
    const hdr: *const WnodeHeader = @ptrCast(@alignCast(buffer orelse return 0xFFFF_FFFF_FFFF_FFFF));
    return hdr.historical_context;
}

pub export fn GetTraceEnableLevel(session_handle: u64) callconv(abi.win_cc) u8 {
    const session = findSessionByHandle(session_handle) orelse return 0;
    return session.enable_level;
}

pub export fn GetTraceEnableFlags(session_handle: u64) callconv(abi.win_cc) u32 {
    const session = findSessionByHandle(session_handle) orelse return 0;
    return session.enable_flags;
}

const BLOCK_MAGIC: usize = 0x574D_0000;

pub export fn WmiOpenBlock(
    guid_ptr: ?*const abi.Guid,
    _: u32,
    data_block_handle: ?*usize,
) callconv(abi.win_cc) u32 {
    const g = guid_ptr orelse return abi.ERROR_INVALID_PARAMETER;
    const out = data_block_handle orelse return abi.ERROR_INVALID_PARAMETER;
    for (&g_blocks, 0..) |*b, idx| {
        if (!b.active) {
            b.* = .{ .active = true, .guid = g.* };
            out.* = BLOCK_MAGIC | idx;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn WmiCloseBlock(data_block_handle: usize) callconv(abi.win_cc) u32 {
    if ((data_block_handle & 0xFFFF_0000) != BLOCK_MAGIC) return abi.ERROR_INVALID_HANDLE;
    const idx = data_block_handle & 0xFFFF;
    if (idx >= MAX_BLOCKS or !g_blocks[idx].active) return abi.ERROR_INVALID_HANDLE;
    g_blocks[idx].active = false;
    return abi.ERROR_SUCCESS;
}

fn wmiQueryCommon(data_block_handle: usize, in_out_size: ?*u32, buffer: ?[*]u8) u32 {
    if ((data_block_handle & 0xFFFF_0000) != BLOCK_MAGIC) return abi.ERROR_INVALID_HANDLE;
    const idx = data_block_handle & 0xFFFF;
    if (idx >= MAX_BLOCKS or !g_blocks[idx].active) return abi.ERROR_INVALID_HANDLE;
    const size_ptr = in_out_size orelse return abi.ERROR_INVALID_PARAMETER;
    const req: u32 = @sizeOf(WnodeHeader);
    if (buffer == null or size_ptr.* < req) {
        size_ptr.* = req;
        return abi.ERROR_INSUFFICIENT_BUFFER;
    }
    var hdr = std.mem.zeroes(WnodeHeader);
    hdr.buffer_size = req;
    hdr.guid = g_blocks[idx].guid;
    const bytes = std.mem.asBytes(&hdr);
    @memcpy(buffer.?[0..req], bytes);
    size_ptr.* = req;
    return abi.ERROR_SUCCESS;
}

pub export fn WmiQueryAllDataA(data_block_handle: usize, in_out_size: ?*u32, buffer: ?[*]u8) callconv(abi.win_cc) u32 {
    return wmiQueryCommon(data_block_handle, in_out_size, buffer);
}

pub export fn WmiQueryAllDataW(data_block_handle: usize, in_out_size: ?*u32, buffer: ?[*]u8) callconv(abi.win_cc) u32 {
    return wmiQueryCommon(data_block_handle, in_out_size, buffer);
}

test "wmi ETW session lifecycle, enable flags, trace events, and WMI blocks" {
    var props = std.mem.zeroes(EventTraceProperties);
    props.wnode.buffer_size = @sizeOf(EventTraceProperties);
    var h: u64 = 0;

    try std.testing.expectEqual(abi.ERROR_SUCCESS, StartTraceA(&h, "VodkaTraceSession", &props));
    try std.testing.expect(h != 0);
    try std.testing.expectEqual(h, GetTraceLoggerHandle(&props.wnode));

    // Duplicate session name rejected
    var h2: u64 = 0;
    try std.testing.expectEqual(ERROR_ALREADY_EXISTS, StartTraceA(&h2, "VodkaTraceSession", &props));

    try std.testing.expectEqual(abi.ERROR_SUCCESS, EnableTrace(1, 0x00FF, 4, &abi.IID_IUnknown, h));
    try std.testing.expectEqual(@as(u8, 4), GetTraceEnableLevel(h));
    try std.testing.expectEqual(@as(u32, 0x00FF), GetTraceEnableFlags(h));

    var dummy_ev: u32 = 1;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, TraceEvent(h, &dummy_ev));
    try std.testing.expectEqual(abi.ERROR_SUCCESS, TraceEvent(h, &dummy_ev));
    try std.testing.expectEqual(abi.ERROR_SUCCESS, ControlTraceA(h, null, &props, EVENT_TRACE_CONTROL_QUERY));
    try std.testing.expectEqual(@as(u32, 2), props.buffers_written);

    var reg_h: u64 = 0;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, RegisterTraceGuidsA(null, null, &abi.IID_IUnknown, 0, null, null, null, &reg_h));
    try std.testing.expectEqual(abi.ERROR_SUCCESS, UnregisterTraceGuids(reg_h));
    try std.testing.expectEqual(abi.ERROR_SUCCESS, StopTraceA(h, null, &props));

    var blk_h: usize = 0;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, WmiOpenBlock(&abi.IID_IUnknown, 0, &blk_h));
    var qbuf: [128]u8 = @splat(0);
    var qsz: u32 = qbuf.len;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, WmiQueryAllDataA(blk_h, &qsz, &qbuf));
    try std.testing.expectEqual(@as(u32, @sizeOf(WnodeHeader)), qsz);
    try std.testing.expectEqual(abi.ERROR_SUCCESS, WmiCloseBlock(blk_h));
}
