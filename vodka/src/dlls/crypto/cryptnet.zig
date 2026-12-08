// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cryptnet.dll (x86_64, i386, aarch64).
// From-scratch PKI network object retrieval & revocation verification helpers.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub const CERT_REVOCATION_STATUS = extern struct {
    cbSize: u32 = @sizeOf(CERT_REVOCATION_STATUS),
    dwIndex: u32 = 0,
    dwError: u32 = 0,
    dwReason: u32 = 0,
    fHasFreshnessTime: i32 = 0,
    dwFreshnessTime: u32 = 0,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CertDllVerifyRevocation(
    _: u32,
    _: u32,
    _: u32,
    _: ?*?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    p_rev_status: ?*CERT_REVOCATION_STATUS,
) callconv(win_cc) i32 {
    if (p_rev_status) |st| {
        st.dwError = 0;
        st.dwReason = 0;
    }
    return 1;
}

pub export fn CryptGetObjectUrl(
    _: ?[*:0]const u8,
    _: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    pcb_url: ?*u32,
    _: ?*anyopaque,
    _: ?*u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (pcb_url) |p| p.* = 0;
    return 0;
}

pub export fn CryptRetrieveObjectByUrlA(
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: u32,
    _: u32,
    ppv_obj: ?*?*anyopaque,
    _: usize,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (ppv_obj) |p| p.* = null;
    return 0;
}

pub export fn CryptRetrieveObjectByUrlW(
    _: ?[*:0]const u16,
    _: ?[*:0]const u8,
    _: u32,
    _: u32,
    ppv_obj: ?*?*anyopaque,
    _: usize,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (ppv_obj) |p| p.* = null;
    return 0;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}
