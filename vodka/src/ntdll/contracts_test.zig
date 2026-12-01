// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Behavioral regression contract suite for Vodka's verified game lifecycles:
// 1. 9 Kings (Unity + DXGI): Clean process shutdown & worker GetMessageW wake even when
//    Unity's hidden non-surface helper windows remain open after DestroyWindow(main_hwnd).
// 2. Balatro (SDL2 + LOVE2D + OpenGL + LuaJIT):
//    - Hidden tiny WGL probe window create/destroy never triggers premature process shutdown.
//    - OpenGL direct drawable dispatches synchronous WM_WINDOWPOSCHANGED (with SWP_NOSIZE clear)
//      + WM_SIZE to WndProc when transitioning from 4K (3840x2160) to a 1080p monitor (1920x1080)
//      or vice versa, keeping GetClientRect, GetMonitorInfoW, and mouse coordinates 1:1.
//    - Generic Proton `steamuser` AppData environment (`getenv`, `_wgetenv`, `SHGetFolderPathW`)
//      resolves cleanly without leaking any host PII.
//    - LuaJIT `%.14g` formatting produces exact integer strings ("1", not "1.000").
// 3. DXGI/Vulkan Swapchain Isolation (9 Kings / DRG / Phasmophobia):
//    - Swapchain-scaled windows preserve logical client rect (1920x1080) and proportionally
//      scale X11 pointer coordinates on 4K / fractionally-scaled surfaces, with zero WM_WINDOWPOSCHANGED bleed.
// 4. Verified Game Profile Snapshot Freeze: Locks resolved FeatureFlags for registered titles.

const std = @import("std");
const os_thunks = @import("os_thunks.zig");
const gui_thunks = @import("gui_thunks.zig");
const ucrt_sys_thunks = @import("ucrt_sys_thunks.zig");
const msvcp_win32_thunks = @import("msvcp_win32_thunks.zig");
const win32_user_io_thunks = @import("win32_user_io_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const desktop_thunks = @import("desktop_thunks.zig");
const win32_deep_thunks = @import("win32_deep_thunks.zig");
const dll_dispatch = @import("dll_dispatch.zig");
const loader = @import("loader.zig");
const u32_types = @import("user32/types.zig");
const game_fixes = @import("game_fixes.zig");
const games_reg = @import("games/registry.zig");

const WS_VISIBLE: u32 = 0x10000000;
const WS_POPUP: u32 = 0x80000000;
const WM_SIZE: u32 = 0x0005;
const WM_WINDOWPOSCHANGED: u32 = 0x0047;

var g_saw_pos_changed: bool = false;
var g_last_pos_cx: i32 = 0;
var g_last_pos_cy: i32 = 0;
var g_saw_wm_size_w: i32 = 0;
var g_saw_wm_size_h: i32 = 0;

fn dummyWndProc(hwnd: usize, msg: u32, wparam: usize, lparam: isize) callconv(if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c) isize {
    if (msg == WM_WINDOWPOSCHANGED and lparam != 0) {
        const wp: *const u32_types.WindowPos = @ptrFromInt(@as(usize, @bitCast(lparam)));
        if ((wp.flags & 0x0001) == 0) { // SWP_NOSIZE must be clear so SDL2 resizes
            g_saw_pos_changed = true;
            g_last_pos_cx = wp.cx;
            g_last_pos_cy = wp.cy;
        }
        return gui_thunks.thunkDefWindowProcW(hwnd, msg, wparam, lparam);
    }
    if (msg == WM_SIZE) {
        const ulp: usize = @bitCast(lparam);
        g_saw_wm_size_w = @intCast(ulp & 0xFFFF);
        g_saw_wm_size_h = @intCast((ulp >> 16) & 0xFFFF);
        return 0;
    }
    return 0;
}

const WorkerCtx = struct {
    started: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    exited: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    ret_code: std.atomic.Value(i32) = std.atomic.Value(i32).init(-99),
};

fn workerGetMessageThread(ctx: *WorkerCtx) void {
    ctx.started.store(true, .release);
    var msg = std.mem.zeroes(gui_thunks.Msg);
    const r = gui_thunks.thunkGetMessageW(&msg, 0, 0, 0);
    ctx.ret_code.store(r, .release);
    ctx.exited.store(true, .release);
}

test "contract: 9 Kings clean exit wakes worker GetMessageW despite Unity hidden helper window" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();

    var wc = std.mem.zeroes(gui_thunks.WndClassExA);
    wc.cbSize = @sizeOf(gui_thunks.WndClassExA);
    wc.lpfnWndProc = @intFromPtr(&dummyWndProc);
    wc.lpszClassName = "UnityWndClass";
    _ = gui_thunks.thunkRegisterClassExA(&wc);

    const helper_hwnd = gui_thunks.thunkCreateWindowExA(0, "UnityWndClass", "UnityHiddenHelper", 0, 0, 0, 32, 32, 0, 0, 0, null);
    try std.testing.expect(helper_hwnd != 0);

    const main_hwnd = gui_thunks.thunkCreateWindowExA(0, "UnityWndClass", "9 Kings", WS_POPUP | WS_VISIBLE, 0, 0, 1920, 1080, 0, 0, 0, null);
    try std.testing.expect(main_hwnd != 0);
    gui_thunks.setMockX11SurfaceForTest(main_hwnd, 0x900001, 3840, 2160);
    gui_thunks.noteWindowPresented(main_hwnd, .swapchain_scaled);

    var wctx = WorkerCtx{};
    const worker = try std.Thread.spawn(.{}, workerGetMessageThread, .{&wctx});
    while (!wctx.started.load(.acquire)) std.Thread.yield() catch {};
    os_thunks.thunkSleep(2);
    try std.testing.expect(!wctx.exited.load(.acquire));
    try std.testing.expect(!os_thunks.isShuttingDown());

    // Unity hides its main window via ShowWindow(SW_HIDE) before calling DestroyWindow.
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkShowWindow(main_hwnd, 0));
    try std.testing.expect(!os_thunks.isShuttingDown());

    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkDestroyWindow(main_hwnd));
    try std.testing.expect(os_thunks.isShuttingDown());

    var waited_ms: usize = 0;
    while (!wctx.exited.load(.acquire) and waited_ms < 200) : (waited_ms += 1) {
        os_thunks.thunkSleep(1);
    }
    try std.testing.expect(wctx.exited.load(.acquire));
    try std.testing.expectEqual(@as(i32, 0), wctx.ret_code.load(.acquire));
    worker.join();

    _ = gui_thunks.thunkDestroyWindow(helper_hwnd);
}

