// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE softpub.dll — Authenticode WinVerifyTrust policy provider.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const TRUST_E_NOSIGNATURE: i32 = @bitCast(@as(u32, 0x800B0100));
pub const TRUST_E_SUBJECT_NOT_TRUSTED: i32 = @bitCast(@as(u32, 0x800B0004));
pub const TRUST_E_PROVIDER_UNKNOWN: i32 = @bitCast(@as(u32, 0x800B0001));

pub const CryptProviderData = extern struct {
    cb_struct: u32,
    p_wintrust_data: ?*anyopaque,
    f_opened_file: i32,
    h_wnd_parent: usize,
    pg_action_id: ?*const abi.Guid,
    h_prov: usize,
    dw_error: u32,
    dw_reg_security_settings: u32,
    dw_reg_policy_settings: u32,
    dw_final_error: u32,
};

fn validateProvData(p_prov_data: ?*CryptProviderData) ?*CryptProviderData {
    const p = p_prov_data orelse return null;
    if (p.cb_struct < @sizeOf(CryptProviderData)) return null;
    return p;
}

pub export fn SoftpubInitialize(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    const p = validateProvData(p_prov_data) orelse return abi.E_INVALIDARG;
    p.dw_error = 0;
    p.dw_final_error = 0;
    return abi.S_OK;
}

pub export fn SoftpubLoadMessage(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    const p = validateProvData(p_prov_data) orelse return abi.E_INVALIDARG;
    if (p.p_wintrust_data == null) {
        p.dw_error = @bitCast(TRUST_E_NOSIGNATURE);
        return TRUST_E_NOSIGNATURE;
    }
    return abi.S_OK;
}

pub export fn SoftpubLoadSignature(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    const p = validateProvData(p_prov_data) orelse return abi.E_INVALIDARG;
    if (p.dw_error != 0) return @bitCast(p.dw_error);
    return abi.S_OK;
}

pub export fn SoftpubCheckCert(
    p_prov_data: ?*CryptProviderData,
    _: u32,
    _: i32,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    const p = validateProvData(p_prov_data) orelse return abi.dllFalse();
    return if (p.dw_error == 0) abi.dllTrue() else abi.dllFalse();
}

pub export fn SoftpubAuthenticode(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    const p = validateProvData(p_prov_data) orelse return abi.E_INVALIDARG;
    if (p.dw_error != 0) {
        p.dw_final_error = p.dw_error;
        return @bitCast(p.dw_error);
    }
    p.dw_final_error = 0;
    return abi.S_OK;
}

pub export fn SoftpubCleanup(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    const p = validateProvData(p_prov_data) orelse return abi.E_INVALIDARG;
    p.f_opened_file = 0;
    return abi.S_OK;
}

pub export fn DriverInitializePolicy(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    return SoftpubInitialize(p_prov_data);
}

pub export fn HTTPSCertificateTrust(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    const p = validateProvData(p_prov_data) orelse return abi.E_INVALIDARG;
    if (p.p_wintrust_data == null) return TRUST_E_SUBJECT_NOT_TRUSTED;
    return abi.S_OK;
}

pub export fn HTTPSFinalProv(p_prov_data: ?*CryptProviderData) callconv(abi.win_cc) i32 {
    return SoftpubAuthenticode(p_prov_data);
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "softpub Authenticode policy pipeline" {
    var dummy_wt: u32 = 1;
    var data = std.mem.zeroes(CryptProviderData);
    data.cb_struct = @sizeOf(CryptProviderData);
    data.p_wintrust_data = &dummy_wt;

    try std.testing.expectEqual(abi.S_OK, SoftpubInitialize(&data));
    try std.testing.expectEqual(abi.S_OK, SoftpubLoadMessage(&data));
    try std.testing.expectEqual(abi.S_OK, SoftpubLoadSignature(&data));
    try std.testing.expectEqual(abi.dllTrue(), SoftpubCheckCert(&data, 0, 0, 0));
    try std.testing.expectEqual(abi.S_OK, SoftpubAuthenticode(&data));
    try std.testing.expectEqual(abi.S_OK, HTTPSCertificateTrust(&data));
    try std.testing.expectEqual(abi.S_OK, HTTPSFinalProv(&data));
    try std.testing.expectEqual(abi.S_OK, SoftpubCleanup(&data));

    data.p_wintrust_data = null;
    try std.testing.expectEqual(TRUST_E_NOSIGNATURE, SoftpubLoadMessage(&data));
    try std.testing.expectEqual(abi.dllFalse(), SoftpubCheckCert(&data, 0, 0, 0));
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
}
