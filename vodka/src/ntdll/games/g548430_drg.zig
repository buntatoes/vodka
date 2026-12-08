// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Vodka Runtime Profile: Deep Rock Galactic (Steam AppID 548430).
// Inherits shared UE4 runtime policy from `engines/ue4.zig`; keep any DRG-only
// overrides or hooks strictly here so they never affect other titles.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "548430",
    .name = "Deep Rock Galactic",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{ "FSD.exe", "FSD-Win64-Shipping.exe" },
    .overrides = .{},
    .hooks = .{},
};
