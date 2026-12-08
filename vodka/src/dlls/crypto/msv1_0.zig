// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msv1_0.dll (x86_64, i386, aarch64).
// From-scratch NTLM (MSV1_0) Authentication Package LSA/User-mode initializer.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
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
