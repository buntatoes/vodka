// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows DLL domain classification and API-set forwarding map for strict per-DLL
// symbol and ordinal dispatch. Core implementation lives in dll_domain.hln and is
// emitted to zero-std Zig by `hlc --no-gc --freestanding --emit-zig` during build.

const std = @import("std");
const h = @import("dll_domain_h");

pub const DllDomain = enum(u8) {
    /// Non-system / third-party / game-local PE DLL (e.g. love.dll, SDL2.dll, UnityPlayer.dll).
    unknown = 0,
    /// Native NT kernel boundary (`ntdll.dll`).
    ntdll,
    /// Win32 base OS, security, crypto, device/setup, and diagnostics DLLs.
    kernel_advapi_sys,
    /// Windowing, messaging, IME, UI Automation, and common controls (`user32`, `imm32`, `uiautomationcore`, `comctl32`).
    user_imm_uia,
    /// Graphics Device Interface, Desktop Window Manager, and visual styles (`gdi32`, `dwmapi`, `uxtheme`).
    gdi_dwm,
    /// COM, WinRT, OLE Automation, and Windows Shell (`ole32`, `combase`, `oleaut32`, `shell32`, `shlwapi`, `shcore`).
    ole_com_shell,
    /// C / C++ runtime libraries (`ucrtbase`, `msvcrt`, `msvcr*`, `vcruntime*`, `msvcp*`, `concrt*`, `vcomp*`).
    crt,
    /// Networking, Winsock, HTTP, DNS, IP Helper, and LDAP (`ws2_32`, `wsock32`, `mswsock`, `iphlpapi`, `winhttp`, `wininet`, `wldap32`).
    winsock_net,
    /// Multimedia timers, waveform audio, WASAPI, DirectSound, and AVRT (`winmm`, `dsound`, `mmdevapi`, `avrt`).
    audio_mm,
    /// Gamepad XInput and HID device stacks (`xinput*`, `hid`).
    xinput_hid,
    /// OpenGL / WGL ICD router (`opengl32.dll`).
    opengl32,
    /// Vulkan loader (`vulkan-1.dll`).
    vulkan,
    /// DirectX Graphics Infrastructure & Direct3D entry points (`dxgi`, `d3d8`..`d3d12`).
    dxgi_d3d,
};

inline fn slicePtr(s: []const u8) [*c]u8 {
    return if (s.len == 0) null else @constCast(s.ptr);
}

pub fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    return h.vodka_ascii_eql_ignore_case(slicePtr(a), a.len, slicePtr(b), b.len);
}

pub fn stripDllStem(dll_name: []const u8) []const u8 {
    const r = h.vodka_strip_dll_stem(slicePtr(dll_name), dll_name.len);
    return dll_name[r.start .. r.start + r.len];
}

/// Maps Windows API-set contract names (`api-ms-win-*`, `ext-ms-win-*`) to their backing host DLL.
pub fn mapApiSetDll(dll_name: []const u8) []const u8 {
    const mapped = h.vodka_map_api_set_dll(slicePtr(dll_name), dll_name.len);
    if (mapped.len > 0 and mapped.ptr != null) {
        return mapped.ptr[0..mapped.len];
    }
    return dll_name;
}

/// Classifies a Windows DLL name into its strict dispatch domain, or `.unknown` for non-system DLLs.
pub fn classifyDll(dll_name: []const u8) DllDomain {
    return @enumFromInt(@intFromEnum(h.vodka_classify_dll(slicePtr(dll_name), dll_name.len)));
}

test "classifyDll maps Windows system DLLs to exact domains and rejects third-party DLLs" {
    try std.testing.expectEqual(DllDomain.ntdll, classifyDll("ntdll.dll"));
    try std.testing.expectEqual(DllDomain.kernel_advapi_sys, classifyDll("KERNEL32.DLL"));
    try std.testing.expectEqual(DllDomain.kernel_advapi_sys, classifyDll("api-ms-win-core-synch-l1-2-0.dll"));
    try std.testing.expectEqual(DllDomain.user_imm_uia, classifyDll("user32.dll"));
    try std.testing.expectEqual(DllDomain.gdi_dwm, classifyDll("GDI32.dll"));
    try std.testing.expectEqual(DllDomain.ole_com_shell, classifyDll("api-ms-win-core-winrt-string-l1-1-0.dll"));
    try std.testing.expectEqual(DllDomain.crt, classifyDll("api-ms-win-crt-stdio-l1-1-0.dll"));
    try std.testing.expectEqual(DllDomain.crt, classifyDll("MSVCP140.dll"));
    try std.testing.expectEqual(DllDomain.crt, classifyDll("msvcr120.dll"));
    try std.testing.expectEqual(DllDomain.opengl32, classifyDll("opengl32.dll"));
    try std.testing.expectEqual(DllDomain.vulkan, classifyDll("vulkan-1.dll"));
    try std.testing.expectEqual(DllDomain.dxgi_d3d, classifyDll("d3d11.dll"));
    try std.testing.expectEqual(DllDomain.winsock_net, classifyDll("WS2_32.dll"));
    try std.testing.expectEqual(DllDomain.audio_mm, classifyDll("winmm.dll"));
    try std.testing.expectEqual(DllDomain.xinput_hid, classifyDll("xinput1_4.dll"));

    // Application / engine / middleware DLLs must never match a system domain.
    try std.testing.expectEqual(DllDomain.unknown, classifyDll("love.dll"));
    try std.testing.expectEqual(DllDomain.unknown, classifyDll("SDL2.dll"));
    try std.testing.expectEqual(DllDomain.unknown, classifyDll("UnityPlayer.dll"));
    try std.testing.expectEqual(DllDomain.unknown, classifyDll("GameAssembly.dll"));
    try std.testing.expectEqual(DllDomain.unknown, classifyDll("fmodstudio.dll"));
    try std.testing.expectEqual(DllDomain.unknown, classifyDll("steam_api64.dll"));
}
