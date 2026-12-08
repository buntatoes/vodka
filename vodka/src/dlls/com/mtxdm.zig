// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mtxdm.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch COM+ / MTS Resource Dispenser Manager backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const IID_IDispenserManager = core.Guid{
    .data1 = 0x5CB31E10,
    .data2 = 0x2B5F,
    .data3 = 0x11CF,
    .data4 = .{ 0xBE, 0x10, 0x00, 0xAA, 0x00, 0xA2, 0xFA, 0x25 },
};

fn dispMgrQI(self: *anyopaque, riid: ?*const core.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return core.E_POINTER;
    };
    if (id.eql(core.IID_IUnknown) or id.eql(IID_IDispenserManager)) {
        ppv.* = self;
        return core.S_OK;
    }
    ppv.* = null;
    return core.E_NOINTERFACE;
}
fn dispMgrAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn dispMgrRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

const g_dispmgr_vtbl = core.IUnknownVtbl{
    .QueryInterface = dispMgrQI,
    .AddRef = dispMgrAddRef,
    .Release = dispMgrRelease,
};
var g_dispmgr_obj = core.ComObject{ .lpVtbl = &g_dispmgr_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GetDispenserManager(pp_dispmgr: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_dispmgr orelse return core.E_INVALIDARG;
    out.* = &g_dispmgr_obj;
    return core.S_OK;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

test "Vodka PE mtxdm GetDispenserManager" {
    var mgr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, GetDispenserManager(&mgr));
    try std.testing.expect(mgr != null);
}
