// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vodkacrt0.dll (x86_64, i386, aarch64).
// From-scratch CRT0 startup, delay-load, COM registration, and version helpers.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export var _fltused: i32 = 1;

var g_crt0_init_count = std.atomic.Value(u32).init(0);

pub const DLLVERSIONINFO = extern struct {
    cbSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformID: u32,
};

pub export fn DllMain(_: ?*anyopaque, reason: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (reason == 1) _ = g_crt0_init_count.fetchAdd(1, .acq_rel);
    return ec.dllTrue();
}

pub export fn VodkaCrt0Init() callconv(win_cc) i32 {
    _ = g_crt0_init_count.fetchAdd(1, .acq_rel);
    return ec.S_OK;
}

pub export fn VodkaCrt0Shutdown() callconv(win_cc) void {
    if (g_crt0_init_count.load(.acquire) > 0) {
        _ = g_crt0_init_count.fetchSub(1, .acq_rel);
    }
}

pub export fn VodkaDllMainCrtStartup(hinst: ?*anyopaque, reason: u32, reserved: ?*anyopaque) callconv(win_cc) DllBool {
    return DllMain(hinst, reason, reserved);
}

pub export fn VodkaExeMainCrtStartup() callconv(win_cc) u32 {
    _ = VodkaCrt0Init();
    return 0;
}

pub export fn VodkaDelayLoadHelper(_: ?*const anyopaque, _: ?*?*anyopaque) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn VodkaGetRuntimeVersion() callconv(.c) u32 {
    return 0x00010000;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return ec.S_FALSE;
}

pub export fn DllGetVersion(info: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const p = info orelse return ec.E_INVALIDARG;
    if (p.cbSize < @sizeOf(DLLVERSIONINFO)) return ec.E_INVALIDARG;
    p.dwMajorVersion = 1;
    p.dwMinorVersion = 0;
    p.dwBuildNumber = 2026;
    p.dwPlatformID = 2;
    return ec.S_OK;
}

test "vodkacrt0 startup and version helpers" {
    try std.testing.expectEqual(ec.S_OK, VodkaCrt0Init());
    var info = DLLVERSIONINFO{
        .cbSize = @sizeOf(DLLVERSIONINFO),
        .dwMajorVersion = 0,
        .dwMinorVersion = 0,
        .dwBuildNumber = 0,
        .dwPlatformID = 0,
    };
    try std.testing.expectEqual(ec.S_OK, DllGetVersion(&info));
    try std.testing.expectEqual(@as(u32, 1), info.dwMajorVersion);
    VodkaCrt0Shutdown();
}
