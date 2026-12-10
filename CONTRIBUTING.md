# Contributing to Vodka

Thank you for your interest in contributing to **Vodka**! Testing and contributions across diverse Linux `x86_64` hardware — especially **NVIDIA** and **Intel** GPUs/CPUs — are welcome.

## Original Code & Licensing Rules

1. **BSD 3-Clause License**: All contributions to Vodka's H, assembly, build script, and documentation files (`build.sh`, `vodka/`, `docs/`) are licensed under the **BSD 3-Clause License** ([LICENSE](LICENSE)).
2. **Original Code Only**: Vodka is a 100% standalone codebase built from scratch in H and inline assembly. Implement against public specifications (ELF, Linux syscalls, Wayland XML protocols, Vulkan, Win32/NT ABI behavior) and original tests; do not copy third-party LGPL/GPL C source code.
3. **Verify Live Behavior**: New runtime capabilities should include H unit tests and, where applicable, live cross-compiled PE32/PE64 verification tests.
4. **Trademark**: The **Vodka** name, wordmark, and logo (`assets/vodka-logo.png`) are **All Rights Reserved**.

## Development Setup

Requirements:
- Linux (`x86_64`)
- **H (`hlc`)**
- **Clang**, **LLD (`ld.lld`)**, **`llvm-dlltool`**, and **`llvm-strip`** (or `strip`)
- **GCC** (with `-m32` multilib for `i386-unix`), `aarch64-linux-gnu-gcc` (for multi-arch loaders), and **MinGW-w64** import libraries (`x86_64-w64-mingw32`, `i686-w64-mingw32`)

Build all host and cross-compiled targets and run all 522 H unit and contract test files before submitting a PR:

```sh
./build.sh --optimize=ReleaseSafe
./build.sh test
```

## Testing Notes

Current development and validation are performed on an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT**. When opening an issue or pull request, please include:
- CPU and GPU model + driver/Mesa version (Mesa/RADV, NVIDIA proprietary/NVK, Intel ANV)
- Linux distro and kernel version (including whether `/dev/ntsync` is enabled)
- Display server (**Wayland** + compositor such as KWin, Sway, Hyprland, GNOME Mutter, or Gamescope vs. **X11**)
- Output of `./build.sh test` and reproduction steps

### Reporting Game Issues

If you are reporting an issue with a specific game, please open a GitHub issue on [buntatoes/vodka](https://github.com/buntatoes/vodka/issues) (or [buntatoes/pisco](https://github.com/buntatoes/pisco/issues) when running through Pisco / Steam Play) with:
- **Game title** (and Steam AppID / launcher, plus any launch options used)
- **Steps to replicate** the issue
- **Hardware & OS details** (CPU, GPU + driver/Mesa version, Linux distro, kernel version, display server Wayland vs. X11)
- **Pisco version** used (and Vodka/Bitters/Tonic version or branch/commit if built from source)
- **Logs (optional, helpful)** — `PROTON_LOG=1` / `PISCO_LOG=1` and `BITTERS_TRACE=1` output (scrubbed of personal paths or credentials)

## Pull Request Checklist

- Include SPDX headers (`# SPDX-License-Identifier: BSD-3-Clause` in `.hln` files, `// SPDX-License-Identifier: BSD-3-Clause` in assembly files) on new source files.
- Keep `vodka-preloader` freestanding (`--no-gc --freestanding`, zero libc, zero dynamic dependencies, and zero ELF relocations).
- Follow the 3-tier compatibility architecture ([docs/GAME_HOOKS.md](docs/GAME_HOOKS.md)): place universal Win32/NT/WSI fixes in Core, shared engine hooks in `vodka/src/ntdll/engines/`, and title-specific flags or direct `GameHooks` strictly in isolated `vodka/src/ntdll/games/g<appid>_<slug>.hln` modules.
- Add H unit tests for every new parser, wire codec, kernel primitive, or math helper, and register new modules/tests in `vodka/build/`.
- Ensure no personal paths, credentials, or local build artifacts (`out/`, `.vodka-cache/`) are included in commits.
