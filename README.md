<p align="center">
  <img src="assets/vodka-logo.png" alt="Vodka Logo" width="140" />
</p>

<h1 align="center">Vodka</h1>

<p align="center">
  A standalone Windows compatibility runtime built from scratch in <strong>Zig</strong>, <strong>inline assembly</strong>, and <strong>H</strong> for Linux and <a href="https://github.com/buntatoes/pisco">Pisco</a>. This tool is aimed as an alternative for Linux/FreeBSD without many dependencies compared to Valve's Proton or Wine which it uses
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: BSD-3-Clause" src="assets/badges/license-bsd3.svg" /></a>
  <img alt="Language: Zig" src="assets/badges/language-zig.svg" />
  <img alt="API: Vulkan 1.4" src="assets/badges/api-vulkan14.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** I am currently in college for Computer Science and learning programming, with an understanding of the core concepts behind low-level languages and other programming languages. I personally designed this project and bounced ideas off of AI (Google Gemini / Antigravity), which assisted in its development.

> [!CAUTION]
> **Anti-Cheat & Online Multiplayer Games — Use at Your Own Risk:**
> Vodka is an experimental, standalone Windows compatibility runtime built from scratch and under active development. While Vodka is designed strictly as a non-invasive compatibility layer (with zero memory tampering, code injection, or anti-cheat bypassing), **running online multiplayer games protected by anti-cheat systems (such as VAC, Easy Anti-Cheat, BattlEye, Warframe's anti-cheat, or other kernel/user-mode anti-cheat software) through Vodka or Pisco is strictly at your own risk.** Game publishers and anti-cheat operators control their own detection policies and may flag, kick, or permanently ban accounts using unofficial or custom compatibility runtimes. Do not test experimental builds on primary accounts you cannot afford to lose.

## Overview

**Vodka** is an early-alpha, standalone Windows compatibility runtime built from scratch in **Zig**, **inline assembly**, and **H** under the **BSD 3-Clause License**, with zero external C/LGPL runtime dependencies.

### Architecture & Key Capabilities

- **Core Runtime & Loader:** Freestanding Linux ELF preloaders (`vodka-preloader`, `vodka64-preloader`), NT kernel daemon (`vodkaserver`), native H protocol compiler (`vodka-proto`), prefix bootstrapper (`vodkaboot`), path translator (`vodkapath`), recursive PE64 and hardware `CS=0x23` PE32 (WoW64) loader, x86_64 SEH/VEH signal recovery, PE-to-Unix host module bridge (`unix_bridge.zig`), cross-compiled Windows PE DLLs, and native developer utilities (`vodka-dev`, `vodka-dbg`, `vodka-triple`).
- **Display, Graphics & Input:** Dual X11/XWayland (default for Steam Overlay `LD_PRELOAD`) and opt-in native Wayland (`PROTON_ENABLE_WAYLAND=1`, `VODKA_FORCE_WAYLAND=1`, or automatic under `GAMESCOPE_WAYLAND_DISPLAY`) display backends with cursor decoding and pointer confinement, Vulkan 1.4 WSI bridge (`vk_vendor_quirks.hln` / `vk_vendor_quirks.zig`, `vk_thunks.zig`), OpenGL context support, Win32 RawInput/DirectInput8, and Linux `evdev` + `FF_RUMBLE` gamepad support.
- **Audio & Networking:** Async ring-buffered PipeWire/ALSA WASAPI audio output and capture, DirectSound streaming, and WinSock2 networking.
- **3-Tier Compatibility Architecture (`Game -> Engine -> Core`):** Strict per-DLL dispatch (`dll_domain.hln` / `dll_domain.zig`, `dll_dispatch.zig`), explicit window/presentation state machines (`user32/`), neutral Win32/CRT thunks, and layered compatibility profiles (`CorePolicy |> Engine.overrides |> Game.overrides`) across Tier 1 core subsystems, Tier 2 engine modules (`vodka/src/ntdll/engines/`), and isolated Tier 3 title profiles (`vodka/src/ntdll/games/`).
- **Hardware Support:** Targets distro-agnostic Linux `x86_64` (`glibc 2.31`, portable `x86_64_v2` baseline with `-Dcpu=` overrides), real `XGETBV(0)` XSTATE validation, Linux sysfs CPU topology (Intel hybrid P/E-core and AMD Ryzen/X3D), AMD RADV (primary verification), and experimental NVIDIA and Intel Vulkan WSI/telemetry (`nvapi64.dll`, `nvapi.dll`, `atiadlxx.dll`) paths.

## Quick Start

Requires **Zig 0.17.1+** and **H (`hlc`)**:

```sh
# Build host Linux x86_64 binaries, Win64/WoW64 (x86_64, i386) PE DLLs, and utilities
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true

# Optional build flags:
#   -Dmulti-arch=false          Skip cross-arch loader/preloader targets
#   -Dwith-pe-dlls=false        Skip cross-compiling Windows PE DLLs
#   -Ddll-set=core|gaming|full  Select Windows PE DLL tier (default: full)

# Run unit and contract tests
zig build test

# Initialize a Vodka prefix and run a Windows executable
VODKAPREFIX=~/.vodka ./zig-out/bin/vodka vodkaboot
VODKAPREFIX=~/.vodka ./zig-out/bin/vodka hostname.exe
```

## Ecosystem

Vodka serves as the standalone Windows/NT runtime core of the BSD-3-Clause Pisco compatibility stack:

- **[Pisco](https://github.com/buntatoes/pisco)** — Steam Play compatibility tool, native H launcher & regression gate (`pisco`, `pisco-regress`), V cleanup CLI (`pisco-clean`), native Zig prefix/PE tooling, and inlined **Campari** / **Cask** / **Decant**.
- **[Bitters](https://github.com/buntatoes/bitters)** — From-scratch Direct3D 8–12 & DXGI to Vulkan 1.3/1.4 translation layer in Zig and H.
- **[Tonic](https://github.com/buntatoes/tonic)** — From-scratch SAPI 5 (`sapi.dll`) speech synthesis (Klatt formant TTS, optional host `libspeechd` bridge) & finite-grammar MFCC/DTW ASR engine in H.
- **[Coupe](https://github.com/buntatoes/coupe)**, **[Potato](https://github.com/buntatoes/potato)**, & **[Tumbler](https://github.com/buntatoes/tumbler)** — Companion geometry/math (`libgraphene-1.0` in H, `BSD-3-Clause`), OpenXR 1.1 loader/bridge (`libopenxr_loader.so` + `vodkaopenxr` in Zig, `BSD-3-Clause`), and AV1 decoder (`libdav1d` C-ABI in Zig/Assembly, `BSD-3-Clause`) libraries.

## Documentation & Issue Reporting

- **Docs:** [Technical Reference (VODKA.md)](VODKA.md) · [3-Tier Compatibility & Game Hooks](docs/GAME_HOOKS.md) · [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/buntatoes/vodka/releases) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)
- **Reporting Game Issues:** Open an issue on [buntatoes/vodka](https://github.com/buntatoes/vodka/issues) (or [buntatoes/pisco](https://github.com/buntatoes/pisco/issues) for Steam Play issues) with the game title/AppID, reproduction steps, hardware/OS/driver/compositor details, Pisco/Vodka version, and scrubbed `PISCO_LOG=1` / `BITTERS_TRACE=1` logs if available.

## Licensing & Trademark

- **Code License (BSD 3-Clause):** All original source code in this repository is licensed under the **BSD 3-Clause License** — see [LICENSE](LICENSE), `Copyright (c) 2026 buntatoes`.
- **Name & Logo (All Rights Reserved):** The **Vodka** name, wordmark, and logo (`assets/vodka-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.` The BSD 3-Clause License does not grant rights to use the Vodka name or logo except as required for reasonable and customary attribution.

## Trademarks & Non-Affiliation

- Vulkan, SPIR-V, and the Vulkan logo are trademarks or registered trademarks of The Khronos Group Inc.
- DirectX, Direct3D, DXGI, and Windows are trademarks or registered trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks or registered trademarks of Valve Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. All other trademarks and product names are the property of their respective owners.
- Vodka is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by The Khronos Group Inc., Microsoft Corporation, Valve Corporation, AMD, NVIDIA, or Intel.
