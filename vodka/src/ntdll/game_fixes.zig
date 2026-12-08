// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka 3-Tier Layered Runtime Router (`Game -> Engine -> Core`).
//
// Architecture:
// - Tier 1 (Universal Core): Standard Win32/NT/DXGI/X11/Wayland/Steamworks ABI
//   implementations with concrete `CorePolicy` defaults and zero game-specific branches.
// - Tier 2 (Engine Modules): Shared engine policies & hooks under `engines/*.zig`
//   (Unity, UE4, UE5, SDL2/LOVE2D, Generic) composed over Core via `PolicyOverrides`.
// - Tier 3 (Per-Game Modules): Isolated files under `games/g<appid>_<slug>.zig`
//   composed over their Engine module via `PolicyOverrides` and routed `GameHooks`.
//   Only the single active game's chain is bound at startup, guaranteeing zero
//   cross-game interference or regressions.

const std = @import("std");
pub const games = @import("games/registry.zig");
pub const engines = @import("engines/registry.zig");
pub const DisplayBackend = games.types.DisplayBackend;
pub const FullscreenPolicy = games.types.FullscreenPolicy;
pub const PointerLockPolicy = games.types.PointerLockPolicy;
pub const GameStatus = games.types.GameStatus;
pub const EngineKind = games.types.EngineKind;
pub const WindowCreateInfo = games.types.WindowCreateInfo;
pub const WindowMessageResult = games.types.WindowMessageResult;
pub const PointerConfineInfo = games.types.PointerConfineInfo;
pub const GameHooks = games.types.GameHooks;
pub const CorePolicy = games.types.CorePolicy;
pub const PolicyOverrides = games.types.PolicyOverrides;
pub const EngineProfile = games.types.EngineProfile;
pub const GameFixFlags = games.types.GameFixFlags;
pub const GameProfile = games.types.GameProfile;

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

var g_active_exe_buf: [256]u8 = @splat(0);
var g_active_exe_len: usize = 0;
var g_active_appid_buf: [64]u8 = @splat(0);
var g_active_appid_len: usize = 0;
var g_active_profile: GameProfile = .{};
var g_active_engine: EngineProfile = .{};
var g_resolved_policy: CorePolicy = .{};
var g_active_hooks: GameHooks = .{};

fn composeHooks(engine_hooks: GameHooks, game_hooks: GameHooks) GameHooks {
    return .{
        .on_process_init = game_hooks.on_process_init orelse engine_hooks.on_process_init,
        .resolve_thunk = game_hooks.resolve_thunk orelse engine_hooks.resolve_thunk,
        .on_window_create = game_hooks.on_window_create orelse engine_hooks.on_window_create,
        .on_window_message = game_hooks.on_window_message orelse engine_hooks.on_window_message,
        .on_cursor_visibility = game_hooks.on_cursor_visibility orelse engine_hooks.on_cursor_visibility,
        .on_pointer_confine = game_hooks.on_pointer_confine orelse engine_hooks.on_pointer_confine,
    };
}

/// Resolves effective runtime policy strictly bottom-up:
///   CorePolicy.defaults |> EngineProfile.overrides |> GameProfile.overrides
pub fn resolvePolicy(engine_prof: EngineProfile, game_prof: GameProfile) CorePolicy {
    const base = CorePolicy{};
    return base.apply(engine_prof.overrides).apply(game_prof.overrides);
}

