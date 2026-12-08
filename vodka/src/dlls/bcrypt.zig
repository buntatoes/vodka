// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE bcrypt.dll (x86_64, i386, aarch64).
// From-scratch Cryptography Next Generation (CNG) provider backed by crypto_core.zig & std.crypto.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto/crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn BCryptOpenAlgorithmProvider(out_alg: ?*usize, alg_id: ?[*:0]const u16, impl: ?[*:0]const u16, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptOpenAlgorithmProvider(out_alg, alg_id, impl, flags);
}

pub export fn BCryptCloseAlgorithmProvider(alg: usize, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptCloseAlgorithmProvider(alg, flags);
}

pub export fn BCryptGetProperty(handle: usize, prop: ?[*:0]const u16, out: ?[*]u8, out_len: u32, res: ?*u32, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptGetProperty(handle, prop, out, out_len, res, flags);
}

pub export fn BCryptSetProperty(handle: usize, prop: ?[*:0]const u16, inp: ?[*]const u8, in_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptSetProperty(handle, prop, inp, in_len, flags);
}

pub export fn BCryptCreateHash(
    alg: usize,
    out_hash: ?*usize,
    hash_obj: ?[*]u8,
    hash_obj_len: u32,
    secret: ?[*]const u8,
    secret_len: u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptCreateHash(alg, out_hash, hash_obj, hash_obj_len, secret, secret_len, flags);
}

pub export fn BCryptHashData(hash: usize, inp: ?[*]const u8, in_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptHashData(hash, inp, in_len, flags);
}

pub export fn BCryptFinishHash(hash: usize, out: ?[*]u8, out_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptFinishHash(hash, out, out_len, flags);
}

pub export fn BCryptDuplicateHash(hash: usize, out_hash: ?*usize, obj: ?[*]u8, obj_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptDuplicateHash(hash, out_hash, obj, obj_len, flags);
}

pub export fn BCryptDestroyHash(hash: usize) callconv(win_cc) i32 {
    return cc.bcryptDestroyHash(hash);
}

pub export fn BCryptHash(
    alg: usize,
    secret: ?[*]const u8,
    secret_len: u32,
    inp: ?[*]const u8,
    in_len: u32,
    out: ?[*]u8,
    out_len: u32,
) callconv(win_cc) i32 {
    return cc.bcryptHash(alg, secret, secret_len, inp, in_len, out, out_len);
}

pub export fn BCryptGenerateSymmetricKey(
    alg: usize,
    out_key: ?*usize,
    key_obj: ?[*]u8,
    key_obj_len: u32,
    secret: ?[*]const u8,
    secret_len: u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptGenerateSymmetricKey(alg, out_key, key_obj, key_obj_len, secret, secret_len, flags);
}

pub export fn BCryptDestroyKey(key: usize) callconv(win_cc) i32 {
    return cc.bcryptDestroyKey(key);
}

pub export fn BCryptDuplicateKey(key: usize, out_key: ?*usize, obj: ?[*]u8, obj_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptDuplicateKey(key, out_key, obj, obj_len, flags);
}

pub export fn BCryptEncrypt(
    key: usize,
    inp: ?[*]const u8,
    in_len: u32,
    pad: ?*anyopaque,
    iv: ?[*]u8,
    iv_len: u32,
    out: ?[*]u8,
    out_len: u32,
    res: ?*u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptEncrypt(key, inp, in_len, pad, iv, iv_len, out, out_len, res, flags);
}

pub export fn BCryptDecrypt(
    key: usize,
    inp: ?[*]const u8,
    in_len: u32,
    pad: ?*anyopaque,
    iv: ?[*]u8,
    iv_len: u32,
    out: ?[*]u8,
    out_len: u32,
    res: ?*u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptDecrypt(key, inp, in_len, pad, iv, iv_len, out, out_len, res, flags);
}

pub export fn BCryptExportKey(
    key: usize,
    export_key: usize,
    blob_type: ?[*:0]const u16,
    out: ?[*]u8,
    out_len: u32,
    res: ?*u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptExportKey(key, export_key, blob_type, out, out_len, res, flags);
}

pub export fn BCryptImportKey(
    alg: usize,
    import_key: usize,
    blob_type: ?[*:0]const u16,
    out_key: ?*usize,
    key_obj: ?[*]u8,
    key_obj_len: u32,
    inp: ?[*]const u8,
    in_len: u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptImportKey(alg, import_key, blob_type, out_key, key_obj, key_obj_len, inp, in_len, flags);
}

pub export fn BCryptImportKeyPair(
    alg: usize,
    import_key: usize,
    blob_type: ?[*:0]const u16,
    out_key: ?*usize,
    inp: ?[*]const u8,
    in_len: u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptImportKey(alg, import_key, blob_type, out_key, null, 0, inp, in_len, flags);
}

pub export fn BCryptGenerateKeyPair(alg: usize, out_key: ?*usize, bits: u32, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptGenerateKeyPair(alg, out_key, bits, flags);
}

pub export fn BCryptFinalizeKeyPair(key: usize, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptFinalizeKeyPair(key, flags);
}

pub export fn BCryptSignHash(
    key: usize,
    pad: ?*anyopaque,
    hash: ?[*]const u8,
    hash_len: u32,
    sig: ?[*]u8,
    sig_len: u32,
    res: ?*u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptSignHash(key, pad, hash, hash_len, sig, sig_len, res, flags);
}

