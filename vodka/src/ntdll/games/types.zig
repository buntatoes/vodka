// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared types for Vodka's modular per-game compatibility profiles (`games/`).

pub const DisplayBackend = enum {
    auto,
    wayland,
    x11,
};

pub const FullscreenPolicy = enum {
    auto,
    force_fullscreen,
    windowed_only,
};

pub const GameStatus = enum {
    playable,
    launches,
    in_progress,
};

pub const GameFixFlags = struct {
    /// Force single-threaded or conservative affinity behavior if a title has a known race.
    conservative_affinity: bool = false,
    /// Prefer windowed presentation fallback when a title requests an unsupported exclusive mode.
    prefer_windowed_fallback: bool = false,
    /// Optional per-game display backend override (.auto uses default X11/Wayland detection).
    display_backend: DisplayBackend = .auto,
    /// Optional per-game fullscreen policy override (.auto uses standard EWMH/xdg fullscreen logic).
    fullscreen_policy: FullscreenPolicy = .auto,
};

pub const GameProfile = struct {
    appid: []const u8 = "",
    name: []const u8 = "",
    status: GameStatus = .in_progress,
    executables: []const []const u8 = &.{},
    flags: GameFixFlags = .{},
};
