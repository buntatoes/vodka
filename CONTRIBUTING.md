# Contributing to Vodka

Thank you for your interest in contributing to **Vodka**! Testing and contributions across diverse hardware — especially **NVIDIA** and **Intel** GPUs/CPUs and **ARM64** Linux systems — are welcome.

## Original Code & Licensing Rules

1. **Apache License 2.0**: All contributions to Vodka's Zig, assembly, build, and documentation files (`build.zig`, `vodka/`, docs) are licensed under the **Apache License 2.0** ([LICENSE](LICENSE)).
2. **Original Code Only**: Vodka is a 100% standalone codebase built from scratch in Zig and inline assembly. Implement against public specifications (ELF, Linux syscalls, Wayland XML protocols, Vulkan, Win32/NT ABI behavior) and original tests; do not copy third-party LGPL/GPL C source code.
3. **Verify Live Behavior**: New runtime capabilities should include unit tests and, where applicable, live cross-compiled PE32/PE64 verification tests.
4. **Trademark**: The **Vodka** name, wordmark, and logo (`assets/vodka-logo.png`) are **All Rights Reserved**.

## Development Setup

Requirements:
- Linux (`x86_64`, `i386`, or `aarch64`)
- **Zig 0.17.1+**

Build all host and cross-compiled targets and run all unit tests before submitting a PR:

```sh
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true
zig build test
```

## Testing Notes

Current development and validation are performed on an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT**. When opening an issue or pull request, please include:
- CPU and GPU model + driver/Mesa version (Mesa/RADV, NVIDIA proprietary/NVK, Intel ANV)
- Linux distro and kernel version (including whether `/dev/ntsync` is enabled)
- Display server (**Wayland** + compositor such as KWin, Sway, Hyprland, GNOME Mutter, or Gamescope vs. **X11**)
- Output of `zig build test` and reproduction steps

### Reporting Game Issues

If you are reporting an issue with a specific game, please open a GitHub issue on [buntatoes/vodka](https://github.com/buntatoes/vodka/issues) (or [buntatoes/pisco](https://github.com/buntatoes/pisco/issues) when running through Pisco / Steam Play) with:
- **Game title** (and Steam AppID / launcher, plus any launch options used)
- **Steps to replicate** the issue
- **Hardware & OS details** (CPU, GPU + driver/Mesa version, Linux distro, kernel version, display server Wayland vs. X11)
- **Pisco version** used (and Vodka/Bitters/Tonic version or branch/commit if built from source)
- **Logs (optional, helpful)** — `PROTON_LOG=1` / `PISCO_LOG=1` and `BITTERS_TRACE=1` output (scrubbed of personal paths or credentials)

## Pull Request Checklist

- Include SPDX headers (`// SPDX-License-Identifier: Apache-2.0`) on new source files.
- Keep `vodka-preloader` freestanding (`link_libc = false`) with zero dynamic dependencies and zero ELF relocations.
- Follow the 3-tier compatibility architecture ([docs/GAME_HOOKS.md](docs/GAME_HOOKS.md)): place universal Win32/NT/WSI fixes in Core, shared engine hooks in `vodka/src/ntdll/engines/`, and title-specific flags or direct `GameHooks` strictly in isolated `vodka/src/ntdll/games/g<appid>_<slug>.zig` modules.
- Add unit tests for every new parser, wire codec, kernel primitive, or math helper.
- Ensure no personal paths, credentials, or local build artifacts (`zig-out/`, `.zig-cache/`) are included in commits.
