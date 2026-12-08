// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE capi2032.dll (x86_64, i386, aarch64).
// From-scratch ISDN Common-ISDN-API (CAPI 2.0) interface.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub const CAPI_NOERROR: u32 = 0x0000;
pub const CAPI_REGNOTINSTALLED: u32 = 0x1009;
pub const CAPI_ILLAPPNR: u32 = 0x1101;
pub const CAPI_QUEUEEMPTY: u32 = 0x1104;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn CAPI_INSTALLED() callconv(win_cc) u32 {
    return CAPI_REGNOTINSTALLED;
}

pub export fn CAPI_REGISTER(_: u32, _: u32, _: u32, _: u32, out_appid: ?*u32) callconv(win_cc) u32 {
    if (out_appid) |p| p.* = 0;
    return CAPI_REGNOTINSTALLED;
}

pub export fn CAPI_RELEASE(_: u32) callconv(win_cc) u32 {
    return CAPI_ILLAPPNR;
}

pub export fn CAPI_PUT_MESSAGE(_: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return CAPI_ILLAPPNR;
}

pub export fn CAPI_GET_MESSAGE(_: u32, out_msg: ?*?*anyopaque) callconv(win_cc) u32 {
    if (out_msg) |p| p.* = null;
    return CAPI_QUEUEEMPTY;
}

pub export fn CAPI_WAIT_FOR_SIGNAL(_: u32) callconv(win_cc) u32 {
    return CAPI_ILLAPPNR;
}

pub export fn CAPI_GET_MANUFACTURER(buf: ?[*]u8) callconv(win_cc) void {
    if (buf) |b| _ = ec.copyCString(b[0..64], "Vodka From-Scratch CAPI 2.0");
}

pub export fn CAPI_GET_VERSION(capi_maj: ?*u32, capi_min: ?*u32, mfg_maj: ?*u32, mfg_min: ?*u32) callconv(win_cc) u32 {
    if (capi_maj) |p| p.* = 2;
    if (capi_min) |p| p.* = 0;
    if (mfg_maj) |p| p.* = 1;
    if (mfg_min) |p| p.* = 0;
    return CAPI_NOERROR;
}

pub export fn CAPI_GET_SERIAL_NUMBER(buf: ?[*]u8) callconv(win_cc) u32 {
    if (buf) |b| _ = ec.copyCString(b[0..8], "0000000");
    return CAPI_NOERROR;
}

pub export fn CAPI_GET_PROFILE(buf: ?[*]u8, ctrl: u32) callconv(win_cc) u32 {
    if (buf) |b| {
        if (ctrl == 0) {
            @memset(b[0..64], 0);
            return CAPI_NOERROR;
        }
    }
    return CAPI_REGNOTINSTALLED;
}

pub export fn CAPI_MANUFACTURER(_: u32, _: u32, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) u32 {
    return CAPI_REGNOTINSTALLED;
}
