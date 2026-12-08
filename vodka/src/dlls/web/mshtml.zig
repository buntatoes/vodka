// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mshtml.dll (x86_64, i386, aarch64).
// From-scratch HTML Document COM server, HTML dialog entry points, and NPAPI bridge.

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

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return wc.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const wc.Guid, riid: ?*const wc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = wc.CLSID_HTMLDocument, .iid = wc.IID_IHTMLDocument2, .instance = &wc.g_generic_disp_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllInstall(_: DllBool, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn CreateHTMLPropertyPage(_: ?*anyopaque, ppPage: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppPage) |p| p.* = null;
    return wc.E_NOTIMPL;
}

pub export fn DllEnumClassObjects(idx: u32, pclsid: ?*wc.Guid, ppunk: ?*?*anyopaque) callconv(win_cc) i32 {
    if (idx == 0) {
        if (pclsid) |c| c.* = wc.CLSID_HTMLDocument;
        if (ppunk) |p| p.* = &wc.g_generic_disp_factory;
        return wc.S_OK;
    }
    if (ppunk) |p| p.* = null;
    return wc.S_FALSE;
}

pub export fn MatchExactGetIDsOfNames(_: ?*anyopaque, _: ?*const wc.Guid, _: ?*?[*:0]const u16, _: u32, _: u32, rgDispId: ?*i32, _: DllBool) callconv(win_cc) i32 {
    if (rgDispId) |p| p.* = -1;
    return wc.DISP_E_UNKNOWNNAME;
}

pub export fn PrintHTML(_: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn RNIGetCompatibleVersion() callconv(win_cc) u32 {
    return 0x00020000;
}

pub export fn RunHTMLApplication(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn ShowHTMLDialog(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn ShowModalDialog(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn ShowModelessHTMLDialog(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, ppWindow: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppWindow) |p| p.* = null;
    return wc.E_NOTIMPL;
}

pub export fn NP_GetEntryPoints(pFuncs: ?*anyopaque) callconv(win_cc) i16 {
    if (pFuncs == null) return 1; // NPERR_GENERIC_ERROR
    return 0; // NPERR_NO_ERROR
}

test "mshtml DllGetClassObject and RNIGetCompatibleVersion" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_HTMLDocument, &wc.IID_IClassFactory, &fac_raw));
    try std.testing.expect(fac_raw != null);
    try std.testing.expectEqual(@as(u32, 0x00020000), RNIGetCompatibleVersion());
    var dummy: u32 = 0;
    try std.testing.expectEqual(@as(i16, 0), NP_GetEntryPoints(&dummy));
}
