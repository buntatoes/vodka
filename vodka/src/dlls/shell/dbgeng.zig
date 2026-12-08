// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dbgeng.dll (Windows Debugger Engine).
// From-scratch DebugCreate / DebugCreateEx / DebugConnect / DebugExtensionInitialize
// backed by a COM IDebugClient object.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const com_base = common.com_base;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const IID_IDebugClient = abi.Guid{
    .data1 = 0x27FE5639,
    .data2 = 0x8407,
    .data3 = 0x4F47,
    .data4 = .{ 0x83, 0x64, 0xEE, 0x11, 0x8F, 0xB0, 0x8A, 0xC8 },
};

fn dbgClientQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDebugClient)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

const g_dbg_client_vtbl = com_base.IUnknownVtbl{
    .QueryInterface = dbgClientQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
};

var g_dbg_client = com_base.ComObject{ .lpVtbl = &g_dbg_client_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DebugCreate(riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return abi.E_INVALIDARG;
    out.* = null;
    return dbgClientQI(&g_dbg_client, riid, out);
}

pub export fn DebugCreateEx(riid: ?*const abi.Guid, _: u32, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return DebugCreate(riid, ppv);
}

pub export fn DebugConnect(remote_opts: ?[*:0]const u8, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (remote_opts == null) return abi.E_INVALIDARG;
    return DebugCreate(riid, ppv);
}

pub export fn DebugConnectWide(remote_opts: ?[*:0]const u16, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (remote_opts == null) return abi.E_INVALIDARG;
    return DebugCreate(riid, ppv);
}

pub export fn DebugExtensionInitialize(version: ?*u32, flags: ?*u32) callconv(win_cc) i32 {
    if (version) |v| v.* = 0x00010000;
    if (flags) |f| f.* = 0;
    return abi.S_OK;
}

test "Vodka PE dbgeng DebugCreate" {
    var client: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DebugCreate(&IID_IDebugClient, &client));
    try std.testing.expect(client != null);
}
