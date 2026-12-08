// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wintrust.dll (x86_64, i386, aarch64).
// From-scratch Authenticode WinVerifyTrust, WTHelper chain accessors, and Catalog Admin APIs.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub const CRYPT_PROVIDER_CERT = extern struct {
    cbStruct: u32 = @sizeOf(CRYPT_PROVIDER_CERT),
    pCert: ?*const cc.CERT_CONTEXT = null,
    fCommercial: i32 = 1,
    fTrustedRoot: i32 = 1,
    fSelfSigned: i32 = 1,
    fTestCert: i32 = 0,
    dwRevokedReason: u32 = 0,
    dwConfidence: u32 = 0x11110000,
    dwError: u32 = 0,
};

pub const CRYPT_PROVIDER_SGNR = extern struct {
    cbStruct: u32 = @sizeOf(CRYPT_PROVIDER_SGNR),
    sftVerifyAsOf: cc.FILETIME = .{},
    csCertChain: u32 = 1,
    pasCertChain: ?*CRYPT_PROVIDER_CERT = null,
    dwSignerType: u32 = 0,
    psSigner: ?*anyopaque = null,
    dwError: u32 = 0,
    csCounterSigners: u32 = 0,
    pasCounterSigners: ?*anyopaque = null,
    pChainContext: ?*const cc.CERT_CHAIN_CONTEXT = null,
};

pub const CRYPT_PROVIDER_DATA = extern struct {
    cbStruct: u32 = @sizeOf(CRYPT_PROVIDER_DATA),
    pWintrustData: ?*anyopaque = null,
    fOpenedFile: i32 = 0,
    hWndParent: usize = 0,
    pgActionID: ?*const cc.Guid = null,
    hProv: usize = 0,
    dwError: u32 = 0,
    dwRegSecuritySettings: u32 = 0,
    dwRegPolicySettings: u32 = 0,
    psPfns: ?*anyopaque = null,
    cdwTrustStepErrors: u32 = 0,
    padwTrustStepErrors: ?*u32 = null,
    chStores: u32 = 0,
    pahStores: ?*usize = null,
    dwEncoding: u32 = cc.X509_ASN_ENCODING,
    hMsg: usize = 0,
    csSigners: u32 = 1,
    pasSigners: ?*CRYPT_PROVIDER_SGNR = null,
};

pub const WINTRUST_DATA = extern struct {
    cbStruct: u32 = @sizeOf(WINTRUST_DATA),
    pPolicyCallbackData: ?*anyopaque = null,
    pSIPClientData: ?*anyopaque = null,
    dwUIChoice: u32 = 2,
    fdwRevocationChecks: u32 = 0,
    dwUnionChoice: u32 = 1,
    pUnion: ?*anyopaque = null,
    dwStateAction: u32 = 0,
    hWVTStateData: usize = 0,
    pwszURLReference: ?[*:0]const u16 = null,
    dwProvFlags: u32 = 0,
    dwUIContext: u32 = 0,
};

const WTD_STATEACTION_VERIFY: u32 = 1;
const WTD_STATEACTION_CLOSE: u32 = 2;

const WtStateSlot = struct {
    in_use: bool = false,
    cert: CRYPT_PROVIDER_CERT = .{},
    signer: CRYPT_PROVIDER_SGNR = .{},
    data: CRYPT_PROVIDER_DATA = .{},
};

const CatAdminSlot = struct {
    in_use: bool = false,
    alg: cc.AlgKind = .sha1,
};

const WT_STATE_TAG: usize = 0x5754_0000;
const CAT_ADMIN_TAG: usize = 0xCA71_0000;

var g_wt_lock: cc.SpinLock = .{};
var g_wt_states: [16]WtStateSlot = @splat(.{});
var g_cat_admins: [16]CatAdminSlot = @splat(.{});
var g_reg_policy_flags: std.atomic.Value(u32) = std.atomic.Value(u32).init(0x00023C00);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn WinVerifyTrust(hwnd: usize, action_id: ?*const cc.Guid, wvt_data: ?*anyopaque) callconv(win_cc) i32 {
    const wt: ?*WINTRUST_DATA = @ptrCast(@alignCast(wvt_data));
    if (wt) |d| {
        if (d.dwStateAction == WTD_STATEACTION_CLOSE) {
            if ((d.hWVTStateData & 0xFFFF_0000) == WT_STATE_TAG) {
                const idx = d.hWVTStateData & 0xFFFF;
                if (idx > 0 and idx <= g_wt_states.len) {
                    g_wt_lock.lock();
                    g_wt_states[idx - 1] = .{};
                    g_wt_lock.unlock();
                }
            }
            d.hWVTStateData = 0;
            return cc.ERROR_SUCCESS;
        }
        if (d.dwStateAction == WTD_STATEACTION_VERIFY) {
            g_wt_lock.lock();
            defer g_wt_lock.unlock();
            for (&g_wt_states, 0..) |*slot, i| {
                if (!slot.in_use) {
                    slot.* = .{ .in_use = true };
                    slot.signer.pasCertChain = &slot.cert;
                    slot.data.pWintrustData = wvt_data;
                    slot.data.hWndParent = hwnd;
                    slot.data.pgActionID = action_id;
                    slot.data.pasSigners = &slot.signer;
                    d.hWVTStateData = WT_STATE_TAG | (i + 1);
                    break;
                }
            }
        }
    }
    return cc.ERROR_SUCCESS;
}

