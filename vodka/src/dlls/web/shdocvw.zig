// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE shdocvw.dll (x86_64, i386, aarch64).
// From-scratch Shell Doc Object and Control Library.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const com_base = common.com_base;
const wc = @import("web_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = wc.win_cc;
const DllBool = wc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn IEWinMain(_: ?[*:0]const u8, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn WhichPlatform() callconv(win_cc) u32 {
    return 2; // PLATFORM_INTEGRATED
}

pub export fn WinList_Init() callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn ShellDDEInit(_: DllBool) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn StopWatchModeFORWARD() callconv(win_cc) u32 {
    return 0;
}

pub export fn StopWatchFlushFORWARD() callconv(win_cc) u32 {
    return 0;
}

pub export fn StopWatchAFORWARD(_: u32, _: ?[*:0]const u8, _: u32, _: u32, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn StopWatchWFORWARD(_: u32, _: ?[*:0]const u16, _: u32, _: u32, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn RunInstallUninstallStubs() callconv(win_cc) void {}
pub export fn RunInstallUninstallStubs2(_: ?[*:0]const u8) callconv(win_cc) void {}

pub export fn SHRestricted2A(_: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn SHRestricted2W(_: u32, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn ResetProfileSharing(_: usize) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn IEParseDisplayNameWithBCW(_: u32, _: ?[*:0]const u16, _: ?*anyopaque, ppidl: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return wc.E_NOTIMPL;
}

pub export fn IsFileUrl(url: ?[*:0]const u8) callconv(win_cc) DllBool {
    const s = wc.utf8Slice(url);
    return if (s.len >= 5 and common.utf16.eqlAsciiIgnoreCase(s[0..5], "file:")) wc.dllTrue() else wc.dllFalse();
}

pub export fn IsFileUrlW(url: ?[*:0]const u16) callconv(win_cc) DllBool {
    const s = wc.utf16Slice(url);
    return if (s.len >= 5 and common.utf16.eqlUtf16IgnoreCaseAscii(s[0..5], "file:")) wc.dllTrue() else wc.dllFalse();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return wc.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const wc.Guid, riid: ?*const wc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = wc.CLSID_WebBrowser, .iid = wc.IID_IWebBrowser2, .instance = &wc.g_generic_disp_factory },
        .{ .clsid = wc.CLSID_InternetExplorer, .iid = wc.IID_IWebBrowser2, .instance = &wc.g_generic_disp_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllGetVersion(info: ?*wc.DLLVERSIONINFO) callconv(win_cc) i32 {
    return wc.fillDllVersion(info, 6, 0, 2900);
}

pub export fn DllInstall(_: DllBool, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DoFileDownload(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DoOrganizeFavDlg(_: usize, _: ?[*:0]const u8) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn DoOrganizeFavDlgW(_: usize, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn ImportPrivacySettings(_: ?[*:0]const u16, _: ?*DllBool, _: ?*DllBool) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn InstallReg_RunDLL(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn OpenURL(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) void {}

pub export fn SetQueryNetSessionCount(op: i32) callconv(win_cc) i32 {
    return wc.adjustNetSessionCount(op);
}

pub export fn URLQualifyA(_: ?[*:0]const u8, _: u32, _: ?[*]u8) callconv(win_cc) i32 {
    return wc.E_NOTIMPL;
}

pub export fn URLQualifyW(_: ?[*:0]const u16, _: u32, _: ?[*]u16) callconv(win_cc) i32 {
    return wc.E_NOTIMPL;
}
