// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Vodka Runtime Profile: DARK SOULS III (Steam AppID 374320).
// Inherits shared runtime policy from `engines/generic.zig`; keep any DS3-only
// overrides or hooks strictly here so they never affect other titles.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "374320",
    .name = "DARK SOULS III",
    .engine = .generic,
    .status = .in_progress,
    .executables = &.{"DarkSoulsIII.exe"},
    .overrides = .{},
    .hooks = .{},
};
