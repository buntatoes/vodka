// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE inseng.dll (x86_64, i386, aarch64).
// From-scratch Active Setup Install Engine COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const wc = @import("web_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = wc.win_cc;
const DllBool = wc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn CheckTrust(_: ?[*:0]const u8, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn CheckTrustEx(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return wc.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const wc.Guid, riid: ?*const wc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = wc.CLSID_InstallEngine, .iid = wc.IID_IUnknown, .instance = &wc.g_generic_disp_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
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

pub export fn DownloadFile(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return wc.E_NOTIMPL;
}

pub export fn GetICifFileFromFile(ppCif: ?*?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    if (ppCif) |p| p.* = null;
    return wc.E_NOTIMPL;
}

pub export fn GetICifRWFileFromFile(ppCif: ?*?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    if (ppCif) |p| p.* = null;
    return wc.E_NOTIMPL;
}

pub export fn PurgeDownloadDirectory(_: ?[*:0]const u8) callconv(win_cc) i32 {
    return wc.S_OK;
}
