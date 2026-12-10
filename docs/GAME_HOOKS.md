# Vodka 3-Tier Compatibility & Direct-Hook (`GameHooks`) Architecture

Vodka uses a **3-Tier Core + Engine + Direct-Hook (`GameHooks`) Architecture** to isolate title-specific compatibility workarounds without cluttering universal Windows/NT/Win32 core subsystems or risking cross-game regressions.

---

## 1. The 3-Tier Architecture

```text
+-------------------------------------------------------------------------+
| Tier 3: Isolated Per-Game Modules (`vodka/src/ntdll/games/`)            |
|   - One file per title: `g<appid>_<slug>.hln`                           |
|   - Registered in `vodka/src/ntdll/games/registry.hln` (`profile_at`)   |
|   - Declares `GameProfile` (metadata, `PolicyOverrides`, `GameHooks`)   |
+------------------------------------+------------------------------------+
                                     | composed over (per-game wins)
+------------------------------------v------------------------------------+
| Tier 2: Engine Modules (`vodka/src/ntdll/engines/`)                     |
|   - Reusable bundles: `generic.hln`, `unity.hln`, `ue4.hln`, `ue5.hln`, |
|     `sdl_love.hln`                                                      |
|   - Resolved by `EngineKind` via `vodka/src/ntdll/engines/registry.hln` |
|   - Declares `EngineProfile` (`kind`, `name`, `overrides`, `hooks`)     |
+------------------------------------+------------------------------------+
                                     | bound at process startup via
                                     | `vodka/src/ntdll/game_fixes.hln`
+------------------------------------v------------------------------------+
| Tier 1: Universal Core (`vodka/src/ntdll/`)                             |
|   - Standard Win32 / NT / PE loader / X11 / Wayland / Vulkan WSI ABI    |
|   - Zero game-specific branches                                         |
|   - Invokes hook seams (`loader.hln`, `gui_thunks.hln`, `unixlib.hln`)  |
+-------------------------------------------------------------------------+
```

### Tier Breakdown

| Tier | Location | Responsibility |
| :--- | :--- | :--- |
| **Tier 1 — Universal Core** | `vodka/src/ntdll/` (`unixlib.hln`, `main.hln`, `loader.hln`, `gui_thunks.hln`, `user32/`, `host/`, etc.) | Standard Windows/NT/Win32/WSI behavior with concrete `CorePolicy` defaults that benefit every application. Contains **zero** title-specific branches; calls into `game_fixes.hln` only at well-defined hook seams. |
| **Tier 2 — Engine Modules** | `vodka/src/ntdll/engines/` (`registry.hln`, `generic.hln`, `unity.hln`, `ue4.hln`, `ue5.hln`, `sdl_love.hln`) | Shared compatibility `PolicyOverrides` and hooks scoped to a game engine (`EngineKind`: `generic`, `unity`, `ue4`, `ue5`, `sdl_love`, `source`, `custom`; also selectable via `PISCO_ENGINE`). Automatically composed underneath any game profile targeting that engine. |
| **Tier 3 — Isolated Per-Game Modules** | `vodka/src/ntdll/games/` (`types.hln`, `registry.hln`, `g<appid>_<slug>.hln`) | Title-specific metadata, optional `PolicyOverrides` (`CorePolicy \|> Engine.overrides \|> Game.overrides`), and optional `GameHooks` function pointers. Current profiles include `g2784470_9kings.hln` (9 Kings, Unity, `GameStatus.playable`), `g2379780_balatro.hln` (Balatro, SDL2/LOVE2D, `GameStatus.playable`), `g548430_drg.hln` (Deep Rock Galactic, UE4, `GameStatus.in_progress`), `g739630_phasmophobia.hln` (Phasmophobia, Unity, `GameStatus.in_progress`), and `g374320_ds3.hln` (DARK SOULS III, Generic, `GameStatus.in_progress`). |

---

## 2. Profile Resolution & Process Startup Binding

At process startup, `vodka/src/ntdll/unixlib.hln` (`vodka_main`) and `vodka/src/ntdll/main.hln` (`main_c` in `vodka-pe`) call `game_fixes.set_active_executable(path_or_name)`:

