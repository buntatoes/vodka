// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE icmp.dll (ICMPv4 / ICMPv6 Echo API).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const IP_SUCCESS: u32 = 0;
pub const IP_BUF_TOO_SMALL: u32 = 11001;
pub const IP_DEST_NET_UNREACHABLE: u32 = 11002;
pub const IP_DEST_HOST_UNREACHABLE: u32 = 11003;
pub const IP_REQ_TIMED_OUT: u32 = 11010;
pub const IP_GENERAL_FAILURE: u32 = 11050;

pub const IP_OPTION_INFORMATION = extern struct {
    ttl: u8,
    tos: u8,
    flags: u8,
    options_size: u8,
    options_data: ?[*]u8,
};

pub const ICMP_ECHO_REPLY = extern struct {
    address: u32,
    status: u32,
    round_trip_time: u32,
    data_size: u16,
    reserved: u16,
    data: ?*anyopaque,
    options: IP_OPTION_INFORMATION,
};

pub const IPV6_ADDRESS_EX = extern struct {
    sin6_port: u16,
    sin6_flowinfo: u32,
    sin6_addr: [8]u16,
    sin6_scope_id: u32,
};

pub const ICMPV6_ECHO_REPLY = extern struct {
    address: IPV6_ADDRESS_EX,
    status: u32,
    round_trip_time: u32,
};

const HandleKind = enum(u8) {
    free = 0,
    ipv4 = 1,
    ipv6 = 2,
};

const IcmpSlot = struct {
    kind: HandleKind = .free,
    seq: u32 = 0,
};

const MAX_HANDLES = 32;
var g_handles: [MAX_HANDLES]IcmpSlot = @splat(.{});

fn invalidHandle() ?*anyopaque {
    return @ptrFromInt(std.math.maxInt(usize));
}

fn handleFromIndex(idx: usize) ?*anyopaque {
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4943_4D50_0100 else 0x4943_0100;
    return @ptrFromInt(base + idx * 4);
}

fn indexFromHandle(handle: ?*anyopaque) ?usize {
    const h = handle orelse return null;
    const val = @intFromPtr(h);
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4943_4D50_0100 else 0x4943_0100;
    if (val < base) return null;
    const diff = val - base;
    if (diff % 4 != 0) return null;
    const idx = diff / 4;
    if (idx >= MAX_HANDLES) return null;
    if (g_handles[idx].kind == .free) return null;
    return idx;
}

fn allocHandle(kind: HandleKind) ?*anyopaque {
    for (&g_handles, 0..) |*slot, i| {
        if (slot.kind == .free) {
            slot.kind = kind;
            slot.seq = 0;
            return handleFromIndex(i);
        }
    }
    return invalidHandle();
}

fn isIpv4Loopback(addr_nbo: u32) bool {
    const bytes: [4]u8 = @bitCast(addr_nbo);
    return bytes[0] == 127 or (bytes[0] == 0 and bytes[1] == 0 and bytes[2] == 0 and bytes[3] == 0);
}

