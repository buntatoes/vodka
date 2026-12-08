// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winbrand.dll (x86_64, i386, aarch64).
// From-scratch Windows Branding string formatting engine.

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

pub export fn BrandingFormatString(fmt: ?[*:0]const u16) callconv(win_cc) ?[*:0]u16 {
    return sc.brandingFormatString(fmt);
}

pub export fn BrandingFormatStringForEdition(fmt: ?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) ?[*:0]u16 {
    return sc.brandingFormatString(fmt);
}

pub export fn BrandingLoadString(_: ?[*:0]const u16, _: u32, dst: ?[*]u16, cch: i32) callconv(win_cc) i32 {
    const out = dst orelse return 0;
    if (cch <= 0) return 0;
    return @intCast(sc.copyAsciiToUtf16Z(out[0..@intCast(cch)], "Windows 10 Pro"));
}

test "winbrand BrandingFormatString expands tokens" {
    var fmt: [64]u16 = undefined;
    _ = sc.copyAsciiToUtf16Z(&fmt, "About %WINDOWS_LONG%");
    const res = BrandingFormatString(@ptrCast(&fmt)).?;
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(res[0..utf16.lenW(res)], "About Windows 10 Pro"));
}
