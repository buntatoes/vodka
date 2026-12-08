// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows Network I/O Subsystem driver (netio.sys).
// Implements NET_LUID <-> GUID / Name / Alias / Index conversions, IPv4 CIDR
// subnet mask math, MIB interface/unicast/route tables, change notifications,
// and Winsock Kernel (WSK) registration.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// NETIO / MIB / WSK ABI Structures
// ---------------------------------------------------------------------------
pub const IF_TYPE_ETHERNET_CSMACD: u16 = 6;
pub const IF_TYPE_SOFTWARE_LOOPBACK: u16 = 24;

pub const MIB_IPINTERFACE_ROW = extern struct {
    family: u16 = 2, // AF_INET
    pad0: u16 = 0,
    pad1: u32 = 0,
    interface_luid: drv.NET_LUID = .{},
    interface_index: u32 = 0,
    max_reassembly_size: u32 = 65535,
    interface_identifier: u64 = 0,
    nl_mtu: u32 = 1500,
    site_prefix_length: u32 = 0,
    metric: u32 = 25,
    connected: u8 = 1,
    reserved: [3]u8 = .{ 0, 0, 0 },
};

pub const MIB_IPINTERFACE_TABLE = extern struct {
    num_entries: u32 = 0,
    pad: u32 = 0,
    table: [2]MIB_IPINTERFACE_ROW = @splat(.{}),
};

pub const MIB_UNICASTIPADDRESS_ROW = extern struct {
    family: u16 = 2,
    pad0: u16 = 0,
    ipv4_addr: [4]u8 = .{ 0, 0, 0, 0 },
    interface_luid: drv.NET_LUID = .{},
    interface_index: u32 = 0,
    prefix_origin: u32 = 1,
    suffix_origin: u32 = 1,
    on_link_prefix_length: u8 = 24,
    dad_state: u8 = 4, // IpDadStatePreferred
    reserved: [2]u8 = .{ 0, 0 },
};

pub const MIB_UNICASTIPADDRESS_TABLE = extern struct {
    num_entries: u32 = 0,
    pad: u32 = 0,
    table: [2]MIB_UNICASTIPADDRESS_ROW = @splat(.{}),
};

pub const MIB_IPFORWARD_ROW2 = extern struct {
    interface_luid: drv.NET_LUID = .{},
    interface_index: u32 = 0,
    dest_prefix_len: u8 = 0,
    pad: [3]u8 = .{ 0, 0, 0 },
    dest_ipv4: [4]u8 = .{ 0, 0, 0, 0 },
    next_hop_ipv4: [4]u8 = .{ 0, 0, 0, 0 },
    metric: u32 = 10,
};

pub const MIB_IPFORWARD_TABLE2 = extern struct {
    num_entries: u32 = 0,
    pad: u32 = 0,
    table: [2]MIB_IPFORWARD_ROW2 = @splat(.{}),
};

pub const WSK_REGISTRATION = extern struct {
    reserved_registration_state: u64 = 0,
    reserved_registration_context: ?*anyopaque = null,
    reserved_registration_lock: usize = 0,
};

pub const WSK_PROVIDER_NPI = extern struct {
    client: ?*anyopaque = null,
    dispatch: ?*const anyopaque = null,
};

// Built-in Vodka virtual NICs: index 1 = loopback (127.0.0.1), index 2 = ethernet_0 (10.0.2.15)
const LUID_LOOPBACK = drv.NET_LUID.make(IF_TYPE_SOFTWARE_LOOPBACK, 0);
const LUID_ETH0 = drv.NET_LUID.make(IF_TYPE_ETHERNET_CSMACD, 0);

var g_mib_pool: drv.FixedPool(512, 32) = .{};
var g_lock: drv.SpinLock = .{};
var g_notifies: [16]bool = @splat(false);
var g_wsk_dispatch_sentinel: u64 = 0x57534B5F4E504931;

fn prefixForIfType(if_type: u16) []const u8 {
    return switch (if_type) {
        IF_TYPE_ETHERNET_CSMACD => "ethernet",
        IF_TYPE_SOFTWARE_LOOPBACK => "loopback",
        71 => "wireless",
        131 => "tunnel",
        else => "iftype",
    };
}

