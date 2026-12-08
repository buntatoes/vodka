// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wldp.dll (x86_64, i386, aarch64).
// From-scratch Windows Lockdown Policy (WLDP) queries.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn WldpQueryWindowsLockdownMode(p_mode: ?*u32) callconv(win_cc) i32 {
    const out = p_mode orelse return cc.E_INVALIDARG;
    out.* = 0; // WLDP_WINDOWS_LOCKDOWN_MODE_UNLOCKED
    return cc.S_OK;
}

pub export fn WldpGetLockdownPolicy(_: ?*const anyopaque, p_state: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = p_state orelse return cc.E_INVALIDARG;
    out.* = 0x80000000; // WLDP_LOCKDOWN_NOT_CONFIGURED
    return cc.S_OK;
}

pub export fn WldpIsDynamicCodePolicyEnabled(p_enabled: ?*i32) callconv(win_cc) i32 {
    const out = p_enabled orelse return cc.E_INVALIDARG;
    out.* = 0;
    return cc.S_OK;
}
