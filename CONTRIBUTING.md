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
- CPU and GPU model + driver stack (Mesa/RADV, NVIDIA proprietary/NVK, Intel ANV)
- Linux kernel version (including whether `/dev/ntsync` is enabled)
- Desktop / Wayland compositor (KWin, Sway, Hyprland, GNOME Mutter, Gamescope, etc.)
- Output of `zig build test` and reproduction steps

## Pull Request Checklist

- Include SPDX headers (`// SPDX-License-Identifier: Apache-2.0`) on new source files.
- Keep `vodka-preloader` freestanding (`link_libc = false`) with zero dynamic dependencies and zero ELF relocations.
- Add unit tests for every new parser, wire codec, kernel primitive, or math helper.
- Ensure no personal paths, credentials, or local build artifacts (`zig-out/`, `.zig-cache/`) are included in commits.
