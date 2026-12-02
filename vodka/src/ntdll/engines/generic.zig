// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Generic (Vodka Win32/NT/Input/Windowing).

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .generic,
    .name = "Generic",
    .overrides = .{},
    .hooks = .{},
};
