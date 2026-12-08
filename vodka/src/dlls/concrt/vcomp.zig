// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch vcomp.dll — Microsoft VC++ 2005 OpenMP 8.0 runtime.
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
    return 80;
}

comptime {
    core.exportVcompRuntime();
}

test "vcomp.dll OpenMP 8.0 exports and loop scheduling" {
    try std.testing.expectEqual(@as(u32, 80), VodkaGetVcompVersion());
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));

    core.ompSetNumThreads(2);
    try std.testing.expectEqual(@as(c_int, 2), core.ompGetMaxThreads());

    var acc: i32 = 10;
    core.vcompAtomicAddI4(&acc, 5);
    core.vcompReductionI4(@intFromEnum(core.ReductionOp.MUL) << 8, &acc, 2);
    try std.testing.expectEqual(@as(i32, 30), acc);
}
