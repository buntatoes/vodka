// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Isolated Vodka runtime profile for 9 Kings (Steam AppID 2784470).
// Verified Playable: keep any 9 Kings-only workarounds strictly inside this file.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2784470",
    .name = "9 Kings",
    .status = .playable,
    .executables = &.{"9Kings.exe"},
    .flags = .{
        .display_backend = .auto,
        .fullscreen_policy = .auto,
    },
};
