// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Per-Game Compatibility Fix Registry (game_fixes.zig).
//
// Architecture rule:
// - Universal Windows/NT/Win32/DXGI/X11/Wayland ABI fixes belong in their respective
//   core runtime subsystems so every title benefits from them.
// - Per-game profiles live in isolated files under `games/g<appid>_<slug>.zig`
//   and are registered in `games/registry.zig`, matched by `PISCO_APPID` / `SteamAppId`
//   first and executable basename second, so editing one title cannot overlap with or
//   regress any other title.

const std = @import("std");
pub const games = @import("games/registry.zig");
pub const DisplayBackend = games.types.DisplayBackend;
pub const FullscreenPolicy = games.types.FullscreenPolicy;
pub const GameStatus = games.types.GameStatus;
pub const GameFixFlags = games.types.GameFixFlags;
pub const GameProfile = games.types.GameProfile;

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

var g_active_exe_buf: [256]u8 = @splat(0);
var g_active_exe_len: usize = 0;
var g_active_appid_buf: [64]u8 = @splat(0);
var g_active_appid_len: usize = 0;
var g_active_profile: GameProfile = .{};

fn detectEnvAppId() []const u8 {
    if (getenv("PISCO_APPID")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    if (getenv("STEAM_COMPAT_APP_ID")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    if (getenv("SteamAppId")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    return "";
}

pub fn setActiveExecutable(path_or_name: []const u8) void {
    const base = if (std.mem.lastIndexOfAny(u8, path_or_name, "/\\")) |sep|
        path_or_name[sep + 1 ..]
    else
        path_or_name;
    const n = @min(base.len, g_active_exe_buf.len - 1);
    @memcpy(g_active_exe_buf[0..n], base[0..n]);
    g_active_exe_buf[n] = 0;
    g_active_exe_len = n;

    const appid = detectEnvAppId();
    const an = @min(appid.len, g_active_appid_buf.len - 1);
    if (an > 0) @memcpy(g_active_appid_buf[0..an], appid[0..an]);
    g_active_appid_buf[an] = 0;
    g_active_appid_len = an;

    g_active_profile = games.resolve(g_active_appid_buf[0..an], g_active_exe_buf[0..n]);
}

pub fn activeExecutable() []const u8 {
    return g_active_exe_buf[0..g_active_exe_len];
}

pub fn activeAppId() []const u8 {
    return g_active_appid_buf[0..g_active_appid_len];
}

pub fn activeProfile() GameProfile {
    return g_active_profile;
}

pub fn activeFlags() GameFixFlags {
    return g_active_profile.flags;
}

pub fn resolveFixesForExecutable(exe_basename: []const u8) GameFixFlags {
    return games.resolve("", exe_basename).flags;
}

test "vodka game_fixes isolates profiles by AppID and executable basename" {
    setActiveExecutable("Z:\\games\\9 Kings\\9Kings.exe");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    try std.testing.expectEqualStrings("9 Kings", activeProfile().name);
    try std.testing.expectEqual(GameStatus.playable, activeProfile().status);
    try std.testing.expect(!activeFlags().conservative_affinity);
    try std.testing.expect(!activeFlags().prefer_windowed_fallback);

    const drg_by_appid = games.resolve("548430", "Launcher.exe");
    try std.testing.expectEqualStrings("Deep Rock Galactic", drg_by_appid.name);

    const drg_by_exe = games.resolve("", "FSD-Win64-Shipping.exe");
    try std.testing.expectEqualStrings("Deep Rock Galactic", drg_by_exe.name);

    const other = games.resolve("9999999", "UnrelatedGame.exe");
    try std.testing.expectEqualStrings("", other.name);
    try std.testing.expect(!other.flags.conservative_affinity);
}
