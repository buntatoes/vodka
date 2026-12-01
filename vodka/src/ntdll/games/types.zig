// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared types for Vodka's 3-tier compatibility architecture:
//   Tier 1: Universal Core (Win32/NT/X11/Wayland/Steamworks)
//   Tier 2: Engine Modules (`engines/*.zig`)
//   Tier 3: Per-Game Modules (`games/g<appid>_<slug>.zig`) wired directly to Core via `GameHooks`

pub const DisplayBackend = enum {
    auto,
    wayland,
    x11,
};

pub const FullscreenPolicy = enum {
    auto,
    force_fullscreen,
    windowed_only,
};

pub const GameStatus = enum {
    playable,
    conditions,
    in_progress,
    planned,
    broken,
};

pub const EngineKind = enum {
    generic,
    unity,
    ue4,
    ue5,
    sdl_love,
    source,
    custom,
};

pub const WindowCreateInfo = struct {
    class_name: []const u8,
    title: []const u8,
    ex_style: u32,
    style: u32,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    wndproc: usize,
};

pub const WindowMessageResult = struct {
    handled: bool = false,
    result: isize = 0,
};

/// Direct Core Hook VTable bound exclusively for the active game/engine at launch.
/// Every hook defaults to `null` (zero overhead, zero cross-game interference).
pub const GameHooks = struct {
    /// Called once when the active game profile is bound at process startup.
    on_process_init: ?*const fn (exe_basename: []const u8) void = null,
    /// Direct import / GetProcAddress interceptor: return non-null to route a Win32/DLL
    /// import to a title- or engine-specific wrapper without modifying core `loader.zig`.
    resolve_thunk: ?*const fn (dll_name: []const u8, func_name: []const u8) ?usize = null,
    /// Called before `CreateWindowEx` finalizes a new window record.
    on_window_create: ?*const fn (info: *WindowCreateInfo) void = null,
    /// Called before `DispatchMessage` invokes a window's WndProc.
    on_window_message: ?*const fn (hwnd: usize, msg: u32, wparam: usize, lparam: isize) WindowMessageResult = null,
    /// Optional override for OS cursor visibility evaluation (`null` keeps core decision).
    on_cursor_visibility: ?*const fn (core_visible: bool) ?bool = null,
};

pub const GameFixFlags = struct {
    /// Force single-threaded or conservative affinity behavior if a title has a known race.
    conservative_affinity: bool = false,
    /// Prefer windowed presentation fallback when a title requests an unsupported exclusive mode.
    prefer_windowed_fallback: bool = false,
    /// Optional per-game display backend override (.auto uses default X11/Wayland detection).
    display_backend: DisplayBackend = .auto,
    /// Optional per-game fullscreen policy override (.auto uses standard EWMH/xdg fullscreen logic).
    fullscreen_policy: FullscreenPolicy = .auto,
};

pub const EngineProfile = struct {
    kind: EngineKind = .generic,
    name: []const u8 = "Generic",
    hooks: GameHooks = .{},
};

pub const GameProfile = struct {
    appid: []const u8 = "",
    name: []const u8 = "",
    engine: EngineKind = .generic,
    status: GameStatus = .in_progress,
    executables: []const []const u8 = &.{},
    flags: GameFixFlags = .{},
    hooks: GameHooks = .{},
};