test "contract: Balatro OpenGL drawable syncs 1080p/4K via WM_WINDOWPOSCHANGED and resolves steamuser AppData" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();

    var wc = std.mem.zeroes(gui_thunks.WndClassExA);
    wc.cbSize = @sizeOf(gui_thunks.WndClassExA);
    wc.lpfnWndProc = @intFromPtr(&dummyWndProc);
    wc.lpszClassName = "SDL_app";
    _ = gui_thunks.thunkRegisterClassExA(&wc);

    // 1. SDL2 hidden 10x10 WGL probe window must NOT mark process shutting down.
    const probe_hwnd = gui_thunks.thunkCreateWindowExA(0, "SDL_app", "", WS_POPUP, 0, 0, 10, 10, 0, 0, 0, null);
    try std.testing.expect(probe_hwnd != 0);
    gui_thunks.setMockX11SurfaceForTest(probe_hwnd, 0xB00001, 10, 10);
    gui_thunks.setWindowPresentationMode(probe_hwnd, .opengl_drawable);
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkDestroyWindow(probe_hwnd));
    try std.testing.expect(!os_thunks.isShuttingDown());

    // 2. Suppose Balatro initially opens at 3840x2160 while placed on a 1920x1080 monitor:
    //    ConfigureNotify(1920, 1080) must deliver WM_WINDOWPOSCHANGED + WM_SIZE(1920, 1080),
    //    sync GetClientRect & MonitorFromWindow to 1920x1080, and map mouse coords 1:1!
    g_saw_pos_changed = false;
    g_saw_wm_size_w = 0;
    g_saw_wm_size_h = 0;

    const game_hwnd = gui_thunks.thunkCreateWindowExA(0, "SDL_app", "Balatro", WS_POPUP | WS_VISIBLE, 0, 0, 3840, 2160, 0, 0, 0, null);
    try std.testing.expect(game_hwnd != 0);
    gui_thunks.setWindowPresentationMode(game_hwnd, .opengl_drawable);
    gui_thunks.setMockX11SurfaceForTest(game_hwnd, 0xB00002, 1920, 1080);

    try std.testing.expect(g_saw_pos_changed);
    try std.testing.expectEqual(@as(i32, 1920), g_last_pos_cx);
    try std.testing.expectEqual(@as(i32, 1080), g_last_pos_cy);
    try std.testing.expectEqual(@as(i32, 1920), g_saw_wm_size_w);
    try std.testing.expectEqual(@as(i32, 1080), g_saw_wm_size_h);

    var rc: gui_thunks.Rect = undefined;
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkGetClientRect(game_hwnd, &rc));
    try std.testing.expectEqual(@as(i32, 1920), rc.right);
    try std.testing.expectEqual(@as(i32, 1080), rc.bottom);

    const pt_1080 = u32_types.mapSurfaceToClientCoords(1919, 1079, rc.right, rc.bottom, 1920, 1080, .opengl_drawable);
    try std.testing.expectEqual(@as(i32, 1919), pt_1080.x);
    try std.testing.expectEqual(@as(i32, 1079), pt_1080.y);

    // 3. Generic `steamuser` AppData env & shell folder resolution (zero host PII).
    const appdata_c = crt_win32_thunks.thunkCrtGetenv("APPDATA");
    try std.testing.expect(appdata_c != null);
    try std.testing.expectEqualStrings("C:\\users\\steamuser\\AppData\\Roaming", std.mem.span(appdata_c.?));

    const w_appdata_key = [_:0]u16{ 'A', 'P', 'P', 'D', 'A', 'T', 'A' };
    try std.testing.expect(msvcp_win32_thunks.thunkWgetenv(&w_appdata_key) != null);

    var folder_buf: [260]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), desktop_thunks.thunkSHGetFolderPathA(0, 0x001A, 0, 0, &folder_buf));
    try std.testing.expectEqualStrings("C:\\users\\steamuser\\AppData\\Roaming", std.mem.sliceTo(&folder_buf, 0));

    // 4. LuaJIT `%.14g` formatting produces `"1"`, never `"1.000"`.
    var fmt_buf: [64]u8 = @splat(0);
    const one_bits = [_]u64{@bitCast(@as(f64, 1.0))};
    _ = ucrt_sys_thunks.thunkStdioCommonVsprintf(0, &fmt_buf, fmt_buf.len, "%.14g", null, &one_bits);
    try std.testing.expectEqualStrings("1", std.mem.span(@as([*:0]const u8, @ptrCast(&fmt_buf))));

    _ = gui_thunks.thunkDestroyWindow(game_hwnd);
    try std.testing.expect(os_thunks.isShuttingDown());
}

