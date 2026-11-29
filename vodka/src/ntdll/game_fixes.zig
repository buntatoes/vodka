// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Per-Game Compatibility Fix Registry (game_fixes.zig).
//
// Architecture rule:
// - Universal Windows/NT/Win32/DXGI/Wayland ABI fixes belong in their respective
//   core runtime subsystems so every title benefits from them.
// - Game-specific quirks or workarounds MUST be isolated in this file under a
//   clearly labeled `// Game specific fixes for <Game Name>` section and gated
//   strictly by executable basename so they never regress other titles.

const std = @import("std");

pub const GameFixFlags = struct {
    /// Force single-threaded or conservative affinity behavior if a title has a known race.
    conservative_affinity: bool = false,
    /// Prefer windowed presentation fallback when a title requests an unsupported exclusive mode.
    prefer_windowed_fallback: bool = false,
};

var g_active_exe_buf: [256]u8 = @splat(0);
var g_active_exe_len: usize = 0;
var g_active_flags: GameFixFlags = .{};

pub fn setActiveExecutable(path_or_name: []const u8) void {
    const base = if (std.mem.lastIndexOfAny(u8, path_or_name, "/\\")) |sep|
        path_or_name[sep + 1 ..]
    else
        path_or_name;
    const n = @min(base.len, g_active_exe_buf.len - 1);
    @memcpy(g_active_exe_buf[0..n], base[0..n]);
    g_active_exe_buf[n] = 0;
    g_active_exe_len = n;
    g_active_flags = resolveFixesForExecutable(g_active_exe_buf[0..n]);
}

pub fn activeExecutable() []const u8 {
    return g_active_exe_buf[0..g_active_exe_len];
}

pub fn activeFlags() GameFixFlags {
    return g_active_flags;
}

/// Resolves per-game compatibility flags strictly for the matched executable basename.
/// Keep each title's workarounds in its own labeled section below.
pub fn resolveFixesForExecutable(exe_basename: []const u8) GameFixFlags {
    var flags = GameFixFlags{};

    // =========================================================================
    // Game specific fixes for 9 Kings
    // =========================================================================
    // Currently 0 game-specific workarounds required: all 9 Kings bring-up fixes
    // (64 KiB VirtualAlloc alignment, Linux 6.13+ MADV_GUARD_INSTALL VirtualQuery
    // + thread guard page mprotect split, real x64 SEH unwinding, futex-backed
    // semaphores/events, WinRT DispatcherQueue/UISettings/AccessibilitySettings,
    // d3d12 ordinal #101, Wayland xdg_toplevel) are universal Windows ABI fixes.
    if (std.ascii.eqlIgnoreCase(exe_basename, "9Kings.exe")) {
        _ = &flags;
    }

    return flags;
}

test "game_fixes isolates flags by executable basename" {
    setActiveExecutable("Z:\\games\\9 Kings\\9Kings.exe");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    const f = activeFlags();
    try std.testing.expect(!f.conservative_affinity);
    try std.testing.expect(!f.prefer_windowed_fallback);

    const other = resolveFixesForExecutable("UnrelatedGame.exe");
    try std.testing.expect(!other.conservative_affinity);
}
