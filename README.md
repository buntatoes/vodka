<p align="center">
  <img src="assets/vodka-logo.png" alt="Vodka Logo" width="140" />
</p>

<h1 align="center">Vodka</h1>

<p align="center">
  A standalone Windows compatibility runtime built from scratch in <strong>Zig</strong> and <strong>inline assembly</strong> for Linux and <a href="https://github.com/buntatoes/pisco">Pisco</a>.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="assets/badges/license-apache2.svg" /></a>
  <img alt="Language: Zig" src="assets/badges/language-zig.svg" />
  <img alt="API: Vulkan 1.4" src="assets/badges/api-vulkan14.svg" />
  <img alt="Modules: 729" src="assets/badges/modules-729.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** I am currently in college for Computer Science and learning programming, with an understanding of the core concepts behind low-level languages and other programming languages. I personally designed this project and bounced ideas off of AI (Google Gemini / Antigravity), which assisted in its development.

> [!CAUTION]
> **Anti-Cheat & Online Multiplayer Games — Use at Your Own Risk:**
> Vodka is an experimental, standalone Windows compatibility runtime built from scratch and under active development. While Vodka is designed strictly as a non-invasive compatibility layer (with zero memory tampering, code injection, or anti-cheat bypassing), **running online multiplayer games protected by anti-cheat systems (such as VAC, Easy Anti-Cheat, BattlEye, Warframe's anti-cheat, or other kernel/user-mode anti-cheat software) through Vodka or Pisco is strictly at your own risk.** Game publishers and anti-cheat operators control their own detection policies and may flag, kick, or permanently ban accounts using unofficial or custom compatibility runtimes. Do not test experimental builds on primary accounts you cannot afford to lose.

## Overview

**Vodka** is a standalone Windows compatibility runtime built from scratch in **Zig** and **inline assembly** under the **Apache License 2.0**. Every subsystem — freestanding Linux ELF preloaders (`vodka-preloader`, `vodka64-preloader`), NT kernel daemon (`vodkaserver`), prefix bootstrapper (`vodkaboot`), path translator (`vodkapath`), dual X11/XWayland (default for Steam Overlay `LD_PRELOAD`) + opt-in native Wayland display backends (with native X11/Wayland cursor shapes, `.cur` bitmask decoding, and pointer confinement), Vulkan 1.4 GPU & WSI bridge, PE-to-Unix host module bridge (`unix_bridge.zig`), async ring-buffered PipeWire/ALSA WASAPI audio engine, WinSock2 & XInput layer, x86_64 SEH/VEH signal-recovery engine, recursive PE64 & hardware `CS=0x23` PE32 (WoW64) loader, 731 cross-compiled Windows PE DLLs, and native developer utilities (`vodka-dev`, `vodka-dbg`, `vodka-triple`, etc.) — is original Vodka code with zero external C/LGPL runtime dependencies.

> [!NOTE]
> Vodka is an active early-stage (`0.1`) runtime. Core PE64 and 32-bit WoW64 execution, NT syscalls, SEH/VEH, Vulkan 1.4 rendering, Win32 windowing & cursor/pointer confinement (X11/XWayland default; opt-in native Wayland via `PROTON_ENABLE_WAYLAND=1`, `VODKA_FORCE_WAYLAND=1`, or automatically under `GAMESCOPE_WAYLAND_DISPLAY`), WinSock2, and async ring-buffered PipeWire/ALSA WASAPI audio are live-verified, while deep compatibility across commercial games and higher-level Windows subsystems continues to be expanded. Vodka enforces strict per-DLL domain dispatch (`dll_domain.zig`, `dll_dispatch.zig`), explicit `WindowLifecycle` / `PresentationMode` / cursor separation (`user32/`), neutral Win32/CRT thunk modules, `contracts_test.zig` regression checks, and a **3-Tier Layered Compatibility & Direct-Hook (`GameHooks`) Architecture** (`CorePolicy |> Engine.overrides |> Game.overrides`): universal Windows/NT/Win32 fixes live in Tier 1 core subsystems, reusable engine policies/hooks live under `vodka/src/ntdll/engines/` (`generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`, also selectable via `PISCO_ENGINE`), and title-specific profiles/hooks are strictly isolated under `vodka/src/ntdll/games/` (composed and bound at startup via `vodka/src/ntdll/game_fixes.zig`). See [docs/GAME_HOOKS.md](docs/GAME_HOOKS.md) for details, and [docs/INLINED_SUBSYSTEMS.md](docs/INLINED_SUBSYSTEMS.md) for Vodka's planned/in-progress **Ouzo** (gamepad launcher UI helper) and **Pumpkin** (multi-arch Unicode/ICU runtime) namespaces.

## Quick Start

Requires **Zig 0.17.1+**:

```sh
# Build host Linux x86_64 binaries, Win64/WoW64 (x86_64, i386) PE DLLs, and utilities
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true

# Optional build flags:
#   -Dmulti-arch=false       Skip cross-arch loader/preloader targets
#   -Dwith-pe-dlls=false     Skip cross-compiling Windows PE DLLs
#   -Ddll-set=core|gaming|full  Select Windows PE DLL tier (default: full)

# Run all unit tests
zig build test

# Initialize a Vodka prefix and run a Windows executable
VODKAPREFIX=~/.vodka ./zig-out/bin/vodka vodkaboot
VODKAPREFIX=~/.vodka ./zig-out/bin/vodka hostname.exe
```

See [VODKA.md](VODKA.md) for architecture details, `VODKADLLOVERRIDES` rules, build artifact layout, and technical documentation.

## Ecosystem

Vodka serves as the standalone runtime core of an Apache-2.0 Zig compatibility stack:

- **[Pisco](https://github.com/buntatoes/pisco)** — Steam Play compatibility tool, static Go launcher & companion CLIs (`pisco`, `pisco-regress`, `pisco-clean`), native Zig prefix/PE tooling, and inlined **Campari** / **Cask** / **Decant**.
- **[Bitters](https://github.com/buntatoes/bitters)** — From-scratch Direct3D 8–12 & DXGI to Vulkan 1.4 graphics translation layer in Zig (early alpha).
- **[Tonic](https://github.com/buntatoes/tonic)** — From-scratch SAPI 5 (`sapi.dll`) speech synthesis (Klatt formant TTS, optional host `libspeechd` bridge) & finite-grammar MFCC/DTW voice-command engine in Zig (early alpha).
- **[Coupe](https://github.com/buntatoes/coupe)**, **[Potato](https://github.com/buntatoes/potato)**, & **[Tumbler](https://github.com/buntatoes/tumbler)** — Companion Apache-2.0 Zig SIMD math (`libgraphene-1.0`), XR 1.1 loader/bridge (`libopenxr_loader.so` + `vodkaopenxr`), and AV1 decoder (`libdav1d` C-ABI) libraries.

## Hardware Support & Testing

All code in this repository targets **distro-agnostic Linux `x86_64`** (running 64-bit `x86_64` and 32-bit `i386`/WoW64 Windows binaries) with portable **`glibc 2.31`** (`-Dglibc-compat=true`) and **`x86_64_v2`** default release builds (SSE4.2 + POPCNT + CMPXCHG16B, overridable via `-Dcpu=x86_64_v3` or `-Dcpu=native`) across **Arch / Manjaro**, **Pop!_OS / Ubuntu**, **Debian**, **Fedora**, **openSUSE**, and **dedicated standalone Solus Linux** (standard soname + multiarch `/usr/lib64`, `/usr/lib/x86_64-linux-gnu`, and `/usr/lib` dynamic library discovery), plus real **`XGETBV(0)` XSTATE validation**, Linux sysfs **CPU topology** (`GetLogicalProcessorInformationEx`, `GetSystemCpuSetInformation`, real `sched_setaffinity`) supporting **Intel 7000-series (7th Gen Kaby Lake) and up** (including 12th–15th Gen hybrid P-core / E-core `EfficiencyClass`) and **AMD Ryzen / FX** (including X3D dual-CCD L3 cache domains). Live verification currently targets an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT** (**Mesa RADV**). Built-in Vulkan/Wayland WSI quirk support (`vodka/src/vk_vendor_quirks.zig`, `vodka/src/ntdll/vk_thunks.zig`), real `VkPhysicalDeviceDriverProperties` probing, `wp_linux_drm_syncobj_manager_v1` explicit sync, `wp_tearing_control_manager_v1`, from-scratch Zig **`nvapi64.dll` / `nvapi.dll`** and **`atiadlxx.dll`** with read-only Linux `hwmon` GPU thermal telemetry (`NvAPI_GPU_GetThermalSettings` / `ADL_Overdrive5_Temperature_Get`), and Linux **`/dev/input/event*` (`evdev`) + `FF_RUMBLE`** gamepad support (Xbox, DualSense/DS4, Switch Pro, handhelds) cover **NVIDIA GTX 1000 (Pascal) through RTX 5000 (Blackwell)** (proprietary 555–580+ & Mesa NVK) and **Intel Gen9.5 (HD/UHD 610–630) / Gen11 (Ice Lake) / Gen12 Xe / Arc / Xe2 / Xe3** (Mesa ANV), awaiting broader hardware validation. Testing reports, bug fixes, and contributions on NVIDIA and Intel Linux `x86_64` systems are very welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

## Reporting Game Issues

If you encounter an issue with a specific game when running through Vodka or Pisco, please open a GitHub issue on [buntatoes/vodka](https://github.com/buntatoes/vodka/issues) (or [buntatoes/pisco](https://github.com/buntatoes/pisco/issues) for Steam Play / Pisco issues) and include:

- **Game title** — full game name, Steam AppID (or launcher), and any launch options used.
- **Steps to replicate** — clear steps to reproduce the issue, plus expected vs. actual behavior.
- **Hardware & OS details** — CPU, GPU and driver/Mesa version (e.g. Mesa RADV, NVIDIA driver, Intel ANV), Linux distro, kernel version (including `/dev/ntsync` status), and display server (**Wayland** + compositor vs. **X11**).
- **Pisco version** — the exact Pisco version used, along with the Vodka (and Bitters/Tonic) version or branch/commit if built from source.
- **Logs (optional, helpful)** — relevant `PROTON_LOG=1` / `PISCO_LOG=1` output and `BITTERS_TRACE=1` for graphics issues (scrubbed of any personal paths or credentials).

## Security

Please report security vulnerabilities responsibly according to [SECURITY.md](SECURITY.md).

## Licensing & Trademark

- **Code License (Apache License 2.0)**: 100% of Vodka's source code (`build.zig`, `vodka/`, and documentation) is licensed under the **Apache License 2.0** — see [LICENSE](LICENSE), `Copyright (c) 2026 buntatoes`.
- **Name & Logo (All Rights Reserved)**: The **Vodka** name, wordmark, and logo (`assets/vodka-logo.png`) are **Copyright (c) 2026 buntatoes. All rights reserved.** The Apache License 2.0 does not grant rights to use the Vodka name or logo except as required for reasonable and customary attribution.

## Trademarks & Non-Affiliation

- Vulkan, SPIR-V, and the Vulkan logo are trademarks or registered trademarks of The Khronos Group Inc.
- DirectX, Direct3D, DXGI, and Windows are trademarks or registered trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks or registered trademarks of Valve Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. All other trademarks and product names are the property of their respective owners.
- Vodka is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by The Khronos Group Inc., Microsoft Corporation, Valve Corporation, AMD, NVIDIA, or Intel.
