// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msftedit.dll (RichEdit 4.1+).
// From-scratch ITextServices COM provider, GUID exports, and DllGetVersion.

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

pub export const IID_IRichEditOle: abi.Guid = core.IID_IRichEditOle;
pub export const IID_IRichEditOleCallback: abi.Guid = core.IID_IRichEditOleCallback;
pub export const IID_ITextServices: abi.Guid = core.IID_ITextServices;
pub export const IID_ITextHost: abi.Guid = core.IID_ITextHost;
pub export const IID_ITextHost2: abi.Guid = core.IID_ITextHost2;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetVersion(pdvi: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const dvi = pdvi orelse return abi.E_INVALIDARG;
    dvi.dwMajorVersion = 4;
    dvi.dwMinorVersion = 1;
    dvi.dwBuildNumber = 19045;
    dvi.dwPlatformID = 2;
    return abi.S_OK;
}

pub export fn CreateTextServices(punk_outer: ?*anyopaque, p_host: ?*anyopaque, pp_unk: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createTextServices(punk_outer, p_host, pp_unk);
}

pub export fn REExtendedRegisterClass() callconv(win_cc) isize {
    return 1;
}

pub export fn RichEdit10ANSIWndProc(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

pub export fn RichEditANSIWndProc(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

test "Vodka PE msftedit DllGetVersion and GUIDs" {
    var dvi = DLLVERSIONINFO{ .cbSize = @sizeOf(DLLVERSIONINFO), .dwMajorVersion = 0, .dwMinorVersion = 0, .dwBuildNumber = 0, .dwPlatformID = 0 };
    try std.testing.expectEqual(abi.S_OK, DllGetVersion(&dvi));
    try std.testing.expectEqual(@as(u32, 4), dvi.dwMajorVersion);
    try std.testing.expect(IID_ITextServices.eql(core.IID_ITextServices));
}
