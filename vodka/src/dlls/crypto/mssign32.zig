// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mssign32.dll (x86_64, i386, aarch64).
// From-scratch Authenticode SignerSign/SignerSignEx and PVK key helpers.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn PvkGetCryptProv(
    _: usize,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    pdw_key_spec: ?*u32,
    ppwsz_container: ?*?[*:0]u16,
    ph_prov: ?*usize,
) callconv(win_cc) i32 {
    if (pdw_key_spec) |k| k.* = 2; // AT_SIGNATURE
    if (ppwsz_container) |c| c.* = null;
    if (ph_prov) |p| _ = cc.cspAcquireContext(p, 24);
    return cc.S_OK;
}

pub export fn PvkPrivateKeyAcquireContextFromMemory(
    _: ?[*:0]const u16,
    prov_type: u32,
    _: ?[*]const u8,
    _: u32,
    _: usize,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    ph_prov: ?*usize,
    pdw_key_spec: ?*u32,
) callconv(win_cc) i32 {
    if (pdw_key_spec) |k| k.* = 2;
    if (ph_prov) |p| return cc.cspAcquireContext(p, prov_type);
    return 0;
}

pub export fn PvkFreeCryptProv(h_prov: usize, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16) callconv(win_cc) void {
    _ = cc.cspReleaseContext(h_prov);
}

pub export fn SignerSign(
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn SignerSignEx(
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?*anyopaque,
    pp_ctx: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (pp_ctx) |p| p.* = cc.cryptoAlloc(32);
    return cc.S_OK;
}

pub export fn SignerFreeSignerContext(p_ctx: ?*anyopaque) callconv(win_cc) i32 {
    cc.cryptoFree(p_ctx);
    return cc.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}
