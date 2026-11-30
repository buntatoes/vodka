// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Vodka Runtime Profile: 9 Kings (Steam AppID 2784470).
// Verified Playable: keep any 9 Kings-only overrides or direct core hooks strictly here.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2784470",
    .name = "9 Kings",
    .engine = .unity,
    .status = .playable,
    .executables = &.{"9Kings.exe"},
    .flags = .{
        .display_backend = .auto,
        .fullscreen_policy = .auto,
    },
    .hooks = .{},
};
