// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ctl3dv2.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit 3D Controls v2 library.

const std = @import("std");
const builtin = @import("builtin");
const ctl3d = @import("ctl3d_dll16.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

comptime {
    _ = ctl3d;
}

test "ctl3dv2_dll16 forwards ctl3d exports" {
    try std.testing.expectEqual(@as(u16, 0x0231), ctl3d.Ctl3dGetVer16());
    try std.testing.expectEqual(@as(u16, 1), ctl3d.Ctl3dEnabled16());
}
