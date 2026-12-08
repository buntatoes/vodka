// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE diasymreader.dll (.NET DIA Symbol Reader COM server).
// From-scratch DllGetClassObject, DllCanUnloadNow, and self-registration.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const com_base = common.com_base;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const CLSID_CorSymBinder_SxS = abi.Guid{
    .data1 = 0x0A29FF9E,
    .data2 = 0x7F9C,
    .data3 = 0x4437,
    .data4 = .{ 0x8B, 0x11, 0xF4, 0x24, 0x49, 0x1E, 0x39, 0x31 },
};

pub const CLSID_CorSymWriter_SxS = abi.Guid{
    .data1 = 0x0AE2DEB0,
    .data2 = 0xF901,
    .data3 = 0x478B,
    .data4 = .{ 0xBB, 0x9F, 0x88, 0x1E, 0xE8, 0x06, 0x67, 0x88 },
};

const servers = [_]com_base.SimpleComServer{
    .{ .clsid = CLSID_CorSymBinder_SxS, .iid = abi.IID_IClassFactory, .instance = &com_base.g_empty_factory },
    .{ .clsid = CLSID_CorSymWriter_SxS, .iid = abi.IID_IClassFactory, .instance = &com_base.g_empty_factory },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return abi.S_OK;
}

test "Vodka PE diasymreader COM class factory" {
    var cf: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_CorSymBinder_SxS, &abi.IID_IClassFactory, &cf));
    try std.testing.expect(cf != null);
}
