# Vodka 3-Tier Compatibility & Direct-Hook (`GameHooks`) Architecture

Vodka uses a **3-Tier Core + Engine + Direct-Hook (`GameHooks`) Architecture** to isolate title-specific compatibility workarounds without cluttering universal Windows/NT/Win32 core subsystems or risking cross-game regressions.

---

## 1. The 3-Tier Architecture

```text
+-------------------------------------------------------------------------+
| Tier 3: Isolated Per-Game Modules (`vodka/src/ntdll/games/`)            |
|   - One file per title: `g<appid>_<slug>.zig`                           |
|   - Registered in `vodka/src/ntdll/games/registry.zig` (`all_profiles`) |
|   - Declares `GameProfile` (metadata, `GameFixFlags`, `GameHooks`)      |
+------------------------------------+------------------------------------+
                                     | composed over (per-game wins)
+------------------------------------v------------------------------------+
| Tier 2: Engine Modules (`vodka/src/ntdll/engines/`)                     |
|   - Reusable bundles: `generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, |
|     `sdl_love.zig`                                                      |
|   - Resolved by `EngineKind` via `vodka/src/ntdll/engines/registry.zig` |
|   - Declares `EngineProfile` (`kind`, `name`, `GameHooks`)              |
+------------------------------------+------------------------------------+
                                     | bound at process startup via
                                     | `vodka/src/ntdll/game_fixes.zig`