test "contract: DXGI swapchain_scaled windows preserve logical client rect and never emit OpenGL WM_WINDOWPOSCHANGED" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();

    var wc = std.mem.zeroes(gui_thunks.WndClassExA);
    wc.cbSize = @sizeOf(gui_thunks.WndClassExA);
    wc.lpfnWndProc = @intFromPtr(&dummyWndProc);
    wc.lpszClassName = "UnrealWindow";
    _ = gui_thunks.thunkRegisterClassExA(&wc);

    g_saw_pos_changed = false;
    const dx_hwnd = gui_thunks.thunkCreateWindowExA(0, "UnrealWindow", "DRG", WS_POPUP | WS_VISIBLE, 0, 0, 1920, 1080, 0, 0, 0, null);
    gui_thunks.setWindowPresentationMode(dx_hwnd, .swapchain_scaled);
    gui_thunks.setMockX11SurfaceForTest(dx_hwnd, 0xD00001, 3840, 2160);
    try std.testing.expect(!g_saw_pos_changed);

    var rc: gui_thunks.Rect = undefined;
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkGetClientRect(dx_hwnd, &rc));
    try std.testing.expectEqual(@as(i32, 1920), rc.right);
    try std.testing.expectEqual(@as(i32, 1080), rc.bottom);

    const mapped = u32_types.mapSurfaceToClientCoords(3839, 2159, 1920, 1080, 3840, 2160, .swapchain_scaled);
    try std.testing.expectEqual(@as(i32, 1919), mapped.x);
    try std.testing.expectEqual(@as(i32, 1079), mapped.y);

    _ = gui_thunks.thunkDestroyWindow(dx_hwnd);
}

