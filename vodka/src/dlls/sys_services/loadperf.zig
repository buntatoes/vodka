// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE loadperf.dll (x86_64, i386, aarch64).
// From-scratch Performance Counter Text Strings Registration API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn InstallPerfDllA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: usize) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn InstallPerfDllW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: usize) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn LoadPerfCounterTextStringsA(_: ?[*:0]const u8, _: i32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn LoadPerfCounterTextStringsW(_: ?[*:0]const u16, _: i32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn UnloadPerfCounterTextStringsA(_: ?[*:0]const u8, _: i32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn UnloadPerfCounterTextStringsW(_: ?[*:0]const u16, _: i32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn UpdatePerfNameFilesA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: usize) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn UpdatePerfNameFilesW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: usize) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn SetServiceAsTrustedA(_: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn SetServiceAsTrustedW(_: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}