fn ifTypeFromPrefix(prefix: []const u8) ?u16 {
    if (utf16.eqlAsciiIgnoreCase(prefix, "ethernet")) return IF_TYPE_ETHERNET_CSMACD;
    if (utf16.eqlAsciiIgnoreCase(prefix, "loopback")) return IF_TYPE_SOFTWARE_LOOPBACK;
    if (utf16.eqlAsciiIgnoreCase(prefix, "wireless")) return 71;
    if (utf16.eqlAsciiIgnoreCase(prefix, "tunnel")) return 131;
    return null;
}

// ---------------------------------------------------------------------------
// Exported NETIO API (25 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn ConvertInterfaceLuidToGuid(
    interface_luid: ?*const drv.NET_LUID,
    interface_guid: ?*abi.Guid,
) callconv(win_cc) i32 {
    const luid = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    const guid = interface_guid orelse return drv.STATUS_INVALID_PARAMETER;
    // Bijective deterministic encoding of NET_LUID into a Vodka namespace GUID
    guid.* = .{
        .data1 = @truncate(luid.value),
        .data2 = @truncate(luid.value >> 32),
        .data3 = @truncate(luid.value >> 48),
        .data4 = .{ 0x56, 0x44, 0x4B, 0x4E, 0x45, 0x54, 0x49, 0x4F }, // "VDKNETIO"
    };
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceGuidToLuid(
    interface_guid: ?*const abi.Guid,
    interface_luid: ?*drv.NET_LUID,
) callconv(win_cc) i32 {
    const guid = interface_guid orelse return drv.STATUS_INVALID_PARAMETER;
    const luid = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    const val: u64 = @as(u64, guid.data1) |
        (@as(u64, guid.data2) << 32) |
        (@as(u64, guid.data3) << 48);
    luid.* = .{ .value = val };
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceLuidToIndex(
    interface_luid: ?*const drv.NET_LUID,
    interface_index: ?*u32,
) callconv(win_cc) i32 {
    const luid = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    const out = interface_index orelse return drv.STATUS_INVALID_PARAMETER;
    if (luid.value == LUID_LOOPBACK.value) {
        out.* = 1;
        return drv.STATUS_SUCCESS;
    }
    if (luid.value == LUID_ETH0.value) {
        out.* = 2;
        return drv.STATUS_SUCCESS;
    }
    out.* = @as(u32, luid.netLuidIndex()) + 3;
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceIndexToLuid(
    interface_index: u32,
    interface_luid: ?*drv.NET_LUID,
) callconv(win_cc) i32 {
    const out = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    if (interface_index == 0) return drv.STATUS_INVALID_PARAMETER;
    if (interface_index == 1) {
        out.* = LUID_LOOPBACK;
        return drv.STATUS_SUCCESS;
    }
    if (interface_index == 2) {
        out.* = LUID_ETH0;
        return drv.STATUS_SUCCESS;
    }
    out.* = drv.NET_LUID.make(IF_TYPE_ETHERNET_CSMACD, @intCast((interface_index - 3) & 0xFFFFFF));
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceLuidToNameA(
    interface_luid: ?*const drv.NET_LUID,
    interface_name: ?[*]u8,
    length: usize,
) callconv(win_cc) i32 {
    const luid = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    const dst = interface_name orelse return drv.STATUS_INVALID_PARAMETER;
    var tmp: [64]u8 = @splat(0);
    const slice = std.fmt.bufPrint(&tmp, "{s}_{d}", .{ prefixForIfType(luid.ifType()), luid.netLuidIndex() }) catch return drv.STATUS_BUFFER_TOO_SMALL;
    if (length < slice.len + 1) return drv.STATUS_BUFFER_TOO_SMALL;
    @memcpy(dst[0..slice.len], slice);
    dst[slice.len] = 0;
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceLuidToNameW(
    interface_luid: ?*const drv.NET_LUID,
    interface_name: ?[*]u16,
    length: usize,
) callconv(win_cc) i32 {
    const dst = interface_name orelse return drv.STATUS_INVALID_PARAMETER;
    var abuf: [64]u8 = @splat(0);
    const st = ConvertInterfaceLuidToNameA(interface_luid, &abuf, abuf.len);
    if (st != drv.STATUS_SUCCESS) return st;
    const alen = utf16.lenA(@ptrCast(&abuf));
    if (length < alen + 1) return drv.STATUS_BUFFER_TOO_SMALL;
    _ = utf16.asciiToUtf16Buf(abuf[0..alen], dst[0..length]);
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceNameToLuidA(
    interface_name: ?[*:0]const u8,
    interface_luid: ?*drv.NET_LUID,
) callconv(win_cc) i32 {
    const np = interface_name orelse return drv.STATUS_INVALID_PARAMETER;
    const out = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    const s = np[0..utf16.lenA(np)];
    const us = std.mem.indexOfScalar(u8, s, '_') orelse return drv.STATUS_INVALID_PARAMETER;
    const if_type = ifTypeFromPrefix(s[0..us]) orelse return drv.STATUS_NOT_FOUND;
    const idx = std.fmt.parseInt(u24, s[us + 1 ..], 10) catch return drv.STATUS_INVALID_PARAMETER;
    out.* = drv.NET_LUID.make(if_type, idx);
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceNameToLuidW(
    interface_name: ?[*:0]const u16,
    interface_luid: ?*drv.NET_LUID,
) callconv(win_cc) i32 {
    const np = interface_name orelse return drv.STATUS_INVALID_PARAMETER;
    var abuf: [64]u8 = @splat(0);
    const wlen = utf16.lenW(np);
    _ = utf16.utf16ToAsciiBuf(np[0..wlen], &abuf);
    return ConvertInterfaceNameToLuidA(@ptrCast(&abuf), interface_luid);
}

pub export fn ConvertInterfaceLuidToAlias(
    interface_luid: ?*const drv.NET_LUID,
    interface_alias: ?[*]u16,
    length: usize,
) callconv(win_cc) i32 {
    const luid = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    const dst = interface_alias orelse return drv.STATUS_INVALID_PARAMETER;
    const alias: []const u8 = if (luid.value == LUID_LOOPBACK.value)
        "Loopback Pseudo-Interface 1"
    else if (luid.value == LUID_ETH0.value)
        "Ethernet"
    else
        "Vodka Virtual Adapter";
    if (length < alias.len + 1) return drv.STATUS_BUFFER_TOO_SMALL;
    _ = utf16.asciiToUtf16Buf(alias, dst[0..length]);
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertInterfaceAliasToLuid(
    interface_alias: ?[*:0]const u16,
    interface_luid: ?*drv.NET_LUID,
) callconv(win_cc) i32 {
    const ap = interface_alias orelse return drv.STATUS_INVALID_PARAMETER;
    const out = interface_luid orelse return drv.STATUS_INVALID_PARAMETER;
    const s = ap[0..utf16.lenW(ap)];
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "Loopback Pseudo-Interface 1")) {
        out.* = LUID_LOOPBACK;
        return drv.STATUS_SUCCESS;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "Ethernet")) {
        out.* = LUID_ETH0;
        return drv.STATUS_SUCCESS;
    }
    return drv.STATUS_NOT_FOUND;
}

pub export fn ConvertLengthToIpv4Mask(mask_length: u32, mask: ?*u32) callconv(win_cc) i32 {
    const out = mask orelse return drv.STATUS_INVALID_PARAMETER;
    if (mask_length > 32) {
        out.* = 0xFFFFFFFF;
        return drv.STATUS_INVALID_PARAMETER;
    }
    const host_mask: u32 = if (mask_length == 0)
        0
    else
        @as(u32, 0xFFFFFFFF) << @as(u5, @intCast(32 - mask_length));
    // Windows IN_ADDR is network byte order (big-endian)
    out.* = std.mem.nativeToBig(u32, host_mask);
    return drv.STATUS_SUCCESS;
}

pub export fn ConvertIpv4MaskToLength(mask: u32, mask_length: ?*u8) callconv(win_cc) i32 {
    const out = mask_length orelse return drv.STATUS_INVALID_PARAMETER;
    const host_mask: u32 = std.mem.bigToNative(u32, mask);
    // Verify contiguous leading 1s: (~host_mask) must be (2^k - 1)
    const inv: u32 = ~host_mask;
    if ((inv & (inv +% 1)) != 0) return drv.STATUS_INVALID_PARAMETER;
    out.* = @intCast(@popCount(host_mask));
    return drv.STATUS_SUCCESS;
}

pub export fn GetIpInterfaceTable(
    _: u16,
    table_out: ?*?*MIB_IPINTERFACE_TABLE,
) callconv(win_cc) i32 {
    const out = table_out orelse return drv.STATUS_INVALID_PARAMETER;
    const raw = g_mib_pool.alloc(@sizeOf(MIB_IPINTERFACE_TABLE), 0x49465442) orelse return drv.STATUS_NO_MEMORY;
    const tbl: *MIB_IPINTERFACE_TABLE = @ptrCast(@alignCast(raw));
    tbl.* = .{
        .num_entries = 2,
        .table = .{
            .{ .family = 2, .interface_luid = LUID_LOOPBACK, .interface_index = 1, .nl_mtu = 65536, .metric = 75 },
            .{ .family = 2, .interface_luid = LUID_ETH0, .interface_index = 2, .nl_mtu = 1500, .metric = 25 },
        },
    };
    out.* = tbl;
    return drv.STATUS_SUCCESS;
}

pub export fn GetUnicastIpAddressTable(
    _: u16,
    table_out: ?*?*MIB_UNICASTIPADDRESS_TABLE,
) callconv(win_cc) i32 {
    const out = table_out orelse return drv.STATUS_INVALID_PARAMETER;
    const raw = g_mib_pool.alloc(@sizeOf(MIB_UNICASTIPADDRESS_TABLE), 0x55495442) orelse return drv.STATUS_NO_MEMORY;
    const tbl: *MIB_UNICASTIPADDRESS_TABLE = @ptrCast(@alignCast(raw));
    tbl.* = .{
        .num_entries = 2,
        .table = .{
            .{ .family = 2, .ipv4_addr = .{ 127, 0, 0, 1 }, .interface_luid = LUID_LOOPBACK, .interface_index = 1, .on_link_prefix_length = 8 },
            .{ .family = 2, .ipv4_addr = .{ 10, 0, 2, 15 }, .interface_luid = LUID_ETH0, .interface_index = 2, .on_link_prefix_length = 24 },
        },
    };
    out.* = tbl;
    return drv.STATUS_SUCCESS;
}

pub export fn GetIpForwardTable2(
    _: u16,
    table_out: ?*?*MIB_IPFORWARD_TABLE2,
) callconv(win_cc) i32 {
    const out = table_out orelse return drv.STATUS_INVALID_PARAMETER;
    const raw = g_mib_pool.alloc(@sizeOf(MIB_IPFORWARD_TABLE2), 0x52545442) orelse return drv.STATUS_NO_MEMORY;
    const tbl: *MIB_IPFORWARD_TABLE2 = @ptrCast(@alignCast(raw));
    tbl.* = .{
        .num_entries = 2,
        .table = .{
            .{ .interface_luid = LUID_LOOPBACK, .interface_index = 1, .dest_prefix_len = 8, .dest_ipv4 = .{ 127, 0, 0, 0 }, .next_hop_ipv4 = .{ 0, 0, 0, 0 }, .metric = 1 },
            .{ .interface_luid = LUID_ETH0, .interface_index = 2, .dest_prefix_len = 0, .dest_ipv4 = .{ 0, 0, 0, 0 }, .next_hop_ipv4 = .{ 10, 0, 2, 2 }, .metric = 25 },
        },
    };
    out.* = tbl;
    return drv.STATUS_SUCCESS;
}

pub export fn FreeMibTable(memory: ?*anyopaque) callconv(win_cc) void {
    _ = g_mib_pool.free(memory);
}

fn allocNotify(out_handle: ?*?*anyopaque) i32 {
    const out = out_handle orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_notifies, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            out.* = @ptrFromInt(0x4E4E0001 + idx);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn NotifyIpInterfaceChange(
    _: u16,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: u8,
    notification_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return allocNotify(notification_handle);
}

pub export fn NotifyUnicastIpAddressChange(
    _: u16,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: u8,
    notification_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return allocNotify(notification_handle);
}

pub export fn CancelMibChangeNotify2(notification_handle: ?*anyopaque) callconv(win_cc) i32 {
    const raw = @intFromPtr(notification_handle orelse return drv.STATUS_INVALID_PARAMETER);
    if (raw < 0x4E4E0001) return drv.STATUS_INVALID_HANDLE;
    const idx = raw - 0x4E4E0001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx >= g_notifies.len or !g_notifies[idx]) return drv.STATUS_INVALID_HANDLE;
    g_notifies[idx] = false;
    return drv.STATUS_SUCCESS;
}

pub export fn WskRegister(
    _: ?*const anyopaque,
    wsk_registration: ?*WSK_REGISTRATION,
) callconv(win_cc) i32 {
    const reg = wsk_registration orelse return drv.STATUS_INVALID_PARAMETER;
    reg.reserved_registration_state = 1;
    reg.reserved_registration_context = @ptrCast(&g_wsk_dispatch_sentinel);
    return drv.STATUS_SUCCESS;
}

pub export fn WskDeregister(wsk_registration: ?*WSK_REGISTRATION) callconv(win_cc) void {
    if (wsk_registration) |reg| {
        reg.* = .{};
    }
}

pub export fn WskCaptureProviderNPI(
    wsk_registration: ?*WSK_REGISTRATION,
    _: u32,
    wsk_provider_npi: ?*WSK_PROVIDER_NPI,
) callconv(win_cc) i32 {
    const reg = wsk_registration orelse return drv.STATUS_INVALID_PARAMETER;
    const npi = wsk_provider_npi orelse return drv.STATUS_INVALID_PARAMETER;
    if (reg.reserved_registration_state == 0) return drv.STATUS_INVALID_HANDLE;
    npi.* = .{
        .client = reg.reserved_registration_context,
        .dispatch = @ptrCast(&g_wsk_dispatch_sentinel),
    };
    return drv.STATUS_SUCCESS;
}

pub export fn WskReleaseProviderNPI(_: ?*WSK_REGISTRATION) callconv(win_cc) void {}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "netio NET_LUID conversions, CIDR math, MIB tables, and WSK NPI" {
    var guid: abi.Guid = undefined;
    var luid_rt: drv.NET_LUID = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, ConvertInterfaceLuidToGuid(&LUID_ETH0, &guid));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, ConvertInterfaceGuidToLuid(&guid, &luid_rt));
    try std.testing.expectEqual(LUID_ETH0.value, luid_rt.value);

    var name_a: [32]u8 = @splat(0);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, ConvertInterfaceLuidToNameA(&LUID_ETH0, &name_a, 32));
    try std.testing.expectEqualStrings("ethernet_0", name_a[0..10]);
    var parsed_luid: drv.NET_LUID = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, ConvertInterfaceNameToLuidA(@ptrCast(&name_a), &parsed_luid));
    try std.testing.expectEqual(LUID_ETH0.value, parsed_luid.value);

    // CIDR /24 <-> 255.255.255.0 (network byte order = 0x00FFFFFF on little-endian)
    var mask: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, ConvertLengthToIpv4Mask(24, &mask));
    var prefix_len: u8 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, ConvertIpv4MaskToLength(mask, &prefix_len));
    try std.testing.expectEqual(@as(u8, 24), prefix_len);
    // Non-contiguous mask rejected
    try std.testing.expectEqual(drv.STATUS_INVALID_PARAMETER, ConvertIpv4MaskToLength(0x00FF00FF, &prefix_len));

    var utbl: ?*MIB_UNICASTIPADDRESS_TABLE = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, GetUnicastIpAddressTable(2, &utbl));
    try std.testing.expectEqual(@as(u32, 2), utbl.?.num_entries);
    try std.testing.expectEqualSlices(u8, &.{ 10, 0, 2, 15 }, &utbl.?.table[1].ipv4_addr);
    FreeMibTable(utbl);

    var reg: WSK_REGISTRATION = .{};
    var npi: WSK_PROVIDER_NPI = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, WskRegister(null, &reg));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, WskCaptureProviderNPI(&reg, 0, &npi));
    try std.testing.expect(npi.dispatch != null);
    WskReleaseProviderNPI(&reg);
    WskDeregister(&reg);
}
