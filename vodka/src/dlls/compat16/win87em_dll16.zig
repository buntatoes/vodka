// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE win87em.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit x87 FPU Emulator Compatibility Library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const WIN87EM_INFO = extern struct {
    Version: u16,
    SizeSaveArea: u16,
    WinDataSeg: u16,
    WinCodeSeg: u16,
    Have80x87: u16,
    Unused: u16,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn __fpMath() callconv(win_cc) void {}

pub export fn __WinEm87Info(info: ?*WIN87EM_INFO, size: u16) callconv(win_cc) u16 {
    if (info == null or size < @sizeOf(WIN87EM_INFO)) return 0;
    info.?.* = .{
        .Version = 0x030A,
        .SizeSaveArea = 94,
        .WinDataSeg = 0,
        .WinCodeSeg = 0,
        .Have80x87 = 1,
        .Unused = 0,
    };
    return 0;
}

pub export fn __WinEm87Save(buf: ?[*]u8, size: u16) callconv(win_cc) u16 {
    if (buf) |p| {
        const n: usize = @min(size, 94);
        @memset(p[0..n], 0);
    }
    return 0;
}

pub export fn __WinEm87Restore(_: ?[*]const u8, _: u16) callconv(win_cc) u16 {
    return 0;
}

test "win87em_dll16 reports hardware x87 presence" {
    var info: WIN87EM_INFO = undefined;
    try std.testing.expectEqual(@as(u16, 0), __WinEm87Info(&info, @sizeOf(WIN87EM_INFO)));
    try std.testing.expectEqual(@as(u16, 1), info.Have80x87);
    try std.testing.expectEqual(@as(u16, 94), info.SizeSaveArea);
}
