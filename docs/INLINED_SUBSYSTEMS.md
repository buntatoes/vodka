# Vodka — Planned & In-Progress Inlined Subsystems

To avoid unnecessary repository sprawl for tightly coupled Win32 runtime components, the following **from-scratch Zig subsystem namespaces** are planned / in progress directly inside **Vodka** (rather than maintained as separate repositories; dedicated `vodka/src/ouzo/` and `vodka/src/pumpkin/` directories are reserved namespaces rather than standalone directories today).

---

## 1. Ouzo *(Planned / In-Progress Namespace — target: `vodka/src/ntdll/` / future `vodka/src/ouzo/`)*
- **Planned to Replace:** `contrib/xalia` (legacy `.NET`/Mono gamepad-to-UI navigation helper)
- **Scope:** Vodka's planned **pure-Zig gamepad-to-Win32 HWND / UI Automation launcher navigator**. Ouzo will read Linux gamepad (`evdev` / XInput) navigation inputs and drive Win32 dialog/launcher focus, button activation, and window rules directly inside Vodka's native window/input subsystem — eliminating the `.NET Framework` / Mono dependency previously needed solely to navigate game launchers with a controller.

## 2. Pumpkin *(Planned / In-Progress Namespace — target: `vodka/src/dlls/` / future `vodka/src/pumpkin/`)*
- **Planned to Replace:** `icu/` (`icu-6.8.2-{x86,x86_64}.tar.xz` prebuilt MSVC C++ PE DLLs in Pisco)
- **Scope:** Vodka's planned **multi-architecture (`x86_64`, `i386`, `aarch64`) Unicode & CLDR runtime**, extending Vodka's existing pure-Zig Windows 10 `icu.dll` implementation with versioned `icuuc68.dll`, `icuin68.dll`, and `icudt68.dll` compatibility exports. Building Pumpkin directly inside Vodka removes prebuilt binary tarballs from Pisco and provides full `aarch64-windows` ICU support alongside `x86_64` and `i386`.
- **Licensing Note:** Implements open, royalty-free Unicode / UAX algorithms and CLDR data tables under Unicode-3.0 / Unicode-DFS-2016 data licensing.
