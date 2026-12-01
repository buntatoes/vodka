// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows DLL domain classification and API-set forwarding map for strict per-DLL
// symbol and ordinal dispatch. Non-system / application-local PE modules classify
// as `.unknown` so their imports and `GetProcAddress` queries never bind to
// builtin Win32/NT/CRT thunks.

const std = @import("std");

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

pub fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

pub fn stripDllStem(dll_name: []const u8) []const u8 {
    var base = dll_name;
    if (std.mem.lastIndexOfAny(u8, base, "/\\")) |sep| {
        base = base[sep + 1 ..];
    }
    if (base.len >= 4 and asciiEqlIgnoreCase(base[base.len - 4 ..], ".dll")) {
        base = base[0 .. base.len - 4];
    }
    return base;
}

/// Maps Windows API-set contract names (`api-ms-win-*`, `ext-ms-win-*`) to their backing host DLL.
pub fn mapApiSetDll(dll_name: []const u8) []const u8 {
    const base = if (std.mem.lastIndexOfAny(u8, dll_name, "/\\")) |sep| dll_name[sep + 1 ..] else dll_name;
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-crt-")) return "ucrtbase.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-core-winrt-")) return "combase.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-core-com-")) return "combase.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-core-path-")) return "kernelbase.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-core-")) return "kernelbase.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-security-")) return "advapi32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-eventing-")) return "advapi32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-service-")) return "advapi32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-mm-")) return "winmm.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-gdi-")) return "gdi32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-devices-config-")) return "cfgmgr32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-shcore-") or std.ascii.startsWithIgnoreCase(base, "api-ms-win-shell-")) return "shell32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-shlwapi-") or std.ascii.startsWithIgnoreCase(base, "api-ms-win-core-shlwapi-")) return "shlwapi.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-downlevel-shlwapi-")) return "shlwapi.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-downlevel-ole32-")) return "ole32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-downlevel-advapi32-")) return "advapi32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-downlevel-version-")) return "version.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-downlevel-kernel32-")) return "kernel32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-downlevel-user32-")) return "user32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-downlevel-normaliz-")) return "normaliz.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-power-")) return "powrprof.dll";
    if (std.ascii.startsWithIgnoreCase(base, "api-ms-win-ntuser-")) return "user32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "ext-ms-win-ntuser-")) return "user32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "ext-ms-win-gdi-")) return "gdi32.dll";
    if (std.ascii.startsWithIgnoreCase(base, "ext-ms-win-")) return "kernelbase.dll";
    return dll_name;
}

/// Classifies a Windows DLL name into its strict dispatch domain, or `.unknown` for non-system DLLs.
pub fn classifyDll(dll_name: []const u8) DllDomain {
    const mapped = mapApiSetDll(dll_name);
    const stem = stripDllStem(mapped);
    if (stem.len == 0) return .unknown;

    if (asciiEqlIgnoreCase(stem, "ntdll")) return .ntdll;
    if (asciiEqlIgnoreCase(stem, "opengl32")) return .opengl32;
    if (asciiEqlIgnoreCase(stem, "vulkan-1")) return .vulkan;

    const dxgi_d3d_list = [_][]const u8{
        "dxgi", "d3d11", "d3d10", "d3d10_1", "d3d10core", "d3d9", "d3d8", "d3d12", "d3d12core",
    };
    for (dxgi_d3d_list) |d| {
        if (asciiEqlIgnoreCase(stem, d)) return .dxgi_d3d;
    }

    if (asciiEqlIgnoreCase(stem, "ucrtbase") or
        asciiEqlIgnoreCase(stem, "msvcrt") or
        std.ascii.startsWithIgnoreCase(stem, "msvcr") or
        std.ascii.startsWithIgnoreCase(stem, "vcruntime") or
        std.ascii.startsWithIgnoreCase(stem, "msvcp") or
        std.ascii.startsWithIgnoreCase(stem, "concrt") or
        std.ascii.startsWithIgnoreCase(stem, "vcomp"))
    {
        return .crt;
    }

    const user_list = [_][]const u8{
        "user32", "win32u", "imm32", "uiautomationcore", "comctl32", "comdlg32",
    };
    for (user_list) |d| {
        if (asciiEqlIgnoreCase(stem, d)) return .user_imm_uia;
    }

    const gdi_list = [_][]const u8{
        "gdi32", "gdi32full", "dwmapi", "uxtheme",
    };
    for (gdi_list) |d| {
        if (asciiEqlIgnoreCase(stem, d)) return .gdi_dwm;
    }

    const com_shell_list = [_][]const u8{
        "ole32", "combase", "oleaut32", "oleacc", "shell32", "shfolder", "shlwapi", "shcore", "propsys",
    };
    for (com_shell_list) |d| {
        if (asciiEqlIgnoreCase(stem, d)) return .ole_com_shell;
    }

    const net_list = [_][]const u8{
        "ws2_32", "wsock32", "mswsock", "iphlpapi", "winhttp", "wininet", "dnsapi", "wldap32",
    };
    for (net_list) |d| {
        if (asciiEqlIgnoreCase(stem, d)) return .winsock_net;
    }

    const audio_list = [_][]const u8{
        "winmm", "dsound", "mmdevapi", "avrt", "ksuser",
    };
    for (audio_list) |d| {
        if (asciiEqlIgnoreCase(stem, d)) return .audio_mm;
    }

    if (asciiEqlIgnoreCase(stem, "hid") or asciiEqlIgnoreCase(stem, "dinput8") or std.ascii.startsWithIgnoreCase(stem, "xinput")) {
        return .xinput_hid;
    }

    const kernel_sys_list = [_][]const u8{
        "kernel32", "kernelbase", "advapi32", "sechost",
        "bcrypt",   "bcryptprimitives", "crypt32", "cryptsp", "cryptbase", "ncrypt", "wintrust", "secur32", "sspicli",
        "version",  "psapi",    "dbghelp",  "imagehlp", "setupapi", "cfgmgr32",
        "powrprof", "normaliz", "rpcrt4",   "ktmw32",   "msi", "userenv", "wtsapi32", "netapi32", "mpr", "pdh",
    };
    for (kernel_sys_list) |d| {
        if (asciiEqlIgnoreCase(stem, d)) return .kernel_advapi_sys;
    }

    return .unknown;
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
