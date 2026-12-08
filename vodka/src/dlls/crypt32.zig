// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE crypt32.dll (x86_64, i386, aarch64).
// From-scratch X.509 Certificate Store, DPAPI, Base64/Hex, PKCS#7/CMS, PFX & ASN.1 engine.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const utf16 = common.utf16;
const cc = @import("crypto/crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

// ============================================================================
// Base64 & Hex Codecs
// ============================================================================

pub export fn CryptBinaryToStringA(pb: ?[*]const u8, cb: u32, flags: u32, psz: ?[*]u8, pcch: ?*u32) callconv(win_cc) i32 {
    return cc.cryptBinaryToStringA(pb, cb, flags, psz, pcch);
}

pub export fn CryptBinaryToStringW(pb: ?[*]const u8, cb: u32, flags: u32, psz: ?[*]u16, pcch: ?*u32) callconv(win_cc) i32 {
    return cc.cryptBinaryToStringW(pb, cb, flags, psz, pcch);
}

pub export fn CryptStringToBinaryA(
    psz: ?[*]const u8,
    cch: u32,
    flags: u32,
    pb_out: ?[*]u8,
    pcb_out: ?*u32,
    pdw_skip: ?*u32,
    pdw_flags: ?*u32,
) callconv(win_cc) i32 {
    return cc.cryptStringToBinaryA(psz, cch, flags, pb_out, pcb_out, pdw_skip, pdw_flags);
}

pub export fn CryptStringToBinaryW(
    psz: ?[*]const u16,
    cch: u32,
    flags: u32,
    pb_out: ?[*]u8,
    pcb_out: ?*u32,
    pdw_skip: ?*u32,
    pdw_flags: ?*u32,
) callconv(win_cc) i32 {
    return cc.cryptStringToBinaryW(psz, cch, flags, pb_out, pcb_out, pdw_skip, pdw_flags);
}

// ============================================================================
// DPAPI (AES-256-GCM + SHA-256 Key Derivation)
// ============================================================================

pub export fn CryptProtectData(
    p_in: ?*const cc.DATA_BLOB,
    sz_desc: ?[*:0]const u16,
    p_ent: ?*const cc.DATA_BLOB,
    reserved: ?*anyopaque,
    prompt: ?*anyopaque,
    flags: u32,
    p_out: ?*cc.DATA_BLOB,
) callconv(win_cc) i32 {
    return cc.cryptProtectData(p_in, sz_desc, p_ent, reserved, prompt, flags, p_out);
}

pub export fn CryptUnprotectData(
    p_in: ?*const cc.DATA_BLOB,
    ppsz_desc: ?*?[*:0]u16,
    p_ent: ?*const cc.DATA_BLOB,
    reserved: ?*anyopaque,
    prompt: ?*anyopaque,
    flags: u32,
    p_out: ?*cc.DATA_BLOB,
) callconv(win_cc) i32 {
    return cc.cryptUnprotectData(p_in, ppsz_desc, p_ent, reserved, prompt, flags, p_out);
}

pub export fn CryptProtectMemory(data: ?[*]u8, data_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.cryptProtectMemory(data, data_len, flags);
}

pub export fn CryptUnprotectMemory(data: ?[*]u8, data_len: u32, flags: u32) callconv(win_cc) i32 {
    return cc.cryptUnprotectMemory(data, data_len, flags);
}

// ============================================================================
// Certificate Store & CERT_CONTEXT Lifecycle
// ============================================================================

pub export fn CertOpenStore(_: ?[*:0]const u8, _: u32, _: usize, _: u32, pv_para: ?*const anyopaque) callconv(win_cc) usize {
    _ = pv_para;
    return cc.certOpenStore("MEMORY");
}

pub export fn CertOpenSystemStoreA(_: usize, name: ?[*:0]const u8) callconv(win_cc) usize {
    const nm: ?[]const u8 = if (name) |p| p[0..utf16.lenA(p)] else "ROOT";
    return cc.certOpenStore(nm);
}

pub export fn CertOpenSystemStoreW(_: usize, name: ?[*:0]const u16) callconv(win_cc) usize {
    var abuf: [64]u8 = @splat(0);
    if (name) |p| {
        const n = utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf);
        return cc.certOpenStore(abuf[0..n]);
    }
    return cc.certOpenStore("ROOT");
}

