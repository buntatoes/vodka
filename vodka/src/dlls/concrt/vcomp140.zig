// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch vcomp140.dll — Microsoft VC++ 2015-2022 OpenMP 14.0 runtime.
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
    return 140;
}

comptime {
    core.exportVcompRuntime();
}

test "vcomp140.dll OpenMP 14.0 exports and auto-parallelizer" {
    try std.testing.expectEqual(@as(u32, 140), VodkaGetVcompVersion());
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));

    var x: f64 = 12.0;
    core.vcompAtomicDivR8(&x, 3.0);
    core.vcompReductionR8(@intFromEnum(core.ReductionOp.ADD) << 8, &x, 6.0);
    try std.testing.expectApproxEqAbs(@as(f64, 10.0), x, 1e-9);
}
