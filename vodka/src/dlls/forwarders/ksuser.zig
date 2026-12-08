// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE ksuser.dll (Kernel Streaming User-Mode Helpers).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const KSALLOCATOR_FRAMING = extern struct {
    options_flags: u32,
    pool_type: u32,
    frames: u32,
    frame_size: u32,
    file_alignment: u32,
    reserved: u32,
};

pub const KSCLOCK_CREATE = extern struct {
    create_flags: u32,
};

pub const KSPIN_CONNECT = extern struct {
    interface_set: abi.Guid,
    interface_id: u32,
    interface_flags: u32,
    medium_set: abi.Guid,
    medium_id: u32,
    medium_flags: u32,
    pin_id: u32,
    pin_to_handle: ?*anyopaque,
    priority_class: u32,
    priority_sub_class: u32,
};

pub const KSNODE_CREATE = extern struct {
    create_flags: u32,
    node: u32,
};

const KsObjectKind = enum(u8) {
    free = 0,
    allocator = 1,
    clock = 2,
    pin = 3,
    topology_node = 4,
};

const KsHandleSlot = struct {
    kind: KsObjectKind = .free,
    parent: ?*anyopaque = null,
    desired_access: u32 = 0,
    param_id: u32 = 0,
};

const MAX_KS_HANDLES = 32;
var g_ks_handles: [MAX_KS_HANDLES]KsHandleSlot = @splat(.{});

fn ksHandleFromIdx(idx: usize) ?*anyopaque {
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4B53_5553_0100 else 0x4B53_0100;
    return @ptrFromInt(base + idx * 4);
}

fn allocKsHandle(kind: KsObjectKind, parent: ?*anyopaque, access: u32, param_id: u32) ?*anyopaque {
    for (&g_ks_handles, 0..) |*slot, i| {
        if (slot.kind == .free) {
            slot.* = .{
                .kind = kind,
                .parent = parent,
                .desired_access = access,
                .param_id = param_id,
            };
            return ksHandleFromIdx(i);
        }
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn KsCreateAllocator(
    connection_handle: ?*anyopaque,
    allocator_framing: ?*const KSALLOCATOR_FRAMING,
    allocator_handle: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    if (connection_handle == null) return abi.ERROR_INVALID_HANDLE;
    const framing = allocator_framing orelse return abi.ERROR_INVALID_PARAMETER;
    const out = allocator_handle orelse return abi.ERROR_INVALID_PARAMETER;
    const h = allocKsHandle(.allocator, connection_handle, 0, framing.frame_size) orelse {
        out.* = null;
        return abi.ERROR_NOT_ENOUGH_MEMORY;
    };
    out.* = h;
    return abi.ERROR_SUCCESS;
}

pub export fn KsCreateClock(
    connection_handle: ?*anyopaque,
    clock_create: ?*const KSCLOCK_CREATE,
    clock_handle: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    if (connection_handle == null) return abi.ERROR_INVALID_HANDLE;
    const cc = clock_create orelse return abi.ERROR_INVALID_PARAMETER;
    const out = clock_handle orelse return abi.ERROR_INVALID_PARAMETER;
    const h = allocKsHandle(.clock, connection_handle, 0, cc.create_flags) orelse {
        out.* = null;
        return abi.ERROR_NOT_ENOUGH_MEMORY;
    };
    out.* = h;
    return abi.ERROR_SUCCESS;
}

pub export fn KsCreatePin(
    filter_handle: ?*anyopaque,
    connect: ?*const KSPIN_CONNECT,
    desired_access: u32,
    connection_handle: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    if (filter_handle == null) return abi.ERROR_INVALID_HANDLE;
    const conn = connect orelse return abi.ERROR_INVALID_PARAMETER;
    const out = connection_handle orelse return abi.ERROR_INVALID_PARAMETER;
    const h = allocKsHandle(.pin, filter_handle, desired_access, conn.pin_id) orelse {
        out.* = null;
        return abi.ERROR_NOT_ENOUGH_MEMORY;
    };
    out.* = h;
    return abi.ERROR_SUCCESS;
}

pub export fn KsCreateTopologyNode(
    parent_handle: ?*anyopaque,
    node_create: ?*const KSNODE_CREATE,
    desired_access: u32,
    node_handle: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    if (parent_handle == null) return abi.ERROR_INVALID_HANDLE;
    const nc = node_create orelse return abi.ERROR_INVALID_PARAMETER;
    const out = node_handle orelse return abi.ERROR_INVALID_PARAMETER;
    const h = allocKsHandle(.topology_node, parent_handle, desired_access, nc.node) orelse {
        out.* = null;
        return abi.ERROR_NOT_ENOUGH_MEMORY;
    };
    out.* = h;
    return abi.ERROR_SUCCESS;
}

test "ksuser create pin, allocator, clock, and topology node" {
    var dummy_filter: u32 = 1;
    const f_handle: *anyopaque = @ptrCast(&dummy_filter);

    const conn = std.mem.zeroes(KSPIN_CONNECT);
    var h_pin: ?*anyopaque = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, KsCreatePin(f_handle, &conn, 0xC0000000, &h_pin));
    try std.testing.expect(h_pin != null);

    const framing = KSALLOCATOR_FRAMING{
        .options_flags = 0,
        .pool_type = 1,
        .frames = 4,
        .frame_size = 4096,
        .file_alignment = 64,
        .reserved = 0,
    };
    var h_alloc: ?*anyopaque = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, KsCreateAllocator(h_pin, &framing, &h_alloc));
    try std.testing.expect(h_alloc != null and h_alloc != h_pin);

    const cc = KSCLOCK_CREATE{ .create_flags = 0 };
    var h_clk: ?*anyopaque = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, KsCreateClock(h_pin, &cc, &h_clk));
    try std.testing.expect(h_clk != null);

    const nc = KSNODE_CREATE{ .create_flags = 0, .node = 2 };
    var h_node: ?*anyopaque = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, KsCreateTopologyNode(f_handle, &nc, 0x80000000, &h_node));
    try std.testing.expect(h_node != null);

    try std.testing.expectEqual(abi.ERROR_INVALID_HANDLE, KsCreateClock(null, &cc, &h_clk));
}