1. **Executable, AppID & Engine Extraction**: Strips the directory prefix to obtain the executable basename, detects the active Steam AppID from the environment in priority order (`PISCO_APPID`, then `STEAM_COMPAT_APP_ID`, then `SteamAppId`), and reads the optional `PISCO_ENGINE` slug exported by Pisco.
2. **Profile Resolution (`games/registry.hln`)**: `games.resolve(app_span, exe_span)` scans `profile_at(0..profile_count)` by exact `appid` first, falling back to a case-insensitive match against each profile's `exe0` and `exe1` strings. Unmatched executables fall back to `default_game_profile()` with `engine` overridden by `PISCO_ENGINE` when set (otherwise `EngineKind.generic`), with all hooks `nil`.
3. **Layered Policy & Hook Composition (`game_fixes.hln`)**: `bind_profile(profile, exe_basename)` resolves the matching `EngineProfile` via `engines.resolve(profile.engine)`, computes `CorePolicy {} |> EngineProfile.overrides |> GameProfile.overrides` via `resolve_policy`, composes the active hook table via `compose_hooks(g_active_engine.hooks, profile.hooks)`, and invokes `on_process_init(exe_basename)` for the engine (if set) and game (if set).

---

## 3. Core Hook Seams (`GameHooks`) & Composition Precedence

Shared types live in `vodka/src/ntdll/games/types.hln`.

### `GameHooks` VTable

```ruby
# Direct Core Hook VTable routed exclusively for the active game/engine at launch.
# Every hook defaults to `nil` (zero overhead, zero cross-game interference).
# Hook signatures stored as Ptr[Void]?:
#   on_process_init:      @[nogc] Fn(u.ByteSpan) -> Void
#   resolve_thunk:        @[nogc] Fn(u.ByteSpan, u.ByteSpan) -> Usize?
#   on_window_create:     @[nogc] Fn(Ptr[WindowCreateInfo]) -> Void
#   on_window_message:    @[nogc] Fn(Usize, U32, Usize, Isize) -> WindowMessageResult
#   on_cursor_visibility: @[nogc] Fn(Bool) -> Bool?
#   on_pointer_confine:   @[nogc] Fn(Ptr[PointerConfineInfo]) -> Bool?
struct GameHooks
  on_process_init: Ptr[Void]?
  resolve_thunk: Ptr[Void]?
  on_window_create: Ptr[Void]?
  on_window_message: Ptr[Void]?
  on_cursor_visibility: Ptr[Void]?
  on_pointer_confine: Ptr[Void]?
end
```

Supporting types in `vodka/src/ntdll/games/types.hln`:
- `WindowCreateInfo`: `{ class_name: u.ByteSpan, title: u.ByteSpan, ex_style: U32, style: U32, x: I32, y: I32, width: I32, height: I32, wndproc: Usize }`
- `WindowMessageResult`: `{ handled: Bool, result: Isize }`
- `PointerConfineInfo`: `{ app_active: Bool, cursor_visible: Bool, clip_active: Bool, clip_width: I32, clip_height: I32, raw_mouse_registered: Bool, raw_mouse_nolegacy: Bool, active_warp_loop: Bool, core_decision: Bool }`
- `CorePolicy` & `PolicyOverrides` (layered via `CorePolicy {}` -> `.apply(engine_prof.overrides)` -> `.apply(game_prof.overrides)`): `{ conservative_affinity: Bool, prefer_windowed_fallback: Bool, display_backend: DisplayBackend, fullscreen_policy: FullscreenPolicy, pointer_lock_policy: PointerLockPolicy, shutdown_on_last_window_destroy: Bool }`

### Direct Core Wiring & Precedence

Every hook field defaults to `nil`. When a hook is `nil`, dispatch reduces to a `!= nil` check with **zero heap allocation and zero runtime overhead**.

