// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wsnmp32.dll (x86_64, i386, aarch64).
// From-scratch WinSNMP v2.0 Session & Mode Management API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub const SNMPAPI_FAILURE: u32 = 0;
pub const SNMPAPI_SUCCESS: u32 = 1;

var g_translate_mode = std.atomic.Value(u32).init(1);
var g_retransmit_mode = std.atomic.Value(u32).init(1);
var g_next_session = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn SnmpStartup(
    major: ?*u32,
    minor: ?*u32,
    level: ?*u32,
    translate: ?*u32,
    retransmit: ?*u32,
) callconv(win_cc) u32 {
    if (major) |p| p.* = 2;
    if (minor) |p| p.* = 0;
    if (level) |p| p.* = 2; // SNMPAPI_V2_SUPPORT
    if (translate) |p| p.* = g_translate_mode.load(.acquire);
    if (retransmit) |p| p.* = g_retransmit_mode.load(.acquire);
    return SNMPAPI_SUCCESS;
}

pub export fn SnmpCleanup() callconv(win_cc) u32 {
    return SNMPAPI_SUCCESS;
}

pub export fn SnmpSetTranslateMode(mode: u32) callconv(win_cc) u32 {
    g_translate_mode.store(mode, .release);
    return SNMPAPI_SUCCESS;
}

pub export fn SnmpGetTranslateMode(out_mode: ?*u32) callconv(win_cc) u32 {
    const out = out_mode orelse return SNMPAPI_FAILURE;
    out.* = g_translate_mode.load(.acquire);
    return SNMPAPI_SUCCESS;
}

pub export fn SnmpSetRetransmitMode(mode: u32) callconv(win_cc) u32 {
    g_retransmit_mode.store(mode, .release);
    return SNMPAPI_SUCCESS;
}

pub export fn SnmpGetRetransmitMode(out_mode: ?*u32) callconv(win_cc) u32 {
    const out = out_mode orelse return SNMPAPI_FAILURE;
    out.* = g_retransmit_mode.load(.acquire);
    return SNMPAPI_SUCCESS;
}

pub export fn SnmpOpen(_: ?*anyopaque, _: u32) callconv(win_cc) ?*anyopaque {
    const id = g_next_session.fetchAdd(1, .acq_rel);
    return @ptrFromInt(0x534E0000 + id);
}

pub export fn SnmpCreateSession(_: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    const id = g_next_session.fetchAdd(1, .acq_rel);
    return @ptrFromInt(0x534E0000 + id);
}

pub export fn SnmpClose(session: ?*anyopaque) callconv(win_cc) u32 {
    return if (session != null) SNMPAPI_SUCCESS else SNMPAPI_FAILURE;
}

pub export fn SnmpGetLastError(_: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

test "wsnmp32 startup, modes and session open/close" {
    var maj: u32 = 0;
    var min: u32 = 0;
    try std.testing.expectEqual(SNMPAPI_SUCCESS, SnmpStartup(&maj, &min, null, null, null));
    try std.testing.expectEqual(@as(u32, 2), maj);
    const s = SnmpOpen(null, 0).?;
    try std.testing.expectEqual(SNMPAPI_SUCCESS, SnmpClose(s));
    try std.testing.expectEqual(SNMPAPI_SUCCESS, SnmpCleanup());
}
