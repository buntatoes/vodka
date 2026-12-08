// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE dhcpcsvc6.dll (DHCPv6 Client API).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const ERROR_MORE_DATA: u32 = 234;
pub const DHCPV6_OPTION_DNS_SERVERS: u32 = 23;
pub const DHCPV6_OPTION_DOMAIN_LIST: u32 = 24;

pub const DHCPV6CAPI_PARAMS = extern struct {
    flags: u32,
    option_id: u32,
    is_vendor: abi.DllBool,
    data: ?[*]u8,
    n_bytes_data: u32,
};

pub const DHCPV6CAPI_PARAMS_ARRAY = extern struct {
    n_params: u32,
    params: ?[*]DHCPV6CAPI_PARAMS,
};

pub const DHCPV6CAPI_CLASSID = extern struct {
    flags: u32,
    data: ?[*]u8,
    n_bytes_data: u32,
};

pub const DHCPV6Prefix = extern struct {
    prefix: [16]u8,
    prefix_length: u32,
    preferred_lifetime: u32,
    valid_lifetime: u32,
    status: u32,
};

pub const DHCPV6PrefixLeaseInformation = extern struct {
    n_prefixes: u32,
    prefix_array: ?[*]DHCPV6Prefix,
    iaid: u32,
    t1: i64,
    t2: i64,
    max_lease_expiration_time: i64,
    last_renewal_time: i64,
    status: u32,
    server_id: ?[*]u8,
    server_id_len: u32,
};

const PrefixLeaseSlot = struct {
    active: bool = false,
    iaid: u32 = 0,
    prefix: DHCPV6Prefix = std.mem.zeroes(DHCPV6Prefix),
};

const MAX_LEASES = 16;
var g_init_count: u32 = 0;
var g_leases: [MAX_LEASES]PrefixLeaseSlot = @splat(.{});
var g_server_duid = [_]u8{ 0x00, 0x03, 0x00, 0x01, 0x56, 0x6F, 0x64, 0x6B, 0x61, 0x06 };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn Dhcpv6CApiInitialize(version: ?*u32) callconv(abi.win_cc) u32 {
    if (version) |v| v.* = 2;
    g_init_count +|= 1;
    return abi.ERROR_SUCCESS;
}

pub export fn Dhcpv6CApiCleanup() callconv(abi.win_cc) void {
    if (g_init_count > 0) g_init_count -= 1;
}

pub export fn Dhcpv6RequestParams(
    force_new_inform: abi.DllBool,
    reserved: ?*anyopaque,
    adapter_name: ?[*:0]const u16,
    class_id: ?*const DHCPV6CAPI_CLASSID,
    recvd_params: ?*DHCPV6CAPI_PARAMS_ARRAY,
    buffer: ?[*]u8,
    p_size: ?*u32,
) callconv(abi.win_cc) u32 {
    _ = force_new_inform;
    _ = reserved;
    _ = class_id;

    if (utf16.lenW(adapter_name) == 0) return abi.ERROR_INVALID_PARAMETER;
    const params_arr = recvd_params orelse return abi.ERROR_INVALID_PARAMETER;
    const size_ptr = p_size orelse return abi.ERROR_INVALID_PARAMETER;

    var needed: u32 = 0;
    if (params_arr.n_params > 0) {
        const list = params_arr.params orelse return abi.ERROR_INVALID_PARAMETER;
        for (0..params_arr.n_params) |i| {
            if (list[i].option_id == DHCPV6_OPTION_DNS_SERVERS) {
                needed += 16;
            }
        }
    }

    const avail = size_ptr.*;
    size_ptr.* = needed;
    if (needed > avail or (needed > 0 and buffer == null)) {
        return ERROR_MORE_DATA;
    }

    if (params_arr.n_params > 0) {
        const list = params_arr.params.?;
        var offset: u32 = 0;
        for (0..params_arr.n_params) |i| {
            if (list[i].option_id == DHCPV6_OPTION_DNS_SERVERS) {
                const dst = buffer.? + offset;
                @memset(dst[0..16], 0);
                dst[15] = 1; // ::1 loopback DNS
                list[i].data = dst;
                list[i].n_bytes_data = 16;
                offset += 16;
            } else {
                list[i].data = null;
                list[i].n_bytes_data = 0;
            }
        }
    }
    return abi.ERROR_SUCCESS;
}

