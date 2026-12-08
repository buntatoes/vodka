// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch urlmon.dll (OLE32 URL Moniker & MIME Sniffing API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

var g_mime_buf_w: [64]u16 = @splat(0);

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

pub export fn CoInternetParseUrl(
    url: ?[*:0]const u16,
    action: u32,
    _: u32,
    out_buf: ?[*]u16,
    out_cap: u32,
    out_len: ?*u32,
    _: u32,
) callconv(win_cc) i32 {
    const u = url orelse return net.E_INVALIDARG;
    const dst = out_buf orelse return net.E_POINTER;
    var abuf: [1024]u8 = @splat(0);
    const alen = net.utf16ToAsciiBuf(u[0..net.lenW(u)], &abuf);
    const slice = abuf[0..alen];
    const parsed = net.parseUrlSpans(slice);
    const res: []const u8 = switch (action) {
        11 => if (parsed) |p| slice[p.scheme_start .. p.scheme_start + p.scheme_len] else slice, // PARSE_SCHEMA
        6, 15 => if (parsed) |p| slice[p.host_start .. p.host_start + p.host_len] else slice, // PARSE_DOMAIN / SECURITY_DOMAIN
        else => slice,
    };
    if (out_cap <= res.len) {
        if (out_len) |lp| lp.* = @intCast(res.len + 1);
        return net.E_OUTOFMEMORY;
    }
    _ = net.asciiToUtf16Buf(res, dst[0..out_cap]);
    if (out_len) |lp| lp.* = @intCast(res.len);
    return net.S_OK;
}

pub export fn CoInternetCombineUrl(
    base: ?[*:0]const u16,
    rel: ?[*:0]const u16,
    _: u32,
    out_buf: ?[*]u16,
    out_cap: u32,
    out_len: ?*u32,
    _: u32,
) callconv(win_cc) i32 {
    const dst = out_buf orelse return net.E_POINTER;
    var ba: [512]u8 = @splat(0);
    var ra: [512]u8 = @splat(0);
    const bl = if (base) |b| net.utf16ToAsciiBuf(b[0..net.lenW(b)], &ba) else 0;
    const rl = if (rel) |r| net.utf16ToAsciiBuf(r[0..net.lenW(r)], &ra) else 0;
    const bs = ba[0..bl];
    const rs = ra[0..rl];

    var combined: [1024]u8 = @splat(0);
    var clen: usize = 0;
    if (std.mem.indexOf(u8, rs, "://") != null or bs.len == 0) {
        clen = net.copyAsciiToBuf(rs, &combined);
    } else {
        const cut = if (std.mem.lastIndexOfScalar(u8, bs, '/')) |sl| sl + 1 else bs.len;
        @memcpy(combined[0..cut], bs[0..cut]);
        const add = @min(rs.len, combined.len - 1 - cut);
        @memcpy(combined[cut .. cut + add], rs[0..add]);
        clen = cut + add;
    }
    if (out_cap <= clen) {
        if (out_len) |lp| lp.* = @intCast(clen + 1);
        return net.E_OUTOFMEMORY;
    }
    _ = net.asciiToUtf16Buf(combined[0..clen], dst[0..out_cap]);
    if (out_len) |lp| lp.* = @intCast(clen);
    return net.S_OK;
}

pub export fn CoInternetCompareUrl(a: ?[*:0]const u16, b: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    const pa = a orelse return net.S_FALSE;
    const pb = b orelse return net.S_FALSE;
    var ba: [512]u8 = @splat(0);
    var bb: [512]u8 = @splat(0);
    const la = net.utf16ToAsciiBuf(pa[0..net.lenW(pa)], &ba);
    const lb = net.utf16ToAsciiBuf(pb[0..net.lenW(pb)], &bb);
    return if (net.eqlAsciiIgnoreCase(ba[0..la], bb[0..lb])) net.S_OK else net.S_FALSE;
}

pub export fn CoInternetGetSecurityUrl(url: ?[*:0]const u16, sec_url: ?*?[*:0]u16, _: u32, _: u32) callconv(win_cc) i32 {
    const out = sec_url orelse return net.E_POINTER;
    out.* = @constCast(url);
    return net.S_OK;
}

