// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch xactengine3_0.dll — XACT 3.0 Cross-Platform Audio Creation Tool runtime.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("xaudio_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const XACT_MAJOR: u32 = 3;
pub const XACT_MINOR: u32 = 0;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

comptime {
    core.exportXACT(XACT_MAJOR, XACT_MINOR);
}

test "xactengine3_0.dll engine creation and class factory" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.dllGetClassObjectXactImpl(XACT_MAJOR, XACT_MINOR, &core.CLSID_XACTEngine_37, &core.IID_IClassFactory, &cf_raw));
    const cf: *const extern struct { lpVtbl: *const core.IClassFactoryVtbl } = @ptrCast(@alignCast(cf_raw.?));
    var eng_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, cf.lpVtbl.CreateInstance(cf_raw.?, null, &core.IID_IXACT3Engine, &eng_raw));
    const eng: *core.XactEngineObj = @ptrCast(@alignCast(eng_raw.?));
    try std.testing.expectEqual(XACT_MAJOR, eng.major);
    try std.testing.expectEqual(XACT_MINOR, eng.minor);
    try std.testing.expectEqual(core.S_OK, eng.lpVtbl.Initialize(eng_raw.?, null));
    try std.testing.expectEqual(core.S_OK, eng.lpVtbl.ShutDown(eng_raw.?));
    try std.testing.expectEqual(@as(u32, 0), eng.lpVtbl.Release(eng_raw.?));
}
