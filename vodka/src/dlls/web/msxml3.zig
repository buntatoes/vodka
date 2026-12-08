// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msxml3.dll (x86_64, i386, aarch64).
// From-scratch MSXML 3.0 COM class factory (DOMDocument30, XMLHTTP30, SAXXMLReader30).

const std = @import("std");
const builtin = @import("builtin");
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
    return wc.msxmlGetClassObject(rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

test "msxml3 provides DOMDocument30 and XMLHTTP30 factories" {
    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_DOMDocument30, &wc.IID_IClassFactory, &fac));
    try std.testing.expect(fac != null);
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_XMLHTTP30, &wc.IID_IClassFactory, &fac));
    try std.testing.expect(fac != null);
}
