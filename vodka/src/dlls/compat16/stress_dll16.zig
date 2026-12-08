// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE stress.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Resource Stress Testing Library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_free_file_handles = std.atomic.Value(u32).init(64);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn AllocMem(_: u32) callconv(win_cc) u16 {
    return 1;
}

pub export fn FreeAllMem() callconv(win_cc) void {}

pub export fn AllocFileHandles(keep_free: u16) callconv(win_cc) i16 {
    g_free_file_handles.store(keep_free, .monotonic);
    return @intCast(keep_free);
}

pub export fn UnAllocFileHandles() callconv(win_cc) void {
    g_free_file_handles.store(64, .monotonic);
}

pub export fn GetFreeFileHandles() callconv(win_cc) i16 {
    return @intCast(g_free_file_handles.load(.monotonic));
}

pub export fn AllocDiskSpace(_: u32, _: u16) callconv(win_cc) i16 {
    return 1;
}

pub export fn UnAllocDiskSpace(_: u16) callconv(win_cc) void {}

pub export fn AllocUserMem(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn FreeAllUserMem() callconv(win_cc) void {}

pub export fn AllocGDIMem(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn FreeAllGDIMem() callconv(win_cc) void {}

test "stress_dll16 file handle quota control" {
    try std.testing.expectEqual(@as(i16, 10), AllocFileHandles(10));
    try std.testing.expectEqual(@as(i16, 10), GetFreeFileHandles());
    UnAllocFileHandles();
    try std.testing.expectEqual(@as(i16, 64), GetFreeFileHandles());
}