fn detectEnvAppId() []const u8 {
    if (getenv("PISCO_APPID")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    if (getenv("STEAM_COMPAT_APP_ID")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    if (getenv("SteamAppId")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    return "";
}

fn detectEnvEngine() []const u8 {
    if (getenv("PISCO_ENGINE")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    return "";
}

pub fn bindProfile(profile: GameProfile, exe_basename: []const u8) void {
    g_active_profile = profile;
    g_active_engine = engines.resolve(profile.engine);
    g_resolved_policy = resolvePolicy(g_active_engine, profile);
    g_active_hooks = composeHooks(g_active_engine.hooks, profile.hooks);
    if (g_active_engine.hooks.on_process_init) |eng_init| eng_init(exe_basename);
    if (profile.hooks.on_process_init) |game_init| game_init(exe_basename);
}

pub fn setActiveProcessWithEngine(appid: []const u8, path_or_name: []const u8, engine_hint: []const u8) void {
    const base = if (std.mem.lastIndexOfAny(u8, path_or_name, "/\\")) |sep|
        path_or_name[sep + 1 ..]
    else
        path_or_name;
    const n = @min(base.len, g_active_exe_buf.len - 1);
    if (n > 0) @memcpy(g_active_exe_buf[0..n], base[0..n]);
    g_active_exe_buf[n] = 0;
    g_active_exe_len = n;

    const an = @min(appid.len, g_active_appid_buf.len - 1);
    if (an > 0) @memcpy(g_active_appid_buf[0..an], appid[0..an]);
    g_active_appid_buf[an] = 0;
    g_active_appid_len = an;

    var prof = games.resolve(g_active_appid_buf[0..an], g_active_exe_buf[0..n]);
    if (prof.name.len == 0 and engine_hint.len > 0) {
        prof.engine = engines.parseSlug(engine_hint);
    }
    bindProfile(prof, g_active_exe_buf[0..n]);
}

pub fn setActiveExecutable(path_or_name: []const u8) void {
    setActiveProcessWithEngine(detectEnvAppId(), path_or_name, detectEnvEngine());
}

pub fn activeExecutable() []const u8 {
    return g_active_exe_buf[0..g_active_exe_len];
}

pub fn activeAppId() []const u8 {
    return g_active_appid_buf[0..g_active_appid_len];
}

pub fn activeProfile() GameProfile {
    return g_active_profile;
}

pub fn activeEngine() EngineProfile {
    return g_active_engine;
}

pub fn activePolicy() CorePolicy {
    return g_resolved_policy;
}

pub fn activeFlags() CorePolicy {
    return g_resolved_policy;
}

pub fn activeHooks() GameHooks {
    return g_active_hooks;
}

pub fn resolveThunkOverride(dll_name: []const u8, func_name: []const u8) ?usize {
    if (g_active_profile.hooks.resolve_thunk) |game_fn| {
        if (game_fn(dll_name, func_name)) |addr| return addr;
    }
    if (g_active_engine.hooks.resolve_thunk) |eng_fn| {
        if (eng_fn(dll_name, func_name)) |addr| return addr;
    }
    return null;
}

pub fn onWindowCreate(info: *WindowCreateInfo) void {
    if (g_active_engine.hooks.on_window_create) |eng_fn| eng_fn(info);
    if (g_active_profile.hooks.on_window_create) |game_fn| game_fn(info);
}

pub fn onWindowMessage(hwnd: usize, msg: u32, wparam: usize, lparam: isize) WindowMessageResult {
    if (g_active_profile.hooks.on_window_message) |game_fn| {
        const res = game_fn(hwnd, msg, wparam, lparam);
        if (res.handled) return res;
    }
    if (g_active_engine.hooks.on_window_message) |eng_fn| {
        const res = eng_fn(hwnd, msg, wparam, lparam);
        if (res.handled) return res;
    }
    return .{};
}

pub fn onCursorVisibility(core_visible: bool) bool {
    var vis = core_visible;
    if (g_active_engine.hooks.on_cursor_visibility) |eng_fn| {
        if (eng_fn(vis)) |v| vis = v;
    }
    if (g_active_profile.hooks.on_cursor_visibility) |game_fn| {
        if (game_fn(vis)) |v| vis = v;
    }
    return vis;
}

pub fn onPointerConfine(info: *const PointerConfineInfo) bool {
    if (g_active_profile.hooks.on_pointer_confine) |game_fn| {
        if (game_fn(info)) |v| return v;
    }
    if (g_active_engine.hooks.on_pointer_confine) |eng_fn| {
        if (eng_fn(info)) |v| return v;
    }
    return info.core_decision;
}

pub fn resolveFixesForExecutable(exe_basename: []const u8) CorePolicy {
    const prof = games.resolve("", exe_basename);
    return resolvePolicy(engines.resolve(prof.engine), prof);
}

fn testDummyThunkOverride(dll_name: []const u8, func_name: []const u8) ?usize {
    if (std.ascii.eqlIgnoreCase(dll_name, "user32.dll") and std.mem.eql(u8, func_name, "TestHookedFn")) {
        return 0xDEAD_BEEF;
    }
    return null;
}

fn testForceHideCursor(_: bool) ?bool {
    return false;
}

test "vodka game_fixes enforces Core -> Engine -> Game policy inheritance and zero bleed" {
    setActiveProcessWithEngine("2784470", "Z:\\games\\9 Kings\\9Kings.exe", "");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    try std.testing.expectEqualStrings("9 Kings", activeProfile().name);
    try std.testing.expectEqual(EngineKind.unity, activeProfile().engine);
    try std.testing.expectEqualStrings("Unity", activeEngine().name);
    try std.testing.expectEqual(GameStatus.playable, activeProfile().status);
    try std.testing.expect(resolveThunkOverride("user32.dll", "TestHookedFn") == null);
    try std.testing.expect(onCursorVisibility(true));

    const drg_by_appid = games.resolve("548430", "Launcher.exe");
    try std.testing.expectEqualStrings("Deep Rock Galactic", drg_by_appid.name);
    try std.testing.expectEqual(EngineKind.ue4, drg_by_appid.engine);

    const drg_by_exe = games.resolve("", "FSD-Win64-Shipping.exe");
    try std.testing.expectEqualStrings("Deep Rock Galactic", drg_by_exe.name);

    // Unregistered UE4 title with PISCO_ENGINE=ue4 inherits UE4 engine policy cleanly
    setActiveProcessWithEngine("1304930", "TOTClient-Win64-Shipping.exe", "ue4");
    try std.testing.expectEqual(EngineKind.ue4, activeEngine().kind);
    try std.testing.expectEqual(PointerLockPolicy.smart_fps_confinement, activePolicy().pointer_lock_policy);

    // Bind a synthetic per-game profile with overrides + direct hooks and verify isolation
    bindProfile(.{
        .appid = "9999998",
        .name = "SyntheticHookTitle",
        .engine = .ue4,
        .overrides = .{ .pointer_lock_policy = .disabled, .conservative_affinity = true },
        .hooks = .{
            .resolve_thunk = testDummyThunkOverride,
            .on_cursor_visibility = testForceHideCursor,
        },
    }, "Synthetic.exe");
    try std.testing.expectEqual(PointerLockPolicy.disabled, activePolicy().pointer_lock_policy);
    try std.testing.expect(activePolicy().conservative_affinity);
    try std.testing.expectEqual(@as(?usize, 0xDEAD_BEEF), resolveThunkOverride("user32.dll", "TestHookedFn"));
    try std.testing.expect(!onCursorVisibility(true));

    // Re-binding 9 Kings completely clears the synthetic game's overrides & hooks
    setActiveProcessWithEngine("2784470", "9Kings.exe", "");
    try std.testing.expectEqual(PointerLockPolicy.smart_fps_confinement, activePolicy().pointer_lock_policy);
    try std.testing.expect(!activePolicy().conservative_affinity);
    try std.testing.expect(resolveThunkOverride("user32.dll", "TestHookedFn") == null);
    try std.testing.expect(onCursorVisibility(true));

    const other = games.resolve("9999999", "UnrelatedGame.exe");
    try std.testing.expectEqualStrings("", other.name);
    try std.testing.expectEqual(EngineKind.generic, other.engine);
}