pub export fn CertDuplicateStore(store: usize) callconv(win_cc) usize {
    return cc.certDuplicateStore(store);
}

pub export fn CertCloseStore(store: usize, _: u32) callconv(win_cc) i32 {
    return cc.certCloseStore(store);
}

pub export fn CertControlStore(_: usize, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CertAddStoreToCollection(_: usize, _: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CertRemoveStoreFromCollection(_: usize, _: usize) callconv(win_cc) void {}

pub export fn CertCreateCertificateContext(enc_type: u32, encoded: ?[*]const u8, encoded_len: u32) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return cc.certCreateCertificateContext(enc_type, encoded, encoded_len);
}

pub export fn CertDuplicateCertificateContext(ctx: ?*const cc.CERT_CONTEXT) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return cc.certDuplicateCertificateContext(ctx);
}

pub export fn CertFreeCertificateContext(ctx: ?*const cc.CERT_CONTEXT) callconv(win_cc) i32 {
    return cc.certFreeCertificateContext(ctx);
}

pub export fn CertAddCertificateContextToStore(
    store: usize,
    ctx: ?*const cc.CERT_CONTEXT,
    disp: u32,
    pp_store_ctx: ?*?*const cc.CERT_CONTEXT,
) callconv(win_cc) i32 {
    return cc.certAddCertificateContextToStore(store, ctx, disp, pp_store_ctx);
}

pub export fn CertAddEncodedCertificateToStore(
    store: usize,
    enc_type: u32,
    encoded: ?[*]const u8,
    encoded_len: u32,
    disp: u32,
    pp_ctx: ?*?*const cc.CERT_CONTEXT,
) callconv(win_cc) i32 {
    return cc.certAddEncodedCertificateToStore(store, enc_type, encoded, encoded_len, disp, pp_ctx);
}

pub export fn CertAddEncodedCertificateToSystemStoreA(name: ?[*:0]const u8, encoded: ?[*]const u8, encoded_len: u32) callconv(win_cc) i32 {
    const st = CertOpenSystemStoreA(0, name);
    if (st == 0) return 0;
    defer _ = CertCloseStore(st, 0);
    return cc.certAddEncodedCertificateToStore(st, cc.X509_ASN_ENCODING, encoded, encoded_len, 0, null);
}

pub export fn CertAddEncodedCertificateToSystemStoreW(name: ?[*:0]const u16, encoded: ?[*]const u8, encoded_len: u32) callconv(win_cc) i32 {
    const st = CertOpenSystemStoreW(0, name);
    if (st == 0) return 0;
    defer _ = CertCloseStore(st, 0);
    return cc.certAddEncodedCertificateToStore(st, cc.X509_ASN_ENCODING, encoded, encoded_len, 0, null);
}

pub export fn CertDeleteCertificateFromStore(ctx: ?*const cc.CERT_CONTEXT) callconv(win_cc) i32 {
    return cc.certDeleteCertificateFromStore(ctx);
}

pub export fn CertEnumCertificatesInStore(store: usize, prev: ?*const cc.CERT_CONTEXT) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return cc.certEnumCertificatesInStore(store, prev);
}

pub export fn CertFindCertificateInStore(
    store: usize,
    enc_type: u32,
    flags: u32,
    find_type: u32,
    find_para: ?*const anyopaque,
    prev: ?*const cc.CERT_CONTEXT,
) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return cc.certFindCertificateInStore(store, enc_type, flags, find_type, find_para, prev);
}

pub export fn CertGetCertificateContextProperty(ctx: ?*const cc.CERT_CONTEXT, prop_id: u32, data: ?[*]u8, data_len: ?*u32) callconv(win_cc) i32 {
    return cc.certGetContextProperty(ctx, prop_id, data, data_len);
}

pub export fn CertSetCertificateContextProperty(ctx: ?*const cc.CERT_CONTEXT, prop_id: u32, _: u32, data: ?*const anyopaque) callconv(win_cc) i32 {
    return cc.certSetContextProperty(ctx, prop_id, data);
}

pub export fn CertGetNameStringA(ctx: ?*const cc.CERT_CONTEXT, ntype: u32, flags: u32, para: ?*anyopaque, out: ?[*]u8, cch: u32) callconv(win_cc) u32 {
    return cc.certGetNameStringA(ctx, ntype, flags, para, out, cch);
}

