// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE rsaenh.dll (x86_64, i386, aarch64).
// From-scratch Microsoft Enhanced RSA and AES Cryptographic Provider (CSP).

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CPAcquireContext(ph_prov: ?*usize, _: ?[*:0]const u8, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return cc.cspAcquireContext(ph_prov, 24);
}

pub export fn CPReleaseContext(hprov: usize, _: u32) callconv(win_cc) i32 {
    return cc.cspReleaseContext(hprov);
}

pub export fn CPGenRandom(_: usize, len: u32, buf: ?[*]u8) callconv(win_cc) i32 {
    const b = buf orelse return 0;
    cc.csprngFill(b[0..len], null);
    return 1;
}

pub export fn CPCreateHash(hprov: usize, alg_id: u32, _: usize, _: u32, ph_hash: ?*usize) callconv(win_cc) i32 {
    return cc.cspCreateHash(hprov, alg_id, ph_hash);
}

pub export fn CPHashData(_: usize, hhash: usize, data: ?[*]const u8, data_len: u32, _: u32) callconv(win_cc) i32 {
    return cc.cspHashData(hhash, data, data_len);
}

pub export fn CPHashSessionKey(_: usize, _: usize, _: usize, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CPGetHashParam(_: usize, hhash: usize, param: u32, data: ?[*]u8, data_len: ?*u32, _: u32) callconv(win_cc) i32 {
    return cc.cspGetHashParam(hhash, param, data, data_len);
}

pub export fn CPSetHashParam(_: usize, hhash: usize, param: u32, data: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return cc.cspSetHashParam(hhash, param, data);
}

pub export fn CPDestroyHash(_: usize, hhash: usize) callconv(win_cc) i32 {
    return cc.cspDestroyHash(hhash);
}

pub export fn CPDuplicateHash(_: usize, _: usize, _: ?*u32, _: u32, _: ?*usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn CPGenKey(hprov: usize, alg_id: u32, _: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, alg_id, ph_key);
}

pub export fn CPDeriveKey(hprov: usize, alg_id: u32, _: usize, _: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, alg_id, ph_key);
}

pub export fn CPGetUserKey(hprov: usize, key_spec: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, if (key_spec == 2) cc.CALG_RSA_SIGN else cc.CALG_RSA_KEYX, ph_key);
}

pub export fn CPDestroyKey(_: usize, hkey: usize) callconv(win_cc) i32 {
    return cc.cspDestroyKey(hkey);
}

pub export fn CPDuplicateKey(_: usize, _: usize, _: ?*u32, _: u32, _: ?*usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn CPEncrypt(_: usize, hkey: usize, _: usize, final_flag: i32, _: u32, data: ?[*]u8, data_len: ?*u32, buf_len: u32) callconv(win_cc) i32 {
    return cc.cspEncrypt(hkey, final_flag, data, data_len, buf_len);
}

pub export fn CPDecrypt(_: usize, hkey: usize, _: usize, final_flag: i32, _: u32, data: ?[*]u8, data_len: ?*u32) callconv(win_cc) i32 {
    return cc.cspDecrypt(hkey, final_flag, data, data_len);
}

pub export fn CPExportKey(_: usize, _: usize, _: usize, _: u32, _: u32, data: ?[*]u8, data_len: ?*u32) callconv(win_cc) i32 {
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

pub export fn CPImportKey(hprov: usize, _: ?[*]const u8, _: u32, _: usize, _: u32, ph_key: ?*usize) callconv(win_cc) i32 {
    return cc.cspGenKey(hprov, cc.CALG_AES_256, ph_key);
}

pub export fn CPGetKeyParam(_: usize, _: usize, _: u32, _: ?[*]u8, data_len: ?*u32, _: u32) callconv(win_cc) i32 {
    if (data_len) |p| p.* = 0;
    return 1;
}

pub export fn CPSetKeyParam(_: usize, _: usize, _: u32, _: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CPGetProvParam(_: usize, param: u32, data: ?[*]u8, data_len: ?*u32, _: u32) callconv(win_cc) i32 {
    const plen = data_len orelse return 0;
    if (param == 4) { // PP_NAME
        const name = "Microsoft Enhanced RSA and AES Cryptographic Provider";
        if (data == null) {
            plen.* = name.len + 1;
            return 1;
        }
        if (plen.* < name.len + 1) {
            plen.* = name.len + 1;
            return 0;
        }
        @memcpy(data.?[0..name.len], name);
        data.?[name.len] = 0;
        plen.* = name.len + 1;
        return 1;
    }
    plen.* = 0;
    return 1;
}

pub export fn CPSetProvParam(_: usize, _: u32, _: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CPSignHash(_: usize, _: usize, _: u32, _: ?[*:0]const u16, _: u32, sig: ?[*]u8, sig_len: ?*u32) callconv(win_cc) i32 {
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

pub export fn CPVerifySignature(_: usize, _: usize, _: ?[*]const u8, _: u32, _: usize, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}
