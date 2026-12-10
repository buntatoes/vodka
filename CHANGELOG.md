# Changelog

All notable changes to Vodka will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Standalone H build and test driver (`build.sh`, `vodka/build/main.hln`, `runner.hln`, `specs.hln`, `dll_manifest.hln`, and ARM64 `__chkstk` routine `win_arm64_chkstk.s`) compiling into `.vodka-cache/vbuild` and installing outputs into `out/`.
- Standalone H and inline-assembly Windows compatibility runtime: ELF preloaders (`vodka-preloader`, `vodka64-preloader`), ELF loaders (`vodka-loader`, `vodka64`), NT kernel daemon (`vodkaserver`), protocol compiler (`vodka-proto`), prefix bootstrapper (`vodkaboot`), path translator (`vodkapath`), PE64 and WoW64 PE32 loader, 19 build/dev CLI tools (`vodka-pe`, `vodka-dev`, `vodka-dbg`, `vodka-triple`, etc.), and 622 per-architecture cross-compiled Windows PE DLLs (731 manifest PE and 16-bit modules across `x86_64-windows`, `i386-windows`, and `aarch64-windows`).
- In-process IOCP fallback (`CreateIoCompletionPort`, `PostQueuedCompletionStatus`, `GetQueuedCompletionStatus`, `GetQueuedCompletionStatusEx`) with FIFO queues, handle cleanup, and `WAIT_TIMEOUT` handling (`kernel_rpc_thunks.hln`, `os_thunks.hln`), plus `kernel32.dll` `__C_specific_handler` routing (`win32_deep_thunks.hln`) and `ucrtbase.dll` `_assert` export (`msvcp_win32_thunks.hln`).
- `x86_64` SEH/VEH exception unwinding, futex-backed NT synchronization handles, `NtHeap64`, live waitable timers, and WinRT COM support.
- Dual X11/XWayland and native Wayland (`xdg_toplevel`, fractional scaling, `wp_viewporter`, pointer confinement) display backends (`libvodkawayland.so`, `vodka-wayland`), plus OpenGL window/context support and `vkCmdBeginQuery`/`vkCmdEndQuery` Vulkan thunks.
- PE-to-Unix host module ABI bridge (`unix_bridge.hln`), DLL override routing, and `steamuser` profile path handling.
- Async ring-buffered PipeWire and ALSA WASAPI audio engine (`libvodka_audio.so`, `vodka-audio`, `vodka-audio-diag`), single-player microphone capture (Phasmophobia), `IMMEndpoint`, and DirectSound streaming.
- DirectInput8, Mouse-in-Pointer, RawInput ring locking, extended PS/2 scancodes, and Linux `evdev` gamepad support with `FF_RUMBLE`.
- Linux sysfs CPU topology (`GetLogicalProcessorInformationEx`, `GetSystemCpuSetInformation`, hybrid P/E-core efficiency classes), from-scratch H NVAPI/ADL thermal telemetry (`nvapi64.dll`, `nvapi.dll`, `atiadlxx.dll`), and NVIDIA/Intel Vulkan WSI quirk profiles (`vk_vendor_quirks.hln`).
- 3-tier layered compatibility architecture (`Game -> Engine -> Core`) with isolated per-game profiles for 9 Kings, Balatro, Deep Rock Galactic, Phasmophobia, and DARK SOULS III, plus H contract (`contracts_test.hln`) and audio regression tests.

### Changed
- Completed migration of all runtime, driver, PE DLL, PE program, tool, build, and test code in Vodka to standalone H (`.hln`) and assembly (`0` `.zig` files remaining):
  - Replaced ELF loaders (`vodka-loader`, `vodka64`), zero-libc ELF preloaders (`vodka-preloader`, `vodka64-preloader`), `psapi.dll`, and 24 Windows PE verification executables (including `i386` WoW64 `vodka_wow64_smoke.exe`) with freestanding H modules compiled via `hlc`.
  - Ported core, gaming (`gaming_extra`, `d3dx`, `xaudio`, `audio_input`, `gl`, `wow64`, `drivers`), COM (`com`, `concrt`), C++ runtime (`cpp`, `crt`), imaging, kernel, shell, win, gfx, media, net, `compat16`, `crypto`, `enterprise`, `forwarders`, `sys_services`, `web`, and `winrt` PE DLLs (with common helpers and tests) to standalone freestanding H.
  - Ported `vk_vendor_quirks.hln`, the complete `ntdll` runtime (`libvodka_ntdll.so` / `ntdll.so`: loader, PE/exec, WoW64, SEH, CPU topology, syscall, virtual, TEB, Win32/UCRT/MSVCP/GUI/DXGI/OpenGL/DInput8/WASAPI/WinSock/Vulkan thunks, 3-tier profiles, `unixlib.hln`), `vodka-pe` (`main.hln`), and all 522 H unit/contract test files (`contracts_test.hln`, `dll_dispatch_loader_wow64_test.hln`, `games_engines_test.hln`, etc.) to `hlc` and `./build.sh test`.
  - Updated CLI tools to remove remaining legacy build targets and references: `vodka-proto` (`--emit-h <out.hln>`), `vodka-unicode` (`--emit-h <out.hln>`), `vodka-gcc` (`clang`/`clang++` with `--target=<triple>`), `vodka-triple` (`-g`/`-s`/`-l`), `vodka-winapi` (H parser and `gen-tests -o <out.hln>`), `vodka-dev findfunc` (`.hln`, `.spec`, `.def`), `vodka-specgen manifest` (`.hln`, `.spec`, `.def`), `vodka-maker` (GNU `Makefile`), `vodka-ci` (`./build.sh` workflows and Containerfiles), and `vodka/src/cli/core.hln` status banner.
- Updated `VODKADLLPATH` lookup priority and strict per-DLL override routing.
- Isolated per-game compatibility hooks and overrides from Tier 1 core runtime paths to prevent cross-title regressions.
- Standardized repository licensing, CLI banners, badges, and static documentation.
- Relicensed Vodka from `Apache-2.0` to `BSD-3-Clause` across `LICENSE`, `NOTICE`, badges, documentation, `szLicensing`, and source SPDX headers.

### Fixed
- Fresh host source-build launch failure when launching games through Pisco.
- WASAPI/ALSA audio crackling and buffer latency issues (verified with audio regression tests).
- Win64 XMM thunk ABI handling, UCRT/ordinal loader resolution, IOCP timeout waits, and window border client sizing.
- Multi-monitor resolution detection, pointer confinement across monitors, and 9 Kings exit hang.
- Deep Rock Galactic XAudio2 playback, unrestricted mouse look, and startup/continue crashes.
- Balatro LuaJIT low-memory allocation support, default Windows environment variables, and game-local runtime loading.
- Phasmophobia startup exception unwinding crashes and background thread message handling.

### Removed
- Removed all `.zig` files from the repository (`build.zig`, `vodka/build/dll_manifest.zig`, `vodka/src/vk_vendor_quirks.zig`, `vodka/src/ntdll/*.zig`, `vodka/src/dlls/**/*.zig`, and `_p1d_build_shim.zig`), along with `zig-out/`, `.zig-cache/`, and all legacy Zig emitter/toolchain flags across Vodka's tools and tests.
