// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE secur32.dll (x86_64, i386, aarch64).
// From-scratch SSPI (Negotiate, NTLM, Kerberos, Schannel), LSA, and identity APIs.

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

pub const SecurityFunctionTableA = extern struct {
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
    ExportSecurityContext: *const @TypeOf(ExportSecurityContext) = ExportSecurityContext,
    ImportSecurityContextA: *const @TypeOf(ImportSecurityContextA) = ImportSecurityContextA,
    AddCredentialsA: *const @TypeOf(AddCredentialsA) = AddCredentialsA,
    Reserved8: ?*const anyopaque = null,
    QuerySecurityContextToken: *const @TypeOf(QuerySecurityContextToken) = QuerySecurityContextToken,
    EncryptMessage: *const @TypeOf(EncryptMessage) = EncryptMessage,
    DecryptMessage: *const @TypeOf(DecryptMessage) = DecryptMessage,
    SetContextAttributesA: *const @TypeOf(SetContextAttributesA) = SetContextAttributesA,
};

pub const SecurityFunctionTableW = extern struct {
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
    ExportSecurityContext: *const @TypeOf(ExportSecurityContext) = ExportSecurityContext,
    ImportSecurityContextW: *const @TypeOf(ImportSecurityContextW) = ImportSecurityContextW,
    AddCredentialsW: *const @TypeOf(AddCredentialsW) = AddCredentialsW,
    Reserved8: ?*const anyopaque = null,
    QuerySecurityContextToken: *const @TypeOf(QuerySecurityContextToken) = QuerySecurityContextToken,
    EncryptMessage: *const @TypeOf(EncryptMessage) = EncryptMessage,
    DecryptMessage: *const @TypeOf(DecryptMessage) = DecryptMessage,
    SetContextAttributesW: *const @TypeOf(SetContextAttributesW) = SetContextAttributesW,
};

var g_sft_a = SecurityFunctionTableA{};
var g_sft_w = SecurityFunctionTableW{};
var g_lsa_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn EnumerateSecurityPackagesA(pc_pkgs: ?*u32, pp_info: ?*?[*]cc.SecPkgInfoA) callconv(win_cc) i32 {
    return cc.sspiEnumeratePackagesA(pc_pkgs, pp_info);
}

pub export fn EnumerateSecurityPackagesW(pc_pkgs: ?*u32, pp_info: ?*?[*]cc.SecPkgInfoW) callconv(win_cc) i32 {
    return cc.sspiEnumeratePackagesW(pc_pkgs, pp_info);
}

pub export fn QuerySecurityPackageInfoA(pkg: ?[*:0]const u8, pp_info: ?*?*cc.SecPkgInfoA) callconv(win_cc) i32 {
    return cc.sspiQueryPackageInfoA(pkg, pp_info);
}

pub export fn QuerySecurityPackageInfoW(pkg: ?[*:0]const u16, pp_info: ?*?*cc.SecPkgInfoW) callconv(win_cc) i32 {
    return cc.sspiQueryPackageInfoW(pkg, pp_info);
}

pub export fn AcquireCredentialsHandleA(
    _: ?[*:0]const u8,
    pkg: ?[*:0]const u8,
    cred_use: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    p_cred: ?*cc.SecHandle,
    p_exp: ?*u64,
) callconv(win_cc) i32 {
    return cc.sspiAcquireCredA(pkg, cred_use, p_cred, p_exp);
}

pub export fn AcquireCredentialsHandleW(
    _: ?[*:0]const u16,
    pkg: ?[*:0]const u16,
    cred_use: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    p_cred: ?*cc.SecHandle,
    p_exp: ?*u64,
) callconv(win_cc) i32 {
    return cc.sspiAcquireCredW(pkg, cred_use, p_cred, p_exp);
}

pub export fn FreeCredentialsHandle(p_cred: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.sspiFreeCred(p_cred);
}

pub export fn InitializeSecurityContextA(
    p_cred: ?*cc.SecHandle,
    p_ctx: ?*cc.SecHandle,
    _: ?[*:0]const u8,
    _: u32,
    _: u32,
    _: u32,
    _: ?*cc.SecBufferDesc,
    _: u32,
    p_new_ctx: ?*cc.SecHandle,
    p_out: ?*cc.SecBufferDesc,
    p_attr: ?*u32,
    p_exp: ?*u64,
) callconv(win_cc) i32 {
    return cc.sspiInitContext(p_cred, p_ctx, p_out, p_new_ctx, p_attr, p_exp);
}

