<p align="center">
  <img src="assets/vodka-logo.png" alt="Vodka Logo" width="140" />
</p>

<h1 align="center">Vodka</h1>

<p align="center">
  A standalone Windows compatibility runtime built from scratch in <strong>H</strong> and <strong>inline assembly</strong> for Linux and <a href="https://github.com/buntatoes/pisco">Pisco</a>, designed to run Windows applications on Linux and FreeBSD without C or LGPL runtime dependencies.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: BSD-3-Clause" src="assets/badges/license-bsd3.svg" /></a>
  <img alt="Language: H" src="assets/badges/language-h.svg" />
  <img alt="API: Vulkan 1.4" src="assets/badges/api-vulkan14.svg" />
  <img alt="OS: Linux" src="assets/badges/os-linux.svg" />
  <img alt="OS: FreeBSD" src="assets/badges/os-freebsd.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** This project is in heavy development, things may break constantly, also keep in mind this is a solo dev'd project until more contribution occurs. Also note; i personally designed this project and bounced ideas off of AI, which assisted in its development.

> [!CAUTION]
> **Anti-Cheat & Online Multiplayer Games — Use at Your Own Risk:**
> Vodka is an experimental, standalone Windows compatibility runtime built from scratch and under active development. While Vodka is designed strictly as a non-invasive compatibility layer (with zero memory tampering, code injection, or anti-cheat bypassing), **running online multiplayer games protected by anti-cheat systems (such as VAC, Easy Anti-Cheat, BattlEye, Warframe's anti-cheat, or other kernel/user-mode anti-cheat software) through Vodka or Pisco is strictly at your own risk.** Game publishers and anti-cheat operators control their own detection policies and may flag, kick, or permanently ban accounts using unofficial or custom compatibility runtimes. Do not test experimental builds on primary accounts you cannot afford to lose.

## Overview

**Vodka** is an early-alpha, standalone Windows compatibility runtime written from scratch in **H** and **inline assembly** under the **BSD 3-Clause License**, with zero C or LGPL runtime dependencies. Its runtime libraries, Windows PE modules, developer CLI tools, tests, and `./build.sh` build driver (`vodka/build/main.hln`) are written in H and assembly.

### Architecture & Key Capabilities

- **Core Runtime & Loader:** Freestanding ELF preloaders (`vodka-preloader`, `vodka64-preloader`), NT kernel daemon (`vodkaserver`), protocol compiler (`vodka-proto`), prefix bootstrapper (`vodkaboot`), path translator (`vodkapath`), recursive PE64 and hardware `CS=0x23` PE32 (WoW64) loader, `x86_64` SEH/VEH signal recovery, PE-to-Unix host module bridge (`unix_bridge.hln`), cross-compiled multi-arch Windows PE DLLs and programs, and developer utilities (`vodka-pe`, `vodka-dev`, `vodka-dbg`, `vodka-triple`).
- **Display, Graphics & Input:** Dual X11/XWayland (default for Steam Overlay `LD_PRELOAD`) and opt-in native Wayland (`PROTON_ENABLE_WAYLAND=1`, `VODKA_FORCE_WAYLAND=1`, or automatic under `GAMESCOPE_WAYLAND_DISPLAY`) display backends with cursor decoding and pointer confinement, Vulkan 1.4 WSI bridge (`vk_vendor_quirks.hln`, `vk_thunks.hln`), OpenGL context support, Win32 RawInput and DirectInput8, and Linux `evdev` + `FF_RUMBLE` gamepad support.
- **Audio & Networking:** Async ring-buffered PipeWire and ALSA WASAPI audio output and capture, DirectSound streaming, and WinSock2 networking.
- **3-Tier Compatibility Architecture (`Game -> Engine -> Core`):** Strict per-DLL dispatch (`dll_domain.hln`, `dll_dispatch.hln`), explicit window and presentation state machines (`user32/`), neutral Win32/CRT thunks, and layered compatibility profiles (`CorePolicy`, engine overrides, and isolated game overrides) across Tier 1 core subsystems, Tier 2 engine modules (`vodka/src/ntdll/engines/`), and Tier 3 title profiles (`vodka/src/ntdll/games/`).
- **Hardware Support:** Targets portable Linux `x86_64` (`x86-64-v2` baseline with `--cpu=` overrides), `CPUID` and `XGETBV(0)` XSTATE validation, Linux sysfs CPU topology (Intel hybrid P/E-core and AMD Ryzen/X3D), AMD RADV (primary live-verified Vulkan hardware), and experimental profile-based NVIDIA and Intel Vulkan WSI/telemetry (`nvapi64.dll`, `nvapi.dll`, `atiadlxx.dll`) paths.

## Quick Start

Requires **H (`hlc`)**, **Clang / LLD / `llvm-dlltool`**, **GCC** (with `-m32` multilib for `i386-unix`), and **MinGW-w64** import libraries (`x86_64-w64-mingw32`, `i686-w64-mingw32`):

```sh
# Build host Linux binaries, multi-arch Windows PE DLLs, utilities, and NLS tables into out/
./build.sh --optimize=ReleaseSafe

# Optional build flags:
#   --multi-arch=false          Skip cross-arch loader/preloader targets
#   --with-pe-dlls=false        Skip cross-compiling Windows PE DLLs
#   --dll-set=core|gaming|full  Select Windows PE DLL tier (default: full)

# Run H unit and contract tests
./build.sh test

# Initialize a Vodka prefix and run a Windows executable
VODKAPREFIX=~/.vodka ./out/bin/vodka vodkaboot
VODKAPREFIX=~/.vodka ./out/bin/vodka hostname.exe
```

## Ecosystem

Vodka serves as the standalone Windows/NT runtime core of the BSD-3-Clause Pisco compatibility stack:

- **[Pisco](https://github.com/buntatoes/pisco)** — Steam Play compatibility tool, native H launcher and regression gate (`pisco`, `pisco-regress`), V cleanup CLI (`pisco-clean`), Zig prefix/PE tooling, and inlined **Campari** / **Cask** / **Decant** (`BSD-3-Clause`).
- **[Bitters](https://github.com/buntatoes/bitters)** — From-scratch Direct3D 8–12 and DXGI to Vulkan 1.3/1.4 translation layer in Zig and H (`BSD-3-Clause`).
- **[Tonic](https://github.com/buntatoes/tonic)** — From-scratch SAPI 5 (`sapi.dll`) speech synthesis (Klatt formant TTS, optional host `libspeechd` bridge) and finite-grammar MFCC/DTW ASR engine in H (`BSD-3-Clause`).
- **[Coupe](https://github.com/buntatoes/coupe)**, **[Potato](https://github.com/buntatoes/potato)**, & **[Tumbler](https://github.com/buntatoes/tumbler)** — Companion geometry/math (`libgraphene-1.0` in H, `BSD-3-Clause`), OpenXR 1.1 loader/bridge (`libopenxr_loader.so` and `vodkaopenxr` in Zig, `BSD-3-Clause`), and AV1 decoder (`libdav1d` v7 C-ABI in Zig and Assembly, `BSD-3-Clause` + `PATENTS.AV1`) libraries.

## Documentation & Issue Reporting

- **Docs:** [Technical Reference (VODKA.md)](VODKA.md) · [3-Tier Compatibility & Game Hooks](docs/GAME_HOOKS.md) · [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/buntatoes/vodka/releases) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)
- **Reporting Game Issues:** Open an issue on [buntatoes/vodka](https://github.com/buntatoes/vodka/issues) (or [buntatoes/pisco](https://github.com/buntatoes/pisco/issues) for Steam Play issues) with the game title/AppID, reproduction steps, hardware/OS/driver/compositor details, Pisco/Vodka version, and scrubbed `PISCO_LOG=1` / `BITTERS_TRACE=1` logs if available.

## Licensing & Trademark

- **Code License (BSD 3-Clause):** All original source code in this repository is licensed under the **BSD 3-Clause License** — see [LICENSE](LICENSE), `Copyright (c) 2026 buntatoes`.
- **Name & Logo (All Rights Reserved):** The **Vodka** name, wordmark, and logo (`assets/vodka-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.` The BSD 3-Clause License does not grant rights to use the Vodka name or logo except as required for reasonable and customary attribution.

## Trademarks & Non-Affiliation

- Vulkan, SPIR-V, and the Vulkan logo are trademarks or registered trademarks of The Khronos Group Inc.
- Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries; the Tux penguin mascot was originally created by Larry Ewing. FreeBSD® and the FreeBSD Logo are registered trademarks of The FreeBSD Foundation.
- DirectX, Direct3D, DXGI, and Windows are trademarks or registered trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks or registered trademarks of Valve Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. All other trademarks and product names are the property of their respective owners.
- Vodka is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by The Khronos Group Inc., The Linux Foundation, The FreeBSD Foundation, Microsoft Corporation, Valve Corporation, AMD, NVIDIA, or Intel.
