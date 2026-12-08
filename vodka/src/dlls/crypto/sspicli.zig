// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE sspicli.dll (x86_64, i386, aarch64).
// From-scratch SSPI client exports & SspiEncodeAuthIdentity helpers backed by crypto_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const utf16 = common.utf16;
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub const LSA_STRING = extern struct {
    Length: u16 = 0,
    MaximumLength: u16 = 0,
    Buffer: ?[*]const u8 = null,
};

var g_lsa_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn EnumerateSecurityPackagesA(pc: ?*u32, pp: ?*?[*]cc.SecPkgInfoA) callconv(win_cc) i32 {
    return cc.sspiEnumeratePackagesA(pc, pp);
}
pub export fn EnumerateSecurityPackagesW(pc: ?*u32, pp: ?*?[*]cc.SecPkgInfoW) callconv(win_cc) i32 {
    return cc.sspiEnumeratePackagesW(pc, pp);
}
pub export fn QuerySecurityPackageInfoA(pkg: ?[*:0]const u8, pp: ?*?*cc.SecPkgInfoA) callconv(win_cc) i32 {
    return cc.sspiQueryPackageInfoA(pkg, pp);
}
pub export fn QuerySecurityPackageInfoW(pkg: ?[*:0]const u16, pp: ?*?*cc.SecPkgInfoW) callconv(win_cc) i32 {
    return cc.sspiQueryPackageInfoW(pkg, pp);
}
pub export fn AcquireCredentialsHandleA(_: ?[*:0]const u8, pkg: ?[*:0]const u8, cred_use: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, p_cred: ?*cc.SecHandle, p_exp: ?*u64) callconv(win_cc) i32 {
    return cc.sspiAcquireCredA(pkg, cred_use, p_cred, p_exp);
}
pub export fn AcquireCredentialsHandleW(_: ?[*:0]const u16, pkg: ?[*:0]const u16, cred_use: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, p_cred: ?*cc.SecHandle, p_exp: ?*u64) callconv(win_cc) i32 {
    return cc.sspiAcquireCredW(pkg, cred_use, p_cred, p_exp);
}
pub export fn FreeCredentialsHandle(h: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.sspiFreeCred(h);
}
pub export fn InitializeSecurityContextA(p_cred: ?*cc.SecHandle, p_ctx: ?*cc.SecHandle, _: ?[*:0]const u8, _: u32, _: u32, _: u32, _: ?*cc.SecBufferDesc, _: u32, p_new: ?*cc.SecHandle, p_out: ?*cc.SecBufferDesc, p_attr: ?*u32, p_exp: ?*u64) callconv(win_cc) i32 {
    return cc.sspiInitContext(p_cred, p_ctx, p_out, p_new, p_attr, p_exp);
}
pub export fn InitializeSecurityContextW(p_cred: ?*cc.SecHandle, p_ctx: ?*cc.SecHandle, _: ?[*:0]const u16, _: u32, _: u32, _: u32, _: ?*cc.SecBufferDesc, _: u32, p_new: ?*cc.SecHandle, p_out: ?*cc.SecBufferDesc, p_attr: ?*u32, p_exp: ?*u64) callconv(win_cc) i32 {
    return cc.sspiInitContext(p_cred, p_ctx, p_out, p_new, p_attr, p_exp);
}
pub export fn AcceptSecurityContext(p_cred: ?*cc.SecHandle, p_ctx: ?*cc.SecHandle, _: ?*cc.SecBufferDesc, _: u32, _: u32, p_new: ?*cc.SecHandle, p_out: ?*cc.SecBufferDesc, p_attr: ?*u32, p_exp: ?*u64) callconv(win_cc) i32 {
    return cc.sspiInitContext(p_cred, p_ctx, p_out, p_new, p_attr, p_exp);
}
pub export fn CompleteAuthToken(_: ?*cc.SecHandle, _: ?*cc.SecBufferDesc) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn DeleteSecurityContext(h: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.sspiDeleteContext(h);
}
pub export fn ApplyControlToken(_: ?*cc.SecHandle, _: ?*cc.SecBufferDesc) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn QueryContextAttributesA(h: ?*cc.SecHandle, a: u32, b: ?*anyopaque) callconv(win_cc) i32 {
    return cc.sspiQueryContextAttributes(h, a, b);
}
pub export fn QueryContextAttributesW(h: ?*cc.SecHandle, a: u32, b: ?*anyopaque) callconv(win_cc) i32 {
    return cc.sspiQueryContextAttributes(h, a, b);
}
pub export fn SetContextAttributesA(_: ?*cc.SecHandle, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn SetContextAttributesW(_: ?*cc.SecHandle, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn QueryCredentialsAttributesA(_: ?*cc.SecHandle, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn QueryCredentialsAttributesW(_: ?*cc.SecHandle, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn EncryptMessage(h: ?*cc.SecHandle, _: u32, d: ?*cc.SecBufferDesc, s: u32) callconv(win_cc) i32 {
    return cc.sspiEncryptMessage(h, d, s);
}
pub export fn DecryptMessage(h: ?*cc.SecHandle, d: ?*cc.SecBufferDesc, s: u32, q: ?*u32) callconv(win_cc) i32 {
    if (q) |p| p.* = 0;
    return cc.sspiDecryptMessage(h, d, s);
}
pub export fn SealMessage(h: ?*cc.SecHandle, q: u32, d: ?*cc.SecBufferDesc, s: u32) callconv(win_cc) i32 {
    return EncryptMessage(h, q, d, s);
}
pub export fn UnsealMessage(h: ?*cc.SecHandle, d: ?*cc.SecBufferDesc, s: u32, q: ?*u32) callconv(win_cc) i32 {
    return DecryptMessage(h, d, s, q);
}
pub export fn MakeSignature(h: ?*cc.SecHandle, _: u32, d: ?*cc.SecBufferDesc, s: u32) callconv(win_cc) i32 {
    return cc.sspiMakeSignature(h, d, s);
}
pub export fn VerifySignature(h: ?*cc.SecHandle, d: ?*cc.SecBufferDesc, s: u32, q: ?*u32) callconv(win_cc) i32 {
    if (q) |p| p.* = 0;
    return cc.sspiVerifySignature(h, d, s);
}
pub export fn FreeContextBuffer(pv: ?*anyopaque) callconv(win_cc) i32 {
    cc.cryptoFree(pv);
    return cc.SEC_E_OK;
}
pub export fn ImpersonateSecurityContext(_: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn RevertSecurityContext(_: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}
pub export fn QuerySecurityContextToken(_: ?*cc.SecHandle, ph_tok: ?*usize) callconv(win_cc) i32 {
    if (ph_tok) |t| t.* = 0x5E70;
    return cc.SEC_E_OK;
}

pub export fn GetUserNameExA(name_fmt: u32, out: ?[*]u8, p_size: ?*u32) callconv(win_cc) u8 {
    const ps = p_size orelse return 0;
    const src = if (name_fmt == 2) "VODKA-PC\\user" else "user";
    if (out == null or ps.* < src.len + 1) {
        ps.* = @intCast(src.len + 1);
        return 0;
    }
    @memcpy(out.?[0..src.len], src);
    out.?[src.len] = 0;
    ps.* = @intCast(src.len);
    return 1;
}

pub export fn GetUserNameExW(name_fmt: u32, out: ?[*]u16, p_size: ?*u32) callconv(win_cc) u8 {
    const ps = p_size orelse return 0;
    const src = if (name_fmt == 2) "VODKA-PC\\user" else "user";
    if (out == null or ps.* < src.len + 1) {
        ps.* = @intCast(src.len + 1);
        return 0;
    }
    _ = utf16.asciiToUtf16Buf(src, out.?[0 .. src.len + 1]);
    ps.* = @intCast(src.len);
    return 1;
}

const SspiTableA = extern struct {
    dwVersion: u32 = 1,
    EnumerateSecurityPackagesA: *const @TypeOf(EnumerateSecurityPackagesA) = EnumerateSecurityPackagesA,
    QueryCredentialsAttributesA: *const @TypeOf(QueryCredentialsAttributesA) = QueryCredentialsAttributesA,
    AcquireCredentialsHandleA: *const @TypeOf(AcquireCredentialsHandleA) = AcquireCredentialsHandleA,
    FreeCredentialsHandle: *const @TypeOf(FreeCredentialsHandle) = FreeCredentialsHandle,
    Reserved2: ?*const anyopaque = null,
    InitializeSecurityContextA: *const @TypeOf(InitializeSecurityContextA) = InitializeSecurityContextA,
    AcceptSecurityContext: *const @TypeOf(AcceptSecurityContext) = AcceptSecurityContext,
    CompleteAuthToken: *const @TypeOf(CompleteAuthToken) = CompleteAuthToken,
    DeleteSecurityContext: *const @TypeOf(DeleteSecurityContext) = DeleteSecurityContext,
    ApplyControlToken: *const @TypeOf(ApplyControlToken) = ApplyControlToken,
    QueryContextAttributesA: *const @TypeOf(QueryContextAttributesA) = QueryContextAttributesA,
    ImpersonateSecurityContext: *const @TypeOf(ImpersonateSecurityContext) = ImpersonateSecurityContext,
    RevertSecurityContext: *const @TypeOf(RevertSecurityContext) = RevertSecurityContext,
    MakeSignature: *const @TypeOf(MakeSignature) = MakeSignature,
    VerifySignature: *const @TypeOf(VerifySignature) = VerifySignature,
    FreeContextBuffer: *const @TypeOf(FreeContextBuffer) = FreeContextBuffer,
    QuerySecurityPackageInfoA: *const @TypeOf(QuerySecurityPackageInfoA) = QuerySecurityPackageInfoA,
    Reserved3: ?*const anyopaque = null,
    Reserved4: ?*const anyopaque = null,
    Reserved5: ?*const anyopaque = null,
    Reserved6: ?*const anyopaque = null,
    Reserved7: ?*const anyopaque = null,
    Reserved8: ?*const anyopaque = null,
    QuerySecurityContextToken: *const @TypeOf(QuerySecurityContextToken) = QuerySecurityContextToken,
    EncryptMessage: *const @TypeOf(EncryptMessage) = EncryptMessage,
    DecryptMessage: *const @TypeOf(DecryptMessage) = DecryptMessage,
    SetContextAttributesA: *const @TypeOf(SetContextAttributesA) = SetContextAttributesA,
};

const SspiTableW = extern struct {
    dwVersion: u32 = 1,
    EnumerateSecurityPackagesW: *const @TypeOf(EnumerateSecurityPackagesW) = EnumerateSecurityPackagesW,
    QueryCredentialsAttributesW: *const @TypeOf(QueryCredentialsAttributesW) = QueryCredentialsAttributesW,
    AcquireCredentialsHandleW: *const @TypeOf(AcquireCredentialsHandleW) = AcquireCredentialsHandleW,
    FreeCredentialsHandle: *const @TypeOf(FreeCredentialsHandle) = FreeCredentialsHandle,
    Reserved2: ?*const anyopaque = null,
    InitializeSecurityContextW: *const @TypeOf(InitializeSecurityContextW) = InitializeSecurityContextW,
    AcceptSecurityContext: *const @TypeOf(AcceptSecurityContext) = AcceptSecurityContext,
    CompleteAuthToken: *const @TypeOf(CompleteAuthToken) = CompleteAuthToken,
    DeleteSecurityContext: *const @TypeOf(DeleteSecurityContext) = DeleteSecurityContext,
    ApplyControlToken: *const @TypeOf(ApplyControlToken) = ApplyControlToken,
    QueryContextAttributesW: *const @TypeOf(QueryContextAttributesW) = QueryContextAttributesW,
    ImpersonateSecurityContext: *const @TypeOf(ImpersonateSecurityContext) = ImpersonateSecurityContext,
    RevertSecurityContext: *const @TypeOf(RevertSecurityContext) = RevertSecurityContext,
    MakeSignature: *const @TypeOf(MakeSignature) = MakeSignature,
    VerifySignature: *const @TypeOf(VerifySignature) = VerifySignature,
    FreeContextBuffer: *const @TypeOf(FreeContextBuffer) = FreeContextBuffer,
    QuerySecurityPackageInfoW: *const @TypeOf(QuerySecurityPackageInfoW) = QuerySecurityPackageInfoW,
    Reserved3: ?*const anyopaque = null,
    Reserved4: ?*const anyopaque = null,
    Reserved5: ?*const anyopaque = null,
    Reserved6: ?*const anyopaque = null,
    Reserved7: ?*const anyopaque = null,
    Reserved8: ?*const anyopaque = null,
    QuerySecurityContextToken: *const @TypeOf(QuerySecurityContextToken) = QuerySecurityContextToken,
    EncryptMessage: *const @TypeOf(EncryptMessage) = EncryptMessage,
    DecryptMessage: *const @TypeOf(DecryptMessage) = DecryptMessage,
    SetContextAttributesW: *const @TypeOf(SetContextAttributesW) = SetContextAttributesW,
};

var g_tbl_a = SspiTableA{};
var g_tbl_w = SspiTableW{};

pub export fn InitSecurityInterfaceA() callconv(win_cc) *SspiTableA {
    return &g_tbl_a;
}
pub export fn InitSecurityInterfaceW() callconv(win_cc) *SspiTableW {
    return &g_tbl_w;
}

pub export fn LsaConnectUntrusted(ph: ?*usize) callconv(win_cc) i32 {
    const out = ph orelse return cc.STATUS_INVALID_PARAMETER;
    out.* = 0x15A1_0000 | g_lsa_counter.fetchAdd(1, .acq_rel);
    return cc.STATUS_SUCCESS;
}
pub export fn LsaRegisterLogonProcess(_: ?*const LSA_STRING, ph: ?*usize, p_mode: ?*u32) callconv(win_cc) i32 {
    if (p_mode) |m| m.* = 0;
    return LsaConnectUntrusted(ph);
}
pub export fn LsaLookupAuthenticationPackage(_: usize, _: ?*const LSA_STRING, p_id: ?*u32) callconv(win_cc) i32 {
    if (p_id) |p| p.* = 1;
    return cc.STATUS_SUCCESS;
}
pub export fn LsaCallAuthenticationPackage(_: usize, _: u32, _: ?*const anyopaque, _: u32, pp_ret: ?*?*anyopaque, p_len: ?*u32, p_st: ?*i32) callconv(win_cc) i32 {
    if (pp_ret) |p| p.* = null;
    if (p_len) |l| l.* = 0;
    if (p_st) |s| s.* = cc.STATUS_SUCCESS;
    return cc.STATUS_SUCCESS;
}
pub export fn LsaFreeReturnBuffer(b: ?*anyopaque) callconv(win_cc) i32 {
    cc.cryptoFree(b);
    return cc.STATUS_SUCCESS;
}
pub export fn LsaDeregisterLogonProcess(_: usize) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

pub export fn SspiEncodeStringsAsAuthIdentity(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, pp_id: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_id orelse return cc.SEC_E_INVALID_TOKEN;
    out.* = cc.cryptoAlloc(64) orelse return cc.SEC_E_INSUFFICIENT_MEMORY;
    return cc.SEC_E_OK;
}
pub export fn SspiEncodeAuthIdentityAsStrings(_: ?*const anyopaque, pp_user: ?*?[*:0]u16, pp_dom: ?*?[*:0]u16, pp_pass: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (pp_user) |p| p.* = null;
    if (pp_dom) |p| p.* = null;
    if (pp_pass) |p| p.* = null;
    return cc.SEC_E_OK;
}
pub export fn SspiFreeAuthIdentity(p_id: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(p_id);
}
pub export fn SspiZeroAuthIdentity(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn SspiLocalFree(p: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(p);
}
pub export fn SspiPrepareForCredWrite(_: ?*const anyopaque, _: ?[*:0]const u16, p_type: ?*u32, pp_user: ?*?[*:0]u16, pp_blob: ?*?[*]u8, p_blob_len: ?*u32, p_persist: ?*u32) callconv(win_cc) i32 {
    if (p_type) |t| t.* = 1;
    if (pp_user) |u| u.* = null;
    if (pp_blob) |b| b.* = null;
    if (p_blob_len) |l| l.* = 0;
    if (p_persist) |p| p.* = 1;
    return cc.SEC_E_OK;
}