pub export fn CertGetNameStringW(ctx: ?*const cc.CERT_CONTEXT, ntype: u32, flags: u32, para: ?*anyopaque, out: ?[*]u16, cch: u32) callconv(win_cc) u32 {
    return cc.certGetNameStringW(ctx, ntype, flags, para, out, cch);
}

pub export fn CertNameToStrA(_: u32, p_name: ?*const cc.DATA_BLOB, _: u32, out: ?[*]u8, cch: u32) callconv(win_cc) u32 {
    const name: []const u8 = if (p_name != null and p_name.?.pbData != null and p_name.?.cbData > 0)
        p_name.?.pbData.?[0..p_name.?.cbData]
    else
        "CN=Vodka";
    if (out == null or cch == 0) return @intCast(name.len + 1);
    const n = @min(name.len, cch - 1);
    @memcpy(out.?[0..n], name[0..n]);
    out.?[n] = 0;
    return @intCast(n + 1);
}

pub export fn CertNameToStrW(_: u32, p_name: ?*const cc.DATA_BLOB, _: u32, out: ?[*]u16, cch: u32) callconv(win_cc) u32 {
    const name: []const u8 = if (p_name != null and p_name.?.pbData != null and p_name.?.cbData > 0)
        p_name.?.pbData.?[0..p_name.?.cbData]
    else
        "CN=Vodka";
    if (out == null or cch == 0) return @intCast(name.len + 1);
    const n = utf16.asciiToUtf16Buf(name, out.?[0..cch]);
    return @intCast(n + 1);
}

pub export fn CertStrToNameA(_: u32, psz: ?[*:0]const u8, _: u32, _: ?*anyopaque, pb_out: ?[*]u8, pcb_out: ?*u32, _: ?*?[*]const u8) callconv(win_cc) i32 {
    const s = psz orelse return 0;
    const p_cb = pcb_out orelse return 0;
    const len = utf16.lenA(s);
    if (pb_out == null) {
        p_cb.* = @intCast(len);
        return 1;
    }
    if (p_cb.* < len) {
        p_cb.* = @intCast(len);
        return 0;
    }
    @memcpy(pb_out.?[0..len], s[0..len]);
    p_cb.* = @intCast(len);
    return 1;
}

pub export fn CertStrToNameW(_: u32, psz: ?[*:0]const u16, _: u32, _: ?*anyopaque, pb_out: ?[*]u8, pcb_out: ?*u32, _: ?*?[*]const u16) callconv(win_cc) i32 {
    const s = psz orelse return 0;
    const p_cb = pcb_out orelse return 0;
    const len = utf16.lenW(s);
    if (pb_out == null) {
        p_cb.* = @intCast(len);
        return 1;
    }
    if (p_cb.* < len) {
        p_cb.* = @intCast(len);
        return 0;
    }
    for (0..len) |i| pb_out.?[i] = if (s[i] < 0x80) @truncate(s[i]) else '?';
    p_cb.* = @intCast(len);
    return 1;
}

pub export fn CertGetCertificateChain(
    _: usize,
    cert_ctx: ?*const cc.CERT_CONTEXT,
    _: ?*const cc.FILETIME,
    _: usize,
    _: ?*const anyopaque,
    _: u32,
    _: ?*anyopaque,
    pp_chain: ?*?*const cc.CERT_CHAIN_CONTEXT,
) callconv(win_cc) i32 {
    return cc.certGetCertificateChain(cert_ctx, pp_chain);
}

pub export fn CertDuplicateCertificateChain(chain: ?*const cc.CERT_CHAIN_CONTEXT) callconv(win_cc) ?*const cc.CERT_CHAIN_CONTEXT {
    return chain;
}

pub export fn CertFreeCertificateChain(chain: ?*const cc.CERT_CHAIN_CONTEXT) callconv(win_cc) void {
    cc.certFreeCertificateChain(chain);
}

pub export fn CertVerifyCertificateChainPolicy(
    _: ?[*:0]const u8,
    p_chain: ?*const cc.CERT_CHAIN_CONTEXT,
    p_para: ?*const anyopaque,
    p_status: ?*cc.CERT_CHAIN_POLICY_STATUS,
) callconv(win_cc) i32 {
    _ = p_para;
    return cc.certVerifyCertificateChainPolicy(p_chain, p_status);
}