| Hook Seam | Dispatcher in `game_fixes.hln` | Core Call Site | Composition / Precedence |
| :--- | :--- | :--- | :--- |
| `on_process_init` | `bind_profile` | `vodka/src/ntdll/unixlib.hln` (`vodka_main`) & `vodka/src/ntdll/main.hln` (`main_c`) via `set_active_executable` | Engine `on_process_init` runs first (if non-nil), then game `on_process_init` (if non-nil). |
| `resolve_thunk` | `resolve_thunk_override` | `vodka/src/ntdll/loader.hln` (`ModuleLoader.get_proc_address` & `ModuleLoader.resolve_single_import`) | Game runs first; if non-nil, that address wins immediately. Otherwise falls back to engine, then Core resolution. |
| `on_window_create` | `on_window_create` | `vodka/src/ntdll/gui_thunks.hln` (`create_window_internal`) | Engine runs first, then game, so per-game mutations to `Ptr[WindowCreateInfo]` have final authority. |
| `on_window_message` | `on_window_message` | `vodka/src/ntdll/gui_thunks.hln` (`thunk_dispatch_message_w`) | Game runs first (short-circuits if `handled == true`), then engine (short-circuits if `handled == true`), otherwise Core invokes `call_wndproc`. |
| `on_cursor_visibility` | `on_cursor_visibility` | `vodka/src/ntdll/gui_thunks.hln` (`is_cursor_visible`) | Engine runs first (updating visibility if non-nil), then game (updating visibility if non-nil so per-game takes final precedence). |
| `on_pointer_confine` | `on_pointer_confine` | `vodka/src/ntdll/gui_thunks.hln` (`should_confine_pointer`) | Game checked first (if non-nil, wins immediately), then engine (if non-nil), otherwise Core `pointer_lock_policy` decision (`info.core_decision`). |

Declarative `CorePolicy` fields (`display_backend`, `fullscreen_policy`, `pointer_lock_policy`, and `shutdown_on_last_window_destroy`) are queried via `game_fixes.active_policy()` and `game_fixes.active_flags()` in `vodka/src/ntdll/gui_thunks.hln`.

---

## 4. Zero Cross-Game Bleed Guarantee

- **Single Active Binding**: Only the resolved `GameProfile` and its corresponding `EngineProfile` are bound in process state (`g_active_profile`, `g_active_engine`, `g_active_hooks`). Unrelated titles' modules are never invoked.
- **No Global Mutation Across Profiles**: Re-binding a profile replaces all active hooks and policies cleanly; hooks from one game can never leak into another. This invariant is verified by `vodka/src/ntdll/games_engines_test.hln` (`./build.sh test`).
- **Strict Per-DLL Symbol & Ordinal Domain Isolation (`dll_domain.hln`, `dll_dispatch.hln`, `loader.hln`)**: `loader.hln` resolves Windows API Sets (`api-ms-win-*`, `ext-ms-win-*`) via `map_api_set_dll`, classifies requested DLLs via `dll_domain.classify_dll` into explicit `DllDomain` boundaries (`ntdll`, `kernel_advapi_sys`, `user_imm_uia`, `gdi_dwm`, `ole_com_shell`, `crt`, `winsock_net`, `audio_mm`, `xinput_hid`, `opengl32`, `vulkan`, `dxgi_d3d`, or `unknown`), and routes `resolve_dll_export` / `resolve_dll_ordinal` exclusively within the owning domain. Non-system and game-local PE DLLs (`DllDomain.unknown`, e.g. `love.dll`, `SDL2.dll`, `UnityPlayer.dll`, `GameAssembly.dll`, `fmodstudio.dll`) resolve strictly against their own PE export tables and never bind to builtin Win32/NT/CRT thunks.
- **Explicit `WindowLifecycle`, Cursor & `PresentationMode` Separation (`user32/lifecycle.hln`, `user32/cursor.hln`, `user32/types.hln`, `user32/msg_queue.hln`)**:
  - `WindowLifecycle` tracks `empty -> created -> shown -> surface_bound -> presented -> hidden -> destroyed` alongside `WindowRole` (`message_only`, `helper_probe`, `interactive`). `is_interactive_primary()` remains true across `ShowWindow(SW_HIDE) -> DestroyWindow` on a presented primary window so process shutdown wakes worker threads blocked in per-thread 1024-slot futex message queues (`user32/msg_queue.hln`), while `HWND_MESSAGE` windows, tiny probe windows (`< 64x64`), and hidden helper windows never trigger premature shutdown.
  - `PresentationMode` separates `swapchain_scaled` (DXGI/Vulkan via Bitters — preserves logical client rects and proportionally scales pointer coordinates) from `opengl_drawable` (WGL/GLX — syncs real X11/XWayland pixel geometry via synchronous `WM_WINDOWPOSCHANGED` + `WM_SIZE` and 1:1 pointer coordinates).
