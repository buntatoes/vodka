// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 4.
// Shared UE4-specific hooks wire cleanly here without affecting Unity or other engines.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue4,
    .name = "Unreal Engine 4",
    .hooks = .{},
};