pub export fn CertVerifyTimeValidity(_: ?*const cc.FILETIME, _: ?*const cc.CERT_INFO) callconv(win_cc) i32 {
    return 0; // Valid
}

pub export fn CertVerifyValidityNesting(_: ?*const cc.CERT_INFO, _: ?*const cc.CERT_INFO) callconv(win_cc) i32 {
    return 1;
}

pub export fn CertCompareCertificate(_: u32, a: ?*const cc.CERT_INFO, b: ?*const cc.CERT_INFO) callconv(win_cc) i32 {
    if (a == null or b == null) return 0;
    return if (a.?.SerialNumber.cbData == b.?.SerialNumber.cbData) 1 else 0;
}

pub export fn CertGetIssuerCertificateFromStore(store: usize, subj: ?*const cc.CERT_CONTEXT, prev: ?*const cc.CERT_CONTEXT, flags: ?*u32) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    _ = subj;
    if (flags) |f| f.* = 0;
    return cc.certEnumCertificatesInStore(store, prev);
}

pub export fn CertGetSubjectCertificateFromStore(store: usize, _: u32, _: ?*const cc.CERT_INFO) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return cc.certEnumCertificatesInStore(store, null);
}

// ============================================================================
// Hashing, Encode/Decode, QueryObject, CryptMsg, PFX & Memory
// ============================================================================

pub export fn CryptHashCertificate(_: usize, alg_id: u32, _: u32, data: ?[*]const u8, data_len: u32, hash_out: ?[*]u8, hash_len: ?*u32) callconv(win_cc) i32 {
    return cc.cryptHashCertificate(alg_id, data, data_len, hash_out, hash_len);
}

pub export fn CryptHashCertificate2(
    alg_w: ?[*:0]const u16,
    _: u32,
    _: ?*anyopaque,
    data: ?[*]const u8,
    data_len: u32,
    hash_out: ?[*]u8,
    hash_len: ?*u32,
) callconv(win_cc) i32 {
    const calg: u32 = switch (cc.parseAlgNameW(alg_w)) {
        .md5 => cc.CALG_MD5,
        .sha1 => cc.CALG_SHA1,
        .sha256 => cc.CALG_SHA_256,
        .sha384 => cc.CALG_SHA_384,
        .sha512 => cc.CALG_SHA_512,
        else => cc.CALG_SHA_256,
    };
    return cc.cryptHashCertificate(calg, data, data_len, hash_out, hash_len);
}

pub export fn CryptEncodeObject(_: u32, _: ?[*:0]const u8, pv_struct: ?*const anyopaque, pb_out: ?[*]u8, pcb_out: ?*u32) callconv(win_cc) i32 {
    const p_cb = pcb_out orelse return 0;
    if (pv_struct == null) return 0;
    const min_der = [_]u8{ 0x30, 0x00 };
    if (pb_out == null) {
        p_cb.* = min_der.len;
        return 1;
    }
    if (p_cb.* < min_der.len) {
        p_cb.* = min_der.len;
        return 0;
    }
    @memcpy(pb_out.?[0..min_der.len], &min_der);
    p_cb.* = min_der.len;
    return 1;
}

pub export fn CryptEncodeObjectEx(
    enc_type: u32,
    struct_type: ?[*:0]const u8,
    pv_struct: ?*const anyopaque,
    flags: u32,
    _: ?*anyopaque,
    pv_out: ?*anyopaque,
    pcb_out: ?*u32,
) callconv(win_cc) i32 {
    const p_cb = pcb_out orelse return 0;
    if ((flags & 0x8000) != 0) { // CRYPT_ENCODE_ALLOC_FLAG
        const out_pp: *?[*]u8 = @ptrCast(@alignCast(pv_out orelse return 0));
        const buf = cc.cryptoAlloc(2) orelse return 0;
        buf[0] = 0x30;
        buf[1] = 0x00;
        out_pp.* = buf;
        p_cb.* = 2;
        return 1;
    }
    return CryptEncodeObject(enc_type, struct_type, pv_struct, @ptrCast(pv_out), p_cb);
}