- **Single Source of Truth & Neutral Thunk Modules (`contracts_test.hln`)**: Every Win32/NT/CRT/WGL/GDI/input thunk lives in its canonical neutral subsystem module (`win32_base_thunks.hln`, `win32_user_io_thunks.hln`, `ucrt_sys_thunks.hln`, `ucrt/fs_stdio_time.hln`, `ucrt/math_conv.hln`, `ucrt/ue5_win32.hln`, `msvcp_win32_thunks.hln`, `win32_legacy_crt_thunks.hln`, `win32_deep_thunks.hln`, `crt_win32_thunks.hln`, `dxgi_crt_thunks.hln`, `gui_thunks.hln`, `gl_thunks.hln`, `net_input_thunks.hln`, `os_thunks.hln`, etc.) with zero shadowed duplicates. `vodka/src/ntdll/contracts_test.hln` locks down Win32/NT call-sequence replay (`ShowWindow(SW_HIDE) -> DestroyWindow` exit, `opengl_drawable` vs `swapchain_scaled` isolation, generic `C:\users\steamuser\` AppData resolution, LuaJIT `%.14g` formatting) and frozen game profile flags.
- **Clean Core**: Because `loader.hln` and `gui_thunks.hln` call only the generic seams in `game_fixes.hln`, adding or removing a title workaround requires zero edits to core runtime logic.

---

## 5. Staging-to-Core Promotion Workflow

The 3-tier layout provides a safe pipeline for maturing fixes without regressing verified playable titles:

1. **Stage in Tier 3 (`games/g<appid>_<slug>.hln`)**: When bringing up or debugging a title, implement experimental thunks, message filters, or window overrides strictly inside that title's `GameHooks`. Verified playable titles remain untouched.
2. **Generalize to Tier 2 (`engines/<engine>.hln`)**: If a workaround proves necessary across multiple titles using the same engine (e.g., Unity, UE4, UE5, or SDL2 / LOVE2D), move the hook into the engine module so every title on that engine inherits it automatically while still allowing per-game overrides.
3. **Promote to Tier 1 (Universal Core)**: Once root-caused to standard Windows/NT/Win32 ABI behavior and validated against existing playable titles and `./build.sh test`, promote the fix into Core (`loader.hln`, `gui_thunks.hln`, etc.) and remove the temporary hook from Tier 2/3.

---

## 6. Example: Adding a Per-Game Module with a Direct Hook

1. Create `vodka/src/ntdll/games/g123456_example.hln`:

```ruby
# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2026 buntatoes

import "ntdll/games/types" as t

@[nogc]
def on_window_create(info: Ptr[t.WindowCreateInfo]) -> Void
  # Example: clamp an invalid zero-sized startup window for this title only.
  if info.width <= 0 or info.height <= 0
    info.width = 1280
    info.height = 720
  end
end

@[nogc]
def on_cursor_visibility(core_visible: Bool) -> Bool?
  # Return `nil` to keep Core's decision, or `true`/`false` to override.
  core_visible
end

@[nogc]
def profile() -> t.GameProfile
  t.GameProfile {
    appid: "123456",
    name: "Example Title",
    engine: t.EngineKind.ue4,
    status: t.GameStatus.in_progress,
    exe0: "ExampleGame-Win64-Shipping.exe",
    exe1: "",
    overrides: t.PolicyOverrides {
      display_backend: t.DisplayBackend.auto,
      fullscreen_policy: t.FullscreenPolicy.auto
    },
    hooks: t.GameHooks {
      on_window_create: bitcast[Ptr[Void]?](&on_window_create),
      on_cursor_visibility: bitcast[Ptr[Void]?](&on_cursor_visibility)
    }
  }
end
```

2. Register it in `vodka/src/ntdll/games/registry.hln` and add `vodka/src/ntdll/games/g123456_example.hln` to `ntdll_core_deps()` in `vodka/build/specs.hln`:

```ruby
import "ntdll/games/g123456_example" as g123456_example

const profile_count: Usize = 6

@[nogc]
def profile_at(idx: Usize) -> types.GameProfile
  match idx
    when 0
      g2784470_9kings.profile()
    # ...
    when 5
      g123456_example.profile()
    else
      types.default_game_profile()
  end
end
```

3. Verify isolation and compilation with `./build.sh test`.
