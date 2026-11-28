<p align="center">
  <img src="assets/vodka-logo.png" alt="Vodka Logo" width="140" />
</p>

<h1 align="center">Vodka</h1>

<p align="center">
  A clean-room Windows compatibility runtime built from the ground up in <strong>Zig</strong> and <strong>inline assembly</strong> for Linux and <a href="https://github.com/buntatoes/pisco">Pisco</a>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Zig-0.17%2B-F7A41D?style=for-the-badge&logo=zig&logoColor=white" alt="Zig 0.17+" />
  <img src="https://img.shields.io/badge/Inline%20Assembly-x86__64%20%7C%20i386%20%7C%20aarch64-6E4C13?style=for-the-badge" alt="Inline Assembly" />
  <img src="https://img.shields.io/badge/Vulkan-1.4%20WSI-AC162C?style=for-the-badge&logo=vulkan&logoColor=white" alt="Vulkan 1.4 WSI" />
  <img src="https://img.shields.io/badge/Wayland-Native%20Zero--Dep-FFBC00?style=for-the-badge&logo=wayland&logoColor=black" alt="Wayland Native" />
  <img src="https://img.shields.io/badge/Platform-Linux-FCC624?style=for-the-badge&logo=linux&logoColor=black" alt="Linux" />
  <img src="https://img.shields.io/badge/License-Apache--2.0-2EA44F?style=for-the-badge" alt="Apache-2.0 License" />
  <a href="https://github.com/buntatoes/pisco"><img src="https://img.shields.io/badge/Runtime%20For-Pisco-6366F1?style=for-the-badge" alt="Runtime for Pisco" /></a>
</p>

---

> [!CAUTION]
> **Anti-Cheat & Online Multiplayer Games — Use at Your Own Risk:**
> Vodka is an experimental, clean-room Windows compatibility runtime under active development. While Vodka is designed strictly as a non-invasive compatibility layer (with zero memory tampering, code injection, or anti-cheat bypassing), **running online multiplayer games protected by anti-cheat systems (such as VAC, Easy Anti-Cheat, BattlEye, Warframe's anti-cheat, or other kernel/user-mode anti-cheat software) through Vodka or Pisco is strictly at your own risk.** Game publishers and anti-cheat operators control their own detection policies and may flag, kick, or permanently ban accounts using unofficial or custom compatibility runtimes. Do not test experimental builds on primary accounts you cannot afford to lose.

## Overview

**Vodka** is a standalone, clean-room Windows compatibility runtime engineered from the ground up in **Zig** and **inline assembly** under the **Apache License 2.0**. Every subsystem — freestanding ELF/Mach-O preloader, NT kernel daemon (`vodkaserver`), prefix bootstrapper (`vodkaboot`), path translator (`vodkapath`), pure-Zig Wayland display driver, Vulkan 1.4 GPU & WSI bridge, PipeWire/ALSA WASAPI audio engine, WinSock2 & XInput layer, x86_64 SEH/VEH signal-recovery engine, recursive PE64 & hardware `CS=0x23` PE32 (WoW64) loader, 731 cross-compiled Windows PE DLLs, and native developer utilities — is original Vodka code with zero external C/LGPL runtime dependencies.

> [!NOTE]
> Vodka is an active early-stage (`0.1`) runtime. Core PE64 and 32-bit WoW64 execution, NT syscalls, SEH/VEH, Vulkan 1.4 rendering, Win32 windowing, WinSock2, and WASAPI audio are live-verified, while deep compatibility across commercial games and higher-level Windows subsystems continues to be expanded.

## Quick Start

Requires **Zig 0.17.1+**:

```sh
# Build all host + multi-arch (x86_64, i386, aarch64) Vodka binaries, DLLs, and utilities
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true

# Run all unit tests
zig build test

# Initialize a Vodka prefix and run a Windows executable
VODKAPREFIX=~/.vodka ./zig-out/bin/vodka vodkaboot
VODKAPREFIX=~/.vodka ./zig-out/bin/vodka hostname.exe
```

See [VODKA.md](VODKA.md) for architecture details, build artifact layout, and technical documentation.

## Hardware Support & Testing

All code in this repository has been tested exclusively on an **AMD Ryzen CPU** and an **AMD Radeon RX 7900 XT** GPU on Linux. **NVIDIA and Intel hardware support is currently unknown.** Testing reports, bug fixes, and contributions on NVIDIA, Intel, and ARM64 systems are very welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

## Security

Please report security vulnerabilities responsibly according to [SECURITY.md](SECURITY.md).

## Licensing & Trademark

- **Code License (Apache License 2.0)**: 100% of Vodka's source code (`build.zig`, `vodka/`, and documentation) is licensed under the **Apache License 2.0** — see [LICENSE](LICENSE), `Copyright (c) 2026 buntatoes`.
- **Name & Logo (All Rights Reserved)**: The **Vodka** name, wordmark, and logo (`assets/vodka-logo.png`) are **Copyright (c) 2026 buntatoes. All rights reserved.** The Apache License 2.0 does not grant rights to use the Vodka name or logo except as required for reasonable and customary attribution.
