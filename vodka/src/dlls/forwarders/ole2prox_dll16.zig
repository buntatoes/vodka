// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win16 OLE2 Proxy (ole2prox.dll16) for Vodka.
// Exposes the standard OLE2 proxy/stub factory buffer class object.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_PSFactoryBuffer = abi.Guid{
    .data1 = 0x00000320,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_IPSFactoryBuffer = abi.Guid{
    .data1 = 0xD5F569D0,
    .data2 = 0x593B,
    .data3 = 0x101A,
    .data4 = .{ 0xB5, 0x69, 0x08, 0x00, 0x2B, 0x2D, 0xBE, 0x6B },
};

const g_servers = [_]com.SimpleComServer{
    .{
        .clsid = CLSID_PSFactoryBuffer,
        .iid = IID_IPSFactoryBuffer,
        .instance = &com.g_empty_factory,
    },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    return com.defaultGetClassObject(&g_servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return fwd.canUnloadNow();
}

test "ole2prox_dll16 class object lookup and unload" {
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_PSFactoryBuffer, &IID_IPSFactoryBuffer, &out));
    try std.testing.expect(out != null);
    try std.testing.expectEqual(abi.CLASS_E_CLASSNOTAVAILABLE, DllGetClassObject(&abi.IID_IDispatch, &abi.IID_IClassFactory, &out));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
