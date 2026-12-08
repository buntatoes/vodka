// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE clusapi.dll (x86_64, i386, aarch64).
// From-scratch Failover Cluster API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn OpenCluster(_: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x434C0001);
}

pub export fn CloseCluster(h: ?*anyopaque) callconv(win_cc) DllBool {
    return if (h != null) sc.dllTrue() else sc.dllFalse();
}

pub export fn ClusterOpenEnum(h: ?*anyopaque, _: u32) callconv(win_cc) ?*anyopaque {
    return if (h != null) @ptrFromInt(0x43450001) else null;
}

pub export fn ClusterEnum(_: ?*anyopaque, _: u32, _: ?*u32, _: ?[*]u16, _: ?*u32) callconv(win_cc) u32 {
    return sc.ERROR_NO_MORE_ITEMS;
}

pub export fn ClusterCloseEnum(h: ?*anyopaque) callconv(win_cc) u32 {
    return if (h != null) sc.ERROR_SUCCESS else sc.ERROR_INVALID_HANDLE;
}

pub export fn GetClusterInformation(_: ?*anyopaque, name_buf: ?[*]u16, name_len: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return if (sc.writeUtf16SizedFromAscii("VODKA-CLUSTER", name_buf, name_len)) sc.ERROR_SUCCESS else sc.ERROR_MORE_DATA;
}

pub export fn GetNodeClusterState(_: ?[*:0]const u16, out_state: ?*u32) callconv(win_cc) u32 {
    const out = out_state orelse return sc.ERROR_INVALID_PARAMETER;
    out.* = 0; // ClusterStateNotInstalled
    return sc.ERROR_SUCCESS;
}