pub export fn CryptDecodeObject(_: u32, _: ?[*:0]const u8, pb_in: ?[*]const u8, cb_in: u32, _: u32, pv_out: ?[*]u8, pcb_out: ?*u32) callconv(win_cc) i32 {
    const p_cb = pcb_out orelse return 0;
    if (pb_in == null or cb_in == 0) return 0;
    if (pv_out == null) {
        p_cb.* = cb_in;
        return 1;
    }
    if (p_cb.* < cb_in) {
        p_cb.* = cb_in;
        return 0;
    }
    @memcpy(pv_out.?[0..cb_in], pb_in.?[0..cb_in]);
    p_cb.* = cb_in;
    return 1;
}

pub export fn CryptDecodeObjectEx(
    enc_type: u32,
    struct_type: ?[*:0]const u8,
    pb_in: ?[*]const u8,
    cb_in: u32,
    flags: u32,
    _: ?*anyopaque,
    pv_out: ?*anyopaque,
    pcb_out: ?*u32,
) callconv(win_cc) i32 {
    const p_cb = pcb_out orelse return 0;
    if (pb_in == null or cb_in == 0) return 0;
    if ((flags & 0x8000) != 0) { // CRYPT_DECODE_ALLOC_FLAG
        const out_pp: *?[*]u8 = @ptrCast(@alignCast(pv_out orelse return 0));
        const buf = cc.cryptoAlloc(cb_in) orelse return 0;
        @memcpy(buf[0..cb_in], pb_in.?[0..cb_in]);
        out_pp.* = buf;
        p_cb.* = cb_in;
        return 1;
    }
    return CryptDecodeObject(enc_type, struct_type, pb_in, cb_in, flags, @ptrCast(pv_out), p_cb);
}

pub export fn CryptQueryObject(
    _: u32,
    pv_obj: ?*const anyopaque,
    _: u32,
    _: u32,
    _: u32,
    pdw_enc: ?*u32,
    pdw_content: ?*u32,
    pdw_fmt: ?*u32,
    ph_store: ?*usize,
    ph_msg: ?*usize,
    ppv_ctx: ?*?*const anyopaque,
) callconv(win_cc) i32 {
    if (pv_obj == null) return 0;
    if (pdw_enc) |e| e.* = cc.X509_ASN_ENCODING | cc.PKCS_7_ASN_ENCODING;
    if (pdw_content) |c| c.* = 1; // CERT_QUERY_CONTENT_CERT
    if (pdw_fmt) |f| f.* = 1; // CERT_QUERY_FORMAT_BINARY
    if (ph_store) |s| s.* = cc.certOpenStore("QUERY");
    if (ph_msg) |m| m.* = cc.cryptMsgOpen();
    if (ppv_ctx) |p| p.* = null;
    return 1;
}

pub export fn CryptMsgOpenToDecode(_: u32, _: u32, _: u32, _: usize, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) usize {
    return cc.cryptMsgOpen();
}

pub export fn CryptMsgOpenToEncode(_: u32, _: u32, _: u32, _: ?*const anyopaque, _: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) usize {
    return cc.cryptMsgOpen();
}

pub export fn CryptMsgUpdate(hmsg: usize, data: ?[*]const u8, data_len: u32, _: i32) callconv(win_cc) i32 {
    return cc.cryptMsgUpdate(hmsg, data, data_len);
}

pub export fn CryptMsgGetParam(hmsg: usize, param_type: u32, _: u32, data: ?[*]u8, data_len: ?*u32) callconv(win_cc) i32 {
    return cc.cryptMsgGetParam(hmsg, param_type, data, data_len);
}

pub export fn CryptMsgClose(hmsg: usize) callconv(win_cc) i32 {
    return cc.cryptMsgClose(hmsg);
}

pub export fn CryptMsgDuplicate(hmsg: usize) callconv(win_cc) usize {
    return hmsg;
}

