// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE inetmib1.dll (x86_64, i386, aarch64).
// From-scratch Internet MIB-II SNMP Extension Agent DLL.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

var g_mib2_ids = [_]u32{ 1, 3, 6, 1, 2, 1 };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn SnmpExtensionInit(
    _: u32,
    out_trap_event: ?*?*anyopaque,
    out_supported_view: ?*sc.AsnObjectIdentifier,
) callconv(win_cc) DllBool {
    if (out_trap_event) |ev| ev.* = null;
    if (out_supported_view) |oid| {
        oid.* = .{ .idLength = g_mib2_ids.len, .ids = &g_mib2_ids };
    }
    return sc.dllTrue();
}

pub export fn SnmpExtensionInitEx(out_next_view: ?*sc.AsnObjectIdentifier) callconv(win_cc) DllBool {
    if (out_next_view) |oid| oid.* = .{};
    return sc.dllFalse();
}

pub export fn SnmpExtensionQuery(
    _: u8,
    _: ?*sc.SnmpVarBindList,
    err_status: ?*i32,
    err_index: ?*i32,
) callconv(win_cc) DllBool {
    if (err_status) |s| s.* = 2; // SNMP_ERRORSTATUS_NOSUCHNAME
    if (err_index) |i| i.* = 1;
    return sc.dllTrue();
}

pub export fn SnmpExtensionTrap(
    _: ?*sc.AsnObjectIdentifier,
    _: ?*i32,
    _: ?*i32,
    _: ?*u32,
    _: ?*sc.SnmpVarBindList,
) callconv(win_cc) DllBool {
    return sc.dllFalse();
}
