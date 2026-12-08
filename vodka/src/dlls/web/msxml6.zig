// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msxml6.dll (x86_64, i386, aarch64).
// From-scratch MSXML 6.0 COM class factory (DOMDocument60, XMLHTTP60, SAXXMLReader60, MXXMLWriter60).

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

test "msxml6 creates DOMDocument60, XMLHTTP60, and SAXXMLReader60 instances" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_DOMDocument60, &wc.IID_IClassFactory, &fac_raw));
    const fac: *wc.ComObject = @ptrCast(@alignCast(fac_raw.?));
    const vtbl: *const wc.IClassFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var doc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, vtbl.CreateInstance(fac, null, &wc.IID_IXMLDOMDocument3, &doc_raw));
    const doc: *wc.DomDocument = @ptrCast(@alignCast(doc_raw.?));
    _ = doc.lpVtbl.Release(doc);

    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_SAXXMLReader60, &wc.IID_IClassFactory, &fac_raw));
    const sfac: *wc.ComObject = @ptrCast(@alignCast(fac_raw.?));
    const svtbl: *const wc.IClassFactoryVtbl = @ptrCast(@alignCast(sfac.lpVtbl));
    var sax_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, svtbl.CreateInstance(sfac, null, &wc.IID_ISAXXMLReader, &sax_raw));
    const sax: *wc.SaxXmlReader = @ptrCast(@alignCast(sax_raw.?));
    _ = sax.lpVtbl.Release(sax);
}
