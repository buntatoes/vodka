// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch iphlpapi.dll (IP Helper API).
// Backed by net/net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net/net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn GetAdaptersInfo(buf: ?*net.IpAdapterInfo, size_ptr: ?*u32) callconv(win_cc) u32 {
    return net.iphGetAdaptersInfo(buf, size_ptr);
}

pub export fn GetAdaptersAddresses(family: u32, flags: u32, _: ?*anyopaque, buf: ?*anyopaque, size_ptr: ?*u32) callconv(win_cc) u32 {
    return net.iphGetAdaptersAddresses(family, flags, buf, size_ptr);
}

pub export fn GetIpAddrTable(tbl: ?*net.MibIpAddrTable, size_ptr: ?*u32, _: i32) callconv(win_cc) u32 {
    return net.iphGetIpAddrTable(tbl, size_ptr);
}

pub export fn GetIfTable(tbl: ?*net.MibIfTable, size_ptr: ?*u32, _: i32) callconv(win_cc) u32 {
    return net.iphGetIfTable(tbl, size_ptr);
}

pub export fn GetIfTable2(tbl_out: ?*?*net.MibIfTable2) callconv(win_cc) u32 {
    return net.iphGetIfTable2(tbl_out);
}

pub export fn GetIfTable2Ex(_: u32, tbl_out: ?*?*net.MibIfTable2) callconv(win_cc) u32 {
    return net.iphGetIfTable2(tbl_out);
}

pub export fn GetIfEntry(row: ?*net.MibIfRow) callconv(win_cc) u32 {
    return net.iphGetIfEntry(row);
}

pub export fn GetIfEntry2(row: ?*net.MibIfRow2) callconv(win_cc) u32 {
    return net.iphGetIfEntry2(row);
}

pub export fn GetIfEntry2Ex(_: u32, row: ?*net.MibIfRow2) callconv(win_cc) u32 {
    return net.iphGetIfEntry2(row);
}

