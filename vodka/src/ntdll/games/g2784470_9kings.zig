// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Vodka Runtime Profile: 9 Kings (Steam AppID 2784470).
// Inherits shared Unity runtime policy from `engines/unity.zig`; keep any
// 9 Kings-only overrides or hooks strictly here.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2784470",
    .name = "9 Kings",
    .engine = .unity,
    .status = .playable,
    .executables = &.{"9Kings.exe"},
    .overrides = .{},
    .hooks = .{},
};
