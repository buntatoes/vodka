// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mgmtapi.dll (x86_64, i386, aarch64).
// From-scratch SNMP Management API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn SnmpMgrOpen(_: ?[*:0]const u8, _: ?[*:0]const u8, _: i32, _: i32) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x4D470001);
}

pub export fn SnmpMgrClose(session: ?*anyopaque) callconv(win_cc) DllBool {
    return if (session != null) sc.dllTrue() else sc.dllFalse();
}

pub export fn SnmpMgrRequest(_: ?*anyopaque, _: u8, _: ?*sc.SnmpVarBindList, err_status: ?*i32, err_index: ?*i32) callconv(win_cc) i32 {
    if (err_status) |s| s.* = 0;
    if (err_index) |i| i.* = 0;
    return 0;
}

pub export fn SnmpMgrTrapListen(out_event: ?*?*anyopaque) callconv(win_cc) DllBool {
    if (out_event) |ev| ev.* = @ptrFromInt(0x4D540001);
    return sc.dllTrue();
}

pub export fn SnmpMgrGetTrap(_: ?*sc.AsnObjectIdentifier, _: ?*sc.AsnOctetString, _: ?*i32, _: ?*i32, _: ?*u32, _: ?*sc.SnmpVarBindList) callconv(win_cc) DllBool {
    return sc.dllFalse();
}

pub export fn SnmpMgrGetTrapEx(_: ?*sc.AsnObjectIdentifier, _: ?*sc.AsnOctetString, _: ?*sc.AsnOctetString, _: ?*i32, _: ?*i32, _: ?*sc.AsnOctetString, _: ?*u32, _: ?*sc.SnmpVarBindList) callconv(win_cc) DllBool {
    return sc.dllFalse();
}

pub export fn SnmpMgrStrToOid(_: ?[*:0]const u8, oid: ?*sc.AsnObjectIdentifier) callconv(win_cc) DllBool {
    if (oid) |o| o.* = .{};
    return sc.dllFalse();
}

pub export fn SnmpMgrOidToStr(oid: ?*const sc.AsnObjectIdentifier, out_str: ?*?[*:0]u8) callconv(win_cc) DllBool {
    const o = oid orelse return sc.dllFalse();
    const out = out_str orelse return sc.dllFalse();
    out.* = sc.snmpIdsToA(o.ids, o.idLength);
    return sc.dllTrue();
}

pub export fn SnmpMgrCtl(_: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: ?*u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}
