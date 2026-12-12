# Vodka — Standalone H + Assembly Windows Compatibility Runtime

Vodka is a standalone Windows compatibility runtime built from scratch in **H** and **inline assembly** for [Pisco](https://github.com/buntatoes/pisco), currently aimed exclusively at **FreeBSD**.

## Design Principles

- **H + Inline Assembly**: The build driver (`vodka/build/*.hln`, `win_arm64_chkstk.s`), Linux ELF loaders/preloaders, NT kernel daemon, dual X11/XWayland + opt-in Wayland display backends, Vulkan 1.4 WSI bridge, PE-to-Unix host module bridge (`unix_bridge.hln`), PipeWire/ALSA WASAPI audio engine, SEH/VEH signal-recovery engine, PE64 & 32-bit WoW64 executors, Windows PE DLLs, developer CLI tools, and 522 H unit/contract test files are written in standalone H (`.hln`) and assembly (`0` `.zig` files).
- **Standalone BSD-3-Clause Codebase**: 100% original code under [LICENSE](LICENSE) (`BSD-3-Clause`), with zero legacy C build systems (`autoconf`, `make`, or external C runtime trees).
- **Direct OS / Hardware Integration**: Native Linux `/dev/ntsync`, `epoll`, `AF_UNIX` binary RPC, `sigaction` → Windows SEH/VEH, hardware `CS=0x23` 32-bit WoW64 execution, real `CPUID`/`XGETBV(0)` + sysfs CPU topology (`EfficiencyClass` hybrid P/E-cores, X3D L3 domains, `sched_setaffinity`), X11/XWayland (default for Steam Overlay `LD_PRELOAD`) + direct Wayland wire protocol (`wl_shm`, `xdg-shell`, `wp_fractional_scale_v1`, `wp_viewporter`, `wp_cursor_shape_v1`, `zwp_confined_pointer_v1`, `wp_linux_drm_syncobj_manager_v1`, `wp_tearing_control_manager_v1`), dynamic `libvulkan.so.1`, from-scratch H `nvapi64.dll` / `nvapi.dll` (`atiadlxx.dll`), Linux `evdev` + `FF_RUMBLE` controllers, and async ring-buffered PipeWire/ALSA WASAPI audio.

## Building & Testing

Requires **H (`hlc`)**, `clang`, `ld.lld`, `llvm-dlltool`, `llvm-strip` (or `strip`), `gcc` (with `-m32` multilib for `i386-unix`), `aarch64-linux-gnu-gcc` (for cross-arch `aarch64-unix` loaders), and MinGW-w64 import libraries (`x86_64-w64-mingw32`, `i686-w64-mingw32`):

```sh
# Build all host binaries, native libraries, NLS tables, and multi-arch PE modules into out/
./build.sh --optimize=ReleaseSafe

# Run all 522 H unit and behavioral contract test files
./build.sh test
```

### `./build.sh` Commands & Options

`./build.sh` compiles `vodka/build/main.hln` (`runner.hln`, `specs.hln`, `dll_manifest.hln`) into `.vodka-cache/vbuild` and runs the selected command:

- **Commands:** `build` (default), `test`, `clean`, `help`

| Option | Default | Description |
| :--- | :--- | :--- |
| `--prefix=<dir>` | `out` | Output prefix directory (`--out=<dir>` also accepted). |
| `--optimize=<mode>` | `ReleaseSafe` | Optimization mode: `Debug`, `ReleaseSafe`, `ReleaseFast`, or `ReleaseSmall`. |
| `--multi-arch=<bool>` | `true` | Cross-compile `vodka-loader`, `vodka64`, `vodka-preloader`, and `vodka64-preloader` across Unix targets (`x86_64`, `i386`, `aarch64`). |
| `--with-pe-dlls=<bool>` | `true` | Cross-compile standalone H Windows PE DLLs (`x86_64-windows`, `i386-windows`, and `aarch64-windows`) and PE verification executables. |
| `--dll-set=<tier>` | `full` | Windows PE DLL tier to build: `core`, `gaming`, or `full`. |
| `--cpu=<name>` | `x86-64-v2` | Target `x86_64` microarchitecture passed to `hlc`. |
| `--sysroot=<dir>` | `""` | Sysroot directory passed to `hlc` and the native linker (e.g., to target an external `glibc 2.31` sysroot). |
| `--h-runtime=<path>` | `""` | Override path to `libhl_runtime_h.o`. |
| `--filter=<substr>` | `""` | Only run test files matching `<substr>` (with `test`). |
| `-j<N>`, `--jobs=<N>` | auto | Parallel worker count. |
| `-f`, `--force` | `false` | Ignore stamp cache in `.vodka-cache/` and rebuild all targets. |

## Build Artifacts (`out/`)

### Core Runtime & Prefix Binaries (`out/bin/` — 12 of 31 ELF binaries)
- `vodka` — top-level CLI launcher (`VODKADLLPATH` / sibling `ntdll.so` loader invoking `vodka_main`)
- `vodka-loader` & `vodka64` — ELF runtime loaders exporting `vodka_r_debug` and `vodka_main_preload_info`
- `vodka-preloader` & `vodka64-preloader` — freestanding static-PIE Linux ELF address-space reservers (`--no-gc --freestanding`, zero libc, zero ELF relocations, honoring `VODKAPRELOADRESERVE`)
- `vodkaserver` — native NT kernel daemon (43-opcode AF_UNIX binary RPC, `epoll`, `/dev/ntsync` probe, registry, handles, pipes, mailslots, IOCP, atoms, jobs, file locks)
- `vodkaboot` — native prefix bootstrapper initializing `$VODKAPREFIX` (`drive_c/users/steamuser/` Auto-Cloud layout, legacy symlinks, `dosdevices`, PE DLL symlinks, `VODKA REGISTRY Version 2` hives)
- `vodkapath` — POSIX ↔ Windows drive path translator CLI
- `vodka-pe` — PE32/PE64 header inspector, export resolver, and direct executor
- `vodka-wayland`, `vodka-audio`, & `vodka-audio-diag` — standalone Wayland display, PipeWire/ALSA audio, and WASAPI audio diagnostic tools

### Native Shared Libraries (`out/lib/`)
- `libvodka_ntdll.so` & `lib/vodka/<arch>-unix/ntdll.so` — core PE64 & 32-bit WoW64 (`CS=0x23`) loader/executor with strict per-DLL domain dispatch (`dll_domain.hln`, `dll_dispatch.hln`), full `PEB64`/`TEB64`/`FastPebLock`/`RtlUserProcessParameters`, OS-backed `Nt*` syscalls, neutral Win32/CRT thunk subsystems (`win32_base_thunks.hln`, `win32_user_io_thunks.hln`, `ucrt_sys_thunks.hln`, `ucrt/*.hln`, `msvcp_win32_thunks.hln`, `win32_legacy_crt_thunks.hln`), `x86_64` `.pdata`/`.xdata` SEH & `sigaction` VEH recovery, dual X11/XWayland + opt-in Wayland display backends, Vulkan 1.4 ICD + WSI swapchain bridge, PE-to-Unix `.so` ABI bridge (`unix_bridge.hln`), Linux↔Win64 Steam callback repacking (`steam_bridge.hln`), DXGI/D3D11 adapter bridge, explicit `WindowLifecycle` / `PresentationMode` / cursor shape & pointer confinement + 1024-slot per-thread futex message queues (`user32/`), WinSock2 + XInput thunks, and async ring-buffered PipeWire/ALSA WASAPI `IAudioClient`/`IAudioRenderClient` COM vtables (`audio_thunks.hln`)
- `libvodkawayland.so` — zero-dependency Wayland client driver & GUI bridge
- `libvodka_audio.so` — PipeWire + ALSA WASAPI ring-buffer engine

### Build & Developer CLI Toolchain (`out/bin/` — 19 of 31 ELF binaries)
- `vodka-build`, `vodka-ci`, `vodka-dbg`, `vodka-dev`, `vodka-dump`, `vodka-gcc`, `vodka-idl`, `vodka-install`, `vodka-makedep`, `vodka-maker`, `vodka-mc`, `vodka-proto`, `vodka-rc`, `vodka-sfnt2fon`, `vodka-specgen`, `vodka-triple`, `vodka-unicode`, `vodka-winapi`, `vodka-xftmpl`

### Cross-Compiled Windows PE Modules (`out/lib/vodka/{x86_64,i386,aarch64}-windows/`)
- **622** cross-compiled Windows PE DLLs per architecture (**731** total manifest modules per architecture including `.cpl`, `.drv`, `.sys`, `.ocx`, `.tlb`, `.acm`, `.ax`, `.ds`, `.msstyles`, `.dll16`/`.drv16`/`.exe16`/`.vxd`, and `ntoskrnl.exe`) defined in `vodka/build/dll_manifest.hln` (`aarch64-windows` links against `vodka/build/win_arm64_chkstk.s`)
- **116** native Windows CLI utilities and system programs (`x86_64-windows`, including `cmd.exe`, `hostname.exe`, `whoami.exe`, `regedit.exe`, `taskmgr.exe`, `explorer.exe`, `vodkacfg.exe`, `vodkaconsole.exe`, `vodkadbg.exe`, etc.) plus `ntoskrnl.exe` (`870` total files in `out/lib/vodka/x86_64-windows/`)
- **23** live PE64 verification executables (`x86_64-windows`, including `vodka_os_test.exe`, `vodka_gui_smoke.exe`, `vodka_vk_test.exe`, `vodka_vk_triangle.exe`, `vodka_vk_3d.exe`, `vodka_server_rpc_test.exe`, `vodka_dxgi_d3d11_test.exe`, `vodka_phase{1..8}_*_test.exe`) and `vodka_wow64_smoke.exe` (`i386-windows`, `732` total files)

### Data & Localization (`out/share/`)
- `vodka/vodka.inf` — standalone prefix setup INF
- `vodka/vodka_info.plist.in` — bundle metadata template
- `vodka/nls/` — 7 standalone binary `.nls` codepage, locale, normalization, and sort tables emitted by `vodka-unicode` (`l_intl.nls`, `c_1252.nls`, `c_437.nls`, `c_28591.nls`, `c_65001.nls`, `normnfd.nls`, `sortdefault.nls`)
- `applications/vodka.desktop` — XDG desktop entry

## Environment Variables

- `VODKAPREFIX` — target Vodka prefix directory (default: `~/.vodka` / `/tmp/vodka-prefix`)
- `VODKADLLPATH` — colon-separated search directories for native `.so` and Windows PE `.dll` modules
- `VODKADLLOVERRIDES` (falls back to `PROTON_DLL_OVERRIDES`) — semicolon-separated DLL override rules supporting comma-separated DLL lists and wildcard `*` fallback, with modes:
  - `n` / `native` — load native (game/prefix) PE DLL only
  - `b` / `builtin` — load Vodka built-in DLL only
  - `n,b` — prefer native, fall back to built-in
  - `b,n` — prefer built-in, fall back to native
  - `d` / `disabled` (or empty `dll=`) — disable loading the DLL
  - Example: `VODKADLLOVERRIDES="d3d11,dxgi=n,b;foo=d;*=b,n"`
- `PROTON_ENABLE_WAYLAND=1` / `VODKA_FORCE_WAYLAND=1` — opt into Vodka's native Wayland display backend instead of the default X11/XWayland backend (also enabled automatically when `GAMESCOPE_WAYLAND_DISPLAY` is set)
- `VODKAPRELOADRESERVE` — hex address range `<start>-<end>` reserved by `vodka-preloader` / `vodka64-preloader`

## Architecture Notes

- **Preloaders (`vodka/src/preloader/`)**: Freestanding static-PIE Linux ELF binaries (`vodka-preloader`, `vodka64-preloader`; `--no-gc --freestanding`, zero libc, zero ELF relocations). Reserve Win32 address-space regions, load the target loader and `PT_INTERP` (`ld-linux`), expose `_r_debug`/`_r_debug_state`, patch `vodka_r_debug` and `vodka_main_preload_info`, rewrite `auxv`, and hand off to `ld-linux`.
- **Dual Display Backends, Cursor/Pointer Confinement & Unified GDI Handle Management (`vodka/src/ntdll/gui_thunks.hln`, `vodka/src/ntdll/user32/cursor.hln`, `vodka/src/ntdll/ucrt/ue5_win32.hln`, `vodka/src/ntdll/ucrt_sys_thunks.hln`, `vodka/src/ntdll/vk_thunks.hln`)**: Defaults to **X11 / XWayland** (`DISPLAY`) when available so Steam Overlay `LD_PRELOAD` hooks work cleanly. Switches to Vodka's native **Wayland** backend when `PROTON_ENABLE_WAYLAND=1`, `VODKA_FORCE_WAYLAND=1`, or `GAMESCOPE_WAYLAND_DISPLAY` is set (or when `DISPLAY` is absent), with XRandR / Wayland output refresh-rate and display-extent queries, native X11 (`XCreateFontCursor` / `XcursorImageLoadCursor`) and Wayland (`wp_cursor_shape_v1` / `zwp_confined_pointer_v1`) cursor shape & pointer confinement with Windows `.cur` / `CreateCursor` AND+XOR bitmask decoding and blank-cursor detection, populated `CREATESTRUCT` delivery on `WM_CREATE`, `USER32!SetClassLongPtrW/A`, synchronous Win32 `WM_WINDOWPOSCHANGED` → `WM_MOVE` / `WM_SIZE` dispatch from `SetWindowPos` and `MoveWindow` through `DefWindowProc`, and unified `GDI32!DeleteObject` cleanup in `ue5_win32.thunk_delete_object` (routed from `ucrt_sys_thunks.hln`, managing `g_gdi_objs` with `gdi_max = 4096`, stock objects, `dxgi_crt_thunks.thunk_delete_object`, and `gui_thunks.delete_brush_object`, while `gui_thunks.resolve_for_domain` excludes `DeleteObject` from `.user_imm_uia` and limits `.gdi_dwm` to `CreateSolidBrush`/`GetStockObject`).
- **Async Ring-Buffered WASAPI / PipeWire / ALSA Audio & Atomic WinSock2 (`vodka/src/ntdll/audio_thunks.hln`, `vodka/src/ntdll/win32_user_io_thunks.hln`)**: Decouples game audio mixing threads from host audio I/O via per-client isolated concurrent WASAPI `IAudioClient` / `IAudioRenderClient` / `IAudioCaptureClient` instances draining atomic ring buffers into PipeWire/ALSA with `snd_pcm_delay`-paced backpressure, automatic short-write and xrun recovery (`write_alsa_frames_with_retry`), initial silence pre-roll, prompt event-driven WASAPI client signaling, WinMM `waveOut` capability queries + `CALLBACK_FUNCTION` notifications, and atomic Winsock2 `WSASendTo`/`WSARecvFrom` I/O.
- **PE-to-Unix Host Bridge & Steam Callback Repacking (`vodka/src/ntdll/unix_bridge.hln`, `vodka/src/ntdll/steam_bridge.hln`)**: Clean BSD-3-Clause registry and Win64-to-SysV calling-convention boundary allowing Windows PE modules (such as native bridges or locally discovered host runtime modules on `VODKADLLPATH`) to load companion Linux `.so` libraries and invoke C-ABI dispatch tables, paired with Linux↔Win64 Steam callback struct layout repacking (`win64_callback_size` / `repack_linux_to_win64_callback`).
- **3-Tier Layered Compatibility & Direct-Hook (`GameHooks`) Architecture (`vodka/src/ntdll/game_fixes.hln`, `vodka/src/ntdll/engines/`, `vodka/src/ntdll/games/`, `contracts_test.hln`)**: Universal Windows/NT/Win32 fixes live in Tier 1 core subsystems with concrete `CorePolicy` defaults and zero game-specific branches; reusable engine `PolicyOverrides` & hook bundles (`generic.hln`, `unity.hln`, `ue4.hln`, `ue5.hln`, `sdl_love.hln`, selectable via `PISCO_ENGINE`) live in Tier 2; and title-specific profiles (`games/g<appid>_<slug>.hln`) live in Tier 3. Only the active title's profile (matched by Steam AppID via `PISCO_APPID` / `STEAM_COMPAT_APP_ID` / `SteamAppId` or case-insensitive executable basename) and its engine bundle are bound at startup, resolving `CorePolicy |> Engine.overrides |> Game.overrides` and exposing zero-overhead optional `GameHooks` (`on_process_init`, `resolve_thunk`, `on_window_create`, `on_window_message`, `on_cursor_visibility`, `on_pointer_confine`) wired directly into `unixlib.hln`, `main.hln`, `loader.hln`, and `gui_thunks.hln`. `contracts_test.hln` verifies Win32/NT replay contracts and profile isolation. See [docs/GAME_HOOKS.md](docs/GAME_HOOKS.md).
- **SEH / VEH (`vodka/src/ntdll/seh.hln`)**: Registers PE64 `.pdata` exception tables on load, implements `RtlLookupFunctionEntry` and `.xdata` `RtlVirtualUnwind`, installs Linux `sigaction(SA_SIGINFO)` handlers translating `SIGSEGV`/`SIGBUS`/`SIGFPE`/`SIGILL`/`SIGTRAP` into Windows `EXCEPTION_POINTERS`, and supports full `EXCEPTION_CONTINUE_EXECUTION` register restoration.
- **WoW64 (`vodka/src/ntdll/wow64.hln`)**: Maps `i386` PE32 images below 4 GiB (`MAP_32BIT`), applies `HIGHLOW` relocations, sets flat 32-bit `DS`/`ES` (`0x2B`), enters hardware 32-bit compatibility mode (`CS=0x23`), and bridges 32-bit `stdcall` API imports across a dynamic `CS=0x23 ↔ CS=0x33` call gate into Vodka's 64-bit runtime.
- **Vulkan WSI, GPU Quirks & Native H NVAPI / Thermal Telemetry (`vodka/src/vk_vendor_quirks.hln`, `vodka/src/wayland/vulkan.hln`, `vodka/src/ntdll/vk_thunks.hln`, `vodka/src/dlls/vulkan1.hln`, `vodka/src/dlls/gaming_extra/nvapi.hln`, `atiadlxx.hln`)**: Live-verified on **AMD RADV** (unclamped fast path) across X11/XWayland (`VK_KHR_xlib_surface`) and Wayland (`VK_KHR_wayland_surface`, with `wp_linux_drm_syncobj_manager_v1` explicit sync and `wp_tearing_control_manager_v1`), with real `VkPhysicalDeviceDriverProperties` probing, `vkCreateBufferView`/`vkDestroyBufferView` texel-buffer forwarding, `_win32` ↔ `_fd` device extension translation, safe `minImageCount` clamping, read-only Linux `hwmon` GPU temperature telemetry (`/sys/class/drm/card*/device/hwmon/hwmon*/temp1_input` wired into `NvAPI_GPU_GetThermalSettings` and `ADL_Overdrive5_Temperature_Get`), and experimental profile-based WSI quirks for **NVIDIA GTX 1000 (Pascal) – RTX 5000 (Blackwell)** (proprietary 555–580+ & Mesa NVK, paired with from-scratch H `nvapi64.dll` / `nvapi.dll` Reflex / GPU query exports) and **Intel Gen9.5 (HD/UHD 610–630) / Gen11 (Ice Lake) / Gen12 Xe / Arc / Xe2 / Xe3** (Mesa ANV: swapchain clamping and unified-memory iGPU VRAM synthesis).
- **CPU Topology & `evdev` Controllers (`vodka/src/ntdll/cpu_topology.hln`, `vodka/src/ntdll/net_input_thunks.hln`)**: Real `CPUID`/`XGETBV(0)` XSTATE validation (`GetEnabledXStateFeatures`), Linux sysfs CPU topology (`GetLogicalProcessorInformationEx`, `GetSystemCpuSetInformation`, real `sched_setaffinity`) exposing SMT siblings, **Intel 12th–15th Gen hybrid P/E-core `EfficiencyClass`**, and **AMD X3D dual-CCD L3 cache domains**; plus Linux `/dev/input/event*` (`evdev`) + `FF_RUMBLE` gamepad mapping (Xbox, DualSense/DS4, Switch Pro, handhelds) alongside `/dev/input/js*` fallback.
