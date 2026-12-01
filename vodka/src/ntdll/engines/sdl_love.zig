// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Profile: SDL2 / LOVE2D (OpenGL + LuaJIT / C++ runtime).

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .sdl_love,
    .name = "SDL2 / LOVE2D",
    .hooks = .{},
};
