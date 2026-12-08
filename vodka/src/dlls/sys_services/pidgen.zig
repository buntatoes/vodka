// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE pidgen.dll (x86_64, i386, aarch64).
// From-scratch Product ID Validation & Generation API.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn PIDGenSimpA(
    key: ?[*:0]const u8,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
) callconv(win_cc) u32 {
    const k = key orelse return sc.ERROR_INVALID_PARAMETER;
    return if (utf16.lenA(k) >= 10) sc.ERROR_SUCCESS else sc.ERROR_INVALID_PARAMETER;
}

pub export fn PIDGenSimpW(
    key: ?[*:0]const u16,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
    _: usize,
) callconv(win_cc) u32 {
    const k = key orelse return sc.ERROR_INVALID_PARAMETER;
    return if (utf16.lenW(k) >= 10) sc.ERROR_SUCCESS else sc.ERROR_INVALID_PARAMETER;
}

pub export fn PIDGenA(
    key: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: i32,
    _: ?[*]u8,
    _: ?[*]u8,
    _: ?*u32,
    _: ?*i32,
) callconv(win_cc) DllBool {
    const k = key orelse return sc.dllFalse();
    return if (utf16.lenA(k) >= 10) sc.dllTrue() else sc.dllFalse();
}

pub export fn PIDGenW(
    key: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: i32,
    _: ?[*]u16,
    _: ?[*]u8,
    _: ?*u32,
    _: ?*i32,
) callconv(win_cc) DllBool {
    const k = key orelse return sc.dllFalse();
    return if (utf16.lenW(k) >= 10) sc.dllTrue() else sc.dllFalse();
}

pub export fn VerifyPIDSequenceW(key: ?[*:0]const u16) callconv(win_cc) DllBool {
    const k = key orelse return sc.dllFalse();
    return if (utf16.lenW(k) >= 10) sc.dllTrue() else sc.dllFalse();
}
