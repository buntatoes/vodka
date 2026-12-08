// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE rometadata.dll (x86_64, i386, aarch64).
// From-scratch WinRT MetaDataGetDispenser COM server.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn MetaDataGetDispenser(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.metaDataGetDispenser(rclsid, riid, ppv);
}

test "rometadata MetaDataGetDispenser returns IMetaDataDispenserEx" {
    var disp: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, MetaDataGetDispenser(&core.CLSID_CorMetaDataDispenser, &core.IID_IMetaDataDispenserEx, &disp));
    try std.testing.expect(disp != null);
}