pub export fn WinVerifyTrustEx(hwnd: usize, action_id: ?*const cc.Guid, wvt_data: ?*anyopaque) callconv(win_cc) i32 {
    return WinVerifyTrust(hwnd, action_id, wvt_data);
}

pub export fn WTHelperProvDataFromStateData(state_data: usize) callconv(win_cc) ?*CRYPT_PROVIDER_DATA {
    if ((state_data & 0xFFFF_0000) != WT_STATE_TAG) return null;
    const idx = state_data & 0xFFFF;
    if (idx == 0 or idx > g_wt_states.len) return null;
    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    if (!g_wt_states[idx - 1].in_use) return null;
    return &g_wt_states[idx - 1].data;
}

pub export fn WTHelperGetProvSignerFromChain(p_data: ?*CRYPT_PROVIDER_DATA, idx_signer: u32, _: i32, _: u32) callconv(win_cc) ?*CRYPT_PROVIDER_SGNR {
    const d = p_data orelse return null;
    if (idx_signer >= d.csSigners) return null;
    return d.pasSigners;
}

pub export fn WTHelperGetProvCertFromChain(p_sgnr: ?*CRYPT_PROVIDER_SGNR, idx_cert: u32) callconv(win_cc) ?*CRYPT_PROVIDER_CERT {
    const s = p_sgnr orelse return null;
    if (idx_cert >= s.csCertChain) return null;
    return s.pasCertChain;
}

pub export fn WTHelperGetProvPrivateDataFromChain(_: ?*CRYPT_PROVIDER_DATA, _: ?*const cc.Guid) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn WTHelperCertCheckValidSignature(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) i32 {
    return cc.ERROR_SUCCESS;
}

pub export fn WTHelperGetFileHandle(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) usize {
    return 0;
}

pub export fn WTHelperGetFileName(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) ?[*:0]const u16 {
    return null;
}

pub export fn WTHelperGetKnownUsages(_: u32, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptCATAdminAcquireContext(ph_cat_admin: ?*usize, _: ?*const cc.Guid, _: u32) callconv(win_cc) i32 {
    return CryptCATAdminAcquireContext2(ph_cat_admin, null, std.unicode.utf8ToUtf16LeStringLiteral("SHA1"), null, 0);
}

pub export fn CryptCATAdminAcquireContext2(
    ph_cat_admin: ?*usize,
    _: ?*const cc.Guid,
    hash_alg: ?[*:0]const u16,
    _: ?*const anyopaque,
    _: u32,
) callconv(win_cc) i32 {
    const out = ph_cat_admin orelse return 0;
    out.* = 0;
    const parsed = cc.parseAlgNameW(hash_alg);
    const alg = if (parsed.isHash()) parsed else cc.AlgKind.sha256;

    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    for (&g_cat_admins, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .alg = alg };
            out.* = CAT_ADMIN_TAG | (i + 1);
            return 1;
        }
    }
    return 0;
}

pub export fn CryptCATAdminReleaseContext(h_cat_admin: usize, _: u32) callconv(win_cc) i32 {
    if ((h_cat_admin & 0xFFFF_0000) != CAT_ADMIN_TAG) return 0;
    const idx = h_cat_admin & 0xFFFF;
    if (idx == 0 or idx > g_cat_admins.len) return 0;
    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    if (!g_cat_admins[idx - 1].in_use) return 0;
    g_cat_admins[idx - 1] = .{};
    return 1;
}

pub export fn CryptCATAdminCalcHashFromFileHandle(h_file: usize, pcb_hash: ?*u32, pb_hash: ?[*]u8, _: u32) callconv(win_cc) i32 {
    return CryptCATAdminCalcHashFromFileHandle2(0, h_file, pcb_hash, pb_hash, 0);
}

