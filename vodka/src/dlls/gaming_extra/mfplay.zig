// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mfplay.dll (x86_64, i386, aarch64).
// From-scratch Media Foundation MFPlay API (MFPCreateMediaPlayer -> IMFPMediaPlayer).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const core = @import("gaming_extra_core.zig");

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

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn MFPCreateMediaPlayer(
    url: ?[*:0]const u16,
    start_playback: i32,
    creation_options: u32,
    callback: ?*anyopaque,
    hwnd: usize,
    out_player: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.mfpCreateMediaPlayerImpl(url, start_playback, creation_options, callback, hwnd, out_player);
}

pub export fn MFPCreateMediaPlayerEx(
    url: ?[*:0]const u16,
    start_playback: i32,
    creation_options: u32,
    callback: ?*anyopaque,
    hwnd: usize,
    _: ?*const anyopaque,
    out_player: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.mfpCreateMediaPlayerImpl(url, start_playback, creation_options, callback, hwnd, out_player);
}

test "mfplay MFPCreateMediaPlayer state transitions and volume controls" {
    var player_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, MFPCreateMediaPlayer(null, 0, 0, null, 0x100, &player_raw));
    try std.testing.expect(player_raw != null);
    defer _ = core.comRelease(player_raw.?);

    const obj: *const com_base.ComObject = @ptrCast(@alignCast(player_raw.?));
    const vtbl: *const core.IMFPMediaPlayerVtbl = @ptrCast(@alignCast(obj.lpVtbl));

    try std.testing.expectEqual(core.S_OK, vtbl.Play(player_raw.?));
    var state: u32 = 0;
    try std.testing.expectEqual(core.S_OK, vtbl.GetState(player_raw.?, &state));
    try std.testing.expectEqual(core.MFP_MEDIAPLAYER_STATE_PLAYING, state);

    try std.testing.expectEqual(core.S_OK, vtbl.SetVolume(player_raw.?, 0.75));
    var vol: f32 = 0.0;
    try std.testing.expectEqual(core.S_OK, vtbl.GetVolume(player_raw.?, &vol));
    try std.testing.expectEqual(@as(f32, 0.75), vol);
    try std.testing.expectEqual(core.S_OK, vtbl.Shutdown(player_raw.?));
}
