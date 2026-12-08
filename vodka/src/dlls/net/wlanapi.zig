// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wlanapi.dll (Native Wi-Fi Client API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const WlanInterfaceInfoList = extern struct {
    dwNumberOfItems: u32,
    dwIndex: u32,
};

var g_wlan_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn WlanOpenHandle(client_ver: u32, _: ?*anyopaque, neg_ver: ?*u32, handle_out: ?*usize) callconv(win_cc) u32 {
    const out = handle_out orelse return net.ERROR_INVALID_PARAMETER;
    if (neg_ver) |v| v.* = if (client_ver >= 2) 2 else 1;
    out.* = 0xA100 + g_wlan_id.fetchAdd(1, .monotonic);
    return net.ERROR_SUCCESS;
}

pub export fn WlanCloseHandle(h: usize, _: ?*anyopaque) callconv(win_cc) u32 {
    return if (h != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}

pub export fn WlanAllocateMemory(size: u32) callconv(win_cc) ?*anyopaque {
    var ptr: ?*anyopaque = null;
    if (net.netApiBufferAllocate(size, &ptr) == net.ERROR_SUCCESS) return ptr;
    return null;
}

pub export fn WlanFreeMemory(ptr: ?*anyopaque) callconv(win_cc) void {
    _ = net.netApiBufferFree(ptr);
}

pub export fn WlanEnumInterfaces(h: usize, _: ?*anyopaque, list_out: ?*?*WlanInterfaceInfoList) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    const out = list_out orelse return net.ERROR_INVALID_PARAMETER;
    var raw: ?*anyopaque = null;
    const rc = net.netApiBufferAllocate(@sizeOf(WlanInterfaceInfoList), &raw);
    if (rc != net.ERROR_SUCCESS) return rc;
    const list: *WlanInterfaceInfoList = @ptrCast(@alignCast(raw.?));
    list.* = .{ .dwNumberOfItems = 0, .dwIndex = 0 };
    out.* = list;
    return net.ERROR_SUCCESS;
}

pub export fn WlanGetAvailableNetworkList(h: usize, _: ?*const net.Guid, _: u32, _: ?*anyopaque, list_out: ?*?*anyopaque) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    if (list_out) |p| p.* = null;
    return net.ERROR_NOT_FOUND;
}

pub export fn WlanQueryInterface(h: usize, _: ?*const net.Guid, _: u32, _: ?*anyopaque, size_out: ?*u32, data_out: ?*?*anyopaque, _: ?*u32) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    if (size_out) |s| s.* = 0;
    if (data_out) |d| d.* = null;
    return net.ERROR_NOT_FOUND;
}

pub export fn WlanScan(h: usize, _: ?*const net.Guid, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return if (h != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}

pub export fn WlanRegisterNotification(h: usize, _: u32, _: i32, _: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, prev: ?*u32) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    if (prev) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn WlanHostedNetworkQueryStatus(h: usize, status_out: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    if (status_out) |p| p.* = null;
    return net.ERROR_NOT_SUPPORTED;
}

pub export fn WlanHostedNetworkQueryProperty(h: usize, _: u32, size_out: ?*u32, data_out: ?*?*anyopaque, _: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    if (size_out) |s| s.* = 0;
    if (data_out) |d| d.* = null;
    return net.ERROR_NOT_SUPPORTED;
}

pub export fn WlanHostedNetworkQuerySecondaryKey(h: usize, len_out: ?*u32, data_out: ?*?*u8, _: ?*i32, _: ?*i32, _: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (h == 0) return net.ERROR_INVALID_HANDLE;
    if (len_out) |l| l.* = 0;
    if (data_out) |d| d.* = null;
    return net.ERROR_NOT_SUPPORTED;
}
