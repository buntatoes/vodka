// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch vcomp100.dll — Microsoft VC++ 2010 OpenMP 10.0 runtime.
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
    return 100;
}

comptime {
    core.exportVcompRuntime();
}

test "vcomp100.dll OpenMP 10.0 exports and locks" {
    try std.testing.expectEqual(@as(u32, 100), VodkaGetVcompVersion());
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));

    var lk: ?*anyopaque = null;
    core.ompInitLock(&lk);
    try std.testing.expectEqual(@as(c_int, 1), core.ompTestLock(&lk));
    core.ompUnsetLock(&lk);
    core.ompDestroyLock(&lk);
    try std.testing.expect(lk == null);
}
