// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE actxprxy.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch ActiveX Interface Marshaling Proxy/Stub DLL backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const CLSID_PSFactoryBuffer = core.Guid{
    .data1 = 0xB8DA6310,
    .data2 = 0xE19B,
    .data3 = 0x11D0,
    .data4 = .{ 0x93, 0x3C, 0x00, 0xA0, 0xC9, 0x0D, 0xCA, 0xA9 },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GetProxyDllInfo(pp_info: ?*?*const anyopaque, p_id: ?*?*const core.Guid) callconv(win_cc) void {
    if (pp_info) |p| p.* = null;
    if (p_id) |id| id.* = &CLSID_PSFactoryBuffer;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

test "Vodka PE actxprxy proxy info & COM exports" {
    var info: ?*const anyopaque = null;
    var clsid: ?*const core.Guid = null;
    GetProxyDllInfo(&info, &clsid);
    try std.testing.expect(clsid != null);
    try std.testing.expect(clsid.?.eql(CLSID_PSFactoryBuffer));
    try std.testing.expectEqual(core.S_OK, DllCanUnloadNow());
}
