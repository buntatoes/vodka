// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 5.
// Shared UE5 runtime & Slate/FPS pointer-lock policy inherited by all UE5 titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue5,
    .name = "Unreal Engine 5",
    .overrides = .{
        .pointer_lock_policy = .smart_fps_confinement,
    },
    .hooks = .{},
};
