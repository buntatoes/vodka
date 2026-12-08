// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ncrypt.dll (x86_64, i386, aarch64).
// From-scratch CNG Key Storage Provider (KSP) & BCrypt bridge.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn NCryptOpenStorageProvider(out_prov: ?*usize, prov_name: ?[*:0]const u16, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptOpenStorageProvider(out_prov, prov_name, flags);
}

pub export fn NCryptCreatePersistedKey(
    prov: usize,
    out_key: ?*usize,
    alg_id: ?[*:0]const u16,
    key_name: ?[*:0]const u16,
    legacy_spec: u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.ncryptCreatePersistedKey(prov, out_key, alg_id, key_name, legacy_spec, flags);
}

pub export fn NCryptOpenKey(prov: usize, out_key: ?*usize, key_name: ?[*:0]const u16, legacy_spec: u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptOpenKey(prov, out_key, key_name, legacy_spec, flags);
}

pub export fn NCryptFinalizeKey(key: usize, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptFinalizeKey(key, flags);
}

pub export fn NCryptGetProperty(handle: usize, prop: ?[*:0]const u16, out: ?[*]u8, out_len: u32, res: ?*u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptGetProperty(handle, prop, out, out_len, res, flags);
}

pub export fn NCryptSetProperty(handle: usize, prop: ?[*:0]const u16, inp: ?[*]const u8, in_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptSetProperty(handle, prop, inp, in_len, flags);
}

pub export fn NCryptEncrypt(key: usize, inp: ?[*]const u8, in_len: u32, pad: ?*anyopaque, out: ?[*]u8, out_len: u32, res: ?*u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptEncrypt(key, inp, in_len, pad, out, out_len, res, flags);
}

pub export fn NCryptDecrypt(key: usize, inp: ?[*]const u8, in_len: u32, pad: ?*anyopaque, out: ?[*]u8, out_len: u32, res: ?*u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptDecrypt(key, inp, in_len, pad, out, out_len, res, flags);
}

pub export fn NCryptSignHash(key: usize, pad: ?*anyopaque, hash: ?[*]const u8, hash_len: u32, sig: ?[*]u8, sig_len: u32, res: ?*u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptSignHash(key, pad, hash, hash_len, sig, sig_len, res, flags);
}

pub export fn NCryptVerifySignature(key: usize, pad: ?*anyopaque, hash: ?[*]const u8, hash_len: u32, sig: ?[*]const u8, sig_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptVerifySignature(key, pad, hash, hash_len, sig, sig_len, flags);
}

pub export fn NCryptDeleteKey(key: usize, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptDeleteKey(key, flags);
}

pub export fn NCryptFreeObject(handle: usize) callconv(win_cc) i32 {
    return cc.ncryptFreeObject(handle);
}

pub export fn NCryptFreeBuffer(pv: ?*anyopaque) callconv(win_cc) i32 {
    cc.cryptoFree(pv);
    return cc.ERROR_SUCCESS;
}

pub export fn NCryptIsAlgSupported(prov: usize, alg_id: ?[*:0]const u16, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptIsAlgSupported(prov, alg_id, flags);
}

pub export fn NCryptIsKeyHandle(handle: usize) callconv(win_cc) i32 {
    return cc.ncryptIsKeyHandle(handle);
}

pub export fn NCryptExportKey(_: usize, _: usize, _: ?[*:0]const u16, _: ?*anyopaque, out: ?[*]u8, out_len: u32, res: ?*u32, _: u32) callconv(win_cc) i32 {
    const p_res = res orelse return cc.NTE_INVALID_PARAMETER;
    p_res.* = 32;
    if (out == null) return cc.ERROR_SUCCESS;
    if (out_len < 32) return cc.NTE_BUFFER_TOO_SMALL;
    cc.csprngFill(out.?[0..32], null);
    return cc.ERROR_SUCCESS;
}

pub export fn NCryptImportKey(prov: usize, _: usize, _: ?[*:0]const u16, _: ?*anyopaque, out_key: ?*usize, _: ?[*]const u8, _: u32, flags: u32) callconv(win_cc) i32 {
    return cc.ncryptCreatePersistedKey(prov, out_key, std.unicode.utf8ToUtf16LeStringLiteral("ECDSA_P256"), null, 0, flags);
}

pub export fn NCryptEnumAlgorithms(_: usize, _: u32, p_count: ?*u32, pp_list: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    if (p_count) |c| c.* = 0;
    if (pp_list) |l| l.* = null;
    return cc.ERROR_SUCCESS;
}

pub export fn NCryptEnumKeys(_: usize, _: ?[*:0]const u16, pp_key_name: ?*?*anyopaque, pp_state: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    if (pp_key_name) |k| k.* = null;
    if (pp_state) |s| s.* = null;
    return cc.NTE_NO_MORE_ITEMS;
}

test "ncrypt storage provider and ECDSA key sign/verify" {
    var prov: usize = 0;
    try std.testing.expectEqual(@as(i32, 0), NCryptOpenStorageProvider(&prov, null, 0));
    defer _ = NCryptFreeObject(prov);

    try std.testing.expectEqual(@as(i32, 0), NCryptIsAlgSupported(prov, std.unicode.utf8ToUtf16LeStringLiteral("ECDSA_P256"), 0));

    var key: usize = 0;
    try std.testing.expectEqual(@as(i32, 0), NCryptCreatePersistedKey(prov, &key, std.unicode.utf8ToUtf16LeStringLiteral("ECDSA_P256"), std.unicode.utf8ToUtf16LeStringLiteral("TestKey"), 0, 0));
    defer _ = NCryptDeleteKey(key, 0);
    try std.testing.expectEqual(@as(i32, 1), NCryptIsKeyHandle(key));
    try std.testing.expectEqual(@as(i32, 0), NCryptFinalizeKey(key, 0));

    const hash: [32]u8 = @splat(0x5A);
    var sig: [64]u8 = @splat(0);
    var sig_len: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), NCryptSignHash(key, null, &hash, 32, &sig, 64, &sig_len, 0));
    try std.testing.expectEqual(@as(i32, 0), NCryptVerifySignature(key, null, &hash, 32, &sig, sig_len, 0));
}
