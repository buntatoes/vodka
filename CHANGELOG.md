# Changelog

All notable changes to Vodka will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Standalone Zig and inline-assembly Windows compatibility runtime: ELF preloaders (`vodka-preloader`, `vodka64-preloader`), NT kernel daemon (`vodkaserver`), prefix bootstrapper (`vodkaboot`), path translator (`vodkapath`), PE64 and WoW64 PE32 loader, and multi-arch cross-compiled Windows PE DLLs.
- Native H protocol compiler (`vodka-proto`, `vodka/src/server/protocol.hln` + `protocol_core.hln`) and freestanding H core modules (`vodka/src/ntdll/dll_domain.hln`, `vodka/src/ntdll/pe_core.hln`, `vodka/src/ntdll/vm_core.hln`, `vodka/src/ntdll/path_core.hln`, `vodka/src/wayland/xkb_core.hln`, `vodka/src/server/server_core.hln`, `vodka/src/vk_vendor_quirks.hln`) compiled directly to native LLVM `.o` object files via `hlc -c --no-gc --freestanding --symbol-prefix ... --emit-zig-abi` and linked live in `build.zig`.
- x86_64 SEH/VEH exception unwinding, futex-backed NT synchronization handles, `NtHeap64`, live waitable timers, and WinRT COM support.
- Dual X11/XWayland and native Wayland (`xdg_toplevel`, fractional scaling, `wp_viewporter`, pointer confinement) display backends, plus OpenGL window/context support and `vkCmdBeginQuery`/`vkCmdEndQuery` Vulkan thunks.
- PE-to-Unix host module ABI bridge (`unix_bridge`), DLL override routing, and `steamuser` profile path handling.
- Async ring-buffered PipeWire and ALSA WASAPI audio playback, single-player microphone capture (Phasmophobia), `IMMEndpoint`, and DirectSound streaming.
- DirectInput8, Mouse-in-Pointer, RawInput ring locking, extended PS/2 scancodes, and Linux `evdev` gamepad support with `FF_RUMBLE`.
- Linux sysfs CPU topology (`GetLogicalProcessorInformationEx`, `GetSystemCpuSetInformation`, hybrid P/E-core efficiency classes), from-scratch Zig NVAPI/ADL thermal telemetry, and NVIDIA/Intel Vulkan WSI quirk profiles.
- 3-tier layered compatibility architecture (`Game -> Engine -> Core`) with isolated per-game profiles for 9 Kings, Balatro, Deep Rock Galactic, Phasmophobia, and DARK SOULS III, plus contract and audio regression tests.

### Changed
- Replaced Zig ELF loaders (`vodka-loader`, `vodka64`), zero-libc ELF preloaders (`vodka-preloader`, `vodka64-preloader`), `psapi.dll`, and 24 Windows PE verification executables (including `i386` WoW64 `vodka_wow64_smoke.exe`) with standalone freestanding H modules compiled via `hlc`.
- Replaced `vodka/src/server/protocol.zig` with native H `vodka-proto` and backed `dll_domain.zig` and `vk_vendor_quirks.zig` with emitted H modules in `build.zig`.
- Updated `VODKADLLPATH` lookup priority and strict per-DLL override routing.
- Isolated per-game compatibility hooks and overrides from Tier 1 core runtime paths to prevent cross-title regressions.
- Standardized repository licensing, CLI banners, badges, and static documentation.
- Relicensed Vodka from `Apache-2.0` to `BSD-3-Clause` across `LICENSE`, `NOTICE`, badges, documentation, `szLicensing`, and source SPDX headers.

### Fixed
- Fresh host source-build launch failure when launching games through Pisco.
- WASAPI/ALSA audio crackling and buffer latency issues (verified with audio regression tests).
- Win64 XMM thunk ABI handling, UCRT/ordinal loader resolution, and window border client sizing.
- Multi-monitor resolution detection, pointer confinement across monitors, and 9 Kings exit hang.
- Deep Rock Galactic XAudio2 playback, unrestricted mouse look, and startup/continue crashes.
- Balatro LuaJIT low-memory allocation support, default Windows environment variables, and game-local runtime loading.
- Phasmophobia startup exception unwinding crashes and background thread message handling.