+------------------------------------v------------------------------------+
| Tier 1: Universal Core (`vodka/src/ntdll/`)                             |
|   - Standard Win32 / NT / PE loader / X11 / Wayland / Vulkan WSI ABI    |
|   - Zero game-specific `if (is_game_x)` branches                        |
|   - Invokes direct hook seams (`loader.zig`, `gui_thunks.zig`, `main`)  |
+-------------------------------------------------------------------------+
```

### Tier Breakdown

| Tier | Location | Responsibility |
| :--- | :--- | :--- |
| **Tier 1 — Universal Core** | `vodka/src/ntdll/` (`main.zig`, `loader.zig`, `gui_thunks.zig`, `user32/`, `host/`, etc.) | Standard Windows/NT/Win32/WSI behavior with concrete `CorePolicy` defaults that benefits every application. Contains **zero** title-specific branches; calls into `game_fixes.zig` only at well-defined hook seams. |
| **Tier 2 — Engine Modules** | `vodka/src/ntdll/engines/` (`registry.zig`, `generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`) | Shared compatibility `PolicyOverrides` and hooks scoped to a game engine (`EngineKind`: `.unity`, `.ue4`, `.ue5`, `.sdl_love`, `.source`, `.custom`, `.generic`; also selectable via `PISCO_ENGINE`). Automatically composed underneath any game profile targeting that engine. |
| **Tier 3 — Isolated Per-Game Modules** | `vodka/src/ntdll/games/` (`types.zig`, `registry.zig`, `g<appid>_<slug>.zig`) | Title-specific metadata, optional `PolicyOverrides` (`CorePolicy |> Engine.overrides |> Game.overrides`), and optional `GameHooks` function pointers. Current profiles include `g2784470_9kings.zig` (9 Kings, Unity, `.playable`), `g2379780_balatro.zig` (Balatro, SDL2/LOVE2D, `.playable`), `g548430_drg.zig` (Deep Rock Galactic, UE4, `.in_progress`), and `g739630_phasmophobia.zig` (Phasmophobia, Unity 6, `.in_progress`). |

---

## 2. Profile Resolution & Process Startup Binding

At process startup, `vodka/src/ntdll/main.zig` calls `game_fixes.setActiveExecutable(path_or_name)`:

1. **Executable, AppID & Engine Extraction**: Strips the directory prefix to obtain the executable basename, detects the active Steam AppID from the environment in priority order (`PISCO_APPID`, then `STEAM_COMPAT_APP_ID`, then `SteamAppId`), and reads the optional `PISCO_ENGINE` slug exported by Pisco.
2. **Profile Resolution (`games/registry.zig`)**: `games.resolve(appid, exe_basename)` matches `all_profiles` by exact `appid` first, falling back to a case-insensitive match against each profile's `executables` list. Unmatched executables inherit the Tier 2 engine profile indicated by `PISCO_ENGINE` when set (otherwise `.generic`), with all hooks `null`.
3. **Layered Policy & Hook Composition (`game_fixes.zig`)**: `bindProfile(profile, exe_basename)` resolves the matching `EngineProfile` via `engines.resolve(profile.engine)`, computes `CorePolicy |> Engine.overrides |> Game.overrides`, composes the active hook table via `composeHooks(g_active_engine.hooks, profile.hooks)`, and invokes `on_process_init(exe_basename)` if bound.

---

## 3. Core Hook Seams (`GameHooks`) & Composition Precedence

Shared types live in `vodka/src/ntdll/games/types.zig` and are re-exported by `vodka/src/ntdll/game_fixes.zig`.

### `GameHooks` VTable

```zig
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
```

Supporting types:
- `WindowCreateInfo`: `{ class_name, title, ex_style, style, x, y, width, height, wndproc }`
- `WindowMessageResult`: `{ handled: bool = false, result: isize = 0 }`
- `PointerConfineInfo`: `{ app_active, cursor_visible, clip_active, clip_width, clip_height, raw_mouse_registered, raw_mouse_nolegacy, active_warp_loop, core_decision }`
- `CorePolicy` (alias `GameFixFlags`) & `PolicyOverrides` (`?T = null`, layered via `CorePolicy |> Engine.overrides |> Game.overrides`): `{ conservative_affinity, prefer_windowed_fallback, display_backend: DisplayBackend, fullscreen_policy: FullscreenPolicy, pointer_lock_policy: PointerLockPolicy }`

### Direct Core Wiring & Precedence

Every hook defaults to `null`. When a hook is `null`, dispatch reduces to a single null-pointer check with **zero heap allocation and zero runtime overhead**.

| Hook Seam | Dispatcher in `game_fixes.zig` | Core Call Site | Composition / Precedence |
| :--- | :--- | :--- | :--- |
| `on_process_init` | `bindProfile` | `vodka/src/ntdll/main.zig` (`setActiveExecutable`) | `game.on_process_init orelse engine.on_process_init` (per-game replaces engine). |
| `resolve_thunk` | `resolveThunkOverride` | `vodka/src/ntdll/loader.zig` (`ModuleLoader.getProcAddress` & `ModuleLoader.resolveSingleImport`) | Per-game runs first; if it returns non-null, that address wins immediately. Otherwise falls back to engine, then Core resolution. |
| `on_window_create` | `onWindowCreate` | `vodka/src/ntdll/gui_thunks.zig` (`createWindowInternal`) | Engine runs first, then per-game, so per-game mutations to `*WindowCreateInfo` have final authority. |
| `on_window_message` | `onWindowMessage` | `vodka/src/ntdll/gui_thunks.zig` (`thunkDispatchMessageW`) | Per-game runs first (short-circuits if `handled == true`), then engine (short-circuits if `handled == true`), otherwise Core invokes `wndproc`. |
| `on_cursor_visibility` | `onCursorVisibility` | `vodka/src/ntdll/gui_thunks.zig` (`isCursorVisible`) | Engine runs first (updating visibility if non-null), then per-game (updating visibility if non-null so per-game takes final precedence). |
| `on_pointer_confine` | `onPointerConfine` | `vodka/src/ntdll/gui_thunks.zig` (pointer lock/confinement evaluation) | Per-game checked first (if non-null, wins immediately), then engine (if non-null), otherwise Core `pointer_lock_policy` decision (`info.core_decision`). |

In addition, declarative `CorePolicy` / `GameFixFlags` (`display_backend`, `fullscreen_policy`, and `pointer_lock_policy`) are queried via `game_fixes.activePolicy()` / `game_fixes.activeFlags()` in `vodka/src/ntdll/gui_thunks.zig`.

---

## 4. Zero Cross-Game Bleed Guarantee

- **Single Active Binding**: Only the resolved `GameProfile` and its corresponding `EngineProfile` are bound in process state (`g_active_profile`, `g_active_engine`, `g_active_hooks`). Unrelated titles' modules are never invoked.
- **No Global Mutation Across Profiles**: Re-binding a profile replaces all active hooks cleanly; hooks from one game can never leak into another. This invariant is verified directly by the unit test in `vodka/src/ntdll/game_fixes.zig` (`zig build test`).
- **Strict Per-DLL Symbol & Ordinal Domain Isolation (`dll_domain.zig`, `dll_dispatch.zig`, `loader.zig`)**: `loader.zig` resolves Windows API Sets (`api-ms-win-*`, `ext-ms-win-*`) via `dll_domain.mapApiSetDll`, classifies requested DLLs via `dll_domain.classifyDll` into explicit `DllDomain` boundaries (`.ntdll`, `.kernel_advapi_sys`, `.user_imm_uia`, `.gdi_dwm`, `.ole_com_shell`, `.crt`, `.winsock_net`, `.audio_mm`, `.xinput_hid`, `.opengl32`, `.vulkan`, `.dxgi_d3d`, or `.unknown`), and routes `resolveDllExport` / `resolveDllOrdinal` exclusively within the owning domain. Non-system and game-local PE DLLs (`.unknown`, e.g. `love.dll`, `SDL2.dll`, `UnityPlayer.dll`, `GameAssembly.dll`, `fmodstudio.dll`) resolve strictly against their own PE export tables and never bind to builtin Win32/NT/CRT thunks.
- **Explicit `WindowLifecycle`, Cursor & `PresentationMode` Separation (`user32/lifecycle.zig`, `user32/cursor.zig`, `user32/types.zig`, `user32/msg_queue.zig`)**:
  - `WindowLifecycle` tracks `empty -> created -> shown -> surface_bound -> presented -> hidden -> destroyed` alongside `WindowRole` (`.message_only`, `.helper_probe`, `.interactive`). `isInteractivePrimary()` remains true across `ShowWindow(SW_HIDE) -> DestroyWindow` on a presented primary window so process shutdown wakes worker threads blocked in per-thread 256-slot futex message queues (`user32/msg_queue.zig`), while `HWND_MESSAGE` windows, tiny probe windows (`< 64x64`), and hidden helper windows never trigger premature shutdown.
  - `PresentationMode` separates `.swapchain_scaled` (DXGI/Vulkan via Bitters — preserves logical client rects and proportionally scales pointer coordinates) from `.opengl_drawable` (WGL/GLX — syncs real X11/XWayland pixel geometry via synchronous `WM_WINDOWPOSCHANGED` + `WM_SIZE` and 1:1 pointer coordinates).
- **Single Source of Truth & Neutral Thunk Modules (`contracts_test.zig`)**: Every Win32/NT/CRT/WGL/GDI/input thunk lives in its canonical neutral subsystem module (`win32_base_thunks.zig`, `win32_user_io_thunks.zig`, `ucrt_sys_thunks.zig`, `msvcp_win32_thunks.zig`, `win32_legacy_crt_thunks.zig`, `win32_deep_thunks.zig`, `crt_win32_thunks.zig`, `dxgi_crt_thunks.zig`, `gui_thunks.zig`, `gl_thunks.zig`, `net_input_thunks.zig`, `os_thunks.zig`, etc.) with zero shadowed duplicates. `vodka/src/ntdll/contracts_test.zig` locks down Win32/NT call-sequence replay (`ShowWindow(SW_HIDE) -> DestroyWindow` exit, `.opengl_drawable` vs `.swapchain_scaled` isolation, generic `C:\users\steamuser\` AppData resolution, LuaJIT `%.14g` formatting) and frozen game profile flags.
- **Clean Core**: Because `loader.zig` and `gui_thunks.zig` call only the generic seams in `game_fixes.zig`, adding or removing a title workaround requires zero edits to core runtime logic.

---

## 5. Staging-to-Core Promotion Workflow

The 3-tier layout provides a safe pipeline for maturing fixes without regressing verified playable titles:

1. **Stage in Tier 3 (`games/g<appid>_<slug>.zig`)**: When bringing up or debugging a title, implement experimental thunks, message filters, or window overrides strictly inside that title's `GameHooks`. Verified playable titles remain completely untouched.
2. **Generalize to Tier 2 (`engines/<engine>.zig`)**: If a workaround proves necessary across multiple titles using the same engine (e.g., Unity, UE4, UE5, or SDL2 / LOVE2D), move the hook into the engine module so every title on that engine inherits it automatically while still allowing per-game overrides.
3. **Promote to Tier 1 (Universal Core)**: Once root-caused to standard Windows/NT/Win32 ABI behavior and validated against existing playable titles and `zig build test`, promote the fix into Core (`loader.zig`, `gui_thunks.zig`, etc.) and remove the temporary hook from Tier 2/3.

---

## 6. Example: Adding a Per-Game Module with a Direct Hook

1. Create `vodka/src/ntdll/games/g123456_example.zig`:

```zig
// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");
const types = @import("types.zig");

fn onWindowCreate(info: *types.WindowCreateInfo) void {
    // Example: clamp an invalid zero-sized startup window for this title only.
    if (info.width <= 0 or info.height <= 0) {
        info.width = 1280;
        info.height = 720;
    }
}

fn onCursorVisibility(core_visible: bool) ?bool {
    // Return `null` to keep Core's decision, or `true`/`false` to override.
    return core_visible;
}

pub const profile = types.GameProfile{
    .appid = "123456",
    .name = "Example Title",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{"ExampleGame-Win64-Shipping.exe"},
    .overrides = .{
        .display_backend = .auto,
        .fullscreen_policy = .auto,
    },
    .hooks = .{
        .on_window_create = onWindowCreate,
        .on_cursor_visibility = onCursorVisibility,
    },
};
```

2. Register it in `vodka/src/ntdll/games/registry.zig`:

```zig
const g123456_example = @import("g123456_example.zig");

pub const all_profiles = [_]types.GameProfile{
    g2784470_9kings.profile,
    g548430_drg.profile,
    g123456_example.profile,
};
```

3. Verify isolation and compilation with `zig build test`.
