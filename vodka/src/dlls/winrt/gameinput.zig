// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE gameinput.dll (x86_64, i386, aarch64).
// From-scratch Microsoft GameInput COM runtime (GameInputCreate -> IGameInput).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn GameInputCreate(game_input: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.gameInputCreate(game_input);
}

test "gameinput GameInputCreate returns valid IGameInput and dispatcher" {
    var gi_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, GameInputCreate(&gi_ptr));
    try std.testing.expect(gi_ptr != null);

    const gi: *core.ComObject = @ptrCast(@alignCast(gi_ptr.?));
    const vtbl: *const core.IGameInputVtbl = @ptrCast(@alignCast(gi.lpVtbl));
    var disp: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, vtbl.CreateDispatcher(gi, &disp));
    try std.testing.expect(disp != null);

    var tok: u64 = 0;
    try std.testing.expectEqual(core.S_OK, vtbl.RegisterDeviceCallback(gi, null, 0, 0, 0, null, null, &tok));
    try std.testing.expect(tok > 0);
    try std.testing.expectEqual(@as(u8, 1), vtbl.UnregisterCallback(gi, tok, 0));
}