test "contract: registered game profiles preserve frozen engine and policy flags" {
    const k9 = games_reg.resolve("2784470", "9Kings.exe");
    try std.testing.expectEqual(games_reg.types.GameStatus.playable, k9.status);
    try std.testing.expectEqual(games_reg.types.DisplayBackend.auto, k9.flags.display_backend);
    try std.testing.expectEqual(games_reg.types.FullscreenPolicy.auto, k9.flags.fullscreen_policy);

    const bal = games_reg.resolve("2379780", "Balatro.exe");
    try std.testing.expectEqual(games_reg.types.GameStatus.in_progress, bal.status);
    try std.testing.expectEqual(games_reg.types.EngineKind.sdl_love, bal.engine);

    const drg = games_reg.resolve("548430", "FSD-Win64-Shipping.exe");
    try std.testing.expectEqual(games_reg.types.EngineKind.ue4, drg.engine);

    const phas = games_reg.resolve("739630", "Phasmophobia.exe");
    try std.testing.expectEqual(games_reg.types.EngineKind.unity, phas.engine);
    _ = game_fixes;
}

test "contract: per-DLL symbol dispatch isolates DLL domains and rejects cross-DLL lookups" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    const LoadLibAFn = *const fn (?[*:0]const u8) callconv(win64_cc) usize;
    const GetProcFn = *const fn (usize, ?[*:0]const u8) callconv(win64_cc) usize;

    var mod_loader = loader.ModuleLoader.init(std.testing.allocator);
    defer mod_loader.deinit();
    mod_loader.activate();

    const load_lib: LoadLibAFn = @ptrFromInt(loader.resolveKernelLoaderThunk("LoadLibraryA").?);
    const get_proc: GetProcFn = @ptrFromInt(loader.resolveKernelLoaderThunk("GetProcAddress").?);

    const h_user32 = load_lib("user32.dll");
    const h_opengl32 = load_lib("opengl32.dll");
    const h_ucrt = load_lib("ucrtbase.dll");
    try std.testing.expect(h_user32 != 0 and h_opengl32 != 0 and h_ucrt != 0);

    try std.testing.expect(get_proc(h_user32, "CreateWindowExW") != 0);
    try std.testing.expectEqual(@as(usize, 0), get_proc(h_user32, "wglCreateContext"));
    try std.testing.expectEqual(@as(usize, 0), get_proc(h_user32, "malloc"));

    try std.testing.expect(get_proc(h_opengl32, "wglCreateContext") != 0);
    try std.testing.expectEqual(@as(usize, 0), get_proc(h_opengl32, "CreateWindowExW"));
    try std.testing.expectEqual(@as(usize, 0), get_proc(h_opengl32, "VirtualAlloc"));

    try std.testing.expect(get_proc(h_ucrt, "malloc") != 0);
    try std.testing.expectEqual(@as(usize, 0), get_proc(h_ucrt, "CreateWindowExW"));
    try std.testing.expectEqual(@as(usize, 0), get_proc(h_ucrt, "wglCreateContext"));

    // Third-party/unknown DLLs must never bind to builtin thunks.
    try std.testing.expect(dll_dispatch.resolveDllExport("love.dll", "CreateWindowExW") == null);
    try std.testing.expect(dll_dispatch.resolveDllExport("UnityPlayer.dll", "VirtualAlloc") == null);
}

