// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Vodka Runtime Profile: Phasmophobia (Steam AppID 739630).
// Keep any Phasmophobia-specific overrides or direct core hooks strictly here
// so they never affect verified Playable titles.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "739630",
    .name = "Phasmophobia",
    .engine = .unity,
    .status = .in_progress,
    .executables = &.{"Phasmophobia.exe"},
    .flags = .{
        .display_backend = .auto,
        .fullscreen_policy = .auto,
    },
    .hooks = .{},
};