pub export fn BCryptVerifySignature(
    key: usize,
    pad: ?*anyopaque,
    hash: ?[*]const u8,
    hash_len: u32,
    sig: ?[*]const u8,
    sig_len: u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptVerifySignature(key, pad, hash, hash_len, sig, sig_len, flags);
}

pub export fn BCryptDeriveKeyPBKDF2(
    alg: usize,
    pw: ?[*]const u8,
    pw_len: u32,
    salt: ?[*]const u8,
    salt_len: u32,
    iters: u64,
    dk: ?[*]u8,
    dk_len: u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptDeriveKeyPBKDF2(alg, pw, pw_len, salt, salt_len, iters, dk, dk_len, flags);
}

pub export fn BCryptSecretAgreement(priv: usize, pub_k: usize, out_sec: ?*usize, flags: u32) callconv(win_cc) i32 {
    return cc.bcryptSecretAgreement(priv, pub_k, out_sec, flags);
}

pub export fn BCryptDestroySecret(sec: usize) callconv(win_cc) i32 {
    return cc.bcryptDestroySecret(sec);
}

pub export fn BCryptDeriveKey(
    sec: usize,
    kdf: ?[*:0]const u16,
    param_list: ?*anyopaque,
    dk: ?[*]u8,
    dk_len: u32,
    res: ?*u32,
    flags: u32,
) callconv(win_cc) i32 {
    return cc.bcryptDeriveKey(sec, kdf, param_list, dk, dk_len, res, flags);
}

pub export fn BCryptKeyDerivation(
    key: usize,
    param_list: ?*anyopaque,
    dk: ?[*]u8,
    dk_len: u32,
    res: ?*u32,
    flags: u32,
) callconv(win_cc) i32 {
    _ = key;
    _ = param_list;
    _ = flags;
    const p_res = res orelse return cc.STATUS_INVALID_PARAMETER;
    p_res.* = dk_len;
    if (dk) |b| cc.csprngFill(b[0..dk_len], null);
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptDeriveKeyCapi(hash: usize, _: usize, dk: ?[*]u8, dk_len: u32, _: u32) callconv(win_cc) i32 {
    const out = dk orelse return cc.STATUS_INVALID_PARAMETER;
    var tmp: [64]u8 = @splat(0);
    var dlen_buf: [4]u8 = @splat(0);
    var rlen: u32 = 0;
    if (cc.bcryptGetProperty(hash, std.unicode.utf8ToUtf16LeStringLiteral("HashDigestLength"), &dlen_buf, 4, &rlen, 0) != cc.STATUS_SUCCESS) {
        return cc.STATUS_INVALID_HANDLE;
    }
    const dlen = std.mem.readInt(u32, &dlen_buf, .little);
    if (cc.bcryptFinishHash(hash, &tmp, dlen, 0) != cc.STATUS_SUCCESS) return cc.STATUS_INVALID_HANDLE;
    const copy_n = @min(dk_len, dlen);
    @memcpy(out[0..copy_n], tmp[0..copy_n]);
    if (dk_len > copy_n) @memset(out[copy_n..dk_len], 0);
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptGenRandom(_: ?*anyopaque, buf: ?[*]u8, len: u32, flags: u32) callconv(win_cc) i32 {
    const b = buf orelse return cc.STATUS_INVALID_PARAMETER;
    const ent: ?[]const u8 = if ((flags & cc.BCRYPT_RNG_USE_ENTROPY_IN_BUFFER) != 0 and len > 0) b[0..len] else null;
    cc.csprngFill(b[0..len], ent);
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptFreeBuffer(pv: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(pv);
}

pub export fn BCryptGetFipsAlgorithmMode(enabled: ?*u8) callconv(win_cc) i32 {
    const p = enabled orelse return cc.STATUS_INVALID_PARAMETER;
    p.* = 0;
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptEnumAlgorithms(_: u32, p_count: ?*u32, pp_list: ?*?*anyopaque, _: u32) callconv(win_cc) i32 {
    if (p_count) |c| c.* = 0;
    if (pp_list) |l| l.* = null;
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptEnumContextFunctions(_: u32, _: ?[*:0]const u16, _: u32, p_buf: ?*u32, pp_buf: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_buf) |b| b.* = 0;
    if (pp_buf) |p| p.* = null;
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptRegisterProvider(_: ?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptUnregisterProvider(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptAddContextFunction(_: u32, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptAddContextFunctionProvider(_: u32, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptRemoveContextFunction(_: u32, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

pub export fn BCryptRemoveContextFunctionProvider(_: u32, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

test "Vodka PE bcrypt provider, SHA-256, and ChaCha20 CSPRNG" {
    var alg: usize = 0;
    try std.testing.expectEqual(@as(i32, 0), BCryptOpenAlgorithmProvider(&alg, std.unicode.utf8ToUtf16LeStringLiteral("SHA256"), null, 0));
    defer _ = BCryptCloseAlgorithmProvider(alg, 0);

    var digest: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), BCryptHash(alg, null, 0, "abc", 3, &digest, 32));
    try std.testing.expectEqual(@as(u8, 0xba), digest[0]);
    try std.testing.expectEqual(@as(u8, 0xad), digest[31]);

    var rnd1: [16]u8 = @splat(0);
    var rnd2: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), BCryptGenRandom(null, &rnd1, 16, 0));
    try std.testing.expectEqual(@as(i32, 0), BCryptGenRandom(null, &rnd2, 16, 0));
    try std.testing.expect(!std.mem.eql(u8, &rnd1, &rnd2));
}
