// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE iertutil.dll (x86_64, i386, aarch64).
// From-scratch Internet Explorer Runtime Utilities (RFC 3986 CreateUri / IUri / WinRT activation).

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const com_base = common.com_base;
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
    return com_base.defaultGetClassObject(&.{}, rclsid, riid, ppv);
}

pub export fn DllGetActivationFactory(_: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    if (factory) |p| p.* = null;
    return wc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn CreateUri(pwzURI: ?[*:0]const u16, _: u32, _: usize, ppURI: ?*?*anyopaque) callconv(win_cc) i32 {
    return wc.createUriW(pwzURI, null, ppURI);
}

pub export fn CreateUriWithFragment(
    pwzURI: ?[*:0]const u16,
    pwzFragment: ?[*:0]const u16,
    _: u32,
    _: usize,
    ppURI: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return wc.createUriW(pwzURI, pwzFragment, ppURI);
}

pub export fn CreateUriFromMultiByteString(
    pszANSIInputUri: ?[*:0]const u8,
    _: u32,
    _: u32,
    _: u32,
    _: usize,
    ppURI: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return wc.createUriUtf8(wc.utf8Slice(pszANSIInputUri), &.{}, ppURI);
}

pub export fn CoInternetCombineIUri(
    pBaseUri: ?*anyopaque,
    pRelativeUri: ?*anyopaque,
    _: u32,
    ppCombinedUri: ?*?*anyopaque,
    _: usize,
) callconv(win_cc) i32 {
    const out = ppCombinedUri orelse return wc.E_POINTER;
    out.* = null;
    const base_raw = pBaseUri orelse return wc.E_INVALIDARG;
    const rel_raw = pRelativeUri orelse return wc.E_INVALIDARG;
    const base: *wc.ParsedUri = @ptrCast(@alignCast(base_raw));
    const rel: *wc.ParsedUri = @ptrCast(@alignCast(rel_raw));

    // If relative already has a scheme, return a copy of relative
    if (rel.scheme_len > 0) {
        return wc.createUriUtf8(rel.raw[0..rel.raw_len], &.{}, ppCombinedUri);
    }

    var buf: [512]u8 = undefined;
    var len: usize = 0;
    const scheme = base.scheme[0..base.scheme_len];
    const host = base.host[0..base.host_len];
    if (scheme.len > 0) {
        @memcpy(buf[len .. len + scheme.len], scheme);
        len += scheme.len;
        @memcpy(buf[len .. len + 3], "://");
        len += 3;
    }
    if (host.len > 0) {
        @memcpy(buf[len .. len + host.len], host);
        len += host.len;
    }
    const rel_s = rel.raw[0..rel.raw_len];
    if (rel_s.len > 0 and rel_s[0] != '/' and len < buf.len) {
        buf[len] = '/';
        len += 1;
    }
    const cn = @min(rel_s.len, buf.len - len);
    @memcpy(buf[len .. len + cn], rel_s[0..cn]);
    len += cn;
    return wc.createUriUtf8(buf[0..len], &.{}, ppCombinedUri);
}

test "iertutil CreateUri, CreateUriWithFragment, and CoInternetCombineIUri" {
    var base_w: [64]u16 = undefined;
    _ = common.utf16.asciiToUtf16Buf("https://vodka.dev/docs/index.html", &base_w);
    var base_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, CreateUri(@ptrCast(&base_w), 0, 0, &base_raw));
    const base: *wc.ParsedUri = @ptrCast(@alignCast(base_raw.?));
    defer _ = base.lpVtbl.Release(base);

    var rel_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, CreateUriFromMultiByteString("guide.html", 0, 0, 0, 0, &rel_raw));
    const rel: *wc.ParsedUri = @ptrCast(@alignCast(rel_raw.?));
    defer _ = rel.lpVtbl.Release(rel);

    var comb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, CoInternetCombineIUri(base, rel, 0, &comb_raw, 0));
    const comb: *wc.ParsedUri = @ptrCast(@alignCast(comb_raw.?));
    defer _ = comb.lpVtbl.Release(comb);

    var abs_bstr: ?[*]u16 = null;
    try std.testing.expectEqual(wc.S_OK, comb.lpVtbl.GetAbsoluteUri(comb, &abs_bstr));
    defer wc.freeBstr(abs_bstr);
    try std.testing.expect(common.utf16.eqlUtf16IgnoreCaseAscii(wc.utf16Slice(@ptrCast(abs_bstr.?)), "https://vodka.dev/guide.html"));
}
