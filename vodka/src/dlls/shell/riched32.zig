// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE riched32.dll (RichEdit 1.0 compatibility layer).
// From-scratch DllGetVersion and RichEdit 1.0 text services entry points.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const DLLVERSIONINFO = extern struct {
    cbSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformID: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetVersion(pdvi: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const dvi = pdvi orelse return abi.E_INVALIDARG;
    dvi.dwMajorVersion = 5;
    dvi.dwMinorVersion = 0;
    dvi.dwBuildNumber = 0;
    dvi.dwPlatformID = 2;
    return abi.S_OK;
}

pub export fn CreateTextServices(punk_outer: ?*anyopaque, p_host: ?*anyopaque, pp_unk: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createTextServices(punk_outer, p_host, pp_unk);
}

pub export fn RichEdit10ANSIWndProc(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

test "Vodka PE riched32 DllGetVersion" {
    var dvi = DLLVERSIONINFO{ .cbSize = @sizeOf(DLLVERSIONINFO), .dwMajorVersion = 0, .dwMinorVersion = 0, .dwBuildNumber = 0, .dwPlatformID = 0 };
    try std.testing.expectEqual(abi.S_OK, DllGetVersion(&dvi));
    try std.testing.expectEqual(@as(u32, 5), dvi.dwMajorVersion);
}
