// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch xaudio2_2.dll — XAudio2 2.2 Spatial Audio runtime.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("xaudio_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const XAUDIO2_MINOR: u32 = 2;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

comptime {
    core.exportXAudio2(XAUDIO2_MINOR);
}

test "xaudio2_2.dll COM activation and lifecycle" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    var xa: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.xaudio2CreateImpl(XAUDIO2_MINOR, &xa, 0, 1));
    const obj: *core.XAudio2Obj = @ptrCast(@alignCast(xa.?));
    try std.testing.expectEqual(@as(u32, 22 - 20), obj.version_minor);
    const vtbl: *const core.IXAudio2LegacyVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var dev_count: u32 = 0;
    try std.testing.expectEqual(core.S_OK, vtbl.GetDeviceCount(xa.?, &dev_count));
    try std.testing.expectEqual(@as(u32, 1), dev_count);
    try std.testing.expectEqual(@as(u32, 0), vtbl.Release(xa.?));
}
