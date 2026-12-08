// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 4.
// Shared UE4 runtime & Slate/FPS pointer-lock policy inherited by all UE4 titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue4,
    .name = "Unreal Engine 4",
    .overrides = .{
        // UE4 Slate menus use full-window ClipCursor + flags==0 RawInput with software cursor,
        // while gameplay engages center warp loops / RIDEV_NOLEGACY. Smart confinement keeps
        // menus interactive on XWayland/Wayland while locking cleanly in FPS gameplay.
        .pointer_lock_policy = .smart_fps_confinement,
    },
    .hooks = .{},
};