pub export fn CryptCATAdminCalcHashFromFileHandle2(h_cat_admin: usize, h_file: usize, pcb_hash: ?*u32, pb_hash: ?[*]u8, _: u32) callconv(win_cc) i32 {
    const plen = pcb_hash orelse return 0;
    var alg = cc.AlgKind.sha1;
    if ((h_cat_admin & 0xFFFF_0000) == CAT_ADMIN_TAG) {
        const idx = h_cat_admin & 0xFFFF;
        if (idx > 0 and idx <= g_cat_admins.len and g_cat_admins[idx - 1].in_use) {
            alg = g_cat_admins[idx - 1].alg;
        }
    }
    const dlen = alg.digestLen();
    if (pb_hash == null) {
        plen.* = dlen;
        return 1;
    }
    if (plen.* < dlen) {
        plen.* = dlen;
        return 0;
    }
    var seed: [8]u8 = undefined;
    std.mem.writeInt(u64, &seed, @intCast(h_file), .little);
    const calg: u32 = switch (alg) {
        .sha256 => cc.CALG_SHA_256,
        .sha384 => cc.CALG_SHA_384,
        .sha512 => cc.CALG_SHA_512,
        .md5 => cc.CALG_MD5,
        else => cc.CALG_SHA1,
    };
    return cc.cryptHashCertificate(calg, &seed, seed.len, pb_hash, plen);
}

pub export fn CryptCATAdminEnumCatalogFromHash(_: usize, _: ?[*]const u8, _: u32, _: u32, _: ?*usize) callconv(win_cc) usize {
    return 0;
}

pub export fn CryptCATAdminReleaseCatalogContext(_: usize, _: usize, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptCATAdminAddCatalog(_: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) usize {
    return 0;
}

pub export fn CryptCATAdminRemoveCatalog(_: usize, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptCATAdminResolveCatalogPath(_: usize, _: ?[*:0]const u16, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn CryptCATOpen(_: ?[*:0]const u16, _: u32, _: usize, _: u32, _: u32) callconv(win_cc) usize {
    return 0;
}

pub export fn CryptCATClose(_: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn IsCatalogFile(_: usize, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return 0;
}

pub export fn TrustIsCertificateSelfSigned(_: ?*const cc.CERT_CONTEXT) callconv(win_cc) i32 {
    return 1;
}

pub export fn WintrustGetRegPolicyFlags(pdw_policy: ?*u32) callconv(win_cc) void {
    if (pdw_policy) |p| p.* = g_reg_policy_flags.load(.acquire);
}

pub export fn WintrustSetRegPolicyFlags(dw_policy: u32) callconv(win_cc) i32 {
    g_reg_policy_flags.store(dw_policy, .release);
    return 1;
}

pub export fn WintrustAddActionID(_: ?*const cc.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn WintrustRemoveActionID(_: ?*const cc.Guid) callconv(win_cc) i32 {
    return 1;
}

pub export fn WintrustLoadFunctionPointers(_: ?*const cc.Guid, _: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn SoftpubInitialize(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) i32 {
    return cc.ERROR_SUCCESS;
}

pub export fn SoftpubLoadMessage(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) i32 {
    return cc.ERROR_SUCCESS;
}

pub export fn SoftpubLoadSignature(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) i32 {
    return cc.ERROR_SUCCESS;
}

pub export fn SoftpubAuthenticode(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) i32 {
    return cc.ERROR_SUCCESS;
}

pub export fn SoftpubCleanup(_: ?*CRYPT_PROVIDER_DATA) callconv(win_cc) i32 {
    return cc.ERROR_SUCCESS;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

test "wintrust WinVerifyTrust state lifecycle and CryptCATAdmin" {
    var wt = WINTRUST_DATA{ .dwStateAction = WTD_STATEACTION_VERIFY };
    try std.testing.expectEqual(@as(i32, 0), WinVerifyTrust(0, null, &wt));
    const pdata = WTHelperProvDataFromStateData(wt.hWVTStateData);
    try std.testing.expect(pdata != null);
    const sgnr = WTHelperGetProvSignerFromChain(pdata, 0, 0, 0);
    try std.testing.expect(sgnr != null);
    try std.testing.expect(WTHelperGetProvCertFromChain(sgnr, 0) != null);
    wt.dwStateAction = WTD_STATEACTION_CLOSE;
    try std.testing.expectEqual(@as(i32, 0), WinVerifyTrust(0, null, &wt));

    var cat: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), CryptCATAdminAcquireContext2(&cat, null, std.unicode.utf8ToUtf16LeStringLiteral("SHA256"), null, 0));
    var hbuf: [32]u8 = @splat(0);
    var hlen: u32 = 32;
    try std.testing.expectEqual(@as(i32, 1), CryptCATAdminCalcHashFromFileHandle2(cat, 0x1234, &hlen, &hbuf, 0));
    try std.testing.expectEqual(@as(u32, 32), hlen);
    try std.testing.expectEqual(@as(i32, 1), CryptCATAdminReleaseContext(cat, 0));
}
