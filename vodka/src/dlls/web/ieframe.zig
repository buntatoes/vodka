// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ieframe.dll (x86_64, i386, aarch64).
// From-scratch WebBrowser / InternetExplorer COM server and IE frame APIs.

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

pub export fn IEWinMain(_: ?[*:0]const u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return wc.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const wc.Guid, riid: ?*const wc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = wc.CLSID_WebBrowser, .iid = wc.IID_IWebBrowser2, .instance = &wc.g_generic_disp_factory },
        .{ .clsid = wc.CLSID_InternetExplorer, .iid = wc.IID_IWebBrowser2, .instance = &wc.g_generic_disp_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn IEGetWriteableHKCU(phKey: ?*usize) callconv(win_cc) i32 {
    const out = phKey orelse return wc.E_INVALIDARG;
    out.* = 0x80000001; // HKEY_CURRENT_USER
    return wc.S_OK;
}

pub export fn IERefreshElevationPolicy() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn OpenURL(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn SetQueryNetSessionCount(op: i32) callconv(win_cc) i32 {
    return wc.adjustNetSessionCount(op);
}

test "ieframe WebBrowser COM server and net session counter" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_WebBrowser, &wc.IID_IClassFactory, &fac_raw));
    try std.testing.expect(fac_raw != null);

    const before = SetQueryNetSessionCount(0);
    try std.testing.expectEqual(before + 1, SetQueryNetSessionCount(1));
    try std.testing.expectEqual(before, SetQueryNetSessionCount(-1));
}
