// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wofutil.dll (x86_64, i386, aarch64).
// From-scratch Windows Overlay Filter (WOF) API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WofIsExternalFile(
    _: ?[*:0]const u16,
    is_external: ?*i32,
    provider: ?*u32,
    _: ?*anyopaque,
    buf_len: ?*u32,
) callconv(win_cc) i32 {
    if (is_external) |p| p.* = 0;
    if (provider) |p| p.* = 0;
    if (buf_len) |l| l.* = 0;
    return sc.S_OK;
}

pub export fn WofShouldCompressBinaries(_: ?[*:0]const u16, should_compress: ?*i32) callconv(win_cc) DllBool {
    if (should_compress) |p| p.* = 0;
    return sc.dllTrue();
}

pub export fn WofGetDriverVersion(_: ?*anyopaque, _: u32, ver: ?*u32) callconv(win_cc) i32 {
    if (ver) |v| v.* = 1;
    return sc.S_OK;
}

pub export fn WofEnumEntries(_: ?[*:0]const u16, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn WofSetFileDataLocation(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return sc.S_OK;
}
