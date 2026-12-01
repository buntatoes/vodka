// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Isolated Vodka runtime profile for Balatro (Steam AppID 2379780).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2379780",
    .name = "Balatro",
    .status = .in_progress,
    .engine = .sdl_love,
    .executables = &.{"Balatro.exe"},
    .flags = .{
        .display_backend = .auto,
        .fullscreen_policy = .auto,
    },
};
