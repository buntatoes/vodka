// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE schannel.dll (x86_64, i386, aarch64).
// From-scratch TLS/SSL Schannel Security Support Provider backed by crypto_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn SslEmptyCacheA(_: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn SslEmptyCacheW(_: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn SpLsaModeInitialize(lsa_ver: u32, pkg_ver: ?*u32, pp_tables: ?*?*anyopaque, p_count: ?*u32) callconv(win_cc) i32 {
    if (pkg_ver) |v| v.* = lsa_ver;
    if (pp_tables) |t| t.* = null;
    if (p_count) |c| c.* = 0;
    return cc.STATUS_SUCCESS;
}

pub export fn SpUserModeInitialize(lsa_ver: u32, pkg_ver: ?*u32, pp_tables: ?*?*anyopaque, p_count: ?*u32) callconv(win_cc) i32 {
    if (pkg_ver) |v| v.* = lsa_ver;
    if (pp_tables) |t| t.* = null;
    if (p_count) |c| c.* = 0;
    return cc.STATUS_SUCCESS;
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
pub export fn DeleteSecurityContext(h: ?*cc.SecHandle) callconv(win_cc) i32 {
    return cc.sspiDeleteContext(h);
}
pub export fn QueryContextAttributesA(h: ?*cc.SecHandle, a: u32, b: ?*anyopaque) callconv(win_cc) i32 {
    return cc.sspiQueryContextAttributes(h, a, b);
}
pub export fn QueryContextAttributesW(h: ?*cc.SecHandle, a: u32, b: ?*anyopaque) callconv(win_cc) i32 {
    return cc.sspiQueryContextAttributes(h, a, b);
}
pub export fn SealMessage(h: ?*cc.SecHandle, _: u32, d: ?*cc.SecBufferDesc, s: u32) callconv(win_cc) i32 {
    return cc.sspiEncryptMessage(h, d, s);
}
pub export fn UnsealMessage(h: ?*cc.SecHandle, d: ?*cc.SecBufferDesc, s: u32, q: ?*u32) callconv(win_cc) i32 {
    if (q) |p| p.* = 0;
    return cc.sspiDecryptMessage(h, d, s);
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
