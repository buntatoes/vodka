// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE icmui.dll (x86_64, i386, aarch64).
// From-scratch Image Color Management UI (SetupColorMatchingA/W).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const ColorMatchSetupHeader = extern struct {
    dwSize: u32,
    dwVersion: u32,
    dwFlags: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn SetupColorMatchingA(pcms: ?*ColorMatchSetupHeader) callconv(win_cc) DllBool {
    const hdr = pcms orelse return core.dllFalse();
    if (hdr.dwSize < @sizeOf(ColorMatchSetupHeader)) return core.dllFalse();
    return core.dllTrue();
}

pub export fn SetupColorMatchingW(pcms: ?*ColorMatchSetupHeader) callconv(win_cc) DllBool {
    const hdr = pcms orelse return core.dllFalse();
    if (hdr.dwSize < @sizeOf(ColorMatchSetupHeader)) return core.dllFalse();
    return core.dllTrue();
}

test "icmui SetupColorMatchingA and W validate header" {
    var hdr = ColorMatchSetupHeader{ .dwSize = @sizeOf(ColorMatchSetupHeader), .dwVersion = 0x200, .dwFlags = 0 };
    try std.testing.expectEqual(core.dllTrue(), SetupColorMatchingA(&hdr));
    try std.testing.expectEqual(core.dllTrue(), SetupColorMatchingW(&hdr));
    try std.testing.expectEqual(core.dllFalse(), SetupColorMatchingW(null));
}
