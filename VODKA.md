# Vodka — Native Zig + Assembly Windows Compatibility Runtime

Vodka is a standalone Windows compatibility runtime built from scratch in **Zig** and **inline assembly** for Linux and [Pisco](https://github.com/buntatoes/pisco).

## Design Principles

- **Zig + Inline Assembly**: Core loaders, NT kernel daemon, Wayland display driver, Vulkan 1.4 WSI bridge, PipeWire/ALSA WASAPI audio engine, SEH/VEH signal-recovery engine, PE64 & 32-bit WoW64 executors, Windows PE DLLs, and developer tools are written in Zig with explicit architecture-specific inline assembly (`x86_64`, `i386`, `aarch64`, `arm`).
- **Standalone Apache-2.0 Codebase**: 100% original code under [LICENSE](LICENSE) (`Apache-2.0`), with zero legacy C build systems (`autoconf`, `make`, or external C runtime trees).
- **Direct OS / Hardware Integration**: Native Linux `/dev/ntsync`, `epoll`, `AF_UNIX` binary RPC, `sigaction` → Windows SEH/VEH, hardware `CS=0x23` 32-bit WoW64 execution, direct Wayland wire protocol (`wl_shm`, `xdg-shell`, `wp_fractional_scale_v1`, `wp_viewporter`), dynamic `libvulkan.so.1`, and PipeWire/ALSA audio.

## Building & Testing

Requires **Zig 0.17.1+**:

```sh
# Build all host binaries, native libraries, NLS tables, and multi-arch PE modules
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true

# Run all unit tests (loader, preloader, ntdll, SEH, WoW64, Vulkan WSI, WinSock2, WASAPI, Wayland, server, tools)
zig build test
```

## Build Artifacts (`zig-out/`)

### Core Runtime Binaries (`zig-out/bin/`)
- `vodka` — top-level CLI launcher (`VODKADLLPATH` / sibling `ntdll.so` loader invoking `vodka_main`)
- `vodka-loader` & `vodka64` — ELF runtime loaders exporting `vodka_r_debug` and `vodka_main_preload_info`
- `vodka-preloader` — freestanding static-PIE ELF address-space reserver (`link_libc = false`, zero ELF relocations, honors `VODKAPRELOADRESERVE`)
- `vodkaserver` — native NT kernel daemon (43-opcode AF_UNIX binary RPC, `epoll`, `/dev/ntsync` probe, registry, handles, pipes, mailslots, IOCP, atoms, jobs, file locks)
- `vodkaboot` — native prefix bootstrapper initializing `$VODKAPREFIX` (`drive_c`, `dosdevices`, PE DLL symlinks, `VODKA REGISTRY Version 2` hives)
- `vodkapath` — POSIX ↔ Windows drive path translator CLI
- `vodka-pe` — PE32/PE64 header inspector, export resolver, and direct executor
- `vodka-wayland` & `vodka-audio` — standalone Wayland display & PipeWire/ALSA audio diagnostic tools

### Native Shared Libraries (`zig-out/lib/`)
- `libvodka_ntdll.so` & `lib/vodka/<arch>-unix/ntdll.so` — core PE64 & 32-bit WoW64 (`CS=0x23`) loader/executor, full `PEB64`/`TEB64`/`FastPebLock`/`RtlUserProcessParameters`, OS-backed `Nt*` syscalls, UCRT/MinGW startup thunks, x86_64 `.pdata`/`.xdata` SEH & `sigaction` VEH recovery, Vulkan 1.4 ICD + WSI swapchain bridge, DXGI/D3D11 adapter bridge, Win32 128-entry message queue + GUI thunks, WinSock2 + XInput thunks, and WASAPI `IAudioClient`/`IAudioRenderClient` COM vtables
- `libvodkawayland.so` — zero-dependency Wayland client driver & GUI bridge
- `libvodka_audio.so` — PipeWire + ALSA WASAPI ring-buffer engine

### Developer & Build Toolchain (`zig-out/bin/`)
- `vodka-idl`, `vodka-rc`, `vodka-mc`, `vodka-dump`, `vodka-build`, `vodka-gcc`, `vodka-makedep`, `vodka-maker`, `vodka-unicode`, `vodka-proto`, `vodka-sfnt2fon`, `vodka-xftmpl`, `vodka-install`, `vodka-winapi`, `vodka-specgen`, `vodka-devutils`, `vodka-ci`, `vodka-debug`

### Cross-Compiled Windows PE Modules (`zig-out/lib/vodka/{x86_64,i386,aarch64}-windows/`)
- **731** cross-compiled Windows PE DLLs across `x86_64-windows`, `i386-windows`, and `aarch64-windows` (`vodka/build/dll_manifest.zig`)
- **100+** native Windows CLI utilities (`cmd.exe`, `hostname.exe`, `whoami.exe`, `regedit.exe`, `taskmgr.exe`, `explorer.exe`, `vodkacfg.exe`, `vodkaconsole.exe`, `vodkadbg.exe`, etc.)
- Live PE64 & PE32 verification binaries (`vodka_wow64_smoke.exe`, `vodka_os_test.exe`, `vodka_gui_smoke.exe`, `vodka_vk_test.exe`, `vodka_vk_triangle.exe`, `vodka_vk_3d.exe`, `vodka_server_rpc_test.exe`, `vodka_dxgi_d3d11_test.exe`, `vodka_phase{1..8}_*_test.exe`)

### Data & Localization (`zig-out/share/vodka/`)
- `vodka.inf` — standalone prefix setup INF
- `nls/` — 7 standalone binary `.nls` codepage, locale, normalization, and sort tables emitted by `vodka-unicode`
- `vodka_info.plist.in` & `share/applications/vodka.desktop`

## Environment Variables

- `VODKAPREFIX` — target Vodka prefix directory (default: `~/.vodka` / `/tmp/vodka-prefix`)
- `VODKADLLPATH` — colon-separated search directories for native `.so` and Windows PE `.dll` modules
- `VODKADLLOVERRIDES` — semicolon-separated DLL override rules (`dll=d` / `dll=disabled`)
- `VODKAPRELOADRESERVE` — hex address range `<start>-<end>` reserved by `vodka-preloader`

## Architecture Notes

- **Preloader (`vodka/src/preloader/`)**: Freestanding static-PIE (`link_libc = false`, zero ELF relocations). Reserves Win32 address-space regions, loads the target loader and `PT_INTERP` (`ld-linux`), exposes `_r_debug`/`_r_debug_state`, patches `vodka_r_debug` and `vodka_main_preload_info`, rewrites `auxv`, and hands off to `ld-linux`.
- **SEH / VEH (`vodka/src/ntdll/seh.zig`)**: Registers PE64 `.pdata` exception tables on load, implements `RtlLookupFunctionEntry` and `.xdata` `RtlVirtualUnwind`, installs Linux `sigaction(SA_SIGINFO)` handlers translating `SIGSEGV`/`SIGBUS`/`SIGFPE`/`SIGILL`/`SIGTRAP` into Windows `EXCEPTION_POINTERS`, and supports full `EXCEPTION_CONTINUE_EXECUTION` register restoration.
- **WoW64 (`vodka/src/ntdll/wow64.zig`)**: Maps `i386` PE32 images below 4 GiB (`MAP_32BIT`), applies `HIGHLOW` relocations, sets flat 32-bit `DS`/`ES` (`0x2B`), enters hardware 32-bit compatibility mode (`CS=0x23`), and bridges 32-bit `stdcall` API imports across a dynamic `CS=0x23 ↔ CS=0x33` call gate into Vodka's 64-bit runtime.
- **Vulkan Wayland WSI & GPU Quirks (`vodka/src/vk_vendor_quirks.zig`, `vodka/src/wayland/vulkan.zig`, `vodka/src/ntdll/vk_thunks.zig`)**: Live-verified on **AMD RADV** (unclamped fast path) with experimental WSI quirk profiles for **NVIDIA RTX 2000+** (proprietary & NVK: FIFO Wayland presentation, DRM syncobj explicit sync, swapchain image count clamping) and **Intel Arc / Xe** (ANV: swapchain clamping and unified-memory iGPU VRAM synthesis).
