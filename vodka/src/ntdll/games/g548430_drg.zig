// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Isolated Vodka runtime profile for Deep Rock Galactic (Steam AppID 548430).
// Keep any DRG-specific workarounds strictly inside this file so they never
// affect verified Playable titles.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "548430",
    .name = "Deep Rock Galactic",
    .status = .in_progress,
    .executables = &.{ "FSD.exe", "FSD-Win64-Shipping.exe" },
    .flags = .{},
};
