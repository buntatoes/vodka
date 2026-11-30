// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 5.
// Shared UE5-specific hooks wire cleanly here without affecting Unity/UE4 or other engines.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue5,
    .name = "Unreal Engine 5",
    .hooks = .{},
};
