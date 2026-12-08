// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch vcomp110.dll — Microsoft VC++ 2012 OpenMP 11.0 runtime.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("concrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetVcompVersion() callconv(.c) u32 {
    return 110;
}

comptime {
    core.exportVcompRuntime();
}

test "vcomp110.dll OpenMP 11.0 exports and dynamic scheduler" {
    try std.testing.expectEqual(@as(u32, 110), VodkaGetVcompVersion());
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));

    core.vcompForDynamicInit(core.VCOMP_DYNAMIC_FLAG_DYNAMIC, 0, 5, 1, 2);
    var b: u32 = 0;
    var e: u32 = 0;
    var chunks: u32 = 0;
    while (core.vcompForDynamicNext(&b, &e) != 0) chunks += 1;
    try std.testing.expectEqual(@as(u32, 3), chunks);
}
