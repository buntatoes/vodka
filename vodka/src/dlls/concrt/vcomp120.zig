// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch vcomp120.dll — Microsoft VC++ 2013 OpenMP 12.0 runtime.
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
    return 120;
}

comptime {
    core.exportVcompRuntime();
}

test "vcomp120.dll OpenMP 12.0 exports and sections" {
    try std.testing.expectEqual(@as(u32, 120), VodkaGetVcompVersion());
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));

    core.vcompSectionsInit(2);
    try std.testing.expectEqual(@as(c_int, 0), core.vcompSectionsNext());
    try std.testing.expectEqual(@as(c_int, 1), core.vcompSectionsNext());
    try std.testing.expectEqual(@as(c_int, -1), core.vcompSectionsNext());
}
