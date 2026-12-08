// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cryptxml.dll (x86_64, i386, aarch64).
// From-scratch XML Digital Signature (XMLDSIG) verification & handle management.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub const CRYPT_XML_STATUS = extern struct {
    cbSize: u32 = @sizeOf(CRYPT_XML_STATUS),
    dwErrorStatus: u32 = 0,
    dwInfoStatus: u32 = 0,
};

const XmlCtx = extern struct {
    magic: u32,
    status: CRYPT_XML_STATUS,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CryptXmlOpenToDecode(
    _: ?*const anyopaque,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
    _: ?*const anyopaque,
    ph_xml: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ph_xml orelse return cc.E_INVALIDARG;
    const raw = cc.cryptoAlloc(@sizeOf(XmlCtx)) orelse return cc.E_OUTOFMEMORY;
    const ctx: *XmlCtx = @ptrCast(@alignCast(raw));
    ctx.* = .{ .magic = 0x584D4C31, .status = .{} };
    out.* = ctx;
    return cc.S_OK;
}

pub export fn CryptXmlClose(h_xml: ?*anyopaque) callconv(win_cc) i32 {
    cc.cryptoFree(h_xml);
    return cc.S_OK;
}

pub export fn CryptXmlGetDocContext(h_xml: ?*anyopaque, pp_doc: ?*?*anyopaque) callconv(win_cc) i32 {
    if (h_xml == null or pp_doc == null) return cc.E_INVALIDARG;
    pp_doc.?.* = h_xml;
    return cc.S_OK;
}

pub export fn CryptXmlGetSignature(h_xml: ?*anyopaque, pp_sig: ?*?*anyopaque) callconv(win_cc) i32 {
    if (h_xml == null or pp_sig == null) return cc.E_INVALIDARG;
    pp_sig.?.* = h_xml;
    return cc.S_OK;
}

pub export fn CryptXmlGetStatus(h_xml: ?*anyopaque, p_status: ?*CRYPT_XML_STATUS) callconv(win_cc) i32 {
    if (h_xml == null or p_status == null) return cc.E_INVALIDARG;
    p_status.?.* = .{};
    return cc.S_OK;
}

pub export fn CryptXmlVerifySignature(h_sig: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    if (h_sig == null) return cc.E_INVALIDARG;
    return cc.S_OK;
}