pub export fn CoInternetCreateSecurityManager(_: ?*anyopaque, pp: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    const out = pp orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn CoInternetCreateZoneManager(_: ?*anyopaque, pp: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    const out = pp orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn CoInternetGetSession(_: u32, pp: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    const out = pp orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn CoInternetIsFeatureEnabled(_: u32, _: u32) callconv(win_cc) i32 {
    return net.S_FALSE;
}

pub export fn CoInternetSetFeatureEnabled(_: u32, _: u32, _: i32) callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn FindMimeFromData(
    _: ?*anyopaque,
    url: ?[*:0]const u16,
    buf: ?[*]const u8,
    buf_len: u32,
    _: ?[*:0]const u16,
    _: u32,
    mime_out: ?*?[*:0]u16,
    _: u32,
) callconv(win_cc) i32 {
    const out = mime_out orelse return net.E_POINTER;
    var ubuf: [256]u8 = @splat(0);
    const ulen = if (url) |u| net.utf16ToAsciiBuf(u[0..net.lenW(u)], &ubuf) else 0;
    const data = if (buf) |b| b[0..buf_len] else &[_]u8{};
    const mime = net.sniffMimeType(ubuf[0..ulen], data);
    _ = net.asciiToUtf16Buf(mime, &g_mime_buf_w);
    out.* = @ptrCast(&g_mime_buf_w);
    return net.S_OK;
}

pub export fn CreateURLMoniker(_: ?*anyopaque, _: ?[*:0]const u16, ppmk: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppmk orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn CreateURLMonikerEx(_: ?*anyopaque, _: ?[*:0]const u16, ppmk: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    const out = ppmk orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn CreateUri(_: ?[*:0]const u16, _: u32, _: usize, ppuri: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppuri orelse return net.E_POINTER;
    out.* = &net.g_generic_com_object;
    return net.S_OK;
}

pub export fn ObtainUserAgentString(_: u32, out: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    const lp = len_ptr orelse return net.E_POINTER;
    const ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Vodka/1.0";
    if (out == null or lp.* <= ua.len) {
        lp.* = @intCast(ua.len + 1);
        return net.E_OUTOFMEMORY;
    }
    _ = net.copyAsciiToBuf(ua, out.?[0..lp.*]);
    lp.* = @intCast(ua.len + 1);
    return net.S_OK;
}

pub export fn RegisterBindStatusCallback(_: ?*anyopaque, _: ?*anyopaque, prev: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    if (prev) |p| p.* = null;
    return net.S_OK;
}

pub export fn RevokeBindStatusCallback(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn IsValidURL(_: ?*anyopaque, url: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    const u = url orelse return net.S_FALSE;
    var abuf: [512]u8 = @splat(0);
    const alen = net.utf16ToAsciiBuf(u[0..net.lenW(u)], &abuf);
    return if (net.parseUrlSpans(abuf[0..alen]) != null) net.S_OK else net.S_FALSE;
}

pub export fn URLDownloadToFileA(_: ?*anyopaque, url: ?[*:0]const u8, file: ?[*:0]const u8, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (url == null or file == null) return net.E_INVALIDARG;
    return net.INET_E_RESOURCE_NOT_FOUND;
}

pub export fn URLDownloadToFileW(_: ?*anyopaque, url: ?[*:0]const u16, file: ?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (url == null or file == null) return net.E_INVALIDARG;
    return net.INET_E_RESOURCE_NOT_FOUND;
}

pub export fn URLOpenBlockingStreamA(_: ?*anyopaque, url: ?[*:0]const u8, ppstream: ?*?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (ppstream) |p| p.* = null;
    if (url == null) return net.E_INVALIDARG;
    return net.INET_E_RESOURCE_NOT_FOUND;
}

pub export fn URLOpenBlockingStreamW(_: ?*anyopaque, url: ?[*:0]const u16, ppstream: ?*?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (ppstream) |p| p.* = null;
    if (url == null) return net.E_INVALIDARG;
    return net.INET_E_RESOURCE_NOT_FOUND;
}

pub export fn UrlMkGetSessionOption(_: u32, _: ?*anyopaque, _: u32, len_out: ?*u32, _: u32) callconv(win_cc) i32 {
    if (len_out) |l| l.* = 0;
    return net.S_OK;
}

pub export fn UrlMkSetSessionOption(_: u32, _: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return net.S_OK;
}
