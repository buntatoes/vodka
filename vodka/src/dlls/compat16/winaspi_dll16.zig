// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winaspi.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit ASPI SCSI Programming Interface.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GetASPISupportInfo16() callconv(win_cc) u16 {
    return 0xE800; // SS_NO_ADAPTERS (high byte 0xE8, 0 adapters)
}

pub export fn SendASPICommand16(_: u32) callconv(win_cc) u16 {
    return 0xE8; // SS_NO_ADAPTERS
}

pub export fn InsertInASPIChain16(_: u16, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn GetASPIDLLVersion16() callconv(win_cc) u32 {
    return 0x00000002;
}

test "winaspi_dll16 version and adapter query" {
    try std.testing.expectEqual(@as(u16, 0xE800), GetASPISupportInfo16());
    try std.testing.expectEqual(@as(u32, 2), GetASPIDLLVersion16());
}
