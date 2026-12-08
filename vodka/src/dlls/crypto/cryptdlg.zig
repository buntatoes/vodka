// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cryptdlg.dll (x86_64, i386, aarch64).
// From-scratch certificate trust policy & friendly name helpers.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CertTrustInit(_: ?*anyopaque) callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn CertTrustCertPolicy(_: ?*anyopaque, _: u32, _: i32, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn CertTrustFinalPolicy(_: ?*anyopaque) callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn CertTrustCleanup(_: ?*anyopaque) callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn FormatVerisignExtension(_: u32, _: u32, _: u32, _: ?*anyopaque, _: ?[*:0]const u8, _: ?[*]const u8, _: u32, _: ?*anyopaque, pcb: ?*u32) callconv(win_cc) i32 {
    if (pcb) |p| p.* = 0;
    return 1;
}

pub export fn CertViewPropertiesA(_: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CertViewPropertiesW(_: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn GetFriendlyNameOfCertA(ctx: ?*const cc.CERT_CONTEXT, out: ?[*]u8, cch: u32) callconv(win_cc) u32 {
    return cc.certGetNameStringA(ctx, 4, 0, null, out, cch);
}

pub export fn GetFriendlyNameOfCertW(ctx: ?*const cc.CERT_CONTEXT, out: ?[*]u16, cch: u32) callconv(win_cc) u32 {
    return cc.certGetNameStringW(ctx, 4, 0, null, out, cch);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}
