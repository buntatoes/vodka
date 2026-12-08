// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dmusic32.dll (x86_64, i386, aarch64).
// From-scratch DirectMusic 32-bit legacy MIDI port emulation helpers.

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

pub export fn CreateCDirectMusicEmulatePort(
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    pp_port: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_port orelse return core.E_POINTER;
    out.* = &com_base.g_empty_factory;
    return core.S_OK;
}

pub export fn EnumLegacyDevices(
    _: ?*anyopaque,
    out_caps: ?*anyopaque,
) callconv(win_cc) i32 {
    if (out_caps == null) return core.S_FALSE;
    return core.S_FALSE;
}

test "dmusic32 port creation and device enumeration" {
    var port: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateCDirectMusicEmulatePort(null, null, &port));
    try std.testing.expect(port != null);
    try std.testing.expectEqual(core.S_FALSE, EnumLegacyDevices(null, null));
}
