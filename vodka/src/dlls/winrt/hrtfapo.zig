// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE hrtfapo.dll (x86_64, i386, aarch64).
// From-scratch HRTF spatial audio XAPO implementation.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CreateHrtfApo(init: ?*const core.HrtfApoInit, xapo: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createHrtfApo(init, xapo);
}

pub export fn CreateHrtfApoWithDatasetType(init: ?*const core.HrtfApoInit, dataset_type: u32, xapo: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createHrtfApoWithDatasetType(init, dataset_type, xapo);
}

pub export fn CreateHrtfEngineFactory(factory: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createHrtfApo(null, factory);
}

pub export fn IsHrtfApoAvailable() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn GetHrtfEngineMinFrameCount() callconv(win_cc) u32 {
    return 1024;
}

test "hrtfapo CreateHrtfApo and CreateHrtfApoWithDatasetType" {
    var apo: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateHrtfApoWithDatasetType(null, 1, &apo));
    try std.testing.expect(apo != null);
    try std.testing.expectEqual(@as(u32, 1024), GetHrtfEngineMinFrameCount());
}
