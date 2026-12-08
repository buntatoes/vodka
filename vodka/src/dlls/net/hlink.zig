// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch hlink.dll (Hyperlink COM API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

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

pub export fn HlinkCreateFromString(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*const net.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn HlinkCreateFromMoniker(_: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*const net.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn HlinkCreateFromData(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*const net.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn HlinkCreateBrowseContext(_: ?*anyopaque, _: ?*const net.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn HlinkNavigate(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn HlinkNavigateToStringReference(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn HlinkIsShortcut(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return net.S_FALSE;
}

pub export fn HlinkTranslateURL(url: ?[*:0]const u16, _: u32, out_url: ?*?[*:0]u16) callconv(win_cc) i32 {
    const out = out_url orelse return net.E_POINTER;
    out.* = @constCast(url);
    return net.S_OK;
}
