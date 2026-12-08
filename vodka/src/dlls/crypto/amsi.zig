// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE amsi.dll (x86_64, i386, aarch64).
// From-scratch Antimalware Scan Interface (AMSI) context, session, and scan APIs.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

var g_amsi_ctx_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);
var g_amsi_ses_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn AmsiInitialize(_: ?[*:0]const u16, out_ctx: ?*usize) callconv(win_cc) i32 {
    const out = out_ctx orelse return cc.E_INVALIDARG;
    out.* = 0xA051_0000 | g_amsi_ctx_id.fetchAdd(1, .acq_rel);
    return cc.S_OK;
}

pub export fn AmsiUninitialize(_: usize) callconv(win_cc) void {}

pub export fn AmsiOpenSession(ctx: usize, out_session: ?*usize) callconv(win_cc) i32 {
    if (ctx == 0) return cc.E_INVALIDARG;
    const out = out_session orelse return cc.E_INVALIDARG;
    out.* = 0xA052_0000 | g_amsi_ses_id.fetchAdd(1, .acq_rel);
    return cc.S_OK;
}

pub export fn AmsiCloseSession(_: usize, _: usize) callconv(win_cc) void {}

pub export fn AmsiScanBuffer(
    ctx: usize,
    buf: ?*const anyopaque,
    _: u32,
    _: ?[*:0]const u16,
    _: usize,
    result: ?*u32,
) callconv(win_cc) i32 {
    if (ctx == 0 or buf == null) return cc.E_INVALIDARG;
    const res = result orelse return cc.E_INVALIDARG;
    res.* = cc.AMSI_RESULT_CLEAN;
    return cc.S_OK;
}

pub export fn AmsiScanString(
    ctx: usize,
    str: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: usize,
    result: ?*u32,
) callconv(win_cc) i32 {
    if (ctx == 0 or str == null) return cc.E_INVALIDARG;
    const res = result orelse return cc.E_INVALIDARG;
    res.* = cc.AMSI_RESULT_CLEAN;
    return cc.S_OK;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

test "amsi context, session, and clean scan results" {
    var ctx: usize = 0;
    var ses: usize = 0;
    try std.testing.expectEqual(cc.S_OK, AmsiInitialize(std.unicode.utf8ToUtf16LeStringLiteral("Vodka"), &ctx));
    try std.testing.expectEqual(cc.S_OK, AmsiOpenSession(ctx, &ses));
    var res: u32 = 99;
    try std.testing.expectEqual(cc.S_OK, AmsiScanString(ctx, std.unicode.utf8ToUtf16LeStringLiteral("Write-Host ok"), null, ses, &res));
    try std.testing.expectEqual(cc.AMSI_RESULT_CLEAN, res);
    AmsiCloseSession(ctx, ses);
    AmsiUninitialize(ctx);
}
