// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch dplayx.dll (DirectPlay Legacy Networking API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub export var gdwDPlaySPRefCount: u32 = 0;

const DPSPGUID_TCPIP = net.Guid{
    .data1 = 0x36E95EE0,
    .data2 = 0x8577,
    .data3 = 0x11CF,
    .data4 = .{ 0x96, 0x0C, 0x00, 0x80, 0xC7, 0x53, 0x4E, 0x82 },
};

const DpEnumCallbackA = *const fn (?*const net.Guid, ?[*:0]const u8, u32, u32, ?*anyopaque) callconv(win_cc) i32;
const DpEnumCallbackW = *const fn (?*const net.Guid, ?[*:0]const u16, u32, u32, ?*anyopaque) callconv(win_cc) i32;

var g_sp_name_a = "Internet TCP/IP Connection For DirectPlay".*;
var g_sp_name_w: [48]u16 = blk: {
    var b: [48]u16 = @splat(0);
    const s = "Internet TCP/IP Connection For DirectPlay";
    for (s, 0..) |c, i| b[i] = c;
    break :blk b;
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DllGetClassObject(rclsid: ?*const net.Guid, riid: ?*const net.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return net.standardDllGetClassObject(rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DirectPlayCreate(_: ?*const net.Guid, ppdp: ?*?*anyopaque, outer: ?*anyopaque) callconv(win_cc) i32 {
    const out = ppdp orelse return net.E_POINTER;
    if (outer != null) return net.CLASS_E_NOAGGREGATION;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn DirectPlayEnumerateA(cb: ?DpEnumCallbackA, ctx: ?*anyopaque) callconv(win_cc) i32 {
    const f = cb orelse return net.E_INVALIDARG;
    _ = f(&DPSPGUID_TCPIP, @ptrCast(&g_sp_name_a), 6, 0, ctx);
    return net.S_OK;
}

pub export fn DirectPlayEnumerate(cb: ?DpEnumCallbackA, ctx: ?*anyopaque) callconv(win_cc) i32 {
    return DirectPlayEnumerateA(cb, ctx);
}

pub export fn DirectPlayEnumerateW(cb: ?DpEnumCallbackW, ctx: ?*anyopaque) callconv(win_cc) i32 {
    const f = cb orelse return net.E_INVALIDARG;
    _ = f(&DPSPGUID_TCPIP, @ptrCast(&g_sp_name_w), 6, 0, ctx);
    return net.S_OK;
}

pub export fn DirectPlayLobbyCreateA(_: ?*const net.Guid, pplobby: ?*?*anyopaque, outer: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const out = pplobby orelse return net.E_POINTER;
    if (outer != null) return net.CLASS_E_NOAGGREGATION;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn DirectPlayLobbyCreateW(_: ?*const net.Guid, pplobby: ?*?*anyopaque, outer: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const out = pplobby orelse return net.E_POINTER;
    if (outer != null) return net.CLASS_E_NOAGGREGATION;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}
