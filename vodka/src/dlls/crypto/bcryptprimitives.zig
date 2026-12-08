// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE bcryptprimitives.dll (x86_64, i386, aarch64).
// From-scratch ProcessPrng CSPRNG provider backed by crypto_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn ProcessPrng(pb_data: ?[*]u8, cb_data: usize) callconv(win_cc) i32 {
    const buf = pb_data orelse return 0;
    cc.csprngFill(buf[0..cb_data], null);
    return 1;
}

test "bcryptprimitives ProcessPrng generates non-zero entropy" {
    var a: [32]u8 = @splat(0);
    var b: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), ProcessPrng(&a, a.len));
    try std.testing.expectEqual(@as(i32, 1), ProcessPrng(&b, b.len));
    try std.testing.expect(!std.mem.eql(u8, &a, &b));
}