test "contract: dual-monitor 4K + 1080p enumeration isolates per-monitor modes and tracks window monitor" {
    const mons = [_]gui_thunks.X11MonitorEntry{
        .{ .x = 0, .y = 0, .x11_w = 3840, .x11_h = 2160, .phys_w = 3840, .phys_h = 2160, .primary = true },
        .{ .x = 3840, .y = 0, .x11_w = 1920, .x11_h = 1080, .phys_w = 1920, .phys_h = 1080, .primary = false },
    };
    gui_thunks.setTestMonitors(&mons);
    defer gui_thunks.clearTestMonitors();

    // GetSystemMetrics reports 2 monitors and full virtual desktop bounds (5760x2160).
    try std.testing.expectEqual(@as(i32, 2), gui_thunks.thunkGetSystemMetrics(80));
    try std.testing.expectEqual(@as(i32, 5760), gui_thunks.thunkGetSystemMetrics(78));
    try std.testing.expectEqual(@as(i32, 2160), gui_thunks.thunkGetSystemMetrics(79));

    // EnumDisplayDevicesA reports DISPLAY1 (primary) and DISPLAY2 (secondary), then stops.
    var dd: win32_user_io_thunks.DisplayDeviceA = std.mem.zeroes(win32_user_io_thunks.DisplayDeviceA);
    dd.cb = @sizeOf(win32_user_io_thunks.DisplayDeviceA);
    try std.testing.expectEqual(@as(i32, 1), win32_user_io_thunks.thunkEnumDisplayDevicesA(null, 0, &dd, 0));
    try std.testing.expectEqualStrings("\\\\.\\DISPLAY1", std.mem.sliceTo(&dd.DeviceName, 0));
    try std.testing.expectEqual(@as(i32, 1), win32_user_io_thunks.thunkEnumDisplayDevicesA(null, 1, &dd, 0));
    try std.testing.expectEqualStrings("\\\\.\\DISPLAY2", std.mem.sliceTo(&dd.DeviceName, 0));
    try std.testing.expectEqual(@as(i32, 0), win32_user_io_thunks.thunkEnumDisplayDevicesA(null, 2, &dd, 0));

    // DISPLAY2 (1080p monitor) reports 1920x1080 at (3840, 0) and NEVER advertises 4K modes.
    var dm: win32_user_io_thunks.DevModeA = std.mem.zeroes(win32_user_io_thunks.DevModeA);
    dm.dmSize = @sizeOf(win32_user_io_thunks.DevModeA);
    try std.testing.expectEqual(@as(i32, 1), win32_user_io_thunks.thunkEnumDisplaySettingsA("\\\\.\\DISPLAY2", 0xFFFF_FFFF, &dm));
    try std.testing.expectEqual(@as(u32, 1920), dm.dmPelsWidth);
    try std.testing.expectEqual(@as(u32, 1080), dm.dmPelsHeight);
    try std.testing.expectEqual(@as(i32, 3840), dm.dmPosition.x);

    var mode_idx: u32 = 0;
    var saw_1080p = false;
    while (win32_user_io_thunks.thunkEnumDisplaySettingsA("\\\\.\\DISPLAY2", mode_idx, &dm) != 0) : (mode_idx += 1) {
        try std.testing.expect(dm.dmPelsWidth <= 1920 and dm.dmPelsHeight <= 1080);
        if (dm.dmPelsWidth == 1920 and dm.dmPelsHeight == 1080) saw_1080p = true;
    }
    try std.testing.expect(saw_1080p);

    // Moving a window onto DISPLAY2 updates MonitorFromWindow and GetMonitorInfoA to DISPLAY2 (1920x1080).
    const hwnd = gui_thunks.thunkCreateWindowExA(0, "VodkaMultiMonCls", "Balatro", WS_VISIBLE | WS_POPUP, 0, 0, 3840, 2160, 0, 0, 0, null);
    try std.testing.expect(hwnd != 0);
    defer _ = gui_thunks.thunkDestroyWindow(hwnd);
    try std.testing.expectEqual(gui_thunks.hmonitorForIndex(0), gui_thunks.thunkMonitorFromWindow(hwnd, 2));

    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkSetWindowPos(hwnd, 0, 3840, 0, 1920, 1080, 0));
    const hmon2 = gui_thunks.thunkMonitorFromWindow(hwnd, 2);
    try std.testing.expectEqual(gui_thunks.hmonitorForIndex(1), hmon2);

    const MonitorInfoExA = extern struct {
        cbSize: u32,
        rcMonitor: u32_types.Rect,
        rcWork: u32_types.Rect,
        dwFlags: u32,
        szDevice: [32]u8,
    };
    var mi: MonitorInfoExA = std.mem.zeroes(MonitorInfoExA);
    mi.cbSize = @sizeOf(MonitorInfoExA);
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkGetMonitorInfoA(hmon2, @ptrCast(&mi)));
    try std.testing.expectEqual(@as(i32, 3840), mi.rcMonitor.left);
    try std.testing.expectEqual(@as(i32, 5760), mi.rcMonitor.right);
    try std.testing.expectEqual(@as(i32, 1080), mi.rcMonitor.bottom);
    try std.testing.expectEqual(@as(u32, 0), mi.dwFlags);
    try std.testing.expectEqualStrings("\\\\.\\DISPLAY2", std.mem.sliceTo(&mi.szDevice, 0));

    // Fullscreen policy isolation across 4K + 1080p monitors:
    // - 1080p borderless popup (DRG / Phasmophobia / 9 Kings) on 4K monitor -> fullscreen
    // - 1080p windowed (WS_CAPTION) on 4K monitor -> stays windowed
    // - 1080p on 1080p DISPLAY2 -> fullscreen
    const WS_CAPTION: u32 = 0x00C00000;
    try std.testing.expect(gui_thunks.shouldX11FullscreenForMonitor(1920, 1080, WS_VISIBLE | WS_POPUP, 0));
    try std.testing.expect(!gui_thunks.shouldX11FullscreenForMonitor(1920, 1080, WS_VISIBLE | WS_CAPTION, 0));
    try std.testing.expect(gui_thunks.shouldX11FullscreenForMonitor(1920, 1080, WS_VISIBLE | WS_CAPTION, 1));
}

