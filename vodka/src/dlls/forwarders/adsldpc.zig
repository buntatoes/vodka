// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE adsldpc.dll (Active Directory LDAP Client).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const HEX_UPPER = "0123456789ABCDEF";
const MAX_ENCODE_SLOTS = 8;
const MAX_ENCODE_CHARS = 512;
const MAX_ENUMS = 8;

var g_encode_pool: [MAX_ENCODE_SLOTS][MAX_ENCODE_CHARS]u16 = @splat(@splat(0));
var g_encode_next: usize = 0;

var g_last_err: u32 = 0;
var g_last_err_text: [256]u16 = @splat(0);
var g_last_provider: [128]u16 = @splat(0);

const EnumState = struct {
    active: bool = false,
    cursor: u32 = 0,
    total: u32 = 0,
};

var g_enums: [MAX_ENUMS]EnumState = @splat(.{});

fn copyUtf16Trunc(src: ?[*:0]const u16, dst: []u16) void {
    if (dst.len == 0) return;
    const p = src orelse {
        dst[0] = 0;
        return;
    };
    const len = @min(utf16.lenW(p), dst.len - 1);
    for (0..len) |i| dst[i] = p[i];
    dst[len] = 0;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn ADsEncodeBinaryData(
    pbSrcData: ?[*]const u8,
    dwSrcLen: u32,
    ppszDestData: ?*?[*]u16,
) callconv(abi.win_cc) i32 {
    const out = ppszDestData orelse return abi.E_INVALIDARG;
    out.* = null;
    if (dwSrcLen > 0 and pbSrcData == null) return abi.E_INVALIDARG;
    const needed: usize = @as(usize, dwSrcLen) * 3 + 1;
    if (needed > MAX_ENCODE_CHARS) return abi.E_OUTOFMEMORY;

    const slot = g_encode_next % MAX_ENCODE_SLOTS;
    g_encode_next +%= 1;
    const dst = &g_encode_pool[slot];
    if (pbSrcData) |src| {
        for (0..dwSrcLen) |i| {
            const b = src[i];
            dst[i * 3] = '\\';
            dst[i * 3 + 1] = HEX_UPPER[b >> 4];
            dst[i * 3 + 2] = HEX_UPPER[b & 0x0F];
        }
    }
    dst[@as(usize, dwSrcLen) * 3] = 0;
    out.* = dst;
    return abi.S_OK;
}

pub export fn ADsFreeAllCachedValues() callconv(abi.win_cc) void {
    g_encode_next = 0;
    g_last_err = 0;
    g_last_err_text[0] = 0;
    g_last_provider[0] = 0;
    for (&g_enums) |*e| e.active = false;
}

pub export fn ADsSetLastError(
    dwErr: u32,
    pszError: ?[*:0]const u16,
    pszProvider: ?[*:0]const u16,
) callconv(abi.win_cc) void {
    g_last_err = dwErr;
    copyUtf16Trunc(pszError, &g_last_err_text);
    copyUtf16Trunc(pszProvider, &g_last_provider);
}

pub export fn ADsGetLastError(
    lpError: ?*u32,
    lpErrorBuf: ?[*]u16,
    dwErrorBufLen: u32,
    lpNameBuf: ?[*]u16,
    dwNameBufLen: u32,
) callconv(abi.win_cc) i32 {
    const err_out = lpError orelse return abi.E_INVALIDARG;
    err_out.* = g_last_err;
    if (lpErrorBuf) |eb| {
        if (dwErrorBufLen > 0) {
            copyUtf16Trunc(@ptrCast(&g_last_err_text[0]), eb[0..dwErrorBufLen]);
        }
    }
    if (lpNameBuf) |nb| {
        if (dwNameBufLen > 0) {
            copyUtf16Trunc(@ptrCast(&g_last_provider[0]), nb[0..dwNameBufLen]);
        }
    }
    return abi.S_OK;
}

pub export fn ADsBuildEnumerator(
    pADsContainer: ?*anyopaque,
    ppEnumVariant: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const out = ppEnumVariant orelse return abi.E_POINTER;
    out.* = null;
    if (pADsContainer == null) return abi.E_INVALIDARG;
    for (&g_enums) |*e| {
        if (!e.active) {
            e.* = .{ .active = true, .cursor = 0, .total = 0 };
            out.* = e;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn ADsFreeEnumerator(pEnumVariant: ?*anyopaque) callconv(abi.win_cc) i32 {
    const ptr = pEnumVariant orelse return abi.E_INVALIDARG;
    for (&g_enums) |*e| {
        if (@intFromPtr(e) == @intFromPtr(ptr)) {
            e.active = false;
            return abi.S_OK;
        }
    }
    return abi.E_INVALIDARG;
}

pub export fn ADsEnumerateNext(
    pEnumVariant: ?*anyopaque,
    cElements: u32,
    pvar: ?*anyopaque,
    pcElementsFetched: ?*u32,
) callconv(abi.win_cc) i32 {
    _ = pvar;
    const fetched_out = pcElementsFetched orelse return abi.E_INVALIDARG;
    fetched_out.* = 0;
    const ptr = pEnumVariant orelse return abi.E_INVALIDARG;
    for (&g_enums) |*e| {
        if (@intFromPtr(e) == @intFromPtr(ptr) and e.active) {
            if (e.cursor >= e.total or cElements == 0) return abi.S_FALSE;
            const avail = e.total - e.cursor;
            const take = @min(avail, cElements);
            e.cursor += take;
            fetched_out.* = take;
            return if (take == cElements) abi.S_OK else abi.S_FALSE;
        }
    }
    return abi.E_INVALIDARG;
}

test "adsldpc encodes binary LDAP bytes and tracks last error and enumerators" {
    const raw = [_]u8{ 0x0A, 0xFF, 0x00, 0x4B };
    var encoded: ?[*]u16 = null;
    try std.testing.expectEqual(abi.S_OK, ADsEncodeBinaryData(&raw, raw.len, &encoded));
    try std.testing.expect(encoded != null);

    var ascii_buf: [32]u8 = undefined;
    const n = utf16.utf16ToAsciiBuf(encoded.?[0..12], &ascii_buf);
    try std.testing.expectEqualStrings("\\0A\\FF\\00\\4B", ascii_buf[0..n]);

    var err_w: [32]u16 = @splat(0);
    var prov_w: [32]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("No such object", &err_w);
    _ = utf16.asciiToUtf16Buf("LDAP", &prov_w);
    ADsSetLastError(32, @ptrCast(&err_w), @ptrCast(&prov_w));

    var code: u32 = 0;
    var out_err: [32]u16 = @splat(0);
    var out_prov: [32]u16 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, ADsGetLastError(&code, &out_err, 32, &out_prov, 32));
    try std.testing.expectEqual(@as(u32, 32), code);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(out_prov[0..4], "ldap"));

    var container: u32 = 1;
    var ev: ?*anyopaque = null;
    var fetched: u32 = 99;
    try std.testing.expectEqual(abi.S_OK, ADsBuildEnumerator(&container, &ev));
    try std.testing.expectEqual(abi.S_FALSE, ADsEnumerateNext(ev, 4, null, &fetched));
    try std.testing.expectEqual(@as(u32, 0), fetched);
    try std.testing.expectEqual(abi.S_OK, ADsFreeEnumerator(ev));
    ADsFreeAllCachedValues();
}