pub export fn Dhcpv6RequestPrefix(
    adapter_name: ?[*:0]const u16,
    pclass_id: ?*const DHCPV6CAPI_CLASSID,
    prefix_lease_info: ?*DHCPV6PrefixLeaseInformation,
    pdw_time_to_wait: ?*u32,
) callconv(abi.win_cc) u32 {
    _ = pclass_id;
    if (utf16.lenW(adapter_name) == 0) return abi.ERROR_INVALID_PARAMETER;
    const lease = prefix_lease_info orelse return abi.ERROR_INVALID_PARAMETER;

    var slot_idx: ?usize = null;
    for (&g_leases, 0..) |*slot, i| {
        if (slot.active and slot.iaid == lease.iaid) {
            slot_idx = i;
            break;
        }
        if (!slot.active and slot_idx == null) {
            slot_idx = i;
        }
    }
    const idx = slot_idx orelse return abi.ERROR_NOT_ENOUGH_MEMORY;

    const prefix = DHCPV6Prefix{
        .prefix = .{ 0xFD, 0x00, 0x56, 0x6F, 0x64, 0x6B, @truncate(lease.iaid >> 8), @truncate(lease.iaid), 0, 0, 0, 0, 0, 0, 0, 0 },
        .prefix_length = 64,
        .preferred_lifetime = 3600,
        .valid_lifetime = 7200,
        .status = 0,
    };
    g_leases[idx] = .{
        .active = true,
        .iaid = lease.iaid,
        .prefix = prefix,
    };

    if (lease.prefix_array) |arr| {
        if (lease.n_prefixes > 0) {
            arr[0] = prefix;
        }
    } else {
        lease.prefix_array = @ptrCast(&g_leases[idx].prefix);
    }
    lease.n_prefixes = 1;
    lease.t1 = 1800;
    lease.t2 = 2880;
    lease.max_lease_expiration_time = 7200;
    lease.last_renewal_time = 0;
    lease.status = 0;
    lease.server_id = &g_server_duid;
    lease.server_id_len = g_server_duid.len;
    if (pdw_time_to_wait) |t| t.* = 1800;
    return abi.ERROR_SUCCESS;
}

pub export fn Dhcpv6ReleasePrefix(
    adapter_name: ?[*:0]const u16,
    class_id: ?*const DHCPV6CAPI_CLASSID,
    prefix_lease_info: ?*DHCPV6PrefixLeaseInformation,
) callconv(abi.win_cc) u32 {
    _ = class_id;
    if (utf16.lenW(adapter_name) == 0) return abi.ERROR_INVALID_PARAMETER;
    const lease = prefix_lease_info orelse return abi.ERROR_INVALID_PARAMETER;

    for (&g_leases) |*slot| {
        if (slot.active and slot.iaid == lease.iaid) {
            slot.* = .{};
            lease.n_prefixes = 0;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_FILE_NOT_FOUND;
}

test "dhcpcsvc6 init, prefix lease lifecycle, and DNS param request" {
    var ver: u32 = 0;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, Dhcpv6CApiInitialize(&ver));
    try std.testing.expectEqual(@as(u32, 2), ver);
    defer Dhcpv6CApiCleanup();

    var wname: [16]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("eth0", &wname);
    const adapter: [*:0]const u16 = @ptrCast(&wname);

    var lease = std.mem.zeroes(DHCPV6PrefixLeaseInformation);
    lease.iaid = 0x0042;
    var wait_time: u32 = 0;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, Dhcpv6RequestPrefix(adapter, null, &lease, &wait_time));
    try std.testing.expectEqual(@as(u32, 1), lease.n_prefixes);
    try std.testing.expectEqual(@as(u32, 64), lease.prefix_array.?[0].prefix_length);
    try std.testing.expectEqual(@as(u32, 1800), wait_time);

    try std.testing.expectEqual(abi.ERROR_SUCCESS, Dhcpv6ReleasePrefix(adapter, null, &lease));
    try std.testing.expectEqual(abi.ERROR_FILE_NOT_FOUND, Dhcpv6ReleasePrefix(adapter, null, &lease));

    var params = [_]DHCPV6CAPI_PARAMS{.{
        .flags = 0,
        .option_id = DHCPV6_OPTION_DNS_SERVERS,
        .is_vendor = abi.dllFalse(),
        .data = null,
        .n_bytes_data = 0,
    }};
    var arr = DHCPV6CAPI_PARAMS_ARRAY{ .n_params = 1, .params = &params };
    var sz: u32 = 0;
    try std.testing.expectEqual(ERROR_MORE_DATA, Dhcpv6RequestParams(abi.dllFalse(), null, adapter, null, &arr, null, &sz));
    try std.testing.expectEqual(@as(u32, 16), sz);

    var buf: [32]u8 = undefined;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, Dhcpv6RequestParams(abi.dllFalse(), null, adapter, null, &arr, &buf, &sz));
    try std.testing.expectEqual(@as(u32, 16), params[0].n_bytes_data);
    try std.testing.expectEqual(@as(u8, 1), params[0].data.?[15]);
}
