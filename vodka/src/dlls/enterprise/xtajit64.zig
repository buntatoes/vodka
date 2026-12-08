// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE xtajit64.dll (x86_64, i386, aarch64).
// From-scratch ARM64 x86-64 binary translation / JIT runtime interface.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

// Exported thunk entry placeholders referenced by WoW64 / ARM64EC loader
pub export var DispatchJump: usize = 0;
pub export var RetToEntryThunk: usize = 0;
pub export var ExitToX64: usize = 0;
pub export var BeginSimulation: usize = 0;

var g_xtajit_inited = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn ProcessInit() callconv(win_cc) i32 {
    g_xtajit_inited.store(1, .release);
    return 0; // STATUS_SUCCESS
}

pub export fn ProcessTerm(_: ?*anyopaque, _: u32, _: i32) callconv(win_cc) i32 {
    g_xtajit_inited.store(0, .release);
    return 0;
}

pub export fn ThreadInit() callconv(win_cc) i32 {
    return 0;
}

pub export fn ThreadTerm(_: ?*anyopaque, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn BTCpu64FlushInstructionCache(_: ?*const anyopaque, _: usize) callconv(win_cc) void {}

pub export fn FlushInstructionCacheHeavy(_: ?*const anyopaque, _: usize) callconv(win_cc) void {}

pub export fn BTCpu64IsProcessorFeaturePresent(feature: u32) callconv(win_cc) u8 {
    // Report baseline x86-64 SSE/SSE2/CMPXCHG8B/RDTSC capabilities
    return switch (feature) {
        0, 6, 8, 10, 12, 13 => 1,
        else => 0,
    };
}

pub export fn BTCpu64NotifyMemoryDirty(_: ?*anyopaque, _: usize) callconv(win_cc) void {}

pub export fn BTCpu64NotifyReadFile(_: ?*anyopaque, _: ?*anyopaque, _: usize, _: u32, _: i32) callconv(win_cc) void {}

pub export fn NotifyMemoryAlloc(_: ?*anyopaque, _: usize, _: u32, _: u32, _: u32, _: i32) callconv(win_cc) void {}

pub export fn NotifyMemoryFree(_: ?*anyopaque, _: usize, _: u32, _: u32, _: i32) callconv(win_cc) void {}

pub export fn NotifyMemoryProtect(_: ?*anyopaque, _: usize, _: u32, _: u32, _: i32) callconv(win_cc) void {}

pub export fn NotifyMapViewOfSection(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: usize, _: u32, _: i32) callconv(win_cc) void {}

pub export fn NotifyUnmapViewOfSection(_: ?*anyopaque, _: u32, _: i32) callconv(win_cc) void {}

pub export fn ResetToConsistentState(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn UpdateProcessorInformation(_: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

test "xtajit64 process lifecycle and feature queries" {
    try std.testing.expectEqual(@as(i32, 0), ProcessInit());
    try std.testing.expectEqual(@as(u8, 1), BTCpu64IsProcessorFeaturePresent(10));
    try std.testing.expectEqual(@as(i32, 0), ProcessTerm(null, 0, 0));
}
