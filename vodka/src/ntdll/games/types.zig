// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Shared types for Vodka's 3-tier compatibility architecture:
//   Tier 1: Universal Core (Win32/NT/X11/Wayland/Steamworks)
//   Tier 2: Engine Modules (`engines/*.zig`)
//   Tier 3: Per-Game Modules (`games/g<appid>_<slug>.zig`) wired through the layered router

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

pub const PointerLockPolicy = enum {
    /// Engage OS pointer lock on tight clip boxes (<=8x8), RIDEV_NOLEGACY, or active recenter warps.
    smart_fps_confinement,
    /// Engage OS pointer lock whenever ClipCursor or hidden RawInput mouse is active.
    clip_or_raw,
    /// Never engage OS pointer grab/lock.
    disabled,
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

pub const PointerConfineInfo = struct {
    app_active: bool = false,
    cursor_visible: bool = true,
    clip_active: bool = false,
    clip_width: i32 = 0,
    clip_height: i32 = 0,
    raw_mouse_registered: bool = false,
    raw_mouse_nolegacy: bool = false,
    active_warp_loop: bool = false,
    core_decision: bool = false,
};

/// Direct Core Hook VTable routed exclusively for the active game/engine at launch.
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
    /// Optional override for OS pointer confinement / lock (`null` keeps policy decision).
    on_pointer_confine: ?*const fn (info: *const PointerConfineInfo) ?bool = null,
};

/// Optional per-layer overrides (`null` inherits from the layer below: Game -> Engine -> Core).
pub const PolicyOverrides = struct {
    conservative_affinity: ?bool = null,
    prefer_windowed_fallback: ?bool = null,
    display_backend: ?DisplayBackend = null,
    fullscreen_policy: ?FullscreenPolicy = null,
    pointer_lock_policy: ?PointerLockPolicy = null,
    shutdown_on_last_window_destroy: ?bool = null,
};

/// Concrete Tier 1 universal runtime defaults resolved via CorePolicy |> Engine.overrides |> Game.overrides.
pub const CorePolicy = struct {
    /// Force single-threaded or conservative affinity behavior if a title has a known race.
    conservative_affinity: bool = false,
    /// Prefer windowed presentation fallback when a title requests an unsupported exclusive mode.
    prefer_windowed_fallback: bool = false,
    /// Optional display backend override (.auto uses default X11/Wayland detection).
    display_backend: DisplayBackend = .auto,
    /// Optional fullscreen policy override (.auto uses standard EWMH/xdg fullscreen logic).
    fullscreen_policy: FullscreenPolicy = .auto,
    /// OS pointer confinement/lock policy for X11/XWayland/Wayland.
    pointer_lock_policy: PointerLockPolicy = .smart_fps_confinement,
    /// When true, destroying the last presented primary window signals process shutdown even
    /// without WM_CLOSE/PostQuitMessage (needed by Unity's Application.Quit teardown order).
    /// Pure Win32 default is false so engines that recreate windows on mode switch (SDL2/LOVE2D,
    /// UE4/UE5) never prematurely terminate background WASAPI/OpenAL message loops.
    shutdown_on_last_window_destroy: bool = false,

    pub fn apply(self: CorePolicy, ov: PolicyOverrides) CorePolicy {
        return .{
            .conservative_affinity = ov.conservative_affinity orelse self.conservative_affinity,
            .prefer_windowed_fallback = ov.prefer_windowed_fallback orelse self.prefer_windowed_fallback,
            .display_backend = ov.display_backend orelse self.display_backend,
            .fullscreen_policy = ov.fullscreen_policy orelse self.fullscreen_policy,
            .pointer_lock_policy = ov.pointer_lock_policy orelse self.pointer_lock_policy,
            .shutdown_on_last_window_destroy = ov.shutdown_on_last_window_destroy orelse self.shutdown_on_last_window_destroy,
        };
    }
};

pub const GameFixFlags = CorePolicy;

pub const EngineProfile = struct {
    kind: EngineKind = .generic,
    name: []const u8 = "Generic",
    overrides: PolicyOverrides = .{},
    hooks: GameHooks = .{},
};

pub const GameProfile = struct {
    appid: []const u8 = "",
    name: []const u8 = "",
    engine: EngineKind = .generic,
    status: GameStatus = .in_progress,
    executables: []const []const u8 = &.{},
    overrides: PolicyOverrides = .{},
    hooks: GameHooks = .{},
};
