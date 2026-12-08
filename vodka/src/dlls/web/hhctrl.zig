// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE hhctrl.ocx (x86_64, i386, aarch64).
// From-scratch HTML Help Control (HtmlHelpA, HtmlHelpW, doWinMain, COM class factory).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const wc = @import("web_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = wc.win_cc;
const DllBool = wc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn doWinMain(_: usize, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return 0;
}

pub export fn HtmlHelpA(hwndCaller: ?*anyopaque, _: ?[*:0]const u8, uCommand: u32, dwData: usize) callconv(win_cc) ?*anyopaque {
    return wc.htmlHelpDispatch(hwndCaller, uCommand, dwData);
}

pub export fn HtmlHelpW(hwndCaller: ?*anyopaque, _: ?[*:0]const u16, uCommand: u32, dwData: usize) callconv(win_cc) ?*anyopaque {
    return wc.htmlHelpDispatch(hwndCaller, uCommand, dwData);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return wc.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const wc.Guid, riid: ?*const wc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = wc.CLSID_HHControl, .iid = wc.IID_IDispatch, .instance = &wc.g_generic_disp_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

test "hhctrl HtmlHelpA/W lifecycle and COM class factory" {
    var cookie: usize = 0;
    _ = HtmlHelpA(null, null, wc.HH_INITIALIZE, @intFromPtr(&cookie));
    try std.testing.expect(cookie >= 1);

    const h = HtmlHelpW(null, null, wc.HH_DISPLAY_TOPIC, 0);
    try std.testing.expect(h != null);

    try std.testing.expectEqual(@as(?*anyopaque, null), HtmlHelpW(null, null, wc.HH_UNINITIALIZE, cookie));

    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_HHControl, &wc.IID_IClassFactory, &fac_raw));
    try std.testing.expect(fac_raw != null);
}