fn isIpv6Loopback(addr: *const [8]u16) bool {
    for (addr[0..7]) |w| {
        if (w != 0) return false;
    }
    const last = addr[7];
    return last == std.mem.nativeToBig(u16, 1) or last == 1;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn IcmpCreateFile() callconv(abi.win_cc) ?*anyopaque {
    return allocHandle(.ipv4);
}

pub export fn Icmp6CreateFile() callconv(abi.win_cc) ?*anyopaque {
    return allocHandle(.ipv6);
}

pub export fn IcmpCloseHandle(icmp_handle: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    const idx = indexFromHandle(icmp_handle) orelse return abi.dllFalse();
    g_handles[idx] = .{};
    return abi.dllTrue();
}

pub export fn IcmpSendEcho(
    icmp_handle: ?*anyopaque,
    destination_address: u32,
    request_data: ?*const anyopaque,
    request_size: u16,
    request_options: ?*const IP_OPTION_INFORMATION,
    reply_buffer: ?*anyopaque,
    reply_size: u32,
    timeout: u32,
) callconv(abi.win_cc) u32 {
    _ = timeout;
    const idx = indexFromHandle(icmp_handle) orelse return 0;
    if (g_handles[idx].kind != .ipv4) return 0;
    const buf = reply_buffer orelse return 0;
    const hdr_size: u32 = @sizeOf(ICMP_ECHO_REPLY);
    if (reply_size < hdr_size) return 0;

    g_handles[idx].seq +%= 1;
    const reply: *ICMP_ECHO_REPLY = @ptrCast(@alignCast(buf));
    const ttl: u8 = if (request_options) |opts| (if (opts.ttl != 0) opts.ttl else 128) else 128;

    if (!isIpv4Loopback(destination_address)) {
        reply.* = .{
            .address = destination_address,
            .status = IP_DEST_HOST_UNREACHABLE,
            .round_trip_time = 0,
            .data_size = 0,
            .reserved = 0,
            .data = null,
            .options = .{
                .ttl = ttl,
                .tos = 0,
                .flags = 0,
                .options_size = 0,
                .options_data = null,
            },
        };
        return 0;
    }

    const req_len: u32 = request_size;
    if (reply_size < hdr_size + req_len) {
        reply.* = .{
            .address = destination_address,
            .status = IP_BUF_TOO_SMALL,
            .round_trip_time = 0,
            .data_size = 0,
            .reserved = 0,
            .data = null,
            .options = .{ .ttl = ttl, .tos = 0, .flags = 0, .options_size = 0, .options_data = null },
        };
        return 0;
    }

    const base_bytes: [*]u8 = @ptrCast(buf);
    const payload_dst = base_bytes + hdr_size;
    if (request_data) |src| {
        if (request_size > 0) {
            const src_bytes: [*]const u8 = @ptrCast(src);
            @memcpy(payload_dst[0..request_size], src_bytes[0..request_size]);
        }
    }

    reply.* = .{
        .address = destination_address,
        .status = IP_SUCCESS,
        .round_trip_time = 0,
        .data_size = request_size,
        .reserved = 0,
        .data = if (request_size > 0) @ptrCast(payload_dst) else null,
        .options = .{
            .ttl = ttl,
            .tos = if (request_options) |opts| opts.tos else 0,
            .flags = if (request_options) |opts| opts.flags else 0,
            .options_size = 0,
            .options_data = null,
        },
    };
    return 1;
}

pub export fn IcmpSendEcho2(
    icmp_handle: ?*anyopaque,
    event: ?*anyopaque,
    apc_routine: ?*anyopaque,
    apc_context: ?*anyopaque,
    destination_address: u32,
    request_data: ?*const anyopaque,
    request_size: u16,
    request_options: ?*const IP_OPTION_INFORMATION,
    reply_buffer: ?*anyopaque,
    reply_size: u32,
    timeout: u32,
) callconv(abi.win_cc) u32 {
    _ = event;
    _ = apc_routine;
    _ = apc_context;
    return IcmpSendEcho(
        icmp_handle,
        destination_address,
        request_data,
        request_size,
        request_options,
        reply_buffer,
        reply_size,
        timeout,
    );
}

pub export fn IcmpSendEcho2Ex(
    icmp_handle: ?*anyopaque,
    event: ?*anyopaque,
    apc_routine: ?*anyopaque,
    apc_context: ?*anyopaque,
    source_address: u32,
    destination_address: u32,
    request_data: ?*const anyopaque,
    request_size: u16,
    request_options: ?*const IP_OPTION_INFORMATION,
    reply_buffer: ?*anyopaque,
    reply_size: u32,
    timeout: u32,
) callconv(abi.win_cc) u32 {
    _ = source_address;
    return IcmpSendEcho2(
        icmp_handle,
        event,
        apc_routine,
        apc_context,
        destination_address,
        request_data,
        request_size,
        request_options,
        reply_buffer,
        reply_size,
        timeout,
    );
}

pub export fn Icmp6SendEcho2(
    icmp_handle: ?*anyopaque,
    event: ?*anyopaque,
    apc_routine: ?*anyopaque,
    apc_context: ?*anyopaque,
    source_address: ?*const anyopaque,
    destination_address: ?*const IPV6_ADDRESS_EX,
    request_data: ?*const anyopaque,
    request_size: u16,
    request_options: ?*const IP_OPTION_INFORMATION,
    reply_buffer: ?*anyopaque,
    reply_size: u32,
    timeout: u32,
) callconv(abi.win_cc) u32 {
    _ = event;
    _ = apc_routine;
    _ = apc_context;
    _ = source_address;
    _ = request_options;
    _ = timeout;

    const idx = indexFromHandle(icmp_handle) orelse return 0;
    if (g_handles[idx].kind != .ipv6) return 0;
    const dst = destination_address orelse return 0;
    const buf = reply_buffer orelse return 0;
    const hdr_size: u32 = @sizeOf(ICMPV6_ECHO_REPLY);
    if (reply_size < hdr_size) return 0;

    g_handles[idx].seq +%= 1;
    const reply: *ICMPV6_ECHO_REPLY = @ptrCast(@alignCast(buf));

    if (!isIpv6Loopback(&dst.sin6_addr)) {
        reply.* = .{
            .address = dst.*,
            .status = IP_DEST_HOST_UNREACHABLE,
            .round_trip_time = 0,
        };
        return 0;
    }

    if (reply_size < hdr_size + @as(u32, request_size)) {
        reply.* = .{
            .address = dst.*,
            .status = IP_BUF_TOO_SMALL,
            .round_trip_time = 0,
        };
        return 0;
    }

    reply.* = .{
        .address = dst.*,
        .status = IP_SUCCESS,
        .round_trip_time = 0,
    };

    if (request_data) |src| {
        if (request_size > 0) {
            const base_bytes: [*]u8 = @ptrCast(buf);
            const src_bytes: [*]const u8 = @ptrCast(src);
            @memcpy((base_bytes + hdr_size)[0..request_size], src_bytes[0..request_size]);
        }
    }
    return 1;
}

pub export fn IcmpParseReplies(reply_buffer: ?*anyopaque, reply_size: u32) callconv(abi.win_cc) u32 {
    const buf = reply_buffer orelse return 0;
    const hdr_size: u32 = @sizeOf(ICMP_ECHO_REPLY);
    if (reply_size < hdr_size) return 0;
    const reply: *const ICMP_ECHO_REPLY = @ptrCast(@alignCast(buf));
    if (reply.status != IP_SUCCESS) return 0;
    if (hdr_size + @as(u32, reply.data_size) > reply_size) return 0;
    return 1;
}

test "icmp IPv4 loopback echo roundtrip and IcmpParseReplies" {
    const h = IcmpCreateFile();
    try std.testing.expect(h != null);
    defer _ = IcmpCloseHandle(h);

    const payload = "VodkaPing";
    var reply_buf: [256]u8 align(@alignOf(ICMP_ECHO_REPLY)) = @splat(0);
    const loopback: u32 = @bitCast([4]u8{ 127, 0, 0, 1 });
    var opts = IP_OPTION_INFORMATION{ .ttl = 64, .tos = 0, .flags = 0, .options_size = 0, .options_data = null };

    const count = IcmpSendEcho(h, loopback, payload.ptr, @intCast(payload.len), &opts, &reply_buf, reply_buf.len, 1000);
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(@as(u32, 1), IcmpParseReplies(&reply_buf, reply_buf.len));

    const reply: *const ICMP_ECHO_REPLY = @ptrCast(@alignCast(&reply_buf));
    try std.testing.expectEqual(IP_SUCCESS, reply.status);
    try std.testing.expectEqual(@as(u8, 64), reply.options.ttl);
    try std.testing.expectEqual(@as(u16, payload.len), reply.data_size);
    const data_ptr: [*]const u8 = @ptrCast(reply.data.?);
    try std.testing.expectEqualStrings(payload, data_ptr[0..reply.data_size]);

    const remote: u32 = @bitCast([4]u8{ 192, 0, 2, 1 });
    try std.testing.expectEqual(@as(u32, 0), IcmpSendEcho2Ex(h, null, null, null, 0, remote, payload.ptr, @intCast(payload.len), null, &reply_buf, reply_buf.len, 500));
    try std.testing.expectEqual(IP_DEST_HOST_UNREACHABLE, reply.status);
}

test "icmp IPv6 loopback echo" {
    const h6 = Icmp6CreateFile();
    try std.testing.expect(h6 != null);
    defer _ = IcmpCloseHandle(h6);

    var dst = IPV6_ADDRESS_EX{
        .sin6_port = 0,
        .sin6_flowinfo = 0,
        .sin6_addr = .{ 0, 0, 0, 0, 0, 0, 0, std.mem.nativeToBig(u16, 1) },
        .sin6_scope_id = 0,
    };
    const msg = "v6ok";
    var buf: [128]u8 align(@alignOf(ICMPV6_ECHO_REPLY)) = @splat(0);
    const count = Icmp6SendEcho2(h6, null, null, null, null, &dst, msg.ptr, @intCast(msg.len), null, &buf, buf.len, 1000);
    try std.testing.expectEqual(@as(u32, 1), count);
    const rep: *const ICMPV6_ECHO_REPLY = @ptrCast(@alignCast(&buf));
    try std.testing.expectEqual(IP_SUCCESS, rep.status);
}