test "contract: mixed-DPI XWayland dual-monitor packing stays contiguous and maps Win32->X11 accurately" {
    // Secondary 1080p monitor inflated by XWayland fractional scaling (3264x1836 at x=0)
    // to the left of primary 4K monitor (3840x2160 at x=3264).
    const mons = [_]gui_thunks.X11MonitorEntry{
        .{ .x = 3264, .y = 0, .x11_w = 3840, .x11_h = 2160, .phys_w = 3840, .phys_h = 2160, .primary = true },
        .{ .x = 0, .y = 0, .x11_w = 3264, .x11_h = 1836, .phys_w = 1920, .phys_h = 1080, .primary = false },
    };
    gui_thunks.setTestMonitors(&mons);
    defer gui_thunks.clearTestMonitors();

    const m0 = gui_thunks.getMonitorByIndex(0).?;
    const m1 = gui_thunks.getMonitorByIndex(1).?;
    try std.testing.expectEqual(@as(i32, 0), m0.x);
    try std.testing.expectEqual(@as(u32, 3840), m0.w);
    // Secondary 1080p packs contiguously at [-1920, 0) instead of leaving a 1344px gap at -3264.
    try std.testing.expectEqual(@as(i32, -1920), m1.x);
    try std.testing.expectEqual(@as(u32, 1920), m1.w);
    try std.testing.expectEqual(@as(u32, 1080), m1.h);
    try std.testing.expectEqual(@as(i32, 5760), gui_thunks.thunkGetSystemMetrics(78));

    // Origin and center of DISPLAY2 map accurately into XWayland coordinates on the left monitor.
    const origin_x11 = gui_thunks.winCoordsToX11(-1920, 0);
    try std.testing.expectEqual(@as(i32, 0), origin_x11.x);
    try std.testing.expectEqual(@as(i32, 0), origin_x11.y);
    const center_x11 = gui_thunks.winCoordsToX11(-960, 540);
    try std.testing.expectEqual(@as(i32, 1632), center_x11.x);
    try std.testing.expectEqual(@as(i32, 918), center_x11.y);

    // Helper DLL imports used by game crash-reporters resolve in their exact Win32 DLL domains.
    try std.testing.expect(dll_dispatch.resolveDllExport("ADVAPI32.dll", "RegDeleteTreeA") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("KERNEL32.dll", "Module32First") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("KERNEL32.dll", "Module32Next") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("KERNEL32.dll", "Module32FirstW") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("KERNEL32.dll", "Module32NextW") != null);
}

