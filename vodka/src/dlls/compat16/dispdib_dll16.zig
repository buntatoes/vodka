// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dispdib.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Full-Screen DIB Display library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DisplayDib(_: ?*const anyopaque, _: ?*const anyopaque, _: u16) callconv(win_cc) u16 {
    return 0; // DISPLAYDIB_NOERROR
}

test "dispdib_dll16 DisplayDib returns success" {
    try std.testing.expectEqual(@as(u16, 0), DisplayDib(null, null, 0));
}
