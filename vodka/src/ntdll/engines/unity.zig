// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unity (IL2CPP / Mono).
// Shared Unity-specific hooks wire cleanly here without affecting UE4/UE5 or other engines.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .unity,
    .name = "Unity",
    .hooks = .{},
};