pub export fn InitializeSecurityContextW(
    p_cred: ?*cc.SecHandle,
    p_ctx: ?*cc.SecHandle,
    _: ?[*:0]const u16,
    _: u32,
    _: u32,
    _: u32,
    _: ?*cc.SecBufferDesc,
    _: u32,
    p_new_ctx: ?*cc.SecHandle,
    p_out: ?*cc.SecBufferDesc,
    p_attr: ?*u32,
    p_exp: ?*u64,
) callconv(win_cc) i32 {
    return cc.sspiInitContext(p_cred, p_ctx, p_out, p_new_ctx, p_attr, p_exp);
}

pub export fn AcceptSecurityContext(
    p_cred: ?*cc.SecHandle,
    p_ctx: ?*cc.SecHandle,
    _: ?*cc.SecBufferDesc,
    _: u32,
    _: u32,
    p_new_ctx: ?*cc.SecHandle,
    p_out: ?*cc.SecBufferDesc,
    p_attr: ?*u32,
    p_exp: ?*u64,
) callconv(win_cc) i32 {
    return cc.sspiInitContext(p_cred, p_ctx, p_out, p_new_ctx, p_attr, p_exp);
}

pub export fn CompleteAuthToken(_: ?*cc.SecHandle, _: ?*cc.SecBufferDesc) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn DeleteSecurityContext(p_ctx: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.sspiDeleteContext(p_ctx);
}

pub export fn ApplyControlToken(_: ?*cc.SecHandle, _: ?*cc.SecBufferDesc) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn QueryContextAttributesA(p_ctx: ?*cc.SecHandle, attr: u32, buf: ?*anyopaque) callconv(win_cc) i32 {
    return cc.sspiQueryContextAttributes(p_ctx, attr, buf);
}

