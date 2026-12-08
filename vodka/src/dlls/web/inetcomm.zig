// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE inetcomm.dll (x86_64, i386, aarch64).
// From-scratch Internet Messaging / MIME (MimeOle*, SMTP/POP3/IMAP transport helpers).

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
        .{ .clsid = wc.CLSID_IMimeMessage, .iid = wc.IID_IMimeMessage, .instance = &wc.g_mime_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn GetDllMajorVersion() callconv(win_cc) u32 {
    return 6;
}

pub export fn CreateIMAPTransport(ppTransport: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppTransport orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_transport;
    return wc.S_OK;
}

pub export fn CreatePOP3Transport(ppTransport: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppTransport orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_transport;
    return wc.S_OK;
}

pub export fn CreateSMTPTransport(ppTransport: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppTransport orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_transport;
    return wc.S_OK;
}

pub export fn MimeGetAddressFormatW(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, ppszFormat: ?*?[*]u16) callconv(win_cc) i32 {
    const out = ppszFormat orelse return wc.E_INVALIDARG;
    out.* = wc.allocBstrFromUtf8("");
    return wc.S_OK;
}

pub export fn MimeOleCreateMessage(_: ?*anyopaque, ppMessage: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppMessage orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_message;
    return wc.S_OK;
}

pub export fn MimeOleCreateSecurity(ppSecurity: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppSecurity orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_security;
    return wc.S_OK;
}

pub export fn MimeOleCreateVirtualStream(ppStream: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppStream orelse return wc.E_INVALIDARG;
    out.* = wc.createMemStream(&.{});
    return if (out.* != null) wc.S_OK else wc.E_OUTOFMEMORY;
}

pub export fn MimeOleFindCharset(pszCharset: ?[*:0]const u8, phCharset: ?*usize) callconv(win_cc) i32 {
    return wc.mimeFindCharset(pszCharset, phCharset);
}

pub export fn MimeOleGetAllocator(ppMalloc: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppMalloc orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_allocator;
    return wc.S_OK;
}

pub export fn MimeOleGetCharsetInfo(hCharset: usize, pInfo: ?*wc.INETCHARSETINFO) callconv(win_cc) i32 {
    return wc.mimeGetCharsetInfo(hCharset, pInfo);
}

pub export fn MimeOleGetDefaultCharset(phCharset: ?*usize) callconv(win_cc) i32 {
    return wc.mimeGetDefaultCharset(phCharset);
}

pub export fn MimeOleGetInternat(ppInternat: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppInternat orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_internat;
    return wc.S_OK;
}

pub export fn MimeOleGetPropertySchema(ppSchema: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppSchema orelse return wc.E_INVALIDARG;
    out.* = &wc.g_mime_internat;
    return wc.S_OK;
}

pub export fn MimeOleObjectFromMoniker(_: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*const wc.Guid, ppv: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return wc.E_NOTIMPL;
}

pub export fn MimeOleSetCompatMode(_: u32) callconv(win_cc) i32 {
    return wc.S_OK;
}

test "inetcomm MIME allocator, virtual stream, and charset table" {
    var alloc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, MimeOleGetAllocator(&alloc_ptr));
    try std.testing.expect(alloc_ptr != null);

    var stm_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, MimeOleCreateVirtualStream(&stm_ptr));
    const stm: *wc.MemStream = @ptrCast(@alignCast(stm_ptr.?));
    defer _ = stm.lpVtbl.Release(stm);

    var hcs: usize = 0;
    try std.testing.expectEqual(wc.S_OK, MimeOleGetDefaultCharset(&hcs));
    var info: wc.INETCHARSETINFO = .{};
    try std.testing.expectEqual(wc.S_OK, MimeOleGetCharsetInfo(hcs, &info));
    try std.testing.expectEqual(@as(u32, 65001), info.cpiInternet);
}
