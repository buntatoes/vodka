// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vodkaps16.drv16 (x86_64, i386, aarch64).
// From-scratch 16-bit PostScript Printer Driver for Vodka.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn PSDRV_DeviceMode16(_: u16, _: u16, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) i16 {
    return 1; // IDOK
}

pub export fn PSDRV_ExtDeviceMode16(
    _: u16,
    _: u16,
    out_dm: ?[*]u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*const anyopaque,
    _: ?[*:0]const u8,
    mode: u16,
) callconv(win_cc) i16 {
    const devmode16_size: i16 = 124;
    if (mode == 0) return devmode16_size;
    if (out_dm) |dst| {
        @memset(dst[0..@intCast(devmode16_size)], 0);
        _ = core.copyCString(dst[0..32], "Vodka PostScript 16");
    }
    return 1; // IDOK
}

pub export fn PSDRV_DeviceCapabilities16(
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    cap: u16,
    _: ?*anyopaque,
    _: ?*const anyopaque,
) callconv(win_cc) u32 {
    return switch (cap) {
        1 => 0x030A, // DC_FIELDS / version
        2 => 1, // DC_PAPERS (Letter)
        5 => 1, // DC_SIZE
        6 => 1, // DC_COPIES
        7 => 0x030A, // DC_DRIVER
        10 => 0x0400, // DC_VERSION
        else => 0,
    };
}

pub export fn PSDRV_AdvancedSetupDialog16(_: u16, _: u16, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i16 {
    return 1; // IDOK
}

test "vodkaps16_drv16 ExtDeviceMode size and capabilities" {
    try std.testing.expectEqual(@as(i16, 124), PSDRV_ExtDeviceMode16(0, 0, null, "VodkaPS", "LPT1:", null, null, 0));
    try std.testing.expectEqual(@as(u32, 0x0400), PSDRV_DeviceCapabilities16("VodkaPS", "LPT1:", 10, null, null));
}