pub export fn QueryContextAttributesW(p_ctx: ?*cc.SecHandle, attr: u32, buf: ?*anyopaque) callconv(win_cc) i32 {
    return cc.sspiQueryContextAttributes(p_ctx, attr, buf);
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

pub export fn EncryptMessage(p_ctx: ?*cc.SecHandle, _: u32, p_msg: ?*cc.SecBufferDesc, seq: u32) callconv(win_cc) i32 {
    return cc.sspiEncryptMessage(p_ctx, p_msg, seq);
}

pub export fn DecryptMessage(p_ctx: ?*cc.SecHandle, p_msg: ?*cc.SecBufferDesc, seq: u32, pf_qop: ?*u32) callconv(win_cc) i32 {
    if (pf_qop) |q| q.* = 0;
    return cc.sspiDecryptMessage(p_ctx, p_msg, seq);
}

pub export fn SealMessage(p_ctx: ?*cc.SecHandle, qop: u32, p_msg: ?*cc.SecBufferDesc, seq: u32) callconv(win_cc) i32 {
    return EncryptMessage(p_ctx, qop, p_msg, seq);
}

pub export fn UnsealMessage(p_ctx: ?*cc.SecHandle, p_msg: ?*cc.SecBufferDesc, seq: u32, pf_qop: ?*u32) callconv(win_cc) i32 {
    return DecryptMessage(p_ctx, p_msg, seq, pf_qop);
}

pub export fn MakeSignature(p_ctx: ?*cc.SecHandle, _: u32, p_msg: ?*cc.SecBufferDesc, seq: u32) callconv(win_cc) i32 {
    return cc.sspiMakeSignature(p_ctx, p_msg, seq);
}

pub export fn VerifySignature(p_ctx: ?*cc.SecHandle, p_msg: ?*cc.SecBufferDesc, seq: u32, pf_qop: ?*u32) callconv(win_cc) i32 {
    if (pf_qop) |q| q.* = 0;
    return cc.sspiVerifySignature(p_ctx, p_msg, seq);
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

pub export fn ExportSecurityContext(_: ?*cc.SecHandle, _: u32, _: ?*cc.SecBuffer, _: ?*usize) callconv(win_cc) i32 {
    return cc.SEC_E_UNSUPPORTED_FUNCTION;
}

pub export fn ImportSecurityContextA(_: ?[*:0]const u8, _: ?*cc.SecBuffer, _: ?*anyopaque, _: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.SEC_E_UNSUPPORTED_FUNCTION;
}

pub export fn ImportSecurityContextW(_: ?[*:0]const u16, _: ?*cc.SecBuffer, _: ?*anyopaque, _: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.SEC_E_UNSUPPORTED_FUNCTION;
}

pub export fn AddCredentialsA(_: ?*cc.SecHandle, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*u64) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn AddCredentialsW(_: ?*cc.SecHandle, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*u64) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn QuerySecurityContextToken(_: ?*cc.SecHandle, ph_tok: ?*usize) callconv(win_cc) i32 {
    if (ph_tok) |t| t.* = 0x5E70;
    return cc.SEC_E_OK;
}

pub export fn AddSecurityPackageA(_: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn AddSecurityPackageW(_: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn DeleteSecurityPackageA(_: ?[*:0]const u8) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn DeleteSecurityPackageW(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return cc.SEC_E_OK;
}

pub export fn InitSecurityInterfaceA() callconv(win_cc) *SecurityFunctionTableA {
    return &g_sft_a;
}

pub export fn InitSecurityInterfaceW() callconv(win_cc) *SecurityFunctionTableW {
    return &g_sft_w;
}

fn copyNameA(src: []const u8, out: ?[*]u8, p_size: ?*u32) u8 {
    const ps = p_size orelse return 0;
    if (out == null or ps.* < src.len + 1) {
        ps.* = @intCast(src.len + 1);
        return 0;
    }
    @memcpy(out.?[0..src.len], src);
    out.?[src.len] = 0;
    ps.* = @intCast(src.len);
    return 1;
}

fn copyNameW(src: []const u8, out: ?[*]u16, p_size: ?*u32) u8 {
    const ps = p_size orelse return 0;
    if (out == null or ps.* < src.len + 1) {
        ps.* = @intCast(src.len + 1);
        return 0;
    }
    _ = utf16.asciiToUtf16Buf(src, out.?[0 .. src.len + 1]);
    ps.* = @intCast(src.len);
    return 1;
}

pub export fn GetUserNameExA(name_fmt: u32, buf: ?[*]u8, p_size: ?*u32) callconv(win_cc) u8 {
    const val = if (name_fmt == 2) "VODKA-PC\\user" else "user";
    return copyNameA(val, buf, p_size);
}

pub export fn GetUserNameExW(name_fmt: u32, buf: ?[*]u16, p_size: ?*u32) callconv(win_cc) u8 {
    const val = if (name_fmt == 2) "VODKA-PC\\user" else "user";
    return copyNameW(val, buf, p_size);
}

pub export fn GetComputerObjectNameA(_: u32, buf: ?[*]u8, p_size: ?*u32) callconv(win_cc) u8 {
    return copyNameA("VODKA-PC$", buf, p_size);
}

pub export fn GetComputerObjectNameW(_: u32, buf: ?[*]u16, p_size: ?*u32) callconv(win_cc) u8 {
    return copyNameW("VODKA-PC$", buf, p_size);
}

pub export fn TranslateNameA(in_name: ?[*:0]const u8, _: u32, _: u32, out: ?[*]u8, p_size: ?*u32) callconv(win_cc) u8 {
    const s = if (in_name) |p| p[0..utf16.lenA(p)] else "user";
    return copyNameA(s, out, p_size);
}

pub export fn TranslateNameW(in_name: ?[*:0]const u16, _: u32, _: u32, out: ?[*]u16, p_size: ?*u32) callconv(win_cc) u8 {
    const ps = p_size orelse return 0;
    const w = in_name orelse return copyNameW("user", out, p_size);
    const len = utf16.lenW(w);
    if (out == null or ps.* < len + 1) {
        ps.* = @intCast(len + 1);
        return 0;
    }
    @memcpy(out.?[0..len], w[0..len]);
    out.?[len] = 0;
    ps.* = @intCast(len);
    return 1;
}

// LSA Authentication Package APIs
pub export fn LsaConnectUntrusted(ph_lsa: ?*usize) callconv(win_cc) i32 {
    const out = ph_lsa orelse return cc.STATUS_INVALID_PARAMETER;
    out.* = 0x15A0_0000 | g_lsa_counter.fetchAdd(1, .acq_rel);
    return cc.STATUS_SUCCESS;
}

pub export fn LsaRegisterLogonProcess(_: ?*const LSA_STRING, ph_lsa: ?*usize, p_mode: ?*u32) callconv(win_cc) i32 {
    if (p_mode) |m| m.* = 0;
    return LsaConnectUntrusted(ph_lsa);
}

pub export fn LsaDeregisterLogonProcess(_: usize) callconv(win_cc) i32 {
    return cc.STATUS_SUCCESS;
}

pub export fn LsaLookupAuthenticationPackage(_: usize, pkg_name: ?*const LSA_STRING, p_pkg_id: ?*u32) callconv(win_cc) i32 {
    const out = p_pkg_id orelse return cc.STATUS_INVALID_PARAMETER;
    if (pkg_name) |s| {
        if (s.Buffer) |b| {
            const name = b[0..s.Length];
            if (utf16.eqlAsciiIgnoreCase(name, "Kerberos")) {
                out.* = 3;
                return cc.STATUS_SUCCESS;
            }
            if (utf16.eqlAsciiIgnoreCase(name, "MICROSOFT_AUTHENTICATION_PACKAGE_V1_0") or utf16.eqlAsciiIgnoreCase(name, "NTLM")) {
                out.* = 2;
                return cc.STATUS_SUCCESS;
            }
        }
    }
    out.* = 1; // Negotiate
    return cc.STATUS_SUCCESS;
}

pub export fn LsaCallAuthenticationPackage(
    _: usize,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
    pp_ret: ?*?*anyopaque,
    p_ret_len: ?*u32,
    p_proto_status: ?*i32,
) callconv(win_cc) i32 {
    if (pp_ret) |p| p.* = null;
    if (p_ret_len) |l| l.* = 0;
    if (p_proto_status) |s| s.* = cc.STATUS_SUCCESS;
    return cc.STATUS_SUCCESS;
}

pub export fn LsaFreeReturnBuffer(buf: ?*anyopaque) callconv(win_cc) i32 {
    cc.cryptoFree(buf);
    return cc.STATUS_SUCCESS;
}

pub export fn LsaEnumerateLogonSessions(p_count: ?*u32, pp_luids: ?*?*anyopaque) callconv(win_cc) i32 {
    if (p_count) |c| c.* = 0;
    if (pp_luids) |l| l.* = null;
    return cc.STATUS_SUCCESS;
}

pub export fn LsaGetLogonSessionData(_: ?*const anyopaque, pp_data: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_data) |d| d.* = null;
    return cc.STATUS_NOT_FOUND;
}

pub export fn LsaLogonUser(
    _: usize,
    _: ?*const LSA_STRING,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    pp_prof: ?*?*anyopaque,
    p_prof_len: ?*u32,
    _: ?*anyopaque,
    ph_tok: ?*usize,
    _: ?*anyopaque,
    p_sub: ?*i32,
) callconv(win_cc) i32 {
    if (pp_prof) |p| p.* = null;
    if (p_prof_len) |l| l.* = 0;
    if (ph_tok) |t| t.* = 0x5E71;
    if (p_sub) |s| s.* = cc.STATUS_SUCCESS;
    return cc.STATUS_SUCCESS;
}

test "secur32 SSPI table, packages, GetUserNameEx, and LSA" {
    const tbl = InitSecurityInterfaceW();
    try std.testing.expectEqual(@as(u32, 1), tbl.dwVersion);

    var n: u32 = 0;
    var pkgs: ?[*]cc.SecPkgInfoW = null;
    try std.testing.expectEqual(cc.SEC_E_OK, EnumerateSecurityPackagesW(&n, &pkgs));
    try std.testing.expectEqual(@as(u32, 4), n);
    try std.testing.expectEqual(cc.SEC_E_OK, FreeContextBuffer(@ptrCast(pkgs)));

    var ubuf: [64]u8 = @splat(0);
    var ulen: u32 = 64;
    try std.testing.expectEqual(@as(u8, 1), GetUserNameExA(2, &ubuf, &ulen));
    try std.testing.expectEqualStrings("VODKA-PC\\user", ubuf[0..ulen]);

    var lsa: usize = 0;
    try std.testing.expectEqual(cc.STATUS_SUCCESS, LsaConnectUntrusted(&lsa));
    try std.testing.expectEqual(cc.STATUS_SUCCESS, LsaDeregisterLogonProcess(lsa));
}