test "contract: CPUID signature and processor feature reporting support Intel and AMD CPUs accurately" {
    // Intel Alder Lake / Raptor Lake (Family 6, Model 0x97 / 0xB7, Stepping 2)
    const intel_sig = win32_deep_thunks.parseCpuIdSignature(0x000B0672);
    try std.testing.expectEqual(@as(u16, 6), intel_sig.level);
    try std.testing.expectEqual(@as(u16, 0xB702), intel_sig.revision);

    // AMD Zen 4 (Family 0x19 = 25, Model 0x61, Stepping 2)
    const amd_zen4 = win32_deep_thunks.parseCpuIdSignature(0x00A60F12);
    try std.testing.expectEqual(@as(u16, 25), amd_zen4.level);
    try std.testing.expectEqual(@as(u16, 0x6102), amd_zen4.revision);

    // AMD Zen 5 (Family 0x1A = 26, Model 0x44, Stepping 0)
    const amd_zen5 = win32_deep_thunks.parseCpuIdSignature(0x00B40F40);
    try std.testing.expectEqual(@as(u16, 26), amd_zen5.level);
    try std.testing.expectEqual(@as(u16, 0x4400), amd_zen5.revision);

    // Feature evaluation: Intel/AMD modern CPU with SSE..AVX2 but without AVX-512
    const modern_no_avx512 = win32_deep_thunks.CpuIdFeatures{
        .level = 6,
        .revision = 0xB702,
        .leaf1_edx = (1 << 25) | (1 << 26),
        .leaf1_ecx = (1 << 0) | (1 << 9) | (1 << 13) | (1 << 19) | (1 << 20) | (1 << 27) | (1 << 28),
        .leaf7_ebx = (1 << 5),
        .ext1_edx = (1 << 27),
    };
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 6)); // SSE
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 10)); // SSE2
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 36)); // SSSE3
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 37)); // SSE4.1
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 38)); // SSE4.2
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 39)); // AVX
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 40)); // AVX2
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.evalProcessorFeature(modern_no_avx512, 41)); // AVX-512F absent

    // Older CPU without OSXSAVE must NOT advertise AVX or AVX2 even if AVX bits were set.
    const no_osxsave = win32_deep_thunks.CpuIdFeatures{
        .leaf1_edx = (1 << 25) | (1 << 26),
        .leaf1_ecx = (1 << 28),
        .leaf7_ebx = (1 << 5) | (1 << 16),
    };
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.evalProcessorFeature(no_osxsave, 39));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.evalProcessorFeature(no_osxsave, 40));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.evalProcessorFeature(no_osxsave, 41));
}

var g_destroy_worker_ctx: ?*WorkerCtx = null;
var g_destroy_worker_joined_inside_wm_destroy: bool = false;

fn wmDestroyJoinWndProc(hwnd: usize, msg: u32, wparam: usize, lparam: isize) callconv(if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c) isize {
    if (msg == 0x0002) { // WM_DESTROY
        if (g_destroy_worker_ctx) |ctx| {
            var waited_ms: usize = 0;
            while (!ctx.exited.load(.acquire) and waited_ms < 200) : (waited_ms += 1) {
                os_thunks.thunkSleep(1);
            }
            g_destroy_worker_joined_inside_wm_destroy = ctx.exited.load(.acquire);
        }
        gui_thunks.thunkPostQuitMessage(0);
        return 0;
    }
    return gui_thunks.thunkDefWindowProcW(hwnd, msg, wparam, lparam);
}

test "contract: 9 Kings WM_DESTROY joining worker GetMessageW thread never deadlocks" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();
    g_destroy_worker_ctx = null;
    g_destroy_worker_joined_inside_wm_destroy = false;

    var wc = std.mem.zeroes(gui_thunks.WndClassExA);
    wc.cbSize = @sizeOf(gui_thunks.WndClassExA);
    wc.lpfnWndProc = @intFromPtr(&wmDestroyJoinWndProc);
    wc.lpszClassName = "Unity9KingsWndClass";
    _ = gui_thunks.thunkRegisterClassExA(&wc);

    const helper_hwnd = gui_thunks.thunkCreateWindowExA(0, "Unity9KingsWndClass", "UnityHelper", 0, 0, 0, 32, 32, 0, 0, 0, null);
    const main_hwnd = gui_thunks.thunkCreateWindowExA(0, "Unity9KingsWndClass", "9 Kings", WS_POPUP | WS_VISIBLE, 0, 0, 1920, 1080, 0, 0, 0, null);
    try std.testing.expect(helper_hwnd != 0 and main_hwnd != 0);
    gui_thunks.setMockX11SurfaceForTest(main_hwnd, 0x900010, 3840, 2160);
    gui_thunks.noteWindowPresented(main_hwnd, .swapchain_scaled);

    var wctx = WorkerCtx{};
    g_destroy_worker_ctx = &wctx;
    defer g_destroy_worker_ctx = null;

    const worker = try std.Thread.spawn(.{}, workerGetMessageThread, .{&wctx});
    while (!wctx.started.load(.acquire)) std.Thread.yield() catch {};
    os_thunks.thunkSleep(2);
    try std.testing.expect(!wctx.exited.load(.acquire));

    // DestroyWindow must mark shutting down and wake worker threads BEFORE invoking WM_DESTROY.
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkDestroyWindow(main_hwnd));
    try std.testing.expect(g_destroy_worker_joined_inside_wm_destroy);
    try std.testing.expectEqual(@as(i32, 0), wctx.ret_code.load(.acquire));
    worker.join();

    _ = gui_thunks.thunkDestroyWindow(helper_hwnd);
}
