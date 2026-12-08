// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE query.dll (x86_64, i386, aarch64).
// From-scratch Indexing Service / Content Index (CI) & IFilter API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn DllGetClassObject(_: ?*const sc.Guid, _: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return sc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn CIState(_: ?[*:0]const u16, _: ?[*:0]const u16, state: ?*anyopaque) callconv(win_cc) i32 {
    if (state) |p| {
        const bytes: [*]u8 = @ptrCast(p);
        @memset(bytes[0..4], 0);
    }
    return sc.E_FAIL;
}

pub export fn LoadIFilter(_: ?[*:0]const u16, _: ?*anyopaque, pp_filter: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_filter) |p| p.* = null;
    return sc.E_FAIL;
}

pub export fn LocateCatalogsA(_: ?[*:0]const u8, _: u32, _: ?[*]u8, _: ?*u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return sc.S_FALSE;
}

pub export fn LocateCatalogsW(_: ?[*:0]const u16, _: u32, _: ?[*]u16, _: ?*u32, _: ?[*]u16, _: ?*u32) callconv(win_cc) i32 {
    return sc.S_FALSE;
}
