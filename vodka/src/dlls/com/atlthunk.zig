// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE atlthunk.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch ATL Window Procedure Thunk allocator backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn AtlThunk_AllocateData() callconv(win_cc) ?*core.AtlThunkData {
    return core.atlThunkAllocateData();
}

pub export fn AtlThunk_InitData(thunk: ?*core.AtlThunkData, proc: ?*anyopaque, first_ctx: usize) callconv(win_cc) void {
    core.atlThunkInitData(thunk, proc, first_ctx);
}

pub export fn AtlThunk_DataToCode(thunk: ?*core.AtlThunkData) callconv(win_cc) ?*anyopaque {
    return core.atlThunkDataToCode(thunk);
}

pub export fn AtlThunk_FreeData(thunk: ?*core.AtlThunkData) callconv(win_cc) void {
    core.atlThunkFreeData(thunk);
}

test "Vodka PE atlthunk allocate/init/code/free" {
    const t = AtlThunk_AllocateData() orelse return error.OutOfMemory;
    AtlThunk_InitData(t, @ptrFromInt(0x4000), 0x123456);
    try std.testing.expectEqual(@as(usize, 0x4000), @intFromPtr(AtlThunk_DataToCode(t)));
    AtlThunk_FreeData(t);
}
