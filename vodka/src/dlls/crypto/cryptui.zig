// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cryptui.dll (x86_64, i386, aarch64).
// From-scratch Certificate UI dialogs & import/export/sign wizards.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CryptUIDlgCertMgr(_: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptUIDlgSelectCertificateA(_: ?*const anyopaque) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return null;
}

pub export fn CryptUIDlgSelectCertificateW(_: ?*const anyopaque) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return null;
}

pub export fn CryptUIDlgSelectCertificateFromStore(
    store: usize,
    _: usize,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
    _: u32,
    _: ?*anyopaque,
) callconv(win_cc) ?*const cc.CERT_CONTEXT {
    return cc.certEnumCertificatesInStore(store, null);
}

pub export fn CryptUIDlgSelectStoreA(_: ?*const anyopaque) callconv(win_cc) usize {
    return cc.certOpenStore("MY");
}

pub export fn CryptUIDlgSelectStoreW(_: ?*const anyopaque) callconv(win_cc) usize {
    return cc.certOpenStore("MY");
}

pub export fn CryptUIDlgViewCertificateA(_: ?*const anyopaque, pf_changed: ?*i32) callconv(win_cc) i32 {
    if (pf_changed) |p| p.* = 0;
    return 1;
}

pub export fn CryptUIDlgViewCertificateW(_: ?*const anyopaque, pf_changed: ?*i32) callconv(win_cc) i32 {
    if (pf_changed) |p| p.* = 0;
    return 1;
}

pub export fn CryptUIDlgViewContext(_: u32, _: ?*const anyopaque, _: usize, _: ?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptUIDlgViewSignerInfoA(_: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptUIWizDigitalSign(_: u32, _: usize, _: ?[*:0]const u16, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptUIWizExport(_: u32, _: usize, _: ?[*:0]const u16, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn CryptUIWizImport(_: u32, _: usize, _: ?[*:0]const u16, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}
