// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unity (IL2CPP / Mono).
// Shared Unity runtime policy inherited by 9 Kings, Phasmophobia, and all Unity titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .unity,
    .name = "Unity",
    .overrides = .{
        .display_backend = .auto,
        .fullscreen_policy = .auto,
        .pointer_lock_policy = .smart_fps_confinement,
        .shutdown_on_last_window_destroy = true,
    },
    .hooks = .{},
};