pub export fn CryptMsgControl(_: usize, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn PFXIsPFXBlob(p_pfx: ?*const cc.DATA_BLOB) callconv(win_cc) i32 {
    const b = p_pfx orelse return 0;
    if (b.pbData == null or b.cbData < 4) return 0;
    return if (b.pbData.?[0] == 0x30) 1 else 0;
}

pub export fn PFXVerifyPassword(p_pfx: ?*const cc.DATA_BLOB, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return PFXIsPFXBlob(p_pfx);
}

pub export fn PFXImportCertStore(p_pfx: ?*const cc.DATA_BLOB, _: ?[*:0]const u16, _: u32) callconv(win_cc) usize {
    const b = p_pfx orelse return 0;
    if (b.pbData == null or b.cbData == 0) return 0;
    const st = cc.certOpenStore("PFX");
    if (st != 0) {
        _ = cc.certAddEncodedCertificateToStore(st, cc.X509_ASN_ENCODING, b.pbData, @min(b.cbData, 2048), 0, null);
    }
    return st;
}

pub export fn PFXExportCertStore(_: usize, p_pfx: ?*cc.DATA_BLOB, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    const b = p_pfx orelse return 0;
    const der = [_]u8{ 0x30, 0x03, 0x02, 0x01, 0x03 };
    if (b.pbData == null) {
        b.cbData = der.len;
        return 1;
    }
    if (b.cbData < der.len) {
        b.cbData = der.len;
        return 0;
    }
    @memcpy(b.pbData.?[0..der.len], &der);
    b.cbData = der.len;
    return 1;
}

pub export fn PFXExportCertStoreEx(store: usize, p_pfx: ?*cc.DATA_BLOB, pw: ?[*:0]const u16, _: ?*anyopaque, flags: u32) callconv(win_cc) i32 {
    return PFXExportCertStore(store, p_pfx, pw, flags);
}

pub export fn CryptMemAlloc(cb: u32) callconv(win_cc) ?[*]u8 {
    return cc.cryptoAlloc(cb);
}

pub export fn CryptMemRealloc(pv: ?*anyopaque, cb: u32) callconv(win_cc) ?[*]u8 {
    return cc.cryptoRealloc(pv, cb);
}

pub export fn CryptMemFree(pv: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(pv);
}

pub export fn CertAlgIdToOID(alg_id: u32) callconv(win_cc) ?[*:0]const u8 {
    return switch (alg_id) {
        cc.CALG_MD5 => "1.2.840.113549.2.5",
        cc.CALG_SHA1 => "1.3.14.3.2.26",
        cc.CALG_SHA_256 => "2.16.840.1.101.3.4.2.1",
        cc.CALG_SHA_384 => "2.16.840.1.101.3.4.2.2",
        cc.CALG_SHA_512 => "2.16.840.1.101.3.4.2.3",
        else => null,
    };
}

pub export fn CertOIDToAlgId(oid: ?[*:0]const u8) callconv(win_cc) u32 {
    const p = oid orelse return 0;
    const s = p[0..utf16.lenA(p)];
    if (std.mem.eql(u8, s, "1.2.840.113549.2.5")) return cc.CALG_MD5;
    if (std.mem.eql(u8, s, "1.3.14.3.2.26")) return cc.CALG_SHA1;
    if (std.mem.eql(u8, s, "2.16.840.1.101.3.4.2.1")) return cc.CALG_SHA_256;
    if (std.mem.eql(u8, s, "2.16.840.1.101.3.4.2.2")) return cc.CALG_SHA_384;
    if (std.mem.eql(u8, s, "2.16.840.1.101.3.4.2.3")) return cc.CALG_SHA_512;
    return 0;
}

pub export fn CryptFindOIDInfo(_: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) ?*const anyopaque {
    return null;
}

pub export fn CryptAcquireCertificatePrivateKey(_: ?*const cc.CERT_CONTEXT, _: u32, _: ?*anyopaque, ph_prov: ?*usize, pdw_spec: ?*u32, pf_free: ?*i32) callconv(win_cc) i32 {
    if (ph_prov) |p| _ = cc.cspAcquireContext(p, 24);
    if (pdw_spec) |s| s.* = 1; // AT_KEYEXCHANGE
    if (pf_free) |f| f.* = 1;
    return 1;
}

test "Vodka PE crypt32 certificate store, Base64, and DPAPI" {
    const st = CertOpenSystemStoreA(0, "ROOT");
    try std.testing.expect(st != 0);
    try std.testing.expectEqual(@as(i32, 1), CertCloseStore(st, 0));

    var out_b64: [32]u8 = @splat(0);
    var out_len: u32 = 32;
    try std.testing.expectEqual(@as(i32, 1), CryptBinaryToStringA("Vodka", 5, cc.CRYPT_STRING_BASE64 | cc.CRYPT_STRING_NOCRLF, &out_b64, &out_len));
    try std.testing.expectEqualStrings("Vm9ka2E=", out_b64[0..out_len]);
}