pub export fn FreeMibTable(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn GetNumberOfInterfaces(out: ?*u32) callconv(win_cc) u32 {
    return net.iphGetNumberOfInterfaces(out);
}

pub export fn GetBestInterface(dest_ip: u32, idx_out: ?*u32) callconv(win_cc) u32 {
    return net.iphGetBestInterface(dest_ip, idx_out);
}

pub export fn GetBestInterfaceEx(dest: ?*const net.SockAddr, idx_out: ?*u32) callconv(win_cc) u32 {
    return net.iphGetBestInterfaceEx(dest, idx_out);
}

pub export fn GetBestRoute(dest_ip: u32, src_ip: u32, route_out: ?*net.MibIpForwardRow) callconv(win_cc) u32 {
    return net.iphGetBestRoute(dest_ip, src_ip, route_out);
}

pub export fn GetNetworkParams(fi: ?*net.FixedInfo, size_ptr: ?*u32) callconv(win_cc) u32 {
    return net.iphGetNetworkParams(fi, size_ptr);
}

pub export fn GetTcpTable(buf: ?[*]u8, size_ptr: ?*u32, _: i32) callconv(win_cc) u32 {
    return net.iphGetTcpTable(buf, size_ptr);
}

pub export fn GetTcpTable2(buf: ?[*]u8, size_ptr: ?*u32, _: i32) callconv(win_cc) u32 {
    return net.iphGetTcpTable(buf, size_ptr);
}

pub export fn GetExtendedTcpTable(buf: ?[*]u8, size_ptr: ?*u32, _: i32, _: u32, _: u32, _: u32) callconv(win_cc) u32 {
    return net.iphGetTcpTable(buf, size_ptr);
}

pub export fn GetUdpTable(buf: ?[*]u8, size_ptr: ?*u32, _: i32) callconv(win_cc) u32 {
    return net.iphGetUdpTable(buf, size_ptr);
}

pub export fn GetExtendedUdpTable(buf: ?[*]u8, size_ptr: ?*u32, _: i32, _: u32, _: u32, _: u32) callconv(win_cc) u32 {
    return net.iphGetUdpTable(buf, size_ptr);
}

pub export fn GetIpForwardTable(tbl: ?*net.MibIpForwardTable, size_ptr: ?*u32, _: i32) callconv(win_cc) u32 {
    return net.iphGetIpForwardTable(tbl, size_ptr);
}

pub export fn NotifyAddrChange(handle: ?*usize, ov: ?*anyopaque) callconv(win_cc) u32 {
    if (handle) |h| h.* = 0x3100;
    return if (ov != null) net.ERROR_IO_PENDING else net.ERROR_SUCCESS;
}

pub export fn CancelIPChangeNotify(_: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn NotifyIpInterfaceChange(_: u16, _: ?*const anyopaque, _: ?*anyopaque, _: u8, handle: ?*usize) callconv(win_cc) u32 {
    if (handle) |h| h.* = 0x3101;
    return net.ERROR_SUCCESS;
}

pub export fn NotifyRouteChange2(_: u16, _: ?*const anyopaque, _: ?*anyopaque, _: u8, handle: ?*usize) callconv(win_cc) u32 {
    if (handle) |h| h.* = 0x3102;
    return net.ERROR_SUCCESS;
}

pub export fn NotifyUnicastIpAddressChange(_: u16, _: ?*const anyopaque, _: ?*anyopaque, _: u8, handle: ?*usize) callconv(win_cc) u32 {
    if (handle) |h| h.* = 0x3103;
    return net.ERROR_SUCCESS;
}

pub export fn CancelMibChangeNotify2(_: usize) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn ConvertInterfaceIndexToLuid(idx: u32, luid_out: ?*net.Luid) callconv(win_cc) u32 {
    return net.iphConvertIndexToLuid(idx, luid_out);
}

pub export fn ConvertInterfaceLuidToIndex(luid: ?*const net.Luid, idx_out: ?*u32) callconv(win_cc) u32 {
    return net.iphConvertLuidToIndex(luid, idx_out);
}

pub export fn ConvertInterfaceLuidToNameA(luid: ?*const net.Luid, name: ?[*]u8, len: usize) callconv(win_cc) u32 {
    return net.iphConvertLuidToNameA(luid, name, len);
}

pub export fn ConvertInterfaceLuidToNameW(luid: ?*const net.Luid, name: ?[*]u16, len: usize) callconv(win_cc) u32 {
    return net.iphConvertLuidToNameW(luid, name, len);
}

pub export fn ConvertInterfaceNameToLuidA(name: ?[*:0]const u8, luid_out: ?*net.Luid) callconv(win_cc) u32 {
    return net.iphConvertNameToLuidA(name, luid_out);
}

pub export fn ConvertInterfaceNameToLuidW(name: ?[*:0]const u16, luid_out: ?*net.Luid) callconv(win_cc) u32 {
    return net.iphConvertNameToLuidW(name, luid_out);
}

pub export fn ConvertInterfaceLuidToGuid(luid: ?*const net.Luid, guid_out: ?*net.Guid) callconv(win_cc) u32 {
    return net.iphConvertLuidToGuid(luid, guid_out);
}

pub export fn ConvertInterfaceLuidToAlias(luid: ?*const net.Luid, alias: ?[*]u16, len: usize) callconv(win_cc) u32 {
    return net.iphConvertLuidToNameW(luid, alias, len);
}

pub export fn ConvertInterfaceAliasToLuid(alias: ?[*:0]const u16, luid_out: ?*net.Luid) callconv(win_cc) u32 {
    return net.iphConvertNameToLuidW(alias, luid_out);
}

pub export fn ConvertLengthToIpv4Mask(mask_len: u32, mask_out: ?*u32) callconv(win_cc) u32 {
    return net.iphConvertLengthToIpv4Mask(mask_len, mask_out);
}

pub export fn if_indextoname(idx: u32, name_buf: ?[*]u8) callconv(win_cc) ?[*:0]u8 {
    var luid: net.Luid = .{ .value = 0 };
    if (net.iphConvertIndexToLuid(idx, &luid) != net.ERROR_SUCCESS) return null;
    if (net.iphConvertLuidToNameA(&luid, name_buf, 256) != net.ERROR_SUCCESS) return null;
    return @ptrCast(name_buf);
}

pub export fn if_nametoindex(name: ?[*:0]const u8) callconv(win_cc) u32 {
    var luid: net.Luid = .{ .value = 0 };
    if (net.iphConvertNameToLuidA(name, &luid) != net.ERROR_SUCCESS) return 0;
    var idx: u32 = 0;
    if (net.iphConvertLuidToIndex(&luid, &idx) != net.ERROR_SUCCESS) return 0;
    return idx;
}

pub export fn IcmpCreateFile() callconv(win_cc) usize {
    return 0x3201;
}

pub export fn Icmp6CreateFile() callconv(win_cc) usize {
    return 0x3202;
}

pub export fn IcmpCloseHandle(h: usize) callconv(win_cc) i32 {
    return if (h == 0x3201 or h == 0x3202) 1 else 0;
}

pub export fn IcmpSendEcho(
    h: usize,
    dest: u32,
    req_data: ?[*]const u8,
    req_size: u16,
    _: ?*anyopaque,
    reply_buf: ?[*]u8,
    reply_size: u32,
    _: u32,
) callconv(win_cc) u32 {
    return net.iphIcmpSendEcho(h, dest, req_data, req_size, reply_buf, reply_size);
}

pub export fn IcmpSendEcho2(
    h: usize,
    _: usize,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    dest: u32,
    req_data: ?[*]const u8,
    req_size: u16,
    _: ?*anyopaque,
    reply_buf: ?[*]u8,
    reply_size: u32,
    _: u32,
) callconv(win_cc) u32 {
    return net.iphIcmpSendEcho(h, dest, req_data, req_size, reply_buf, reply_size);
}

pub export fn IcmpParseReplies(_: ?*anyopaque, reply_size: u32) callconv(win_cc) u32 {
    return if (reply_size >= @sizeOf(net.IcmpEchoReply)) 1 else 0;
}

pub export fn SendARP(_: u32, _: u32, mac_out: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) u32 {
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    if (mac_out == null or lp.* < 6) {
        lp.* = 6;
        return net.ERROR_INSUFFICIENT_BUFFER;
    }
    mac_out.?[0..6].* = .{ 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x01 };
    lp.* = 6;
    return net.ERROR_SUCCESS;
}

test "Vodka PE iphlpapi GetBestInterface and GetNumberOfInterfaces" {
    var idx: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), GetBestInterface(0x0100007F, &idx));
    try std.testing.expectEqual(@as(u32, 1), idx);
    var count: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), GetNumberOfInterfaces(&count));
    try std.testing.expectEqual(@as(u32, 2), count);
}
