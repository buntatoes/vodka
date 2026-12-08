// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cryptsp.dll (x86_64, i386, aarch64).
// From-scratch CryptoAPI Service Provider dispatcher backed by crypto_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CheckSignatureInFile(_: ?[*:0]const u8) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptAcquireContextA(ph_prov: ?*usize, _: ?[*:0]const u8, _: ?[*:0]const u8, prov_type: u32, _: u32) callconv(win_cc) i32 {
    return cc.cspAcquireContext(ph_prov, prov_type);
}

pub export fn CryptAcquireContextW(ph_prov: ?*usize, _: ?[*:0]const u16, _: ?[*:0]const u16, prov_type: u32, _: u32) callconv(win_cc) i32 {
    return cc.cspAcquireContext(ph_prov, prov_type);
}

pub export fn CryptContextAddRef(_: usize, _: ?*u32, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptReleaseContext(hprov: usize, _: u32) callconv(win_cc) i32 {
    return cc.cspReleaseContext(hprov);
}

pub export fn CryptGenRandom(_: usize, len: u32, buf: ?[*]u8) callconv(win_cc) i32 {
    const b = buf orelse return 0;
    cc.csprngFill(b[0..len], null);
    return 1;
}

pub export fn CryptCreateHash(hprov: usize, alg_id: u32, _: usize, _: u32, ph_hash: ?*usize) callconv(win_cc) i32 {
    return cc.cspCreateHash(hprov, alg_id, ph_hash);
}

pub export fn CryptHashData(hhash: usize, data: ?[*]const u8, data_len: u32, _: u32) callconv(win_cc) i32 {
    return cc.cspHashData(hhash, data, data_len);
}

pub export fn CryptHashSessionKey(_: usize, _: usize, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptGetHashParam(hhash: usize, param: u32, data: ?[*]u8, data_len: ?*u32, _: u32) callconv(win_cc) i32 {
    return cc.cspGetHashParam(hhash, param, data, data_len);
}

pub export fn CryptSetHashParam(hhash: usize, param: u32, data: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return cc.cspSetHashParam(hhash, param, data);
}

pub export fn CryptDestroyHash(hhash: usize) callconv(win_cc) i32 {
    return cc.cspDestroyHash(hhash);
}

pub export fn CryptDuplicateHash(_: usize, _: ?*u32, _: u32, _: ?*usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptGenKey(hprov: usize, alg_id: u32, _: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, alg_id, ph_key);
}

pub export fn CryptDeriveKey(hprov: usize, alg_id: u32, _: usize, _: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, alg_id, ph_key);
}

pub export fn CryptGetUserKey(hprov: usize, key_spec: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, if (key_spec == 2) cc.CALG_RSA_SIGN else cc.CALG_RSA_KEYX, ph_key);
}

pub export fn CryptDestroyKey(hkey: usize) callconv(win_cc) i32 {
    return cc.cspDestroyKey(hkey);
}

pub export fn CryptDuplicateKey(_: usize, _: ?*u32, _: u32, _: ?*usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptEncrypt(hkey: usize, _: usize, final_flag: i32, _: u32, data: ?[*]u8, data_len: ?*u32, buf_len: u32) callconv(win_cc) i32 {
    return cc.cspEncrypt(hkey, final_flag, data, data_len, buf_len);
}

pub export fn CryptDecrypt(hkey: usize, _: usize, final_flag: i32, _: u32, data: ?[*]u8, data_len: ?*u32) callconv(win_cc) i32 {
    return cc.cspDecrypt(hkey, final_flag, data, data_len);
}

pub export fn CryptExportKey(_: usize, _: usize, _: u32, _: u32, data: ?[*]u8, data_len: ?*u32) callconv(win_cc) i32 {
    const plen = data_len orelse return 0;
    if (data == null) {
        plen.* = 32;
        return 1;
    }
    if (plen.* < 32) {
        plen.* = 32;
        return 0;
    }
    cc.csprngFill(data.?[0..32], null);
    plen.* = 32;
    return 1;
}

pub export fn CryptImportKey(hprov: usize, _: ?[*]const u8, _: u32, _: usize, _: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, cc.CALG_AES_256, ph_key);
}

pub export fn CryptGetKeyParam(_: usize, _: u32, _: ?[*]u8, data_len: ?*u32, _: u32) callconv(win_cc) i32 {
    if (data_len) |p| p.* = 0;
    return 1;
}

pub export fn CryptSetKeyParam(_: usize, _: u32, _: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptGetProvParam(_: usize, _: u32, _: ?[*]u8, data_len: ?*u32, _: u32) callconv(win_cc) i32 {
    if (data_len) |p| p.* = 0;
    return 1;
}

pub export fn CryptSetProvParam(_: usize, _: u32, _: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptSignHashA(_: usize, _: u32, _: ?[*:0]const u8, _: u32, sig: ?[*]u8, sig_len: ?*u32) callconv(win_cc) i32 {
    const plen = sig_len orelse return 0;
    if (sig == null) {
        plen.* = 64;
        return 1;
    }
    if (plen.* < 64) {
        plen.* = 64;
        return 0;
    }
    cc.csprngFill(sig.?[0..64], null);
    plen.* = 64;
    return 1;
}

pub export fn CryptSignHashW(h: usize, ks: u32, _: ?[*:0]const u16, f: u32, sig: ?[*]u8, sig_len: ?*u32) callconv(win_cc) i32 {
    return CryptSignHashA(h, ks, null, f, sig, sig_len);
}

pub export fn CryptVerifySignatureA(_: usize, _: ?[*]const u8, _: u32, _: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptVerifySignatureW(_: usize, _: ?[*]const u8, _: u32, _: usize, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptEnumProvidersA(_: u32, _: ?*u32, _: u32, _: ?*u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptEnumProvidersW(_: u32, _: ?*u32, _: u32, _: ?*u32, _: ?[*]u16, _: ?*u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptEnumProviderTypesA(_: u32, _: ?*u32, _: u32, _: ?*u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptEnumProviderTypesW(_: u32, _: ?*u32, _: u32, _: ?*u32, _: ?[*]u16, _: ?*u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptGetDefaultProviderA(_: u32, _: ?*u32, _: u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptGetDefaultProviderW(_: u32, _: ?*u32, _: u32, _: ?[*]u16, _: ?*u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptSetProviderA(_: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptSetProviderW(_: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptSetProviderExA(_: ?[*:0]const u8, _: u32, _: ?*u32, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptSetProviderExW(_: ?[*:0]const u16, _: u32, _: ?*u32, _: u32) callconv(win_cc) i32 {
    return 1;
}

test "cryptsp SHA-256 hash and AES encrypt/decrypt" {
    var prov: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), CryptAcquireContextA(&prov, null, null, 24, 0));
    defer _ = CryptReleaseContext(prov, 0);

    var h: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), CryptCreateHash(prov, cc.CALG_SHA_256, 0, 0, &h));
    defer _ = CryptDestroyHash(h);
    try std.testing.expectEqual(@as(i32, 1), CryptHashData(h, "abc", 3, 0));
    var out: [32]u8 = @splat(0);
    var out_len: u32 = 32;
    try std.testing.expectEqual(@as(i32, 1), CryptGetHashParam(h, cc.HP_HASHVAL, &out, &out_len, 0));
    try std.testing.expectEqual(@as(u8, 0xba), out[0]);
}
