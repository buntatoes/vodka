// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Profile: SDL2 / LOVE2D (OpenGL + LuaJIT / C++ runtime).
// Shared SDL2/LOVE2D policy inherited by Balatro and other SDL2/LOVE2D titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .sdl_love,
    .name = "SDL2 / LOVE2D",
    .overrides = .{
        .display_backend = .auto,
        .fullscreen_policy = .auto,
        .pointer_lock_policy = .smart_fps_confinement,
        .shutdown_on_last_window_destroy = false,
    },
    .hooks = .{},
};
