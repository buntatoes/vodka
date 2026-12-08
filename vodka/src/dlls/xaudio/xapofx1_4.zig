// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch xapofx1_4.dll — XAPOFX 1.4 Audio DSP Effects runtime.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("xaudio_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const XAPOFX_MINOR: u32 = 4;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

comptime {
    core.exportXAPOFX(XAPOFX_MINOR);
}

test "xapofx1_4.dll CreateFX DSP lifecycle" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    var fx: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.createFxImpl(&core.CLSID_FXEcho, &fx, null, 0));
    const apo: *core.IXAPO = @ptrCast(@alignCast(fx.?));
    try std.testing.expectEqual(@as(u32, 0), apo.lpVtbl.Release(fx.?));
}
