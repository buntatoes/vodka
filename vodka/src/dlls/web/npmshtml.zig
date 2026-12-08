// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE npmshtml.dll (x86_64, i386, aarch64).
// From-scratch NPAPI plugin wrapper for MSHTML.

const std = @import("std");
const builtin = @import("builtin");
const wc = @import("web_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = wc.win_cc;
const DllBool = wc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn NP_GetEntryPoints(pFuncs: ?*anyopaque) callconv(win_cc) i16 {
    if (pFuncs == null) return 1;
    return 0;
}

pub export fn NP_Initialize(pFuncs: ?*anyopaque) callconv(win_cc) i16 {
    if (pFuncs == null) return 1;
    return 0;
}

pub export fn NP_Shutdown() callconv(win_cc) i16 {
    return 0;
}
