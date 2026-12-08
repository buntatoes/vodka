// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Strict per-DLL Win32 / NT / CRT / WGL / Vulkan symbol and ordinal dispatch router.
// Routes PE imports and `GetProcAddress` queries exclusively to the domain matching
// the requested Windows DLL, preventing cross-DLL symbol bleed and preventing
// application-local or third-party native DLLs from binding to builtin stubs.
// Keep every DLL in its own damn lane: flat global symbol soup is how one stray CRT export accidentally hijacks a completely unrelated subsystem and ruins everyone's weekend.

const std = @import("std");
pub const dll_domain = @import("dll_domain.zig");
pub const DllDomain = dll_domain.DllDomain;

const reg_thunks = @import("reg_thunks.zig");
const vk_thunks = @import("vk_thunks.zig");
const gl_thunks = @import("gl_thunks.zig");
const net_input_thunks = @import("net_input_thunks.zig");
const dinput8_thunks = @import("dinput8_thunks.zig");
const desktop_thunks = @import("desktop_thunks.zig");
const audio_thunks = @import("audio_thunks.zig");
const kernel_rpc_thunks = @import("kernel_rpc_thunks.zig");
const proc_thunks = @import("proc_thunks.zig");
const dxgi_crt_thunks = @import("dxgi_crt_thunks.zig");
const seh = @import("seh.zig");
const win32_deep_thunks = @import("win32_deep_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const os_thunks = @import("os_thunks.zig");
const unix_bridge = @import("unix_bridge.zig");
const gui_thunks = @import("gui_thunks.zig");
const win32_base_thunks = @import("win32_base_thunks.zig");
const win32_user_io_thunks = @import("win32_user_io_thunks.zig");
const ucrt_sys_thunks = @import("ucrt_sys_thunks.zig");
const msvcp_win32_thunks = @import("msvcp_win32_thunks.zig");
const win32_legacy_crt_thunks = @import("win32_legacy_crt_thunks.zig");
const loader = @import("loader.zig");

/// Resolves a named export strictly within the target Windows DLL's domain.
/// Returns `null` immediately for non-system / application-local DLLs (`.unknown`).
pub fn resolveDllExport(dll_name: []const u8, func_name: []const u8) ?usize {
    const domain = dll_domain.classifyDll(dll_name);
    return resolveDomainExport(domain, func_name);
}

pub fn resolveDomainExport(domain: DllDomain, func_name: []const u8) ?usize {
    return switch (domain) {
        .unknown => null,
        .opengl32 => gl_thunks.resolveForDomain(.opengl32, func_name),
        .vulkan => vk_thunks.resolveVkThunk(func_name),
        .dxgi_d3d => dxgi_crt_thunks.resolveForDomain(.dxgi_d3d, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.dxgi_d3d, func_name),
        .ntdll => unix_bridge.resolveUnixBridgeThunk(func_name) orelse
            crt_win32_thunks.resolveForDomain(.ntdll, func_name) orelse
            seh.resolveForDomain(.ntdll, func_name) orelse
            win32_deep_thunks.resolveForDomain(.ntdll, func_name) orelse
            win32_base_thunks.resolveForDomain(.ntdll, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.ntdll, func_name) orelse
            msvcp_win32_thunks.resolveForDomain(.ntdll, func_name) orelse
            dxgi_crt_thunks.resolveForDomain(.ntdll, func_name),
        .kernel_advapi_sys => loader.resolveKernelLoaderThunk(func_name) orelse
            reg_thunks.resolveRegThunk(func_name) orelse
            kernel_rpc_thunks.resolveKernelRpcThunk(func_name) orelse
            win32_base_thunks.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            proc_thunks.resolveProcThunk(func_name) orelse
            seh.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            win32_deep_thunks.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            crt_win32_thunks.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            os_thunks.resolveOsThunk(func_name) orelse
            desktop_thunks.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            win32_user_io_thunks.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            msvcp_win32_thunks.resolveForDomain(.kernel_advapi_sys, func_name) orelse
            win32_legacy_crt_thunks.resolveForDomain(.kernel_advapi_sys, func_name),
        .user_imm_uia => gui_thunks.resolveForDomain(.user_imm_uia, func_name) orelse
            win32_user_io_thunks.resolveForDomain(.user_imm_uia, func_name) orelse
            crt_win32_thunks.resolveForDomain(.user_imm_uia, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.user_imm_uia, func_name) orelse
            msvcp_win32_thunks.resolveForDomain(.user_imm_uia, func_name) orelse
            win32_legacy_crt_thunks.resolveForDomain(.user_imm_uia, func_name),
        .gdi_dwm => gui_thunks.resolveForDomain(.gdi_dwm, func_name) orelse
            gl_thunks.resolveForDomain(.gdi_dwm, func_name) orelse
            dxgi_crt_thunks.resolveForDomain(.gdi_dwm, func_name) orelse
            win32_user_io_thunks.resolveForDomain(.gdi_dwm, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.gdi_dwm, func_name) orelse
            msvcp_win32_thunks.resolveForDomain(.gdi_dwm, func_name) orelse
            win32_legacy_crt_thunks.resolveForDomain(.gdi_dwm, func_name),
        .ole_com_shell => desktop_thunks.resolveForDomain(.ole_com_shell, func_name) orelse
            win32_base_thunks.resolveForDomain(.ole_com_shell, func_name) orelse
            win32_user_io_thunks.resolveForDomain(.ole_com_shell, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.ole_com_shell, func_name) orelse
            win32_legacy_crt_thunks.resolveForDomain(.ole_com_shell, func_name),
        .crt => crt_win32_thunks.resolveForDomain(.crt, func_name) orelse
            dxgi_crt_thunks.resolveForDomain(.crt, func_name) orelse
            win32_deep_thunks.resolveForDomain(.crt, func_name) orelse
            win32_base_thunks.resolveForDomain(.crt, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.crt, func_name) orelse
            msvcp_win32_thunks.resolveForDomain(.crt, func_name) orelse
            win32_legacy_crt_thunks.resolveForDomain(.crt, func_name),
        .winsock_net => net_input_thunks.resolveForDomain(.winsock_net, func_name) orelse
            win32_user_io_thunks.resolveForDomain(.winsock_net, func_name) orelse
            win32_deep_thunks.resolveForDomain(.winsock_net, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.winsock_net, func_name) orelse
            win32_legacy_crt_thunks.resolveForDomain(.winsock_net, func_name),
        .audio_mm => audio_thunks.resolveAudioThunk(func_name) orelse
            net_input_thunks.resolveForDomain(.audio_mm, func_name) orelse
            win32_user_io_thunks.resolveForDomain(.audio_mm, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.audio_mm, func_name) orelse
            msvcp_win32_thunks.resolveForDomain(.audio_mm, func_name) orelse
            win32_legacy_crt_thunks.resolveForDomain(.audio_mm, func_name),
        .xinput_hid => dinput8_thunks.resolveDirectInputThunk(func_name) orelse
            net_input_thunks.resolveForDomain(.xinput_hid, func_name) orelse
            win32_user_io_thunks.resolveForDomain(.xinput_hid, func_name) orelse
            ucrt_sys_thunks.resolveForDomain(.xinput_hid, func_name),
    };
}

/// Resolves an ordinal export strictly within the target Windows DLL.
pub fn resolveDllOrdinal(dll_name: []const u8, ordinal: u16, fallback_stub: usize) ?usize {
    const mapped = dll_domain.mapApiSetDll(dll_name);
    const domain = dll_domain.classifyDll(mapped);
    if (domain == .unknown) return null;

    if (win32_base_thunks.resolveOrdinal(mapped, ordinal)) |addr| return addr;
    if (win32_user_io_thunks.resolveOrdinal(mapped, ordinal)) |addr| return addr;
    if (ucrt_sys_thunks.resolveOrdinal(mapped, ordinal)) |addr| return addr;
    if (msvcp_win32_thunks.resolveOrdinal(mapped, ordinal)) |addr| return addr;

    const stem = dll_domain.stripDllStem(mapped);
    if (dll_domain.asciiEqlIgnoreCase(stem, "ws2_32") or dll_domain.asciiEqlIgnoreCase(stem, "wsock32")) {
        return switch (ordinal) {
            1 => @intFromPtr(&net_input_thunks.thunkAccept),
            2 => @intFromPtr(&net_input_thunks.thunkBind),
            3 => @intFromPtr(&net_input_thunks.thunkClosesocket),
            4 => @intFromPtr(&net_input_thunks.thunkConnect),
            5 => @intFromPtr(&net_input_thunks.thunkGetpeername),
            6 => @intFromPtr(&net_input_thunks.thunkGetsockname),
            7 => @intFromPtr(&net_input_thunks.thunkGetsockopt),
            8 => @intFromPtr(&net_input_thunks.thunkHtonl),
            9 => @intFromPtr(&net_input_thunks.thunkHtons),
            10 => @intFromPtr(&net_input_thunks.thunkIoctlsocket),
            11 => @intFromPtr(&net_input_thunks.thunkInetAddr),
            12 => @intFromPtr(&win32_user_io_thunks.thunkInetNtoa),
            13 => @intFromPtr(&net_input_thunks.thunkListen),
            14 => @intFromPtr(&net_input_thunks.thunkHtonl),
            15 => @intFromPtr(&net_input_thunks.thunkHtons),
            16 => @intFromPtr(&net_input_thunks.thunkRecv),
            17 => @intFromPtr(&net_input_thunks.thunkRecvfrom),
            18 => @intFromPtr(&net_input_thunks.thunkSelect),
            19 => @intFromPtr(&net_input_thunks.thunkSend),
            20 => @intFromPtr(&net_input_thunks.thunkSendto),
            21 => @intFromPtr(&net_input_thunks.thunkSetsockopt),
            22 => @intFromPtr(&net_input_thunks.thunkShutdown),
            23 => @intFromPtr(&net_input_thunks.thunkSocket),
            57 => @intFromPtr(&net_input_thunks.thunkGethostname),
            111 => @intFromPtr(&net_input_thunks.thunkWSAGetLastError),
            112 => @intFromPtr(&net_input_thunks.thunkWSASetLastError),
            115 => @intFromPtr(&net_input_thunks.thunkWSAStartup),
            116 => @intFromPtr(&net_input_thunks.thunkWSACleanup),
            else => fallback_stub,
        };
    }
    if (dll_domain.asciiEqlIgnoreCase(stem, "comctl32") or dll_domain.asciiEqlIgnoreCase(stem, "wldap32")) {
        return fallback_stub;
    }
    return null;
}

fn resolvesInAnyDomain(sym: []const u8) bool {
    const all_domains = [_]DllDomain{
        .ntdll,
        .kernel_advapi_sys,
        .user_imm_uia,
        .gdi_dwm,
        .ole_com_shell,
        .crt,
        .winsock_net,
        .audio_mm,
        .xinput_hid,
        .opengl32,
        .vulkan,
        .dxgi_d3d,
    };
    for (all_domains) |d| {
        if (resolveDomainExport(d, sym) != null) return true;
    }
    return false;
}

test "dll_dispatch enforces strict per-DLL boundaries and rejects third-party DLLs" {
    // 1. Non-system / game / engine DLLs must NEVER bind to builtin Win32/CRT thunks.
    try std.testing.expect(resolveDllExport("love.dll", "malloc") == null);
    try std.testing.expect(resolveDllExport("SDL2.dll", "CreateWindowExW") == null);
    try std.testing.expect(resolveDllExport("UnityPlayer.dll", "VirtualAlloc") == null);
    try std.testing.expect(resolveDllExport("GameAssembly.dll", "EnterCriticalSection") == null);
    try std.testing.expect(resolveDllExport("fmodstudio.dll", "waveOutOpen") == null);
    try std.testing.expect(resolveDllExport("steam_api64.dll", "WSAStartup") == null);
    try std.testing.expect(resolveDllOrdinal("love.dll", 2, 0x1234) == null);

    // 2. Cross-DLL isolation: symbols only resolve on their owning Windows DLL domain.
    try std.testing.expect(resolveDllExport("kernel32.dll", "VirtualAlloc") != null);
    // 2b. Canonical ws2_32.dll ordinals (10=ioctlsocket, 11=inet_addr, 12=inet_ntoa).
    try std.testing.expectEqual(@as(?usize, @intFromPtr(&net_input_thunks.thunkIoctlsocket)), resolveDllOrdinal("ws2_32.dll", 10, 0));
    try std.testing.expectEqual(@as(?usize, @intFromPtr(&net_input_thunks.thunkInetAddr)), resolveDllOrdinal("ws2_32.dll", 11, 0));
    try std.testing.expectEqual(@as(?usize, @intFromPtr(&win32_user_io_thunks.thunkInetNtoa)), resolveDllOrdinal("ws2_32.dll", 12, 0));
    try std.testing.expect(resolveDllExport("kernel32.dll", "CreateWindowExW") == null);
    try std.testing.expect(resolveDllExport("kernel32.dll", "malloc") == null);
    try std.testing.expect(resolveDllExport("kernel32.dll", "wglCreateContext") == null);
    try std.testing.expect(resolveDllExport("kernel32.dll", "vkCreateInstance") == null);

    try std.testing.expect(resolveDllExport("user32.dll", "CreateWindowExW") != null);
    try std.testing.expect(resolveDllExport("user32.dll", "VirtualAlloc") == null);
    try std.testing.expect(resolveDllExport("user32.dll", "malloc") == null);
    try std.testing.expect(resolveDllExport("user32.dll", "CreateSolidBrush") == null);
    try std.testing.expect(resolveDllExport("gdi32.dll", "CreateSolidBrush") != null);
    try std.testing.expect(resolveDllExport("gdi32.dll", "SwapBuffers") != null);
    try std.testing.expect(resolveDllExport("gdi32.dll", "wglCreateContext") == null);

    try std.testing.expect(resolveDllExport("opengl32.dll", "wglCreateContext") != null);
    try std.testing.expect(resolveDllExport("opengl32.dll", "CreateFileW") == null);

    try std.testing.expect(resolveDllExport("vulkan-1.dll", "vkCreateInstance") != null);
    try std.testing.expect(resolveDllExport("vulkan-1.dll", "LoadLibraryA") == null);

    try std.testing.expect(resolveDllExport("ucrtbase.dll", "malloc") != null);
    try std.testing.expect(resolveDllExport("ucrtbase.dll", "__stdio_common_vsprintf") != null);
    try std.testing.expect(resolveDllExport("ucrtbase.dll", "CreateWindowExW") == null);
    try std.testing.expect(resolveDllExport("ucrtbase.dll", "VirtualAlloc") == null);

    try std.testing.expect(resolveDllExport("dxgi.dll", "CreateDXGIFactory1") != null);
    try std.testing.expect(resolveDllExport("dxgi.dll", "memcpy") == null);

    try std.testing.expect(resolveDllExport("ws2_32.dll", "WSAStartup") != null);
    try std.testing.expect(resolveDllExport("ws2_32.dll", "HeapAlloc") == null);

    // 3. Key cross-stack symbols resolve in their exact expected Windows DLLs.
    const critical = [_]struct { dll: []const u8, sym: []const u8 }{
        .{ .dll = "ntdll.dll", .sym = "RtlExitUserProcess" },
        .{ .dll = "ntdll.dll", .sym = "RtlGetVersion" },
        .{ .dll = "kernel32.dll", .sym = "FindClose" },
        .{ .dll = "kernel32.dll", .sym = "WaitForSingleObject" },
        .{ .dll = "kernel32.dll", .sym = "CopyFileW" },
        .{ .dll = "kernel32.dll", .sym = "CopyFileExW" },
        .{ .dll = "kernel32.dll", .sym = "CopyFile2" },
        .{ .dll = "kernel32.dll", .sym = "CompareStringW" },
        .{ .dll = "kernel32.dll", .sym = "CompareStringEx" },
        .{ .dll = "kernel32.dll", .sym = "SystemTimeToFileTime" },
        .{ .dll = "kernel32.dll", .sym = "SystemTimeToTzSpecificLocalTime" },
        .{ .dll = "api-ms-win-core-winrt-string-l1-1-0.dll", .sym = "WindowsCreateString" },
        .{ .dll = "shell32.dll", .sym = "CommandLineToArgvW" },
        .{ .dll = "shell32.dll", .sym = "SHGetFolderPathA" },
        .{ .dll = "ole32.dll", .sym = "CoCreateInstance" },
        .{ .dll = "oleaut32.dll", .sym = "SysAllocString" },
        .{ .dll = "msvcp140.dll", .sym = "?cout@std@@3V?$basic_ostream@DU?$char_traits@D@std@@@1@A" },
        .{ .dll = "winmm.dll", .sym = "timeGetTime" },
        .{ .dll = "avrt.dll", .sym = "AvSetMmThreadCharacteristicsW" },
        .{ .dll = "xinput1_4.dll", .sym = "XInputGetState" },
        .{ .dll = "hid.dll", .sym = "HidD_GetHidGuid" },
    };
    for (critical) |c| {
        try std.testing.expect(resolveDllExport(c.dll, c.sym) != null);
        try std.testing.expect(resolvesInAnyDomain(c.sym));
    }
    // Verify Kernel32 Co*/Sys* exports never bleed into OLE32/OLEAUT32 domains.
    try std.testing.expect(resolveDllExport("ole32.dll", "CopyFileW") == null);
    try std.testing.expect(resolveDllExport("oleaut32.dll", "SystemTimeToTzSpecificLocalTime") == null);
}
