// SPDX-License-Identifier: BSD-3-Clause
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
const win32_base_thunks = @import("win32_base_thunks.zig");
const net_input_thunks = @import("net_input_thunks.zig");
const dinput8_thunks = @import("dinput8_thunks.zig");
const teb = @import("teb.zig");
const path_mod = @import("path.zig");
const seh = @import("seh.zig");
const dll_dispatch = @import("dll_dispatch.zig");
const kernel_rpc_thunks = @import("kernel_rpc_thunks.zig");
const loader = @import("loader.zig");
const audio_thunks = @import("audio_thunks.zig");
const u32_types = @import("user32/types.zig");
const game_fixes = @import("game_fixes.zig");
const games_reg = @import("games/registry.zig");
const pe_mod = @import("pe.zig");
const virtual_mod = @import("virtual.zig");
const pe_h = @import("pe_core_h");
const vm_h = @import("vm_core_h");
const path_h = @import("path_core_h");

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
    game_fixes.setActiveProcessWithEngine("2784470", "9 Kings.exe", "unity");
    defer game_fixes.setActiveProcessWithEngine("", "", "");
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

    game_fixes.setActiveProcessWithEngine("2379780", "Balatro.exe", "sdl_love");
    defer game_fixes.setActiveProcessWithEngine("", "", "");
    gui_thunks.noteWindowPresented(game_hwnd, .opengl_drawable);
    // Explicit WM_CLOSE -> DefWindowProcW -> DestroyWindow cleanly marks shutdown.
    _ = gui_thunks.thunkDefWindowProcW(game_hwnd, 0x0010, 0, 0);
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

test "contract: registered game profiles preserve layered Core -> Engine -> Game policy" {
    const k9 = games_reg.resolve("2784470", "9Kings.exe");
    const k9_pol = game_fixes.resolvePolicy(game_fixes.engines.resolve(k9.engine), k9);
    try std.testing.expectEqual(games_reg.types.GameStatus.playable, k9.status);
    try std.testing.expectEqual(games_reg.types.DisplayBackend.auto, k9_pol.display_backend);
    try std.testing.expectEqual(games_reg.types.FullscreenPolicy.auto, k9_pol.fullscreen_policy);

    const bal = games_reg.resolve("2379780", "Balatro.exe");
    try std.testing.expectEqual(games_reg.types.GameStatus.playable, bal.status);
    try std.testing.expectEqual(games_reg.types.EngineKind.sdl_love, bal.engine);

    const drg = games_reg.resolve("548430", "FSD-Win64-Shipping.exe");
    const drg_pol = game_fixes.resolvePolicy(game_fixes.engines.resolve(drg.engine), drg);
    try std.testing.expectEqual(games_reg.types.EngineKind.ue4, drg.engine);
    try std.testing.expectEqual(games_reg.types.PointerLockPolicy.smart_fps_confinement, drg_pol.pointer_lock_policy);

    const phas = games_reg.resolve("739630", "Phasmophobia.exe");
    try std.testing.expectEqual(games_reg.types.EngineKind.unity, phas.engine);

    // Unregistered UE4 title inherits UE4 engine policy cleanly via PISCO_ENGINE hint
    game_fixes.setActiveProcessWithEngine("1304930", "TOTClient-Win64-Shipping.exe", "ue4");
    try std.testing.expectEqual(games_reg.types.EngineKind.ue4, game_fixes.activeEngine().kind);
    try std.testing.expectEqual(games_reg.types.PointerLockPolicy.smart_fps_confinement, game_fixes.activePolicy().pointer_lock_policy);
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
    game_fixes.setActiveProcessWithEngine("2784470", "9 Kings.exe", "unity");
    defer game_fixes.setActiveProcessWithEngine("", "", "");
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

test "contract: DRG / UE4 high-concurrency event pool exceeds 8192 live handles and recycles cleanly" {
    const alloc = std.testing.allocator;
    const total: usize = 12288; // Exceeds legacy 8192 fixed-array ceiling by 50%
    const handles = try alloc.alloc(usize, total);
    defer alloc.free(handles);

    for (0..total) |i| {
        const h = os_thunks.thunkCreateEventA(null, 1, 0, null);
        try std.testing.expect(h != 0 and h != os_thunks.INVALID_HANDLE_VALUE);
        handles[i] = h;
    }

    // Verify high-index handles signal and wait accurately.
    const last_h = handles[total - 1];
    try std.testing.expectEqual(os_thunks.WAIT_TIMEOUT, os_thunks.thunkWaitForSingleObject(last_h, 0));
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkSetEvent(last_h));
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(last_h, 0));

    // Close half and re-allocate to verify O(1) freelist reuse without leaking slots.
    for (0..total / 2) |i| {
        try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkCloseHandle(handles[i]));
        handles[i] = 0;
    }
    for (0..total / 2) |i| {
        const h = os_thunks.thunkCreateEventA(null, 0, 1, null);
        try std.testing.expect(h != 0 and h != os_thunks.INVALID_HANDLE_VALUE);
        handles[i] = h;
    }
    for (handles) |h| {
        try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkCloseHandle(h));
    }

    // ConnectNamedPipe and DisconnectNamedPipe resolve in KERNEL32 domain and honor overlapped ERROR_IO_PENDING.
    const connect_addr = dll_dispatch.resolveDllExport("KERNEL32.dll", "ConnectNamedPipe") orelse return error.TestUnexpectedResult;
    const disconnect_addr = dll_dispatch.resolveDllExport("KERNEL32.dll", "DisconnectNamedPipe") orelse return error.TestUnexpectedResult;
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    const ConnectFn = *const fn (usize, ?*anyopaque) callconv(win64_cc) i32;
    const DisconnectFn = *const fn (usize) callconv(win64_cc) i32;
    const connect_fn: ConnectFn = @ptrFromInt(connect_addr);
    const disconnect_fn: DisconnectFn = @ptrFromInt(disconnect_addr);
    var dummy_ov: [4]u64 = .{ 0, 0, 0, 0 };
    try std.testing.expectEqual(@as(i32, 0), connect_fn(0x4000_0001, &dummy_ov));
    try std.testing.expectEqual(@as(u32, 997), os_thunks.thunkGetLastError());
    try std.testing.expectEqual(@as(i32, 1), connect_fn(0x4000_0001, null));
    try std.testing.expectEqual(@as(i32, 1), disconnect_fn(0x4000_0001));
}

test "contract: Win32 cursor shapes, blank custom cursors, WindowFromPoint, and WM_SETCURSOR coalescing" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();

    // Standard USER32 cursor exports resolve strictly in USER32 domain.
    try std.testing.expect(dll_dispatch.resolveDllExport("USER32.dll", "GetCursor") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("USER32.dll", "CreateCursor") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("USER32.dll", "GetPhysicalCursorPos") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("USER32.dll", "SetPhysicalCursorPos") != null);

    // Distinct standard cursor handles via LoadCursorW(NULL, MAKEINTRESOURCE(IDC_*)).
    const h_arrow = gui_thunks.thunkLoadCursor(0, @ptrFromInt(32512)); // IDC_ARROW
    const h_ibeam = gui_thunks.thunkLoadCursor(0, @ptrFromInt(32513)); // IDC_IBEAM
    const h_hand = gui_thunks.thunkLoadCursor(0, @ptrFromInt(32649)); // IDC_HAND
    try std.testing.expect(h_arrow != 0 and h_ibeam != h_arrow and h_hand != h_ibeam);

    _ = gui_thunks.thunkSetCursor(h_hand);
    try std.testing.expectEqual(h_hand, gui_thunks.thunkGetCursor());

    // All-transparent custom cursor hides pointer visibility (no ghost OS arrow).
    const and_blank = [_]u8{0xFF};
    const xor_blank = [_]u8{0x00};
    const h_blank = gui_thunks.thunkCreateCursor(0, 0, 0, 8, 1, &and_blank, &xor_blank);
    try std.testing.expect(h_blank != 0);
    _ = gui_thunks.thunkSetCursor(h_blank);
    var ci: extern struct { cbSize: u32, flags: u32, hCursor: usize, pt: u32_types.Point } = undefined;
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkGetCursorInfo(@ptrCast(&ci)));
    try std.testing.expectEqual(@as(u32, 0), ci.flags);

    // Restoring IDC_ARROW makes cursor visible again and DestroyCursor releases custom slot.
    _ = gui_thunks.thunkSetCursor(h_arrow);
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkGetCursorInfo(@ptrCast(&ci)));
    try std.testing.expectEqual(@as(u32, 1), ci.flags);
    try std.testing.expectEqual(@as(i32, 1), win32_user_io_thunks.thunkDestroyCursor(h_blank));

    // WindowFromPoint hit-tests exact window rectangles.
    const w1 = gui_thunks.thunkCreateWindowExA(0, "VodkaCursorTest", "W1", WS_POPUP | WS_VISIBLE, 0, 0, 400, 300, 0, 0, 0, null);
    const w2 = gui_thunks.thunkCreateWindowExA(0, "VodkaCursorTest", "W2", WS_POPUP | WS_VISIBLE, 500, 100, 400, 300, 0, 0, 0, null);
    try std.testing.expect(w1 != 0 and w2 != 0);
    defer _ = gui_thunks.thunkDestroyWindow(w1);
    defer _ = gui_thunks.thunkDestroyWindow(w2);
    const pt_in_w2: u64 = (@as(u64, 200) << 32) | @as(u64, 650);
    try std.testing.expectEqual(w2, gui_thunks.thunkWindowFromPoint(pt_in_w2));

    // Consecutive WM_SETCURSOR messages coalesce cleanly instead of overflowing the queue.
    const sc_lparam: isize = @intCast((@as(usize, 0x0200) << 16) | 1);
    for (0..50) |_| {
        try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkPostMessageW(w1, 0x0020, w1, sc_lparam));
    }
    var msg: u32_types.Msg = undefined;
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkPeekMessageW(&msg, w1, 0x0020, 0x0020, 1));
    try std.testing.expectEqual(@as(i32, 0), gui_thunks.thunkPeekMessageW(&msg, w1, 0x0020, 0x0020, 1));

    // Active visible cursor with ClipCursor(NULL) and no RawInput must NOT confine.
    _ = gui_thunks.thunkSetCursor(0x3001);
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkClipCursor(null));
    try std.testing.expect(!gui_thunks.shouldConfinePointer());

    // Hidden cursor + flags==0 RawInput + full-window ClipCursor (UE4 / DRG FPS gameplay)
    // MUST confine/lock the pointer so mouse look never escapes onto an adjacent monitor.
    _ = gui_thunks.thunkSetCursor(0);
    gui_thunks.registerRawInputDevice(1, 2, 0, w1);
    const full_rc = u32_types.Rect{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkClipCursor(&full_rc));
    try std.testing.expect(gui_thunks.shouldConfinePointer());

    // Releasing ClipCursor and restoring a visible cursor returns to unconfined menu mode.
    _ = gui_thunks.thunkSetCursor(0x3001);
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkClipCursor(null));
    try std.testing.expect(!gui_thunks.shouldConfinePointer());

    // Continuous FPS warp loop (2nd SetCursorPos within 250ms) with hidden cursor engages pointer lock.
    _ = gui_thunks.thunkSetCursor(0);
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkSetCursorPos(960, 540));
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkSetCursorPos(960, 540));
    try std.testing.expect(gui_thunks.shouldConfinePointer());

    // Reset and verify tight 1x1 ClipCursor engages pointer lock even with visible cursor.
    gui_thunks.resetWindowStateForTest();
    const lock_rc = u32_types.Rect{ .left = 960, .top = 540, .right = 961, .bottom = 541 };
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkClipCursor(&lock_rc));
    try std.testing.expect(gui_thunks.shouldConfinePointer());

    // Reset and verify RIDEV_NOLEGACY + hidden cursor engages pointer lock.
    gui_thunks.resetWindowStateForTest();
    _ = gui_thunks.thunkSetCursor(0);
    gui_thunks.registerRawInputDevice(1, 2, 0x30, w1); // RIDEV_NOLEGACY
    try std.testing.expect(gui_thunks.shouldConfinePointer());
}

test "contract: VCRUNTIME140 __RTDynamicCast and __RTtypeid resolve MSVC x64 RVA RTTI hierarchies" {
    const Td = extern struct {
        vfptr: usize = 0,
        spare: ?*anyopaque = null,
        name: [32]u8,
    };
    const Pmd = extern struct { mdisp: i32, pdisp: i32, vdisp: i32 };
    const Bcd = extern struct {
        td_rva: u32,
        num_contained: u32,
        where: Pmd,
        attributes: u32,
        chd_rva: u32,
    };
    const Chd = extern struct {
        signature: u32 = 0,
        attributes: u32 = 1, // multiple inheritance
        num_bases: u32,
        bca_rva: u32,
    };
    const Col64 = extern struct {
        signature: u32 = 1,
        offset: u32 = 0,
        cd_offset: u32 = 0,
        td_rva: u32,
        chd_rva: u32,
        self_rva: u32,
    };
    const RttiImage = extern struct {
        dos_header_pad: u64,
        td_derived: Td,
        td_mid: Td,
        td_base: Td,
        td_unrelated: Td,
        td_private: Td,
        bcd_derived: Bcd,
        bcd_mid: Bcd,
        bcd_base: Bcd,
        bcd_private: Bcd,
        bca: [4]u32,
        chd: Chd,
        col_primary: Col64,
        col_secondary: Col64,
        vtable_primary: [2]usize,
        vtable_secondary: [2]usize,
    };
    var img: RttiImage = std.mem.zeroes(RttiImage);
    @memcpy(img.td_derived.name[0..25], ".?AVDecimalFormat@icu@@\x00\x00");
    @memcpy(img.td_mid.name[0..24], ".?AVNumberFormat@icu@@\x00\x00");
    @memcpy(img.td_base.name[0..18], ".?AVFormat@icu@@\x00\x00");
    @memcpy(img.td_unrelated.name[0..21], ".?AVUnrelated@icu@@\x00\x00");
    @memcpy(img.td_private.name[0..19], ".?AVPrivate@icu@@\x00\x00");

    const base_addr = @intFromPtr(&img);
    const rva = struct {
        fn of(b: usize, p: anytype) u32 {
            return @intCast(@intFromPtr(p) - b);
        }
    }.of;

    img.bcd_derived = .{ .td_rva = rva(base_addr, &img.td_derived), .num_contained = 2, .where = .{ .mdisp = 0, .pdisp = -1, .vdisp = 0 }, .attributes = 0x40, .chd_rva = rva(base_addr, &img.chd) };
    img.bcd_mid = .{ .td_rva = rva(base_addr, &img.td_mid), .num_contained = 1, .where = .{ .mdisp = 0, .pdisp = -1, .vdisp = 0 }, .attributes = 0x40, .chd_rva = rva(base_addr, &img.chd) };
    img.bcd_base = .{ .td_rva = rva(base_addr, &img.td_base), .num_contained = 0, .where = .{ .mdisp = 16, .pdisp = -1, .vdisp = 0 }, .attributes = 0x40, .chd_rva = rva(base_addr, &img.chd) };
    img.bcd_private = .{ .td_rva = rva(base_addr, &img.td_private), .num_contained = 0, .where = .{ .mdisp = 8, .pdisp = -1, .vdisp = 0 }, .attributes = 0x01, .chd_rva = rva(base_addr, &img.chd) };
    img.bca = .{
        rva(base_addr, &img.bcd_derived),
        rva(base_addr, &img.bcd_mid),
        rva(base_addr, &img.bcd_base),
        rva(base_addr, &img.bcd_private),
    };
    img.chd = .{ .signature = 0, .attributes = 1, .num_bases = 4, .bca_rva = rva(base_addr, &img.bca) };
    img.col_primary = .{
        .signature = 1,
        .offset = 0,
        .cd_offset = 0,
        .td_rva = rva(base_addr, &img.td_derived),
        .chd_rva = rva(base_addr, &img.chd),
        .self_rva = rva(base_addr, &img.col_primary),
    };
    img.col_secondary = .{
        .signature = 1,
        .offset = 16,
        .cd_offset = 0,
        .td_rva = rva(base_addr, &img.td_derived),
        .chd_rva = rva(base_addr, &img.chd),
        .self_rva = rva(base_addr, &img.col_secondary),
    };
    img.vtable_primary[0] = @intFromPtr(&img.col_primary);
    img.vtable_secondary[0] = @intFromPtr(&img.col_secondary);

    const Obj = extern struct {
        primary_vptr: usize,
        payload: usize,
        secondary_vptr: usize,
    };
    var obj = Obj{
        .primary_vptr = @intFromPtr(&img.vtable_primary[1]),
        .payload = 0x1234,
        .secondary_vptr = @intFromPtr(&img.vtable_secondary[1]),
    };

    // Secondary base (offset +16) -> complete object Derived (offset 0)
    const as_derived = ucrt_sys_thunks.thunkRTDynamicCast(@ptrCast(&obj.secondary_vptr), 0, @ptrCast(&img.td_base), @ptrCast(&img.td_derived), 0);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&obj)), as_derived);

    // Secondary base (offset +16) -> intermediate NumberFormat (offset 0)
    const as_mid = ucrt_sys_thunks.thunkRTDynamicCast(@ptrCast(&obj.secondary_vptr), 0, @ptrCast(&img.td_base), @ptrCast(&img.td_mid), 0);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&obj)), as_mid);

    // Primary object -> secondary base (offset +16 via PMD.mdisp)
    const as_base = ucrt_sys_thunks.thunkRTDynamicCast(@ptrCast(&obj), 0, @ptrCast(&img.td_derived), @ptrCast(&img.td_base), 0);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&obj.secondary_vptr)), as_base);

    // Unrelated and private (NOTVISIBLE) targets must return null
    try std.testing.expectEqual(@as(?*anyopaque, null), ucrt_sys_thunks.thunkRTDynamicCast(@ptrCast(&obj), 0, @ptrCast(&img.td_derived), @ptrCast(&img.td_unrelated), 0));
    try std.testing.expectEqual(@as(?*anyopaque, null), ucrt_sys_thunks.thunkRTDynamicCast(@ptrCast(&obj), 0, @ptrCast(&img.td_derived), @ptrCast(&img.td_private), 0));

    // __RTtypeid returns dynamic TypeDescriptor even from secondary subobject
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&img.td_derived)), ucrt_sys_thunks.thunkRTtypeid(@ptrCast(&obj.secondary_vptr)));
}

test "contract: DuplicateHandle(GetCurrentThread()) produces real per-thread handle for cross-thread GetThreadContext" {
    const DupWorkerCtx = struct {
        ready: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        release: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        dup_handle: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
        worker_sp: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
        worker_tid: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        vq_clamped_ok: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    };
    const S = struct {
        fn run(ctx: *DupWorkerCtx) void {
            const bounds = os_thunks.splitCurrentThreadGuardPage();
            var local_var: usize = 0;
            var mbi = std.mem.zeroes(crt_win32_thunks.MemoryBasicInfo);
            if (crt_win32_thunks.thunkVirtualQuery(&local_var, &mbi, @sizeOf(crt_win32_thunks.MemoryBasicInfo)) == @sizeOf(crt_win32_thunks.MemoryBasicInfo)) {
                if (mbi.BaseAddress + mbi.RegionSize <= bounds.high and mbi.AllocationBase == bounds.low) {
                    ctx.vq_clamped_ok.store(1, .release);
                }
            }
            ctx.worker_sp.store(@intFromPtr(&local_var), .release);
            ctx.worker_tid.store(os_thunks.thunkGetCurrentThreadId(), .release);
            var real_h: usize = 0;
            const cur_proc = win32_deep_thunks.thunkGetCurrentProcess();
            const cur_thr = win32_deep_thunks.thunkGetCurrentThread();
            const ok = win32_deep_thunks.thunkDuplicateHandle(cur_proc, cur_thr, cur_proc, &real_h, 0, 0, 2);
            if (ok != 0) ctx.dup_handle.store(real_h, .release);
            ctx.ready.store(1, .release);
            while (ctx.release.load(.acquire) == 0) std.Thread.yield() catch {};
            os_thunks.notifyCurrentThreadExit(0);
        }
    };

    var wctx = DupWorkerCtx{};
    const th = try std.Thread.spawn(.{}, S.run, .{&wctx});
    while (wctx.ready.load(.acquire) == 0) std.Thread.yield() catch {};

    const dup_h = wctx.dup_handle.load(.acquire);
    const pseudo_cur = win32_deep_thunks.thunkGetCurrentThread();
    try std.testing.expect(dup_h != 0);
    try std.testing.expect(dup_h != pseudo_cur);
    try std.testing.expectEqual(wctx.worker_tid.load(.acquire), os_thunks.thunkGetThreadId(dup_h));

    var ctx = seh.Context64{};
    try std.testing.expectEqual(@as(i32, 1), win32_base_thunks.thunkGetThreadContext(dup_h, &ctx));
    const wsp = wctx.worker_sp.load(.acquire);
    const rsp: usize = @intCast(ctx.Rsp);
    const diff = if (rsp >= wsp) rsp - wsp else wsp - rsp;
    // Cross-thread GetThreadContext must return an Rsp on the worker's own stack, never the caller's stack.
    try std.testing.expect(diff < 16 * 1024 * 1024);

    try std.testing.expectEqual(@as(u32, 1), wctx.vq_clamped_ok.load(.acquire));
    wctx.release.store(1, .release);
    th.join();
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkCloseHandle(dup_h));
}

test "contract: Winsock thunks reject INVALID_SOCKET and ignore it in WSAPoll/select without panicking" {
    const invalid_sock: usize = std.math.maxInt(usize);
    try std.testing.expectEqual(@as(i32, -1), net_input_thunks.thunkClosesocket(invalid_sock));
    try std.testing.expectEqual(@as(i32, 10038), net_input_thunks.thunkWSAGetLastError());
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, -1), net_input_thunks.thunkSend(invalid_sock, &buf, 16, 0));
    try std.testing.expectEqual(@as(i32, -1), net_input_thunks.thunkRecv(invalid_sock, &buf, 16, 0));
    try std.testing.expectEqual(@as(i32, -1), net_input_thunks.thunkShutdown(invalid_sock, 2));

    var pfd = [_]net_input_thunks.WsaPollFd{.{ .fd = invalid_sock, .events = 0x0100, .revents = 0x55 }};
    try std.testing.expectEqual(@as(i32, 0), net_input_thunks.thunkWSAPoll(&pfd, 1, 0));
    try std.testing.expectEqual(@as(i16, 0), pfd[0].revents);

    var rset = net_input_thunks.WinFdSet{ .fd_count = 1, .fd_array = @splat(invalid_sock) };
    const tv = net_input_thunks.WinTimeval{ .tv_sec = 0, .tv_usec = 0 };
    try std.testing.expectEqual(@as(i32, 0), net_input_thunks.thunkSelect(0, &rset, null, null, &tv));
    try std.testing.expectEqual(@as(u32, 0), rset.fd_count);
}

test "contract: SetWindowPos and MoveWindow dispatch synchronous WM_WINDOWPOSCHANGED -> WM_MOVE/WM_SIZE" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();

    const State = struct {
        var wp_changed: u32 = 0;
        var moves: u32 = 0;
        var sizes: u32 = 0;
        var last_x: i16 = 0;
        var last_y: i16 = 0;
        var last_w: u16 = 0;
        var last_h: u16 = 0;

        fn wndProc(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(.{ .x86_64_win = .{} }) isize {
            const u: usize = @bitCast(lp);
            switch (msg) {
                0x0047 => wp_changed += 1, // WM_WINDOWPOSCHANGED
                0x0003 => { // WM_MOVE
                    moves += 1;
                    last_x = @bitCast(@as(u16, @truncate(u)));
                    last_y = @bitCast(@as(u16, @truncate(u >> 16)));
                },
                0x0005 => { // WM_SIZE
                    sizes += 1;
                    last_w = @truncate(u);
                    last_h = @truncate(u >> 16);
                },
                else => {},
            }
            return gui_thunks.thunkDefWindowProcW(hwnd, msg, wp, lp);
        }
    };
    State.wp_changed = 0;
    State.moves = 0;
    State.sizes = 0;

    var wc = std.mem.zeroes(gui_thunks.WndClassExA);
    wc.cbSize = @sizeOf(gui_thunks.WndClassExA);
    wc.lpfnWndProc = @intFromPtr(&State.wndProc);
    wc.lpszClassName = "SwpSyncTest";
    try std.testing.expect(gui_thunks.thunkRegisterClassExA(&wc) != 0);

    const hwnd = gui_thunks.thunkCreateWindowExA(0, "SwpSyncTest", "Test", 0x90000000, 0, 0, 1280, 720, 0, 0, 0, null);
    try std.testing.expect(hwnd != 0);

    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkSetWindowPos(hwnd, 0, 100, 50, 1920, 1080, 0x0014));
    try std.testing.expectEqual(@as(u32, 1), State.wp_changed);
    try std.testing.expectEqual(@as(u32, 1), State.moves);
    try std.testing.expectEqual(@as(u32, 1), State.sizes);
    try std.testing.expectEqual(@as(i16, 100), State.last_x);
    try std.testing.expectEqual(@as(i16, 50), State.last_y);
    try std.testing.expectEqual(@as(u16, 1920), State.last_w);
    try std.testing.expectEqual(@as(u16, 1080), State.last_h);

    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkMoveWindow(hwnd, 20, 30, 1600, 900, 1));
    try std.testing.expectEqual(@as(u32, 2), State.wp_changed);
    try std.testing.expectEqual(@as(u32, 2), State.moves);
    try std.testing.expectEqual(@as(u32, 2), State.sizes);
    try std.testing.expectEqual(@as(i16, 20), State.last_x);
    try std.testing.expectEqual(@as(i16, 30), State.last_y);
    try std.testing.expectEqual(@as(u16, 1600), State.last_w);
    try std.testing.expectEqual(@as(u16, 900), State.last_h);
}

test "contract: GDI32 DeleteObject routes to unified GDI table and recycles CreateRectRgn handles without exhaustion" {
    const del_addr = dll_dispatch.resolveDllExport("gdi32.dll", "DeleteObject") orelse return error.MissingSymbol;
    try std.testing.expectEqual(@intFromPtr(&ucrt_sys_thunks.thunkDeleteObject), del_addr);

    // Simulate >GDI_MAX CreateRectRgn -> PtInRegion -> DeleteObject cycles (as in per-frame hit-testing).
    for (0..5000) |_| {
        const hrgn = ucrt_sys_thunks.thunkCreateRectRgn(0, 0, 1920, 1080);
        try std.testing.expect(hrgn != 0);
        try std.testing.expectEqual(@as(i32, 1), ucrt_sys_thunks.thunkPtInRegion(hrgn, 960, 540));
        try std.testing.expectEqual(@as(i32, 0), ucrt_sys_thunks.thunkPtInRegion(hrgn, 2000, 540));
        try std.testing.expectEqual(@as(i32, 1), ucrt_sys_thunks.thunkDeleteObject(hrgn));
    }

    // Brushes allocated via gui_thunks also free cleanly through unified GDI32 DeleteObject.
    const hbr = gui_thunks.thunkCreateSolidBrush(0x00112233);
    try std.testing.expect(hbr != 0);
    try std.testing.expectEqual(@as(i32, 1), ucrt_sys_thunks.thunkDeleteObject(hbr));
}

test "contract: hidden non-tiny OpenGL probe window destruction never triggers shutdown or kills audio worker loops" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();

    var wc = std.mem.zeroes(gui_thunks.WndClassExA);
    wc.cbSize = @sizeOf(gui_thunks.WndClassExA);
    wc.lpfnWndProc = @intFromPtr(&dummyWndProc);
    wc.lpszClassName = "SDL_probe_test";
    _ = gui_thunks.thunkRegisterClassExA(&wc);

    // SDL2 / LOVE2D creates a hidden 128x128 OpenGL capability-probe window (WS_VISIBLE == 0),
    // binds a GLX/X11 drawable to it, and immediately destroys it before showing the main window.
    const probe_hwnd = gui_thunks.thunkCreateWindowExA(0, "SDL_probe_test", "", WS_POPUP, 0, 0, 128, 128, 0, 0, 0, null);
    try std.testing.expect(probe_hwnd != 0);
    gui_thunks.setMockX11SurfaceForTest(probe_hwnd, 0xC00001, 128, 128);
    gui_thunks.setWindowPresentationMode(probe_hwnd, .opengl_drawable);

    var wctx = WorkerCtx{};
    const worker = try std.Thread.spawn(.{}, workerGetMessageThread, .{&wctx});
    while (!wctx.started.load(.acquire)) std.Thread.yield() catch {};
    os_thunks.thunkSleep(2);

    // Destroying the hidden probe window must NOT mark process shutdown or terminate OpenAL/WASAPI worker threads.
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkDestroyWindow(probe_hwnd));
    try std.testing.expect(!os_thunks.isShuttingDown());
    os_thunks.thunkSleep(5);
    try std.testing.expect(!wctx.exited.load(.acquire));

    // Even a visible presented startup/mode-switch window (e.g. SDL2/LOVE2D pre-setMode window
    // that swaps once before love.window.setMode recreates it) must NOT trigger shutdown or
    // terminate OpenAL/WASAPI worker threads when destroyed without WM_CLOSE.
    game_fixes.setActiveProcessWithEngine("2379780", "Balatro.exe", "sdl_love");
    defer game_fixes.setActiveProcessWithEngine("", "", "");
    const startup_hwnd = gui_thunks.thunkCreateWindowExA(0, "SDL_probe_test", "Init", WS_POPUP | WS_VISIBLE, 0, 0, 800, 600, 0, 0, 0, null);
    try std.testing.expect(startup_hwnd != 0);
    gui_thunks.setMockX11SurfaceForTest(startup_hwnd, 0xC00003, 800, 600);
    gui_thunks.noteWindowPresented(startup_hwnd, .opengl_drawable);
    try std.testing.expectEqual(@as(i32, 1), gui_thunks.thunkDestroyWindow(startup_hwnd));
    try std.testing.expect(!os_thunks.isShuttingDown());
    os_thunks.thunkSleep(5);
    try std.testing.expect(!wctx.exited.load(.acquire));

    // Only closing an actually presented primary window (WM_CLOSE -> DestroyWindow) triggers shutdown and wakes the worker loop.
    const main_hwnd = gui_thunks.thunkCreateWindowExA(0, "SDL_probe_test", "Game", WS_POPUP | WS_VISIBLE, 0, 0, 1280, 720, 0, 0, 0, null);
    try std.testing.expect(main_hwnd != 0);
    gui_thunks.setMockX11SurfaceForTest(main_hwnd, 0xC00002, 1280, 720);
    gui_thunks.noteWindowPresented(main_hwnd, .opengl_drawable);
    _ = gui_thunks.thunkDefWindowProcW(main_hwnd, 0x0010, 0, 0);
    try std.testing.expect(os_thunks.isShuttingDown());

    var waited_ms: usize = 0;
    while (!wctx.exited.load(.acquire) and waited_ms < 200) : (waited_ms += 1) {
        os_thunks.thunkSleep(1);
    }
    try std.testing.expect(wctx.exited.load(.acquire));
    worker.join();
}

test "contract: ALSA write loop preserves every frame across partial writes, EINTR, and EPIPE recovery" {
    const MockAlsa = struct {
        var call_idx: usize = 0;
        var prepare_calls: usize = 0;
        var out_bytes: [64 * 8]u8 = @splat(0);
        var out_frames: usize = 0;

        fn reset() void {
            call_idx = 0;
            prepare_calls = 0;
            out_frames = 0;
            @memset(&out_bytes, 0);
        }

        fn mockWrite(_: ?*anyopaque, data: *const anyopaque, frames: usize) callconv(.c) isize {
            const idx = call_idx;
            call_idx += 1;
            if (idx == 0) return -4; // -EINTR before first frame
            if (idx == 1) {
                const n: usize = @min(frames, @as(usize, 17)); // partial write
                const src: [*]const u8 = @ptrCast(data);
                @memcpy(out_bytes[out_frames * 8 ..][0 .. n * 8], src[0 .. n * 8]);
                out_frames += n;
                return @intCast(n);
            }
            if (idx == 2) return -32; // -EPIPE mid-chunk
            if (idx == 3) {
                const n: usize = @min(frames, @as(usize, 23)); // second partial write
                const src: [*]const u8 = @ptrCast(data);
                @memcpy(out_bytes[out_frames * 8 ..][0 .. n * 8], src[0 .. n * 8]);
                out_frames += n;
                return @intCast(n);
            }
            if (idx == 4) return -86; // -ESTRPIPE suspended
            const src: [*]const u8 = @ptrCast(data);
            @memcpy(out_bytes[out_frames * 8 ..][0 .. frames * 8], src[0 .. frames * 8]);
            out_frames += frames;
            return @intCast(frames);
        }

        fn mockPrepare(_: ?*anyopaque) callconv(.c) c_int {
            prepare_calls += 1;
            return 0;
        }
    };

    MockAlsa.reset();
    var src_frames: [64 * 2]f32 = undefined;
    for (0..64) |i| {
        src_frames[i * 2 + 0] = @as(f32, @floatFromInt(i + 1)) * 0.01;
        src_frames[i * 2 + 1] = -@as(f32, @floatFromInt(i + 1)) * 0.01;
    }
    const src_bytes: [*]const u8 = @ptrCast(&src_frames[0]);
    const written = audio_thunks.writeAlsaFramesWithRetry(
        null,
        &MockAlsa.mockWrite,
        &MockAlsa.mockPrepare,
        src_bytes,
        8,
        64,
    );
    try std.testing.expectEqual(@as(usize, 64), written);
    try std.testing.expectEqual(@as(usize, 64), MockAlsa.out_frames);
    try std.testing.expectEqual(@as(usize, 2), MockAlsa.prepare_calls);
    try std.testing.expectEqualSlices(u8, src_bytes[0 .. 64 * 8], MockAlsa.out_bytes[0 .. 64 * 8]);
}

test "contract: WASAPI ring buffer preserves continuous PCM waveform, honors volume/mute, and resets cleanly" {
    const ComGuid = extern struct { d1: u32, d2: u16, d3: u16, d4: [8]u8 };
    const IID_IAudioClient = ComGuid{ .d1 = 0x1cb9ad4c, .d2 = 0xdbfa, .d3 = 0x4c32, .d4 = .{ 0xb1, 0x78, 0xc2, 0xf5, 0x68, 0xa7, 0x03, 0xb2 } };
    const IID_IAudioRenderClient = ComGuid{ .d1 = 0xf294acfc, .d2 = 0x3146, .d3 = 0x4483, .d4 = .{ 0xa7, 0xbf, 0xad, 0xdc, 0xa7, 0xc2, 0x60, 0xe2 } };
    const IID_ISimpleAudioVolume = ComGuid{ .d1 = 0x87ce5498, .d2 = 0x68d6, .d3 = 0x44e5, .d4 = .{ 0x92, 0x15, 0x6d, 0xa4, 0x7e, 0xf8, 0x83, 0xd8 } };
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

    const IMMDevEnumVtbl = extern struct {
        qi: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        addref: *const fn (*anyopaque) callconv(win64_cc) u32,
        rel: *const fn (*anyopaque) callconv(win64_cc) u32,
        enum_ep: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
        get_def: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
    };
    const IMMDevVtbl = extern struct {
        qi: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        addref: *const fn (*anyopaque) callconv(win64_cc) u32,
        rel: *const fn (*anyopaque) callconv(win64_cc) u32,
        activate: *const fn (*anyopaque, ?*const anyopaque, u32, ?*anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    };
    const ISimpleVolVtbl = extern struct {
        qi: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        addref: *const fn (*anyopaque) callconv(win64_cc) u32,
        rel: *const fn (*anyopaque) callconv(win64_cc) u32,
        set_vol: *const fn (*anyopaque, f32, ?*const anyopaque) callconv(win64_cc) i32,
        get_vol: *const fn (*anyopaque, *f32) callconv(win64_cc) i32,
        set_mute: *const fn (*anyopaque, i32, ?*const anyopaque) callconv(win64_cc) i32,
        get_mute: *const fn (*anyopaque, *i32) callconv(win64_cc) i32,
    };
    const ObjEnum = extern struct { lpVtbl: *const IMMDevEnumVtbl };
    const ObjDev = extern struct { lpVtbl: *const IMMDevVtbl };
    const ObjVol = extern struct { lpVtbl: *const ISimpleVolVtbl };

    const dev_enum: *ObjEnum = @ptrCast(@alignCast(audio_thunks.getMMDeviceEnumerator()));
    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev_enum.lpVtbl.get_def(dev_enum, 0, 0, &dev_raw));
    const dev: *ObjDev = @ptrCast(@alignCast(dev_raw.?));

    var ac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev.lpVtbl.activate(dev_raw.?, &IID_IAudioClient, 0x17, null, &ac_raw));
    const ac: *audio_thunks.AudioClientObj = @ptrCast(@alignCast(ac_raw.?));
    defer _ = ac.lpVtbl.Release(ac_raw.?);

    var fmt: ?*audio_thunks.WaveFormatEx = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetMixFormat(ac_raw.?, &fmt));
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Initialize(ac_raw.?, 0, 0, 200_000, 0, fmt, null));

    var rc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetService(ac_raw.?, &IID_IAudioRenderClient, &rc_raw));
    const rc: *audio_thunks.AudioRenderClientObj = @ptrCast(@alignCast(rc_raw.?));

    var vol_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetService(ac_raw.?, &IID_ISimpleAudioVolume, &vol_raw));
    const vol: *ObjVol = @ptrCast(@alignCast(vol_raw.?));
    try std.testing.expectEqual(@as(i32, 0), vol.lpVtbl.set_mute(vol_raw.?, 0, null));
    try std.testing.expectEqual(@as(i32, 0), vol.lpVtbl.set_vol(vol_raw.?, 0.5, null));
    defer {
        _ = vol.lpVtbl.set_mute(vol_raw.?, 0, null);
        _ = vol.lpVtbl.set_vol(vol_raw.?, 1.0, null);
    }

    // Submit two back-to-back non-zero chunks before Start so playback thread does not drain them.
    var p1: ?[*]u8 = null;
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.GetBuffer(rc_raw.?, 32, &p1));
    const f1: [*]align(1) f32 = @ptrCast(p1.?);
    for (0..64) |i| f1[i] = 0.8;
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.ReleaseBuffer(rc_raw.?, 32, 0));

    var p2: ?[*]u8 = null;
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.GetBuffer(rc_raw.?, 32, &p2));
    const f2: [*]align(1) f32 = @ptrCast(p2.?);
    for (0..64) |i| f2[i] = -0.4;
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.ReleaseBuffer(rc_raw.?, 32, 0));

    var pad: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetCurrentPadding(ac_raw.?, &pad));
    try std.testing.expectEqual(@as(u32, 64), pad);

    var snap: [64 * 8]u8 = @splat(0);
    const got = audio_thunks.copyRingFramesForTest(&snap);
    try std.testing.expectEqual(@as(usize, 64), got);
    const out_f: [*]align(1) const f32 = @ptrCast(&snap[0]);
    for (0..64) |i| try std.testing.expectApproxEqAbs(@as(f32, 0.4), out_f[i], 0.001);
    for (64..128) |i| try std.testing.expectApproxEqAbs(@as(f32, -0.2), out_f[i], 0.001);

    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Reset(ac_raw.?));
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetCurrentPadding(ac_raw.?, &pad));
    try std.testing.expectEqual(@as(u32, 0), pad);
}

test "contract: SEH RtlUnwind STATUS_LONGJUMP, KERNEL32 LockFile/WriteProcessMemory, and ws2_32 ordinals" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

    // 1. Both ntdll.dll!RtlUnwind and KERNEL32.dll!RtlUnwind resolve to the x86_64 naked entry.
    const nt_unwind = dll_dispatch.resolveDllExport("ntdll.dll", "RtlUnwind") orelse return error.TestUnexpectedResult;
    const k32_unwind = dll_dispatch.resolveDllExport("KERNEL32.dll", "RtlUnwind") orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(nt_unwind, k32_unwind);
    if (@import("builtin").os.tag == .linux and @import("builtin").cpu.arch == .x86_64) {
        try std.testing.expectEqual(@intFromPtr(&seh.thunkRtlUnwindEntry), nt_unwind);
        var cap_addr: usize = dll_dispatch.resolveDllExport("ntdll.dll", "RtlCaptureContext") orelse return error.TestUnexpectedResult;
        const capture: *const fn (*seh.Context64) callconv(win64_cc) void =
            @ptrFromInt(@as(*const volatile usize, &cap_addr).*);
        var unw_addr: usize = nt_unwind;
        const rtl_unwind: *const fn (usize, usize, ?*seh.ExceptionRecord, usize) callconv(win64_cc) void =
            @ptrFromInt(@as(*const volatile usize, &unw_addr).*);

        var ctx = seh.Context64{};
        var jumped = std.atomic.Value(bool).init(false);
        capture(&ctx);
        if (!jumped.swap(true, .acq_rel)) {
            var jb = seh.JumpBuffer64{
                .Frame = ctx.Rsp,
                .Rbx = ctx.Rbx,
                .Rsp = ctx.Rsp,
                .Rbp = ctx.Rbp,
                .Rsi = ctx.Rsi,
                .Rdi = ctx.Rdi,
                .R12 = ctx.R12,
                .R13 = ctx.R13,
                .R14 = ctx.R14,
                .R15 = ctx.R15,
                .Rip = ctx.Rip,
                .MxCsr = ctx.MxCsr,
            };
            @memcpy(&jb.Xmm6_15, ctx.FltSave[0x100..0x1A0]);
            var rec = seh.ExceptionRecord{
                .ExceptionCode = seh.STATUS_LONGJUMP,
                .NumberParameters = 1,
            };
            rec.ExceptionInformation[0] = @intFromPtr(&jb);
            rtl_unwind(jb.Frame, jb.Rip, &rec, 7);
            unreachable;
        }
        try std.testing.expect(jumped.load(.acquire));
    }

    // 2. KERNEL32.dll LockFile/UnlockFile and WriteProcessMemory/ReadProcessMemory roundtrip.
    const lock_addr = dll_dispatch.resolveDllExport("KERNEL32.dll", "LockFile") orelse return error.TestUnexpectedResult;
    const unlock_addr = dll_dispatch.resolveDllExport("KERNEL32.dll", "UnlockFile") orelse return error.TestUnexpectedResult;
    const wpm_addr = dll_dispatch.resolveDllExport("KERNEL32.dll", "WriteProcessMemory") orelse return error.TestUnexpectedResult;
    const rpm_addr = dll_dispatch.resolveDllExport("KERNEL32.dll", "ReadProcessMemory") orelse return error.TestUnexpectedResult;
    const LockFn = *const fn (usize, u32, u32, u32, u32) callconv(win64_cc) i32;
    const WpmFn = *const fn (usize, ?*anyopaque, ?[*]const u8, usize, ?*usize) callconv(win64_cc) i32;
    const RpmFn = *const fn (usize, ?*const anyopaque, ?[*]u8, usize, ?*usize) callconv(win64_cc) i32;
    try std.testing.expectEqual(@as(i32, 1), @as(LockFn, @ptrFromInt(lock_addr))(0x100, 0, 0, 64, 0));
    try std.testing.expectEqual(@as(i32, 1), @as(LockFn, @ptrFromInt(unlock_addr))(0x100, 0, 0, 64, 0));

    var src = [_]u8{ 0x50, 0x49, 0x53, 0x43, 0x4F, 0x21 };
    var mid = [_]u8{ 0, 0, 0, 0, 0, 0 };
    var dst = [_]u8{ 0, 0, 0, 0, 0, 0 };
    var written: usize = 0;
    var read_n: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), @as(WpmFn, @ptrFromInt(wpm_addr))(os_thunks.INVALID_HANDLE_VALUE, &mid, &src, src.len, &written));
    try std.testing.expectEqual(src.len, written);
    try std.testing.expectEqual(@as(i32, 1), @as(RpmFn, @ptrFromInt(rpm_addr))(os_thunks.INVALID_HANDLE_VALUE, &mid, &dst, dst.len, &read_n));
    try std.testing.expectEqual(src.len, read_n);
    try std.testing.expectEqualSlices(u8, &src, &dst);

    // 3. Canonical ws2_32.dll ordinal dispatch stays pinned to Windows Winsock2 ABI.
    const ord10 = dll_dispatch.resolveDllOrdinal("ws2_32.dll", 10, 0) orelse return error.TestUnexpectedResult;
    const ord11 = dll_dispatch.resolveDllOrdinal("ws2_32.dll", 11, 0) orelse return error.TestUnexpectedResult;
    const ord12 = dll_dispatch.resolveDllOrdinal("ws2_32.dll", 12, 0) orelse return error.TestUnexpectedResult;
    const ord16 = dll_dispatch.resolveDllOrdinal("ws2_32.dll", 16, 0) orelse return error.TestUnexpectedResult;
    const ord19 = dll_dispatch.resolveDllOrdinal("ws2_32.dll", 19, 0) orelse return error.TestUnexpectedResult;
    const ord23 = dll_dispatch.resolveDllOrdinal("ws2_32.dll", 23, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(dll_dispatch.resolveDllExport("ws2_32.dll", "ioctlsocket").?, ord10);
    try std.testing.expectEqual(dll_dispatch.resolveDllExport("ws2_32.dll", "inet_addr").?, ord11);
    try std.testing.expectEqual(dll_dispatch.resolveDllExport("ws2_32.dll", "inet_ntoa").?, ord12);
    try std.testing.expectEqual(dll_dispatch.resolveDllExport("ws2_32.dll", "recv").?, ord16);
    try std.testing.expectEqual(dll_dispatch.resolveDllExport("ws2_32.dll", "send").?, ord19);
    try std.testing.expectEqual(dll_dispatch.resolveDllExport("ws2_32.dll", "socket").?, ord23);
    try std.testing.expect(ord10 != ord11 and ord11 != ord12);
}

const GcMultiThreadArg = struct {
    ready: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    stop: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    canary: u64,
    slot_addr: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
};

noinline fn gcMultiThreadDeepSpin(arg: *GcMultiThreadArg) void {
    var frame_pad: [16 * 1024]u8 = undefined;
    @memset(frame_pad[0..64], 0x5A);
    var local_canary: u64 = arg.canary;
    std.mem.doNotOptimizeAway(&frame_pad);
    std.mem.doNotOptimizeAway(&local_canary);
    arg.slot_addr.store(@intFromPtr(&local_canary), .release);
    arg.ready.store(true, .release);
    while (!arg.stop.load(.acquire)) {
        os_thunks.thunkSleep(1);
    }
    std.mem.doNotOptimizeAway(local_canary);
}

fn gcMultiThreadProc(param: ?*anyopaque) callconv(if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c) u32 {
    const arg: *GcMultiThreadArg = @ptrCast(@alignCast(param.?));
    gcMultiThreadDeepSpin(arg);
    return 0;
}

test "contract: CREATE_SUSPENDED + multi-thread SuspendThread/GetThreadContext/ResumeThread GC root visibility" {
    if (@import("builtin").os.tag != .linux or @import("builtin").cpu.arch != .x86_64) return;
    const CREATE_SUSPENDED: u32 = 0x4;

    var args = [_]GcMultiThreadArg{
        .{ .canary = 0xCAFE_BABE_1111_0001 },
        .{ .canary = 0xCAFE_BABE_2222_0002 },
    };
    var handles: [2]usize = .{ 0, 0 };

    for (&args, 0..) |*a, i| {
        var tid: u32 = 0;
        const h = os_thunks.thunkCreateThread(null, 0, @intFromPtr(&gcMultiThreadProc), @intFromPtr(a), CREATE_SUSPENDED, &tid);
        try std.testing.expect(h != 0 and tid != 0);
        handles[i] = h;
    }
    // Threads created with CREATE_SUSPENDED must not enter their start routine until ResumeThread.
    os_thunks.thunkSleep(5);
    for (&args) |*a| try std.testing.expect(!a.ready.load(.acquire));

    for (handles) |h| {
        try std.testing.expectEqual(@as(u32, 1), win32_base_thunks.thunkResumeThread(h));
    }
    for (&args) |*a| {
        var tries: usize = 0;
        while (!a.ready.load(.acquire) and tries < 200) : (tries += 1) os_thunks.thunkSleep(1);
        try std.testing.expect(a.ready.load(.acquire));
    }

    // Suspend both threads, verify GetThreadContext exposes live deep-stack Rsp covering each canary, then resume.
    for (handles, 0..) |h, i| {
        try std.testing.expectEqual(@as(u32, 0), win32_base_thunks.thunkSuspendThread(h));
        var ctx = seh.Context64{};
        try std.testing.expectEqual(@as(i32, 1), win32_base_thunks.thunkGetThreadContext(h, &ctx));
        const stack_top = os_thunks.getThreadStackTop(h) orelse return error.TestUnexpectedResult;
        const slot = args[i].slot_addr.load(.acquire);
        try std.testing.expect(ctx.Rsp != 0 and ctx.Rsp <= slot and slot < stack_top);
        try std.testing.expectEqual(args[i].canary, @as(*const u64, @ptrFromInt(slot)).*);
        try std.testing.expectEqual(@as(u32, 1), win32_base_thunks.thunkResumeThread(h));
    }

    for (&args) |*a| a.stop.store(true, .release);
    for (handles) |h| {
        try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(h, 2000));
        try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkCloseHandle(h));
    }
}

const MutexContendCtx = struct {
    h_mutex: usize,
    non_owner_rel_ok: std.atomic.Value(i32) = std.atomic.Value(i32).init(-1),
    non_owner_err: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    wait_timeout_res: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    acquired: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
};

fn mutexContendThread(param: ?*anyopaque) callconv(if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c) u32 {
    const ctx: *MutexContendCtx = @ptrCast(@alignCast(param.?));
    const rel = os_thunks.thunkReleaseMutex(ctx.h_mutex);
    ctx.non_owner_rel_ok.store(rel, .release);
    ctx.non_owner_err.store(os_thunks.thunkGetLastError(), .release);
    const w0 = os_thunks.thunkWaitForSingleObject(ctx.h_mutex, 20);
    ctx.wait_timeout_res.store(w0, .release);
    const w1 = os_thunks.thunkWaitForSingleObject(ctx.h_mutex, 2000);
    if (w1 == os_thunks.WAIT_OBJECT_0) {
        ctx.acquired.store(true, .release);
        _ = os_thunks.thunkReleaseMutex(ctx.h_mutex);
    }
    return 0;
}

test "contract: Win32 Mutex thread-recursive ownership, cross-thread blocking, and non-owner ReleaseMutex" {
    const name_w = std.unicode.utf8ToUtf16LeStringLiteral("Local\\VodkaContractRecursiveMutex");
    const h1 = os_thunks.thunkCreateMutexW(null, 1, name_w);
    try std.testing.expect(h1 != 0);
    defer _ = os_thunks.thunkCloseHandle(h1);

    const h2 = os_thunks.thunkOpenMutexW(0x001F0001, 0, name_w);
    try std.testing.expect(h2 != 0);
    defer _ = os_thunks.thunkCloseHandle(h2);

    // Same thread recursively acquiring an owned mutex must succeed immediately (depth 2).
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(h2, 0));

    var ctx = MutexContendCtx{ .h_mutex = h2 };
    var tid: u32 = 0;
    const th = os_thunks.thunkCreateThread(null, 0, @intFromPtr(&mutexContendThread), @intFromPtr(&ctx), 0, &tid);
    try std.testing.expect(th != 0);
    defer _ = os_thunks.thunkCloseHandle(th);

    // Wait until the contending thread observes ERROR_NOT_OWNER (288) and WAIT_TIMEOUT.
    var tries: usize = 0;
    while (ctx.wait_timeout_res.load(.acquire) == 0 and tries < 200) : (tries += 1) {
        os_thunks.thunkSleep(2);
    }
    try std.testing.expectEqual(@as(i32, 0), ctx.non_owner_rel_ok.load(.acquire));
    try std.testing.expectEqual(@as(u32, 288), ctx.non_owner_err.load(.acquire));
    try std.testing.expectEqual(os_thunks.WAIT_TIMEOUT, ctx.wait_timeout_res.load(.acquire));

    // Releasing once drops recursion depth from 2 to 1; contender must still remain blocked.
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkReleaseMutex(h1));
    os_thunks.thunkSleep(15);
    try std.testing.expect(!ctx.acquired.load(.acquire));

    // Second release drops recursion depth to 0; contender acquires and exits.
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkReleaseMutex(h1));
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(th, 2000));
    try std.testing.expect(ctx.acquired.load(.acquire));
}

const SelfSuspendCtx = struct {
    about_to_suspend: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    resumed: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
};

fn selfSuspendThreadProc(param: ?*anyopaque) callconv(if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c) u32 {
    const ctx: *SelfSuspendCtx = @ptrCast(@alignCast(param.?));
    ctx.about_to_suspend.store(true, .release);
    const pseudo_cur = std.math.maxInt(usize) - 1;
    _ = win32_base_thunks.thunkSuspendThread(pseudo_cur);
    ctx.resumed.store(true, .release);
    return 0;
}

test "contract: self-SuspendThread pauses current thread until external ResumeThread" {
    if (@import("builtin").os.tag != .linux or @import("builtin").cpu.arch != .x86_64) return;
    var ctx = SelfSuspendCtx{};
    var tid: u32 = 0;
    const th = os_thunks.thunkCreateThread(null, 0, @intFromPtr(&selfSuspendThreadProc), @intFromPtr(&ctx), 0, &tid);
    try std.testing.expect(th != 0);
    defer _ = os_thunks.thunkCloseHandle(th);

    var tries: usize = 0;
    while (!ctx.about_to_suspend.load(.acquire) and tries < 200) : (tries += 1) os_thunks.thunkSleep(1);
    os_thunks.thunkSleep(20);
    try std.testing.expect(!ctx.resumed.load(.acquire));

    try std.testing.expectEqual(@as(u32, 1), win32_base_thunks.thunkResumeThread(th));
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(th, 2000));
    try std.testing.expect(ctx.resumed.load(.acquire));
}

var g_int2d_veh_code: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_int2d_veh_hits: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

fn int2dVehHandler(ep: *seh.ExceptionPointers) callconv(if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c) i32 {
    if (ep.ExceptionRecord.ExceptionCode == 0x80000003) {
        g_int2d_veh_code.store(ep.ExceptionRecord.ExceptionCode, .release);
        _ = g_int2d_veh_hits.fetchAdd(1, .acq_rel);
        // Rip already points past `int 0x2d` (rip + 2) per Windows KiDebugServiceTrap semantics.
        return -1; // EXCEPTION_CONTINUE_EXECUTION
    }
    return 0;
}

test "contract: x64 int 0x2d KiDebugServiceTrap delivers EXCEPTION_BREAKPOINT to VEH" {
    if (@import("builtin").os.tag != .linux or @import("builtin").cpu.arch != .x86_64) return;
    seh.installSignalHandlers();
    g_int2d_veh_code.store(0, .release);
    g_int2d_veh_hits.store(0, .release);

    const cookie = seh.thunkAddVectoredExceptionHandler(1, &int2dVehHandler);
    try std.testing.expect(cookie != 0);
    defer _ = seh.thunkRemoveVectoredExceptionHandler(cookie);

    asm volatile ("int $0x2d" ::: .{ .memory = true });
    try std.testing.expectEqual(@as(u32, 0x80000003), g_int2d_veh_code.load(.acquire));
    try std.testing.expectEqual(@as(u32, 1), g_int2d_veh_hits.load(.acquire));
}

test "contract: GetProcessHeap backs readable NtHeap64 flags and HeapWalk enumerates clean busy block" {
    const h_heap = os_thunks.thunkGetProcessHeap();
    try std.testing.expect(h_heap >= 0x10000);
    try std.testing.expectEqual(h_heap, teb.defaultProcessHeapHandle());

    const heap_ptr: *const teb.NtHeap64 = @ptrFromInt(h_heap);
    try std.testing.expectEqual(teb.HEAP_GROWABLE, heap_ptr.flags);
    try std.testing.expectEqual(@as(u32, 0), heap_ptr.force_flags);
    try std.testing.expectEqual(teb.HEAP_SIGNATURE, heap_ptr.signature);

    var entry = std.mem.zeroes(msvcp_win32_thunks.ProcessHeapEntry);
    try std.testing.expectEqual(@as(i32, 1), msvcp_win32_thunks.thunkHeapWalk(h_heap, &entry));
    try std.testing.expect(entry.lpData != null);
    try std.testing.expect(entry.cbData > 0);
    try std.testing.expect((entry.wFlags & 0x0004) != 0); // PROCESS_HEAP_ENTRY_BUSY

    try std.testing.expectEqual(@as(i32, 0), msvcp_win32_thunks.thunkHeapWalk(h_heap, &entry));
    try std.testing.expectEqual(@as(u32, 259), os_thunks.thunkGetLastError()); // ERROR_NO_MORE_ITEMS
}

test "contract: Z: drive case-insensitive path resolution locates mixed-case asset files" {
    if (@import("builtin").os.tag != .linux) return;
    const alloc = std.testing.allocator;
    const dir_path = "/tmp/vodka_ci_path_contract";
    const file_path = "/tmp/vodka_ci_path_contract/Data0.bdt";

    _ = std.c.unlink(file_path);
    _ = std.c.rmdir(dir_path);
    try std.testing.expectEqual(@as(c_int, 0), std.c.mkdir(dir_path, 0o755));
    defer _ = std.c.rmdir(dir_path);

    const fd = std.c.open(file_path, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, @as(std.c.mode_t, 0o644));
    try std.testing.expect(fd >= 0);
    _ = std.c.close(fd);
    defer _ = std.c.unlink(file_path);

    const resolved = try path_mod.win32ToPosixAlloc(alloc, "Z:\\tmp\\vodka_ci_path_contract\\data0.bdt", null);
    defer alloc.free(resolved);
    try std.testing.expectEqualStrings(file_path, resolved);
}

test "contract: DirectInput 8 live keyboard and mouse immediate + buffered input" {
    var di_opt: ?*anyopaque = null;
    try std.testing.expectEqual(
        dinput8_thunks.DI_OK,
        dinput8_thunks.thunkDirectInput8Create(0, 0x0800, &dinput8_thunks.IID_IDirectInput8W, &di_opt, null),
    );
    try std.testing.expect(di_opt != null);
    const di = di_opt.?;
    const di_vtbl: *const dinput8_thunks.IDirectInput8Vtbl = @as(*const *const dinput8_thunks.IDirectInput8Vtbl, @ptrCast(@alignCast(di))).*;
    defer _ = di_vtbl.Release(di);

    // Keyboard device
    var kb_opt: ?*anyopaque = null;
    try std.testing.expectEqual(dinput8_thunks.DI_OK, di_vtbl.CreateDevice(di, &dinput8_thunks.GUID_SysKeyboard, &kb_opt, null));
    try std.testing.expect(kb_opt != null);
    const kb = kb_opt.?;
    const kb_vtbl: *const dinput8_thunks.IDirectInputDevice8Vtbl = @as(*const *const dinput8_thunks.IDirectInputDevice8Vtbl, @ptrCast(@alignCast(kb))).*;
    defer _ = kb_vtbl.Release(kb);

    try std.testing.expectEqual(dinput8_thunks.DI_OK, kb_vtbl.Acquire(kb));
    gui_thunks.setKeyStateForTest(0x0D, true); // VK_RETURN -> DIK_RETURN (0x1C)
    defer gui_thunks.setKeyStateForTest(0x0D, false);

    var keys: [256]u8 = @splat(0);
    try std.testing.expectEqual(dinput8_thunks.DI_OK, kb_vtbl.GetDeviceState(kb, 256, &keys));
    try std.testing.expectEqual(@as(u8, 0x80), keys[0x1C]);

    var evs: [8]dinput8_thunks.DiDeviceObjectData = @splat(.{});
    var cnt: u32 = 8;
    try std.testing.expectEqual(dinput8_thunks.DI_OK, kb_vtbl.GetDeviceData(kb, @sizeOf(dinput8_thunks.DiDeviceObjectData), &evs, &cnt, 0));
    var saw_return = false;
    for (evs[0..cnt]) |e| {
        if (e.dwOfs == 0x1C and e.dwData == 0x80) saw_return = true;
    }
    try std.testing.expect(saw_return);

    // Mouse device
    var mouse_opt: ?*anyopaque = null;
    try std.testing.expectEqual(dinput8_thunks.DI_OK, di_vtbl.CreateDevice(di, &dinput8_thunks.GUID_SysMouse, &mouse_opt, null));
    try std.testing.expect(mouse_opt != null);
    const mouse = mouse_opt.?;
    const m_vtbl: *const dinput8_thunks.IDirectInputDevice8Vtbl = @as(*const *const dinput8_thunks.IDirectInputDevice8Vtbl, @ptrCast(@alignCast(mouse))).*;
    defer _ = m_vtbl.Release(mouse);

    gui_thunks.setKeyStateForTest(0x01, true); // VK_LBUTTON
    defer gui_thunks.setKeyStateForTest(0x01, false);
    gui_thunks.injectMouseDeltaForTest(14, -9, 120);

    var ms = dinput8_thunks.DiMouseState2{};
    try std.testing.expectEqual(dinput8_thunks.DI_OK, m_vtbl.GetDeviceState(mouse, @sizeOf(dinput8_thunks.DiMouseState2), &ms));
    try std.testing.expectEqual(@as(i32, 14), ms.lX);
    try std.testing.expectEqual(@as(i32, -9), ms.lY);
    try std.testing.expectEqual(@as(i32, 120), ms.lZ);
    try std.testing.expectEqual(@as(u8, 0x80), ms.rgbButtons[0]);
}

test "contract: WaitableTimer signals WaitForSingleObject periodically and honors CancelWaitableTimer" {
    const h = win32_base_thunks.thunkCreateWaitableTimerA(null, 0, null);
    try std.testing.expect(h != 0);
    defer _ = os_thunks.thunkCloseHandle(h);

    var due: i64 = -100_000; // 10ms relative
    try std.testing.expectEqual(@as(i32, 1), win32_base_thunks.thunkSetWaitableTimer(h, &due, 15, null, null, 0));

    // Must wake os_thunks.thunkWaitForSingleObject directly (not only WaitForSingleObjectEx)
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(h, 500));
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(h, 500));

    // CancelWaitableTimer stops future periodic firings
    try std.testing.expectEqual(@as(i32, 1), msvcp_win32_thunks.thunkCancelWaitableTimer(h));
    _ = os_thunks.thunkResetEvent(h);
    try std.testing.expectEqual(os_thunks.WAIT_TIMEOUT, os_thunks.thunkWaitForSingleObject(h, 40));

    // CreateWaitableTimerW must also register in the live waitable timer table
    const hw = msvcp_win32_thunks.thunkCreateWaitableTimerW(null, 1, null);
    try std.testing.expect(hw != 0);
    defer _ = os_thunks.thunkCloseHandle(hw);
    var due_w: i64 = -100_000; // 10ms one-shot
    try std.testing.expectEqual(@as(i32, 1), win32_base_thunks.thunkSetWaitableTimer(hw, &due_w, 0, null, null, 0));
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(hw, 500));
}

test "contract: WASAPI IMMDevice QueryInterface returns IMMEndpoint with eRender data flow" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    const Guid = extern struct { d1: u32, d2: u16, d3: u16, d4: [8]u8 };
    const IID_IMMEndpoint = Guid{ .d1 = 0x1be09788, .d2 = 0x6894, .d3 = 0x4089, .d4 = .{ 0x85, 0x86, 0x9a, 0x2a, 0x6c, 0x26, 0x5a, 0xc5 } };
    const IID_UNKNOWN_BOGUS = Guid{ .d1 = 0xdeadbeef, .d2 = 0x1234, .d3 = 0x5678, .d4 = .{ 1, 2, 3, 4, 5, 6, 7, 8 } };

    const EnumVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        EnumAudioEndpoints: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
        GetDefaultAudioEndpoint: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
    };
    const DevVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    };
    const EpVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        GetDataFlow: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    };

    const en = audio_thunks.getMMDeviceEnumerator();
    const en_vtbl: *const EnumVtbl = @as(*const *const EnumVtbl, @ptrCast(@alignCast(en))).*;
    var dev_opt: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), en_vtbl.GetDefaultAudioEndpoint(en, 0, 0, &dev_opt));
    const dev = dev_opt.?;
    const dev_vtbl: *const DevVtbl = @as(*const *const DevVtbl, @ptrCast(@alignCast(dev))).*;

    var ep_opt: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev_vtbl.QI(dev, &IID_IMMEndpoint, &ep_opt));
    try std.testing.expect(ep_opt != null);
    try std.testing.expect(ep_opt.? != dev);

    const ep = ep_opt.?;
    const ep_vtbl: *const EpVtbl = @as(*const *const EpVtbl, @ptrCast(@alignCast(ep))).*;
    var flow: u32 = 99;
    try std.testing.expectEqual(@as(i32, 0), ep_vtbl.GetDataFlow(ep, &flow));
    try std.testing.expectEqual(@as(u32, 0), flow); // eRender

    var bogus_opt: ?*anyopaque = dev;
    try std.testing.expectEqual(@as(i32, @bitCast(@as(u32, 0x80004002))), dev_vtbl.QI(dev, &IID_UNKNOWN_BOGUS, &bogus_opt));
    try std.testing.expect(bogus_opt == null);
}

test "contract: DirectInput 8 multi-device mouse Poll + GetDeviceState + GetDeviceData + EnumObjects" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

    var di_opt: ?*anyopaque = null;
    try std.testing.expectEqual(
        dinput8_thunks.DI_OK,
        dinput8_thunks.thunkDirectInput8Create(0, 0x0800, &dinput8_thunks.IID_IDirectInput8W, &di_opt, null),
    );
    const di = di_opt.?;
    const di_vtbl: *const dinput8_thunks.IDirectInput8Vtbl = @as(*const *const dinput8_thunks.IDirectInput8Vtbl, @ptrCast(@alignCast(di))).*;
    defer _ = di_vtbl.Release(di);

    var m1_opt: ?*anyopaque = null;
    var m2_opt: ?*anyopaque = null;
    try std.testing.expectEqual(dinput8_thunks.DI_OK, di_vtbl.CreateDevice(di, &dinput8_thunks.GUID_SysMouse, &m1_opt, null));
    try std.testing.expectEqual(dinput8_thunks.DI_OK, di_vtbl.CreateDevice(di, &dinput8_thunks.GUID_SysMouse, &m2_opt, null));
    const m1 = m1_opt.?;
    const m2 = m2_opt.?;
    const v1: *const dinput8_thunks.IDirectInputDevice8Vtbl = @as(*const *const dinput8_thunks.IDirectInputDevice8Vtbl, @ptrCast(@alignCast(m1))).*;
    const v2: *const dinput8_thunks.IDirectInputDevice8Vtbl = @as(*const *const dinput8_thunks.IDirectInputDevice8Vtbl, @ptrCast(@alignCast(m2))).*;
    defer _ = v1.Release(m1);
    defer _ = v2.Release(m2);

    var buf_prop = dinput8_thunks.DiPropDword{
        .diph = .{ .dwSize = @sizeOf(dinput8_thunks.DiPropDword), .dwHeaderSize = @sizeOf(dinput8_thunks.DiPropHeader) },
        .dwData = 32,
    };
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v2.SetProperty(m2, 1, &buf_prop.diph)); // DIPROP_BUFFERSIZE
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v1.Acquire(m1));
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v2.Acquire(m2));

    gui_thunks.setKeyStateForTest(0x02, true); // VK_RBUTTON
    defer gui_thunks.setKeyStateForTest(0x02, false);
    gui_thunks.injectMouseDeltaForTest(25, -15, -120);

    // Calling Poll() before GetDeviceState() must NOT steal mouse deltas from either device.
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v1.Poll(m1));
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v2.Poll(m2));

    var s1 = dinput8_thunks.DiMouseState2{};
    var s2 = dinput8_thunks.DiMouseState2{};
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v1.GetDeviceState(m1, @sizeOf(dinput8_thunks.DiMouseState2), &s1));
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v2.GetDeviceState(m2, @sizeOf(dinput8_thunks.DiMouseState2), &s2));
    try std.testing.expectEqual(@as(i32, 25), s1.lX);
    try std.testing.expectEqual(@as(i32, -15), s1.lY);
    try std.testing.expectEqual(@as(i32, -120), s1.lZ);
    try std.testing.expectEqual(@as(u8, 0x80), s1.rgbButtons[1]);
    try std.testing.expectEqual(@as(i32, 25), s2.lX);
    try std.testing.expectEqual(@as(i32, -15), s2.lY);
    try std.testing.expectEqual(@as(i32, -120), s2.lZ);
    try std.testing.expectEqual(@as(u8, 0x80), s2.rgbButtons[1]);

    // Buffered GetDeviceData on m2 must also observe the transitions.
    var evs: [8]dinput8_thunks.DiDeviceObjectData = @splat(.{});
    var cnt: u32 = 8;
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v2.GetDeviceData(m2, @sizeOf(dinput8_thunks.DiDeviceObjectData), &evs, &cnt, 0));
    try std.testing.expect(cnt >= 4);

    // EnumObjects & GetObjectInfo enumerate mouse axes and buttons.
    const EnumCtx = struct { count: u32 = 0 };
    const cb = struct {
        fn call(_: *const dinput8_thunks.DiDeviceObjectInstanceW, ref_opt: ?*anyopaque) callconv(win64_cc) i32 {
            const c: *EnumCtx = @ptrCast(@alignCast(ref_opt.?));
            c.count += 1;
            return 1;
        }
    }.call;
    var ctx = EnumCtx{};
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v1.EnumObjects(m1, &cb, &ctx, 0));
    try std.testing.expect(ctx.count >= 8);

    var oi = dinput8_thunks.DiDeviceObjectInstanceW{};
    try std.testing.expectEqual(dinput8_thunks.DI_OK, v1.GetObjectInfo(m1, &oi, 0, 1)); // DIPH_BYOFFSET, DIMOFS_X
    try std.testing.expectEqual(@as(u16, 'X'), oi.tszName[0]);
}

test "contract: DirectSound 8 streaming buffer Lock wraparound + Play/Status/Stop lifecycle" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    const Wfx = extern struct {
        wFormatTag: u16 align(1) = 1,
        nChannels: u16 align(1) = 2,
        nSamplesPerSec: u32 align(1) = 48000,
        nAvgBytesPerSec: u32 align(1) = 48000 * 4,
        nBlockAlign: u16 align(1) = 4,
        wBitsPerSample: u16 align(1) = 16,
        cbSize: u16 align(1) = 0,
    };
    const DsBufDesc = extern struct {
        dwSize: u32 = @sizeOf(@This()),
        dwFlags: u32 = 0,
        dwBufferBytes: u32 = 1024,
        dwReserved: u32 = 0,
        lpwfxFormat: ?*const Wfx = null,
        guid3DAlgorithm: [16]u8 = @splat(0),
    };
    const DsVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        CreateSoundBuffer: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    };
    const DsbVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        GetCaps: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
        GetCurrentPosition: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win64_cc) i32,
        GetFormat: *const fn (*anyopaque, ?*anyopaque, u32, ?*u32) callconv(win64_cc) i32,
        GetVolume: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
        GetPan: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
        GetFrequency: *const fn (*anyopaque, ?*u32) callconv(win64_cc) i32,
        GetStatus: *const fn (*anyopaque, ?*u32) callconv(win64_cc) i32,
        Initialize: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
        Lock: *const fn (*anyopaque, u32, u32, ?*?*anyopaque, ?*u32, ?*?*anyopaque, ?*u32, u32) callconv(win64_cc) i32,
        Play: *const fn (*anyopaque, u32, u32, u32) callconv(win64_cc) i32,
        SetCurrentPosition: *const fn (*anyopaque, u32) callconv(win64_cc) i32,
        SetFormat: *const fn (*anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
        SetVolume: *const fn (*anyopaque, i32) callconv(win64_cc) i32,
        SetPan: *const fn (*anyopaque, i32) callconv(win64_cc) i32,
        SetFrequency: *const fn (*anyopaque, u32) callconv(win64_cc) i32,
        Stop: *const fn (*anyopaque) callconv(win64_cc) i32,
        Unlock: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, u32) callconv(win64_cc) i32,
    };

    var ds_opt: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ucrt_sys_thunks.thunkDirectSoundCreate8(null, &ds_opt, null));
    const ds = ds_opt.?;
    const ds_vtbl: *const DsVtbl = @as(*const *const DsVtbl, @ptrCast(@alignCast(ds))).*;
    defer _ = ds_vtbl.Release(ds);

    const wfx = Wfx{};
    const desc = DsBufDesc{ .dwBufferBytes = 1024, .lpwfxFormat = &wfx };
    var dsb_opt: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ds_vtbl.CreateSoundBuffer(ds, &desc, &dsb_opt, null));
    const dsb = dsb_opt.?;
    const v: *const DsbVtbl = @as(*const *const DsbVtbl, @ptrCast(@alignCast(dsb))).*;
    defer _ = v.Release(dsb);

    // Wraparound Lock across end of 1024-byte ring (offset 768, len 512 -> 256 + 256)
    var p1: ?*anyopaque = null;
    var n1: u32 = 0;
    var p2: ?*anyopaque = null;
    var n2: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), v.Lock(dsb, 768, 512, &p1, &n1, &p2, &n2, 0));
    try std.testing.expect(p1 != null and p2 != null);
    try std.testing.expectEqual(@as(u32, 256), n1);
    try std.testing.expectEqual(@as(u32, 256), n2);
    try std.testing.expectEqual(@as(i32, 0), v.Unlock(dsb, p1, n1, p2, n2));

    try std.testing.expectEqual(@as(i32, 0), v.SetVolume(dsb, -600));
    var vol: i32 = 0;
    try std.testing.expectEqual(@as(i32, 0), v.GetVolume(dsb, &vol));
    try std.testing.expectEqual(@as(i32, -600), vol);

    try std.testing.expectEqual(@as(i32, 0), v.Play(dsb, 0, 0, 1)); // DSBPLAY_LOOPING
    var status: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), v.GetStatus(dsb, &status));
    try std.testing.expectEqual(@as(u32, 5), status); // DSBSTATUS_PLAYING | DSBSTATUS_LOOPING

    try std.testing.expectEqual(@as(i32, 0), v.Stop(dsb));
    try std.testing.expectEqual(@as(i32, 0), v.GetStatus(dsb, &status));
    try std.testing.expectEqual(@as(u32, 0), status);
}

test "contract: concurrent secondary WASAPI IAudioClient isolates stream state and exposes IAudioCaptureClient" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    const ComGuid = extern struct { d1: u32, d2: u16, d3: u16, d4: [8]u8 };
    const IID_IAudioClient = ComGuid{ .d1 = 0x1cb9ad4c, .d2 = 0xdbfa, .d3 = 0x4c32, .d4 = .{ 0xb1, 0x78, 0xc2, 0xf5, 0x68, 0xa7, 0x03, 0xb2 } };
    const IID_IAudioRenderClient = ComGuid{ .d1 = 0xf294acfc, .d2 = 0x3146, .d3 = 0x4483, .d4 = .{ 0xa7, 0xbf, 0xad, 0xdc, 0xa7, 0xc2, 0x60, 0xe2 } };
    const IID_IAudioCaptureClient = ComGuid{ .d1 = 0xc8adbd64, .d2 = 0xe71e, .d3 = 0x48a0, .d4 = .{ 0xa4, 0xde, 0x18, 0x5c, 0x39, 0x5c, 0xd3, 0x17 } };

    const EnumVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        EnumAudioEndpoints: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
        GetDefaultAudioEndpoint: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
    };
    const DevVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        Activate: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    };
    const AcVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        Initialize: *const fn (*anyopaque, u32, u32, i64, i64, ?*const audio_thunks.WaveFormatEx, ?*const anyopaque) callconv(win64_cc) i32,
        GetBufferSize: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
        GetStreamLatency: *const fn (*anyopaque, *i64) callconv(win64_cc) i32,
        GetCurrentPadding: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
        IsFormatSupported: *const fn (*anyopaque, u32, ?*const audio_thunks.WaveFormatEx, ?*?*audio_thunks.WaveFormatEx) callconv(win64_cc) i32,
        GetMixFormat: *const fn (*anyopaque, *?*audio_thunks.WaveFormatEx) callconv(win64_cc) i32,
        GetDevicePeriod: *const fn (*anyopaque, ?*i64, ?*i64) callconv(win64_cc) i32,
        Start: *const fn (*anyopaque) callconv(win64_cc) i32,
        Stop: *const fn (*anyopaque) callconv(win64_cc) i32,
        Reset: *const fn (*anyopaque) callconv(win64_cc) i32,
        SetEventHandle: *const fn (*anyopaque, usize) callconv(win64_cc) i32,
        GetService: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    };
    const CapVtbl = extern struct {
        QI: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
        Release: *const fn (*anyopaque) callconv(win64_cc) u32,
        GetBuffer: *const fn (*anyopaque, *?[*]u8, *u32, *u32, ?*u64, ?*u64) callconv(win64_cc) i32,
        ReleaseBuffer: *const fn (*anyopaque, u32) callconv(win64_cc) i32,
        GetNextPacketSize: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    };

    const dev_enum = audio_thunks.getMMDeviceEnumerator();
    const enum_v: *const EnumVtbl = @as(*const *const EnumVtbl, @ptrCast(@alignCast(dev_enum))).*;
    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), enum_v.GetDefaultAudioEndpoint(dev_enum, 0, 0, &dev_raw));
    const dev = dev_raw.?;
    const dev_v: *const DevVtbl = @as(*const *const DevVtbl, @ptrCast(@alignCast(dev))).*;

    var primary_raw: ?*anyopaque = null;
    var secondary_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev_v.Activate(dev, &IID_IAudioClient, 0x17, null, &primary_raw));
    try std.testing.expectEqual(@as(i32, 0), dev_v.Activate(dev, &IID_IAudioClient, 0x17, null, &secondary_raw));
    const ac1 = primary_raw.?;
    const ac2 = secondary_raw.?;
    const ac1_v: *const AcVtbl = @as(*const *const AcVtbl, @ptrCast(@alignCast(ac1))).*;
    const ac2_v: *const AcVtbl = @as(*const *const AcVtbl, @ptrCast(@alignCast(ac2))).*;
    defer _ = ac1_v.Release(ac1);
    defer _ = ac2_v.Release(ac2);

    const fmt48 = audio_thunks.WaveFormatEx{ .wFormatTag = 3, .nChannels = 2, .nSamplesPerSec = 48000, .nAvgBytesPerSec = 48000 * 8, .nBlockAlign = 8, .wBitsPerSample = 32, .cbSize = 0 };
    const fmt16 = audio_thunks.WaveFormatEx{ .wFormatTag = 1, .nChannels = 1, .nSamplesPerSec = 16000, .nAvgBytesPerSec = 16000 * 2, .nBlockAlign = 2, .wBitsPerSample = 16, .cbSize = 0 };

    // Initialize primary client (50ms @ 48kHz = 2400 frames).
    try std.testing.expectEqual(@as(i32, 0), ac1_v.Initialize(ac1, 0, 0, 500_000, 0, &fmt48, null));
    var primary_buf_before: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ac1_v.GetBufferSize(ac1, &primary_buf_before));
    try std.testing.expect(primary_buf_before >= 2400);

    // Initialize secondary concurrent client (e.g. voice SDK loopback/capture @ 16kHz).
    try std.testing.expectEqual(@as(i32, 0), ac2_v.Initialize(ac2, 0, 0x00020000, 200_000, 0, &fmt16, null));
    var secondary_buf: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ac2_v.GetBufferSize(ac2, &secondary_buf));
    try std.testing.expect(secondary_buf > 0);

    // Primary client's buffer size and render service must remain intact.
    var primary_buf_after: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ac1_v.GetBufferSize(ac1, &primary_buf_after));
    try std.testing.expectEqual(primary_buf_before, primary_buf_after);

    var rc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac1_v.GetService(ac1, &IID_IAudioRenderClient, &rc_raw));
    try std.testing.expect(rc_raw != null);

    // Secondary client exposes IAudioCaptureClient returning AUDCLNT_S_BUFFER_EMPTY cleanly.
    var cap_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac2_v.GetService(ac2, &IID_IAudioCaptureClient, &cap_raw));
    const cap = cap_raw.?;
    const cap_v: *const CapVtbl = @as(*const *const CapVtbl, @ptrCast(@alignCast(cap))).*;
    var data_ptr: ?[*]u8 = null;
    var num_frames: u32 = 99;
    var flags: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0x08890001), cap_v.GetBuffer(cap, &data_ptr, &num_frames, &flags, null, null));
    try std.testing.expectEqual(@as(u32, 0), num_frames);
    try std.testing.expectEqual(@as(i32, 0), cap_v.ReleaseBuffer(cap, 0));
    try std.testing.expectEqual(@as(i32, 0), ac2_v.Stop(ac2));
    try std.testing.expectEqual(@as(i32, 0), ac1_v.Stop(ac1));
}

test "contract: WinMM waveOut device caps match waveOutGetNumDevs and deliver CALLBACK_FUNCTION lifecycle notifications" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    try std.testing.expectEqual(@as(u32, 1), audio_thunks.thunkWaveOutGetNumDevs());

    var caps_a: [52]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 0), win32_user_io_thunks.thunkWaveOutGetDevCapsA(0, &caps_a, caps_a.len));
    try std.testing.expect(caps_a[8] != 0); // szPname populated
    try std.testing.expectEqual(@as(u32, 2), win32_user_io_thunks.thunkWaveOutGetDevCapsA(1, &caps_a, caps_a.len)); // MMSYSERR_BADDEVICEID

    var caps_w: [84]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 0), win32_user_io_thunks.thunkWaveOutGetDevCapsW(0xFFFF_FFFF, &caps_w, caps_w.len));
    try std.testing.expect(caps_w[8] != 0);

    const CbState = struct {
        var saw_open: bool = false;
        var saw_done: bool = false;
        var saw_close: bool = false;
        var last_instance: usize = 0;
        var last_hdr: usize = 0;

        fn waveProc(_: usize, u_msg: u32, dw_inst: usize, dw_p1: usize, _: usize) callconv(win64_cc) void {
            last_instance = dw_inst;
            switch (u_msg) {
                0x3BB => saw_open = true, // WOM_OPEN
                0x3BD => { // WOM_DONE
                    saw_done = true;
                    last_hdr = dw_p1;
                },
                0x3BC => saw_close = true, // WOM_CLOSE
                else => {},
            }
        }
    };
    CbState.saw_open = false;
    CbState.saw_done = false;
    CbState.saw_close = false;
    CbState.last_instance = 0;
    CbState.last_hdr = 0;

    var hwo: usize = 0;
    const fmt = audio_thunks.WaveFormatEx{ .wFormatTag = 1, .nChannels = 2, .nSamplesPerSec = 48000, .nAvgBytesPerSec = 192000, .nBlockAlign = 4, .wBitsPerSample = 16, .cbSize = 0 };
    const sentinel_inst: usize = 0xCAFE_BEEF;
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveOutOpen(&hwo, 0, &fmt, @intFromPtr(&CbState.waveProc), sentinel_inst, 0x00030000));
    try std.testing.expect(hwo != 0);
    try std.testing.expect(CbState.saw_open);
    try std.testing.expectEqual(sentinel_inst, CbState.last_instance);

    var pcm: [64]u8 = @splat(0);
    const WaveHdr = extern struct {
        lpData: ?[*]u8,
        dwBufferLength: u32,
        dwBytesRecorded: u32 = 0,
        dwUser: usize = 0,
        dwFlags: u32 = 0x2,
        dwLoops: u32 = 0,
        lpNext: ?*anyopaque = null,
        reserved: usize = 0,
    };
    var hdr = WaveHdr{ .lpData = &pcm, .dwBufferLength = pcm.len };
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveOutWrite(hwo, @ptrCast(&hdr), @sizeOf(WaveHdr)));
    try std.testing.expect(CbState.saw_done);
    try std.testing.expectEqual(@intFromPtr(&hdr), CbState.last_hdr);
    try std.testing.expect((hdr.dwFlags & 0x1) != 0); // WHDR_DONE

    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveOutClose(hwo));
    try std.testing.expect(CbState.saw_close);
}

test "contract: WSASendTo and WSARecvFrom perform atomic multi-WSABUF UDP scatter/gather loopback I/O" {
    try std.testing.expect(dll_dispatch.resolveDllExport("WS2_32.dll", "WSASendTo") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("WS2_32.dll", "WSARecvFrom") != null);

    const s_recv = net_input_thunks.thunkSocket(2, 2, 17); // AF_INET, SOCK_DGRAM, IPPROTO_UDP
    const s_send = net_input_thunks.thunkSocket(2, 2, 17);
    try std.testing.expect(s_recv != os_thunks.INVALID_HANDLE_VALUE and s_send != os_thunks.INVALID_HANDLE_VALUE);
    defer _ = net_input_thunks.thunkClosesocket(s_recv);
    defer _ = net_input_thunks.thunkClosesocket(s_send);

    const SockAddrIn = extern struct {
        sin_family: u16,
        sin_port: u16,
        sin_addr: [4]u8,
        sin_zero: [8]u8 = @splat(0),
    };
    var bind_addr = SockAddrIn{ .sin_family = 2, .sin_port = 0, .sin_addr = .{ 127, 0, 0, 1 } };
    try std.testing.expectEqual(@as(i32, 0), net_input_thunks.thunkBind(s_recv, @ptrCast(&bind_addr), @sizeOf(SockAddrIn)));

    var bound_addr = std.mem.zeroes(SockAddrIn);
    var bound_len: i32 = @sizeOf(SockAddrIn);
    try std.testing.expectEqual(@as(i32, 0), net_input_thunks.thunkGetsockname(s_recv, @ptrCast(&bound_addr), &bound_len));
    try std.testing.expect(bound_addr.sin_port != 0);

    var part1 = [_]u8{ 'P', 'I', 'N', 'G' };
    var part2 = [_]u8{ '1', '2', '3', '4' };
    const send_bufs = [_]win32_user_io_thunks.WsaBuf{
        .{ .len = part1.len, .buf = &part1 },
        .{ .len = part2.len, .buf = &part2 },
    };
    const h_ev = os_thunks.thunkCreateEventA(null, 1, 0, null);
    try std.testing.expect(h_ev != 0);
    defer _ = os_thunks.thunkCloseHandle(h_ev);
    var ov: [4]usize = .{ 0, 0, 0, h_ev };
    var bytes_sent: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), win32_user_io_thunks.thunkWSASendTo(s_send, &send_bufs, 2, &bytes_sent, 0, &bound_addr, @sizeOf(SockAddrIn), &ov, null));
    try std.testing.expectEqual(@as(u32, 8), bytes_sent);
    try std.testing.expectEqual(os_thunks.WAIT_OBJECT_0, os_thunks.thunkWaitForSingleObject(h_ev, 0));

    var r1: [4]u8 = @splat(0);
    var r2: [4]u8 = @splat(0);
    var recv_bufs = [_]win32_user_io_thunks.WsaBuf{
        .{ .len = r1.len, .buf = &r1 },
        .{ .len = r2.len, .buf = &r2 },
    };
    var from_addr = std.mem.zeroes(SockAddrIn);
    var from_len: i32 = @sizeOf(SockAddrIn);
    var flags: u32 = 0;
    var bytes_recvd: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), win32_user_io_thunks.thunkWSARecvFrom(s_recv, &recv_bufs, 2, &bytes_recvd, &flags, &from_addr, &from_len, null, null));
    try std.testing.expectEqual(@as(u32, 8), bytes_recvd);
    try std.testing.expectEqualStrings("PING", &r1);
    try std.testing.expectEqualStrings("1234", &r2);
    try std.testing.expectEqual(@as(u16, 2), from_addr.sin_family);
}

test "contract: CreateWindowEx delivers CREATESTRUCT with lpCreateParams in WM_CREATE and USER32 resolves SetClassLongPtrW/A" {
    gui_thunks.resetWindowStateForTest();
    defer gui_thunks.resetWindowStateForTest();

    // Per-DLL isolation for SetClassLongPtrW/A and GetClassLongPtrA.
    try std.testing.expect(dll_dispatch.resolveDllExport("USER32.dll", "SetClassLongPtrW") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("USER32.dll", "SetClassLongPtrA") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("USER32.dll", "GetClassLongPtrA") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("KERNEL32.dll", "SetClassLongPtrW") == null);
    try std.testing.expect(dll_dispatch.resolveDllExport("OPENGL32.dll", "SetClassLongPtrW") == null);

    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    const CreateStruct = extern struct {
        lpCreateParams: ?*anyopaque,
        hInstance: usize,
        hMenu: usize,
        hwndParent: usize,
        cy: i32,
        cx: i32,
        y: i32,
        x: i32,
        style: i32,
        lpszName: ?*const anyopaque,
        lpszClass: ?*const anyopaque,
        dwExStyle: u32,
    };
    const State = struct {
        var saw_create: bool = false;
        var got_param: ?*anyopaque = null;
        var got_cx: i32 = 0;
        var got_cy: i32 = 0;

        fn wndProc(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win64_cc) isize {
            if (msg == 0x0001 and lp != 0) { // WM_CREATE
                const cs: *const CreateStruct = @ptrFromInt(@as(usize, @bitCast(lp)));
                saw_create = true;
                got_param = cs.lpCreateParams;
                got_cx = cs.cx;
                got_cy = cs.cy;
            }
            return gui_thunks.thunkDefWindowProcW(hwnd, msg, wp, lp);
        }
    };
    State.saw_create = false;
    State.got_param = null;
    State.got_cx = 0;
    State.got_cy = 0;

    var wc = std.mem.zeroes(gui_thunks.WndClassExA);
    wc.cbSize = @sizeOf(gui_thunks.WndClassExA);
    wc.lpfnWndProc = @intFromPtr(&State.wndProc);
    wc.lpszClassName = "CreateParamTestCls";
    try std.testing.expect(gui_thunks.thunkRegisterClassExA(&wc) != 0);

    var sentinel_ctx: u64 = 0x11223344_55667788;
    const hwnd = gui_thunks.thunkCreateWindowExA(0, "CreateParamTestCls", "ParamWin", WS_POPUP, 10, 20, 320, 240, 0, 0, 0, &sentinel_ctx);
    try std.testing.expect(hwnd != 0);
    defer _ = gui_thunks.thunkDestroyWindow(hwnd);
    try std.testing.expect(State.saw_create);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&sentinel_ctx)), State.got_param);
    try std.testing.expectEqual(@as(i32, 320), State.got_cx);
    try std.testing.expectEqual(@as(i32, 240), State.got_cy);
}

test "contract: WinHTTP sets ERROR_WINHTTP_* on failure, resolves WinHttpSetOption, and parses chunked responses & query headers" {
    try std.testing.expect(dll_dispatch.resolveDllExport("WINHTTP.dll", "WinHttpSetOption") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("WINHTTP.dll", "WinHttpQueryOption") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("WINHTTP.dll", "WinHttpAddRequestHeaders") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("WINHTTP.dll", "WinHttpWriteData") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("WINHTTP.dll", "WinHttpSetTimeouts") != null);

    // 1. Failure paths MUST set non-zero WinHTTP last error (never leaving GetLastError() == 0).
    const h_sess = win32_deep_thunks.thunkWinHttpOpen(null, 0, null, null, 0);
    try std.testing.expect(h_sess != 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_sess);

    var timeout_ms: u32 = 2000;
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpSetOption(h_sess, 6, &timeout_ms, 4));

    const host_loop = [_:0]u16{ '1', '2', '7', '.', '0', '.', '0', '.', '1' };
    const verb_get = [_:0]u16{ 'G', 'E', 'T' };
    const path_root = [_:0]u16{ '/', 'v', 'i', 'v', 'o', 'x' };

    // Spin up a one-shot loopback HTTP/1.1 server sending chunked body + Content-Type.
    const srv_sock = net_input_thunks.thunkSocket(2, 1, 6); // AF_INET, SOCK_STREAM, IPPROTO_TCP
    try std.testing.expect(srv_sock != os_thunks.INVALID_HANDLE_VALUE);
    defer _ = net_input_thunks.thunkClosesocket(srv_sock);

    const SockAddrIn = extern struct {
        sin_family: u16,
        sin_port: u16,
        sin_addr: [4]u8,
        sin_zero: [8]u8 = @splat(0),
    };
    var bind_sa = SockAddrIn{ .sin_family = 2, .sin_port = 0, .sin_addr = .{ 127, 0, 0, 1 } };
    try std.testing.expectEqual(@as(i32, 0), net_input_thunks.thunkBind(srv_sock, @ptrCast(&bind_sa), @sizeOf(SockAddrIn)));
    try std.testing.expectEqual(@as(i32, 0), net_input_thunks.thunkListen(srv_sock, 4));
    var bound_sa = std.mem.zeroes(SockAddrIn);
    var bound_len: i32 = @sizeOf(SockAddrIn);
    try std.testing.expectEqual(@as(i32, 0), net_input_thunks.thunkGetsockname(srv_sock, @ptrCast(&bound_sa), &bound_len));
    const port_host: u16 = std.mem.bigToNative(u16, bound_sa.sin_port);

    const Srv = struct {
        fn run(listen_fd: usize) void {
            const client = net_input_thunks.thunkAccept(listen_fd, null, null);
            if (client == os_thunks.INVALID_HANDLE_VALUE) return;
            defer _ = net_input_thunks.thunkClosesocket(client);
            var req_buf: [512]u8 = undefined;
            _ = net_input_thunks.thunkRecv(client, &req_buf, req_buf.len, 0);
            const resp =
                "HTTP/1.1 200 OK\r\n" ++
                "Content-Type: application/json\r\n" ++
                "Transfer-Encoding: chunked\r\n" ++
                "\r\n" ++
                "7\r\n{\"ok\":1\r\n" ++
                "1\r\n}\r\n" ++
                "0\r\n\r\n";
            _ = net_input_thunks.thunkSend(client, resp.ptr, resp.len, 0);
        }
    };
    const srv_thr = try std.Thread.spawn(.{}, Srv.run, .{srv_sock});

    const h_conn = win32_deep_thunks.thunkWinHttpConnect(h_sess, &host_loop, port_host, 0);
    try std.testing.expect(h_conn != 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_conn);

    const h_req = win32_deep_thunks.thunkWinHttpOpenRequest(h_conn, &verb_get, &path_root, null, null, null, 0);
    try std.testing.expect(h_req != 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_req);

    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpSendRequest(h_req, null, 0, null, 0, 0, 0));
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpReceiveResponse(h_req, null));
    srv_thr.join();

    // Query status code (WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER = 0x20000013)
    var status_code: u32 = 0;
    var sc_len: u32 = 4;
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpQueryHeaders(h_req, 0x20000013, null, &status_code, &sc_len, null));
    try std.testing.expectEqual(@as(u32, 200), status_code);

    // Query Content-Type (WINHTTP_QUERY_CONTENT_TYPE = 1)
    var ct_buf: [64]u16 = @splat(0);
    var ct_len: u32 = @sizeOf(@TypeOf(ct_buf));
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpQueryHeaders(h_req, 1, null, &ct_buf, &ct_len, null));
    try std.testing.expectEqual(@as(u32, 16 * 2), ct_len); // "application/json"

    // Query Content-Length (WINHTTP_QUERY_CONTENT_LENGTH | WINHTTP_QUERY_FLAG_NUMBER = 0x20000005) -> decoded chunked length (8)
    var cl_num: u32 = 0;
    var cl_len: u32 = 4;
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpQueryHeaders(h_req, 0x20000005, null, &cl_num, &cl_len, null));
    try std.testing.expectEqual(@as(u32, 8), cl_num);

    // Missing header sets ERROR_WINHTTP_HEADER_NOT_FOUND (12150)
    var loc_len: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkWinHttpQueryHeaders(h_req, 33, null, null, &loc_len, null));
    try std.testing.expectEqual(@as(u32, 12150), os_thunks.thunkGetLastError());

    // Read decoded chunked body
    var body: [32]u8 = @splat(0);
    var n_read: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpReadData(h_req, &body, body.len, &n_read));
    try std.testing.expectEqualStrings("{\"ok\":1}", body[0..n_read]);

    // Connecting to a closed port must return 0 AND set ERROR_WINHTTP_CANNOT_CONNECT (12029)
    const h_bad_conn = win32_deep_thunks.thunkWinHttpConnect(h_sess, &host_loop, 1, 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_bad_conn);
    const h_bad_req = win32_deep_thunks.thunkWinHttpOpenRequest(h_bad_conn, &verb_get, &path_root, null, null, null, 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_bad_req);
    os_thunks.thunkSetLastError(0);
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkWinHttpSendRequest(h_bad_req, null, 0, null, 0, 0, 0));
    try std.testing.expectEqual(@as(u32, 12029), os_thunks.thunkGetLastError());
}

test "contract: WinHTTP stops on Content-Length without waiting for EOF, handles 100 Continue, and follows 302 redirects" {
    const SockAddrIn = extern struct {
        sin_family: u16 = 2,
        sin_port: u16 = 0,
        sin_addr: u32 = 0x0100007F,
        sin_zero: [8]u8 = @splat(0),
    };
    const lfd = std.c.socket(2, 1, 0);
    try std.testing.expect(lfd >= 0);
    defer _ = std.c.close(lfd);
    var one: c_int = 1;
    _ = std.c.setsockopt(lfd, 1, 2, &one, @sizeOf(c_int));
    var bind_addr = SockAddrIn{};
    try std.testing.expectEqual(@as(c_int, 0), std.c.bind(lfd, @ptrCast(&bind_addr), @sizeOf(SockAddrIn)));
    try std.testing.expectEqual(@as(c_int, 0), std.c.listen(lfd, 4));
    var actual_addr = SockAddrIn{};
    var addr_len: u32 = @sizeOf(SockAddrIn);
    try std.testing.expectEqual(@as(c_int, 0), std.c.getsockname(lfd, @ptrCast(&actual_addr), &addr_len));
    const port_host: u16 = std.mem.bigToNative(u16, actual_addr.sin_port);

    var stop_flag = std.atomic.Value(bool).init(false);
    const SrvCtx = struct {
        lfd: c_int,
        stop: *std.atomic.Value(bool),
        fn run(ctx: @This()) void {
            // Connection 1: 302 redirect to /final, intentionally left open until stop_flag!
            const c1 = std.c.accept(ctx.lfd, null, null);
            if (c1 >= 0) {
                var req1: [512]u8 = undefined;
                _ = std.c.recv(c1, &req1, req1.len, 0);
                const r1 = "HTTP/1.1 302 Found\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n";
                _ = std.c.send(c1, r1.ptr, r1.len, 0);
                // Connection 2: 100 Continue + 200 OK with Content-Length, intentionally held open!
                const c2 = std.c.accept(ctx.lfd, null, null);
                if (c2 >= 0) {
                    var req2: [512]u8 = undefined;
                    _ = std.c.recv(c2, &req2, req2.len, 0);
                    const r2 = "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5\r\n\r\nREADY";
                    _ = std.c.send(c2, r2.ptr, r2.len, 0);
                    while (!ctx.stop.load(.acquire)) {
                        var ts = std.os.linux.timespec{ .sec = 0, .nsec = 5_000_000 };
                        _ = std.os.linux.nanosleep(&ts, null);
                    }
                    _ = std.c.close(c2);
                }
                _ = std.c.close(c1);
            }
        }
    };
    const srv = try std.Thread.spawn(.{}, SrvCtx.run, .{SrvCtx{ .lfd = lfd, .stop = &stop_flag }});
    defer {
        stop_flag.store(true, .release);
        srv.join();
    }

    const h_sess = win32_deep_thunks.thunkWinHttpOpen(null, 0, null, null, 0);
    try std.testing.expect(h_sess != 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_sess);

    var host_loop = [_:0]u16{ '1', '2', '7', '.', '0', '.', '0', '.', '1' };
    var verb_get = [_:0]u16{ 'G', 'E', 'T' };
    var path_start = [_:0]u16{ '/', 's', 't', 'a', 'r', 't' };

    const h_conn = win32_deep_thunks.thunkWinHttpConnect(h_sess, &host_loop, port_host, 0);
    try std.testing.expect(h_conn != 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_conn);
    const h_req = win32_deep_thunks.thunkWinHttpOpenRequest(h_conn, &verb_get, &path_start, null, null, null, 0);
    try std.testing.expect(h_req != 0);
    defer _ = win32_deep_thunks.thunkWinHttpCloseHandle(h_req);

    // Must complete promptly even though both server sockets stay open without EOF!
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpSendRequest(h_req, null, 0, null, 0, 0, 0));
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpReceiveResponse(h_req, null));

    var status_code: u32 = 0;
    var sc_len: u32 = 4;
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpQueryHeaders(h_req, 0x20000013, null, &status_code, &sc_len, null));
    try std.testing.expectEqual(@as(u32, 200), status_code);

    var body: [16]u8 = @splat(0);
    var n_read: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), win32_deep_thunks.thunkWinHttpReadData(h_req, &body, body.len, &n_read));
    try std.testing.expectEqualStrings("READY", body[0..n_read]);
}

test "contract: OpenThread returns a real waitable handle by TID that blocks WaitForSingleObject until exit and reports real exit code" {
    const builtin_mod = @import("builtin");
    const win_cc: std.builtin.CallingConvention = if (builtin_mod.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

    const Task = struct {
        gate: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        result: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    };
    const Worker = struct {
        fn entry(param: ?*anyopaque) callconv(win_cc) u32 {
            const t: *Task = @ptrCast(@alignCast(param.?));
            while (t.gate.load(.acquire) == 0) {
                var ts = std.os.linux.timespec{ .sec = 0, .nsec = 2_000_000 };
                _ = std.os.linux.nanosleep(&ts, null);
            }
            t.result.store(0xCAFE_1234, .release);
            return 42;
        }
    };

    var task = Task{};
    var tid: u32 = 0;
    const h_orig = os_thunks.thunkCreateThread(null, 0, @intFromPtr(&Worker.entry), @intFromPtr(&task), 0, &tid);
    try std.testing.expect(h_orig != 0);
    try std.testing.expect(tid != 0);

    // Close the original CreateThread handle immediately; the thread is still alive so OpenThread(tid) must succeed.
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkCloseHandle(h_orig));

    const h_open = win32_base_thunks.thunkOpenThread(0x0010_0000, 0, tid); // SYNCHRONIZE
    try std.testing.expect(h_open != 0);
    try std.testing.expectEqual(tid, os_thunks.thunkGetThreadId(h_open));

    var exit_code: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), ucrt_sys_thunks.thunkGetExitCodeThread(h_open, &exit_code));
    try std.testing.expectEqual(@as(u32, 259), exit_code); // STILL_ACTIVE

    // Wait with 0 timeout must NOT prematurely signal while worker is running.
    try std.testing.expectEqual(@as(u32, 0x0000_0102), os_thunks.thunkWaitForSingleObject(h_open, 0)); // WAIT_TIMEOUT

    // Release the worker and join via the OpenThread handle.
    task.gate.store(1, .release);
    try std.testing.expectEqual(@as(u32, 0), os_thunks.thunkWaitForSingleObject(h_open, 5000)); // WAIT_OBJECT_0
    try std.testing.expectEqual(@as(u32, 0xCAFE_1234), task.result.load(.acquire));

    try std.testing.expectEqual(@as(i32, 1), ucrt_sys_thunks.thunkGetExitCodeThread(h_open, &exit_code));
    try std.testing.expectEqual(@as(u32, 42), exit_code);

    // Once all handles to the exited thread are closed, OpenThread(tid) must return 0 (ERROR_INVALID_PARAMETER).
    try std.testing.expectEqual(@as(i32, 1), os_thunks.thunkCloseHandle(h_open));
    os_thunks.thunkSetLastError(0);
    try std.testing.expectEqual(@as(usize, 0), win32_base_thunks.thunkOpenThread(0x0010_0000, 0, tid));
    try std.testing.expectEqual(@as(u32, 87), os_thunks.thunkGetLastError());
}

test "contract: WASAPI eCapture microphone enumeration, IMMEndpoint dataflow, and IAudioCaptureClient lifecycle" {
    const builtin_mod = @import("builtin");
    const win_cc: std.builtin.CallingConvention = if (builtin_mod.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

    const ComGuid = extern struct { d1: u32, d2: u16, d3: u16, d4: [8]u8 };
    const IID_IMMEndpoint = ComGuid{ .d1 = 0x1BE09788, .d2 = 0x6894, .d3 = 0x4089, .d4 = .{ 0x85, 0x86, 0x9A, 0x2A, 0x6C, 0x26, 0x5A, 0xC5 } };
    const IID_IAudioClient = ComGuid{ .d1 = 0x1CB9AD4C, .d2 = 0xDBFA, .d3 = 0x4C32, .d4 = .{ 0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2 } };
    const IID_IAudioCaptureClient = ComGuid{ .d1 = 0xC8ADBD64, .d2 = 0xE71E, .d3 = 0x48A0, .d4 = .{ 0xA4, 0xDE, 0x18, 0x5C, 0x39, 0x5C, 0xD3, 0x17 } };

    const IMMDeviceEnumeratorVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
        Release: *const fn (*anyopaque) callconv(win_cc) u32,
        EnumAudioEndpoints: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
        GetDefaultAudioEndpoint: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
        GetDevice: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    };
    const IMMDeviceCollectionVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
        Release: *const fn (*anyopaque) callconv(win_cc) u32,
        GetCount: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
        Item: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    };
    const IMMDeviceVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
        Release: *const fn (*anyopaque) callconv(win_cc) u32,
        Activate: *const fn (*anyopaque, ?*const ComGuid, u32, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
        OpenPropertyStore: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
        GetId: *const fn (*anyopaque, *?[*]u16) callconv(win_cc) i32,
        GetState: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    };
    const IMMEndpointVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
        Release: *const fn (*anyopaque) callconv(win_cc) u32,
        GetDataFlow: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    };
    const IAudioClientVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
        Release: *const fn (*anyopaque) callconv(win_cc) u32,
        Initialize: *const fn (*anyopaque, u32, u32, i64, i64, ?*const anyopaque, ?*const anyopaque) callconv(win_cc) i32,
        GetBufferSize: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
        GetStreamLatency: *const fn (*anyopaque, *i64) callconv(win_cc) i32,
        GetCurrentPadding: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
        IsFormatSupported: *const fn (*anyopaque, u32, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
        GetMixFormat: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
        GetDevicePeriod: *const fn (*anyopaque, ?*i64, ?*i64) callconv(win_cc) i32,
        Start: *const fn (*anyopaque) callconv(win_cc) i32,
        Stop: *const fn (*anyopaque) callconv(win_cc) i32,
        Reset: *const fn (*anyopaque) callconv(win_cc) i32,
        SetEventHandle: *const fn (*anyopaque, usize) callconv(win_cc) i32,
        GetService: *const fn (*anyopaque, ?*const ComGuid, *?*anyopaque) callconv(win_cc) i32,
    };
    const IAudioCaptureClientVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
        AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
        Release: *const fn (*anyopaque) callconv(win_cc) u32,
        GetBuffer: *const fn (*anyopaque, *?[*]u8, *u32, *u32, ?*u64, ?*u64) callconv(win_cc) i32,
        ReleaseBuffer: *const fn (*anyopaque, u32) callconv(win_cc) i32,
        GetNextPacketSize: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    };

    const ObjHdr = extern struct { vtbl: *const anyopaque };
    const enum_raw = audio_thunks.getMMDeviceEnumerator();
    const enum_vtbl: *const IMMDeviceEnumeratorVtbl = @ptrCast(@alignCast(@as(*const ObjHdr, @ptrCast(@alignCast(enum_raw))).vtbl));

    // 1. EnumAudioEndpoints(eCapture=1) returns 1 device; EnumAudioEndpoints(eAll=2) returns 2 devices.
    var cap_col: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), enum_vtbl.EnumAudioEndpoints(enum_raw, 1, 1, &cap_col));
    try std.testing.expect(cap_col != null);
    const col_vtbl: *const IMMDeviceCollectionVtbl = @ptrCast(@alignCast(@as(*const ObjHdr, @ptrCast(@alignCast(cap_col.?))).vtbl));
    var cap_count: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), col_vtbl.GetCount(cap_col.?, &cap_count));
    try std.testing.expectEqual(@as(u32, 1), cap_count);

    var all_col: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), enum_vtbl.EnumAudioEndpoints(enum_raw, 2, 1, &all_col));
    var all_count: u32 = 0;
    const all_vtbl: *const IMMDeviceCollectionVtbl = @ptrCast(@alignCast(@as(*const ObjHdr, @ptrCast(@alignCast(all_col.?))).vtbl));
    try std.testing.expectEqual(@as(i32, 0), all_vtbl.GetCount(all_col.?, &all_count));
    try std.testing.expectEqual(@as(u32, 2), all_count);

    // 2. GetDefaultAudioEndpoint(eCapture=1, eConsole=0) returns capture endpoint with eCapture dataflow.
    var mic_dev: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), enum_vtbl.GetDefaultAudioEndpoint(enum_raw, 1, 0, &mic_dev));
    try std.testing.expect(mic_dev != null);
    const dev_vtbl: *const IMMDeviceVtbl = @ptrCast(@alignCast(@as(*const ObjHdr, @ptrCast(@alignCast(mic_dev.?))).vtbl));

    var ep_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev_vtbl.QueryInterface(mic_dev.?, &IID_IMMEndpoint, &ep_raw));
    try std.testing.expect(ep_raw != null);
    const ep_vtbl: *const IMMEndpointVtbl = @ptrCast(@alignCast(@as(*const ObjHdr, @ptrCast(@alignCast(ep_raw.?))).vtbl));
    var data_flow: u32 = 99;
    try std.testing.expectEqual(@as(i32, 0), ep_vtbl.GetDataFlow(ep_raw.?, &data_flow));
    try std.testing.expectEqual(@as(u32, 1), data_flow); // eCapture

    // 3. Activate IAudioClient on capture endpoint -> Initialize -> GetService(IAudioCaptureClient) -> Start -> receive frames -> Stop.
    var ac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev_vtbl.Activate(mic_dev.?, &IID_IAudioClient, 0x17, null, &ac_raw));
    try std.testing.expect(ac_raw != null);
    const ac_vtbl: *const IAudioClientVtbl = @ptrCast(@alignCast(@as(*const ObjHdr, @ptrCast(@alignCast(ac_raw.?))).vtbl));
    defer _ = ac_vtbl.Release(ac_raw.?);

    var mix_fmt: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac_vtbl.GetMixFormat(ac_raw.?, &mix_fmt));
    try std.testing.expect(mix_fmt != null);
    try std.testing.expectEqual(@as(i32, 0), ac_vtbl.Initialize(ac_raw.?, 0, 0x00040000, 1_000_000, 0, mix_fmt, null));

    const ev = os_thunks.thunkCreateEventA(null, 0, 0, null);
    try std.testing.expect(ev != 0);
    defer _ = os_thunks.thunkCloseHandle(ev);
    try std.testing.expectEqual(@as(i32, 0), ac_vtbl.SetEventHandle(ac_raw.?, ev));

    var cap_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac_vtbl.GetService(ac_raw.?, &IID_IAudioCaptureClient, &cap_raw));
    try std.testing.expect(cap_raw != null);
    const cc_vtbl: *const IAudioCaptureClientVtbl = @ptrCast(@alignCast(@as(*const ObjHdr, @ptrCast(@alignCast(cap_raw.?))).vtbl));
    defer _ = cc_vtbl.Release(cap_raw.?);

    try std.testing.expectEqual(@as(i32, 0), ac_vtbl.Start(ac_raw.?));
    defer _ = ac_vtbl.Stop(ac_raw.?);

    // Wait for capture thread to deliver at least one packet (either real PipeWire/ALSA or headless silent fallback).
    var pkt_frames: u32 = 0;
    var tries: usize = 0;
    while (tries < 50) : (tries += 1) {
        try std.testing.expectEqual(@as(i32, 0), cc_vtbl.GetNextPacketSize(cap_raw.?, &pkt_frames));
        if (pkt_frames > 0) break;
        _ = os_thunks.thunkWaitForSingleObject(ev, 20);
    }
    try std.testing.expect(pkt_frames > 0);

    var buf_ptr: ?[*]u8 = null;
    var got_frames: u32 = 0;
    var flags: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), cc_vtbl.GetBuffer(cap_raw.?, &buf_ptr, &got_frames, &flags, null, null));
    try std.testing.expect(buf_ptr != null);
    try std.testing.expect(got_frames > 0);
    try std.testing.expectEqual(@as(i32, 0), cc_vtbl.ReleaseBuffer(cap_raw.?, got_frames));
}

test "contract: WinMM waveIn microphone caps, CALLBACK_EVENT capture delivery, IsDBCSLeadByteEx, and SetupDiGetClassDevsA" {
    // 1. WinMM waveIn device enumeration & caps
    try std.testing.expectEqual(@as(u32, 1), win32_user_io_thunks.thunkWaveInGetNumDevs());
    var caps_a: [64]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 0), win32_user_io_thunks.thunkWaveInGetDevCapsA(0, &caps_a, caps_a.len));
    var caps_w: [96]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 0), win32_user_io_thunks.thunkWaveInGetDevCapsW(0, &caps_w, caps_w.len));

    // 2. WinMM waveInOpen + PrepareHeader + AddBuffer + Start + CALLBACK_EVENT buffer completion + Reset + Close
    const ev = os_thunks.thunkCreateEventA(null, 0, 0, null);
    try std.testing.expect(ev != 0);
    defer _ = os_thunks.thunkCloseHandle(ev);

    const wfx = audio_thunks.WaveFormatEx{
        .wFormatTag = 1,
        .nChannels = 1,
        .nSamplesPerSec = 16000,
        .nAvgBytesPerSec = 32000,
        .nBlockAlign = 2,
        .wBitsPerSample = 16,
        .cbSize = 0,
    };
    var hwi: usize = 0;
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveInOpen(&hwi, 0, &wfx, ev, 0, 0x0005_0000)); // CALLBACK_EVENT
    try std.testing.expect(hwi != 0);

    var pcm_buf: [640]u8 = @splat(0x5A); // 20 ms at 16 kHz 16-bit mono
    var hdr = audio_thunks.WaveHdr{
        .lpData = &pcm_buf,
        .dwBufferLength = pcm_buf.len,
        .dwBytesRecorded = 0,
        .dwUser = 0,
        .dwFlags = 0,
        .dwLoops = 0,
        .lpNext = null,
        .reserved = 0,
    };
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveInPrepareHeader(hwi, &hdr, @sizeOf(audio_thunks.WaveHdr)));
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveInAddBuffer(hwi, &hdr, @sizeOf(audio_thunks.WaveHdr)));
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveInStart(hwi));

    var tries: usize = 0;
    while (tries < 50 and (hdr.dwFlags & 1) == 0) : (tries += 1) {
        _ = os_thunks.thunkWaitForSingleObject(ev, 20);
    }
    try std.testing.expect((hdr.dwFlags & 1) != 0); // WHDR_DONE
    try std.testing.expectEqual(@as(u32, pcm_buf.len), hdr.dwBytesRecorded);

    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveInReset(hwi));
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveInUnprepareHeader(hwi, &hdr, @sizeOf(audio_thunks.WaveHdr)));
    try std.testing.expectEqual(@as(u32, 0), audio_thunks.thunkWaveInClose(hwi));

    // 3. KERNEL32 IsDBCSLeadByteEx (Shift-JIS CP 932 vs UTF-8 CP 65001) and dispatch registration
    try std.testing.expectEqual(@as(i32, 1), win32_base_thunks.thunkIsDBCSLeadByteEx(932, 0x81));
    try std.testing.expectEqual(@as(i32, 0), win32_base_thunks.thunkIsDBCSLeadByteEx(932, 'A'));
    try std.testing.expectEqual(@as(i32, 0), win32_base_thunks.thunkIsDBCSLeadByteEx(65001, 0x81));
    try std.testing.expect(dll_dispatch.resolveDllExport("KERNEL32.dll", "IsDBCSLeadByteEx") != null);

    // 4. SetupDiGetClassDevsA returns valid empty device-set handle (matching SetupDiGetClassDevsW)
    const dev_set_a = win32_user_io_thunks.thunkSetupDiGetClassDevsA(null, null, 0, 0);
    try std.testing.expect(dev_set_a != 0 and dev_set_a != std.math.maxInt(usize));
}

test "contract: ntdll Rtl*CriticalSection thunks return NTSTATUS STATUS_SUCCESS (0)" {
    var cs: win32_deep_thunks.WinCriticalSection = undefined;
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlInitializeCriticalSection(&cs));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlEnterCriticalSection(&cs));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlEnterCriticalSection(&cs));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlLeaveCriticalSection(&cs));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlLeaveCriticalSection(&cs));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlDeleteCriticalSection(&cs));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlInitializeCriticalSectionAndSpinCount(&cs, 4000));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlInitializeCriticalSectionEx(&cs, 4000, 0));
    try std.testing.expectEqual(@as(i32, 0), win32_deep_thunks.thunkRtlDeleteCriticalSection(&cs));
    try std.testing.expect(dll_dispatch.resolveDllExport("ntdll.dll", "RtlLeaveCriticalSection") == @intFromPtr(&win32_deep_thunks.thunkRtlLeaveCriticalSection));
    try std.testing.expect(dll_dispatch.resolveDllExport("ntdll.dll", "RtlEnterCriticalSection") == @intFromPtr(&win32_deep_thunks.thunkRtlEnterCriticalSection));
}

test "contract: ntdll Unicode/FullPath/Ldr thunks and core DLL precedence guards" {
    const crt_thunks = @import("crt_win32_thunks.zig");
    const ldr_mod = @import("loader.zig");

    // RtlUpcaseUnicodeChar
    try std.testing.expectEqual(@as(u16, 'A'), crt_thunks.thunkRtlUpcaseUnicodeChar('a'));
    try std.testing.expectEqual(@as(u16, 'Z'), crt_thunks.thunkRtlUpcaseUnicodeChar('z'));
    try std.testing.expectEqual(@as(u16, '9'), crt_thunks.thunkRtlUpcaseUnicodeChar('9'));

    // RtlEqualUnicodeString
    const w1 = [_]u16{ 'S', 't', 'e', 'a', 'm' };
    const w2 = [_]u16{ 's', 't', 'e', 'a', 'm' };
    const us1 = crt_thunks.UnicodeString{ .length = w1.len * 2, .max_length = w1.len * 2, .buffer = &w1 };
    const us2 = crt_thunks.UnicodeString{ .length = w2.len * 2, .max_length = w2.len * 2, .buffer = &w2 };
    try std.testing.expectEqual(@as(u8, 0), crt_thunks.thunkRtlEqualUnicodeString(&us1, &us2, 0));
    try std.testing.expectEqual(@as(u8, 1), crt_thunks.thunkRtlEqualUnicodeString(&us1, &us2, 1));

    // RtlGetFullPathName_U returns byte counts per WDK spec
    const rel_w = [_:0]u16{ 'C', ':', '\\', 'w', 'i', 'n', 'd', 'o', 'w', 's', '\\', 's', 'y', 's', 't', 'e', 'm', '3', '2', '\\', 's', 't', 'e', 'a', 'm', '.', 'e', 'x', 'e' };
    var out_w: [64]u16 = @splat(0);
    var file_part: ?[*]u16 = null;
    const req_bytes = crt_thunks.thunkRtlGetFullPathNameU(&rel_w, 4, &out_w, &file_part);
    try std.testing.expectEqual(@as(u32, 30 * 2), req_bytes);
    const written_bytes = crt_thunks.thunkRtlGetFullPathNameU(&rel_w, out_w.len * 2, &out_w, &file_part);
    try std.testing.expectEqual(@as(u32, 29 * 2), written_bytes);
    try std.testing.expect(file_part != null);

    // LdrGetProcedureAddress / RtlFindExportedRoutineByName parameter validation & dispatch
    var fn_addr: usize = 0x1234;
    const status_inv: i32 = @bitCast(@as(u32, 0xC000000D));
    try std.testing.expectEqual(status_inv, crt_thunks.thunkLdrGetProcedureAddress(0, null, 0, &fn_addr));
    try std.testing.expectEqual(@as(usize, 0), fn_addr);
    try std.testing.expectEqual(@as(usize, 0), crt_thunks.thunkRtlFindExportedRoutineByName(0, "Test"));

    try std.testing.expect(dll_dispatch.resolveDllExport("ntdll.dll", "LdrGetProcedureAddress") == @intFromPtr(&crt_thunks.thunkLdrGetProcedureAddress));
    try std.testing.expect(dll_dispatch.resolveDllExport("ntdll.dll", "RtlEqualUnicodeString") == @intFromPtr(&crt_thunks.thunkRtlEqualUnicodeString));
    try std.testing.expect(dll_dispatch.resolveDllExport("ntdll.dll", "RtlGetFullPathName_U") == @intFromPtr(&crt_thunks.thunkRtlGetFullPathNameU));
    try std.testing.expect(dll_dispatch.resolveDllExport("ntdll.dll", "RtlUpcaseUnicodeChar") == @intFromPtr(&crt_thunks.thunkRtlUpcaseUnicodeChar));
    try std.testing.expect(dll_dispatch.resolveDllExport("ntdll.dll", "RtlFindExportedRoutineByName") == @intFromPtr(&crt_thunks.thunkRtlFindExportedRoutineByName));

    // Loader core DLL and Windows system directory precedence helpers
    try std.testing.expect(ldr_mod.ModuleLoader.isCoreKnownDll("ntdll.dll"));
    try std.testing.expect(!ldr_mod.ModuleLoader.isCoreKnownDll("unityplayer.dll"));
    try std.testing.expect(ldr_mod.ModuleLoader.isWindowsSystemDir("/pfx/drive_c/windows/system32"));
    try std.testing.expect(ldr_mod.ModuleLoader.isWindowsSystemDir("/pfx/drive_c/Windows/SysWOW64/"));
    try std.testing.expect(!ldr_mod.ModuleLoader.isWindowsSystemDir("/games/MyGame"));

    var foreign_pe: [0x80]u8 = @splat(0);
    foreign_pe[0] = 'M';
    foreign_pe[1] = 'Z';
    @memcpy(foreign_pe[0x40 .. 0x40 + 16], "Wine builtin DLL");
    try std.testing.expect(ldr_mod.ModuleLoader.isForeignRuntimeBuiltinPe(&foreign_pe));

    var native_pe: [0x80]u8 = @splat(0);
    native_pe[0] = 'M';
    native_pe[1] = 'Z';
    @memcpy(native_pe[0x40 .. 0x40 + 16], "This program can");
    try std.testing.expect(!ldr_mod.ModuleLoader.isForeignRuntimeBuiltinPe(&native_pe));
}

test "contract: joinArgsAlloc quotes spaced/empty/quoted Win32 arguments and kernel32 exports vodka_get_dos_file_name" {
    const ntdll_main = @import("main.zig");
    const crt_thunks = @import("crt_win32_thunks.zig");
    const alloc = std.testing.allocator;

    const argv_spaced = [_][*:0]const u8{
        "c:\\windows\\system32\\steam.exe",
        "/games/Space Title/Game.exe",
        "-dx11",
    };
    const joined1 = try ntdll_main.joinArgsAlloc(alloc, &argv_spaced);
    defer alloc.free(joined1);
    try std.testing.expectEqualStrings(
        "c:\\windows\\system32\\steam.exe \"/games/Space Title/Game.exe\" -dx11",
        joined1,
    );

    const argv_edge = [_][*:0]const u8{
        "app.exe",
        "",
        "C:\\Program Files\\Dir\\",
        "say \"hi\"",
    };
    const joined2 = try ntdll_main.joinArgsAlloc(alloc, &argv_edge);
    defer alloc.free(joined2);
    try std.testing.expectEqualStrings(
        "app.exe \"\" \"C:\\Program Files\\Dir\\\\\" \"say \\\"hi\\\"\"",
        joined2,
    );

    try std.testing.expect(dll_dispatch.resolveDllExport("kernel32.dll", "vodka_get_dos_file_name") == @intFromPtr(&crt_thunks.thunkVodkaGetDosFileName));
}

test "contract: freestanding H core modules parity across PE, VM/KUSER_SHARED_DATA, and NT paths" {
    // 1. VM protection mapping, alignment, NT clock/delay math, and KUSER_SHARED_DATA layout
    try std.testing.expectEqual(@as(c_int, 0), try virtual_mod.winProtectToUnix(virtual_mod.PAGE_NOACCESS));
    try std.testing.expectEqual(@as(c_int, 0), try virtual_mod.winProtectToUnix(virtual_mod.PAGE_READWRITE | virtual_mod.PAGE_GUARD));
    try std.testing.expectEqual(@as(c_int, 3), try virtual_mod.winProtectToUnix(virtual_mod.PAGE_READWRITE));
    try std.testing.expectEqual(@as(c_int, 7), try virtual_mod.winProtectToUnix(virtual_mod.PAGE_EXECUTE_READWRITE));
    try std.testing.expectError(error.InvalidPageProtection, virtual_mod.winProtectToUnix(0xFF));
    try std.testing.expectEqual(@as(usize, 65536), virtual_mod.alignUp(1, 65536));
    try std.testing.expectEqual(@as(usize, 65536), virtual_mod.alignDown(65537, 65536));

    const delay = vm_h.vm_core_h__vm_nt_delay_to_timespec(-15_000_000);
    try std.testing.expect(delay.should_sleep);
    try std.testing.expectEqual(@as(i64, 1), delay.tv_sec);
    try std.testing.expectEqual(@as(i64, 500_000_000), delay.tv_nsec);
    try std.testing.expect(!vm_h.vm_core_h__vm_nt_delay_to_timespec(0).should_sleep);

    var kusd: [4096]u8 = undefined;
    vm_h.vm_core_h__vm_kusd_populate_static(&kusd, 8);
    try std.testing.expectEqual(@as(u32, 0x0100_0000), std.mem.readInt(u32, kusd[0x004..0x008], .little));
    try std.testing.expectEqual(@as(u32, 19045), std.mem.readInt(u32, kusd[0x260..0x264], .little));
    try std.testing.expectEqual(@as(u32, 10), std.mem.readInt(u32, kusd[0x26C..0x270], .little));
    try std.testing.expectEqual(@as(u32, 0x4B55_5352), std.mem.readInt(u32, kusd[0x330..0x334], .little));
    try std.testing.expectEqual(@as(u32, 8), std.mem.readInt(u32, kusd[0x3C0..0x3C4], .little));

    // 2. Win32 / NT path prefix stripping, slash normalization, and UTF-16 surrogate decoding
    const nt_path = "\\??\\D:\\Games\\Bin\\app.exe";
    const parsed_p = path_h.path_core_h__path_parse_win32_prefix(@constCast(nt_path.ptr), nt_path.len);
    try std.testing.expect(parsed_p.has_drive);
    try std.testing.expectEqual(@as(u8, 'd'), parsed_p.drive_lower);
    try std.testing.expectEqualStrings("Games\\Bin\\app.exe", nt_path[parsed_p.rest_offset..]);

    var norm_buf: [17]u8 = undefined;
    const sub_p = nt_path[parsed_p.rest_offset..];
    path_h.path_core_h__path_normalize_to_posix(&norm_buf, @constCast(sub_p.ptr), sub_p.len);
    try std.testing.expectEqualStrings("Games/Bin/app.exe", &norm_buf);

    const surr = [_]u16{ 0xD83D, 0xDE00, 0 }; // U+1F600
    const step = path_h.path_core_h__path_decode_utf16_step(@constCast(&surr), 0);
    try std.testing.expectEqual(@as(u32, 0x1F600), step.codepoint);
    try std.testing.expectEqual(@as(usize, 2), step.units_consumed);

    // 3. PE header validation errors + downward (negative delta) DIR64 relocation wrap check
    const bad_dos: [64]u8 = @splat(0);
    try std.testing.expectError(error.InvalidDosMagic, pe_mod.parsePeHeaders(&bad_dos));
    var reloc_img: [0x200]u8 = @splat(0);
    std.mem.writeInt(u64, reloc_img[0x010..0x018], 0x180001234, .little);
    std.mem.writeInt(u32, reloc_img[0x100..0x104], 0x0, .little);
    std.mem.writeInt(u32, reloc_img[0x104..0x108], 12, .little);
    std.mem.writeInt(u16, reloc_img[0x108..0x10A], (@as(u16, pe_mod.IMAGE_REL_BASED_DIR64) << 12) | 0x010, .little);
    const rel_res = pe_h.pe_core_h__pe_apply_base_relocations(&reloc_img, reloc_img.len, 0x100, 12, 0x180000000, 0x140000000);
    try std.testing.expectEqual(@as(u32, 0), rel_res.status);
    try std.testing.expectEqual(@as(usize, 1), rel_res.applied);
    try std.testing.expectEqual(@as(u64, 0x140001234), std.mem.readInt(u64, reloc_img[0x010..0x018], .little));
}

test "contract: WASAPI IAudioClock::GetPosition stays monotonic and Reset clears submitted frames" {
    const win64_cc: std.builtin.CallingConvention = if (@import("builtin").cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
    const ComGuid = extern struct { d1: u32, d2: u16, d3: u16, d4: [8]u8 };
    const IID_IAudioClient = ComGuid{ .d1 = 0x1cb9ad4c, .d2 = 0xdbfa, .d3 = 0x4c32, .d4 = .{ 0xb1, 0x78, 0xc2, 0xf5, 0x68, 0xa7, 0x03, 0xb2 } };
    const IID_IAudioRenderClient = ComGuid{ .d1 = 0xf294acfc, .d2 = 0x3146, .d3 = 0x4483, .d4 = .{ 0xa7, 0xbf, 0xad, 0xdc, 0xa7, 0xc2, 0x60, 0xe2 } };
    const IID_IAudioClock = ComGuid{ .d1 = 0xcd63314f, .d2 = 0x3fba, .d3 = 0x4a1b, .d4 = .{ 0x81, 0x2c, 0xef, 0x96, 0x35, 0x87, 0x28, 0xe7 } };
    const IMMDevEnumVtbl = extern struct {
        qi: *const anyopaque,
        ar: *const anyopaque,
        rel: *const anyopaque,
        enum_ep: *const anyopaque,
        get_def: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
    };
    const IMMDevVtbl = extern struct {
        qi: *const anyopaque,
        ar: *const anyopaque,
        rel: *const anyopaque,
        activate: *const fn (*anyopaque, ?*const anyopaque, u32, ?*anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    };
    const IAudioClockObj = extern struct { lpVtbl: *const audio_thunks.IAudioClockVtbl };
    const ObjEnum = extern struct { lpVtbl: *const IMMDevEnumVtbl };
    const ObjDev = extern struct { lpVtbl: *const IMMDevVtbl };

    const dev_enum: *ObjEnum = @ptrCast(@alignCast(audio_thunks.getMMDeviceEnumerator()));
    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev_enum.lpVtbl.get_def(dev_enum, 0, 0, &dev_raw));
    const dev: *ObjDev = @ptrCast(@alignCast(dev_raw.?));

    var ac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev.lpVtbl.activate(dev_raw.?, &IID_IAudioClient, 0x17, null, &ac_raw));
    const ac: *audio_thunks.AudioClientObj = @ptrCast(@alignCast(ac_raw.?));
    defer _ = ac.lpVtbl.Release(ac_raw.?);

    var fmt: ?*audio_thunks.WaveFormatEx = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetMixFormat(ac_raw.?, &fmt));
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Initialize(ac_raw.?, 0, 0, 200_000, 0, fmt, null));

    var rc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetService(ac_raw.?, &IID_IAudioRenderClient, &rc_raw));
    const rc: *audio_thunks.AudioRenderClientObj = @ptrCast(@alignCast(rc_raw.?));

    var clk_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetService(ac_raw.?, &IID_IAudioClock, &clk_raw));
    const clk: *IAudioClockObj = @ptrCast(@alignCast(clk_raw.?));

    // Submitting audio before Start must not report unplayed frames as already played (no backwards jump later).
    var p: ?[*]u8 = null;
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.GetBuffer(rc_raw.?, 480, &p));
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.ReleaseBuffer(rc_raw.?, 480, 0));

    var pos: u64 = 999;
    try std.testing.expectEqual(@as(i32, 0), clk.lpVtbl.GetPosition(clk_raw.?, &pos, null));
    try std.testing.expectEqual(@as(u64, 0), pos);

    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Reset(ac_raw.?));
    try std.testing.expectEqual(@as(i32, 0), clk.lpVtbl.GetPosition(clk_raw.?, &pos, null));
    try std.testing.expectEqual(@as(u64, 0), pos);
}

test "contract: audio_thunks H engine preserves 80ms ALSA cushion, 10ms blocking drain chunk, and non-starving event pump" {
    const audio_h = @import("audio_thunks_h");
    // 80ms ALSA/PipeWire high-water calculation at 48kHz / 44.1kHz.
    try std.testing.expectEqual(@as(u64, 4000), audio_h.audio_thunks_h__audio_alsa_high_water(48000));
    try std.testing.expectEqual(@as(u64, 3840), audio_h.audio_thunks_h__audio_alsa_high_water(44100));
    // Playback drain targets ~10ms per blocking snd_pcm_writei call so PipeWire/ALSA paces the DAC clock cleanly.
    try std.testing.expectEqual(@as(usize, 480), audio_h.audio_thunks_h__audio_alsa_period_chunk(48000, 1920));
    try std.testing.expectEqual(@as(usize, 441), audio_h.audio_thunks_h__audio_alsa_period_chunk(44100, 1920));
    try std.testing.expectEqual(@as(usize, 960), audio_h.audio_thunks_h__audio_alsa_period_chunk(96000, 1920));
    try std.testing.expectEqual(@as(usize, 200), audio_h.audio_thunks_h__audio_alsa_period_chunk(48000, 200));
    // Event pump must continue signaling while running even when queued == buffer_frames to prevent client starvation.
    try std.testing.expect(audio_h.audio_thunks_h__audio_should_signal_event(true, false, false, 960, 0, 960));
    try std.testing.expect(!audio_h.audio_thunks_h__audio_should_signal_event(false, false, false, 0, 0, 960));
}

fn iocpPosterWorker(port: usize) void {
    _ = os_thunks.thunkSleep(10);
    _ = kernel_rpc_thunks.thunkPostQueuedCompletionStatus(port, 77, 0xABCD, 0x5678);
}

test "contract: UCRT _assert and kernel32 __C_specific_handler dispatch cleanly while preserving DLL boundaries" {
    try std.testing.expect(dll_dispatch.resolveDllExport("kernel32.dll", "__C_specific_handler") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("kernel32.dll", "calloc") == null);
    try std.testing.expect(dll_dispatch.resolveDllExport("api-ms-win-crt-runtime-l1-1-0.dll", "_assert") != null);
    try std.testing.expect(dll_dispatch.resolveDllExport("ucrtbase.dll", "_assert") != null);
}

test "contract: IOCP CreateIoCompletionPort, Post/GetQueuedCompletionStatus(Ex), and timeout fallback work cleanly" {
    const port = kernel_rpc_thunks.thunkCreateIoCompletionPort(std.math.maxInt(usize), 0, 0, 1);
    try std.testing.expect(port != 0);
    defer _ = os_thunks.thunkCloseHandle(port);

    // FIFO ordering across single dequeue and batch Ex drain.
    try std.testing.expectEqual(@as(i32, 1), kernel_rpc_thunks.thunkPostQueuedCompletionStatus(port, 11, 0x101, 0x201));
    try std.testing.expectEqual(@as(i32, 1), kernel_rpc_thunks.thunkPostQueuedCompletionStatus(port, 22, 0x102, 0x202));
    try std.testing.expectEqual(@as(i32, 1), kernel_rpc_thunks.thunkPostQueuedCompletionStatus(port, 33, 0x103, 0x203));

    var bytes: u32 = 0;
    var key: usize = 0;
    var ov: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), kernel_rpc_thunks.thunkGetQueuedCompletionStatus(port, &bytes, &key, &ov, 0));
    try std.testing.expectEqual(@as(u32, 11), bytes);
    try std.testing.expectEqual(@as(usize, 0x101), key);
    try std.testing.expectEqual(@as(usize, 0x201), ov);

    var entries: [4]kernel_rpc_thunks.OverlappedEntry = @splat(.{
        .completion_key = 0,
        .overlapped = 0,
        .internal = 0,
        .bytes_transferred = 0,
    });
    var removed: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), msvcp_win32_thunks.thunkGetQueuedCompletionStatusEx(port, &entries, 4, &removed, 0, 0));
    try std.testing.expectEqual(@as(u32, 2), removed);
    try std.testing.expectEqual(@as(u32, 22), entries[0].bytes_transferred);
    try std.testing.expectEqual(@as(usize, 0x102), entries[0].completion_key);
    try std.testing.expectEqual(@as(u32, 33), entries[1].bytes_transferred);
    try std.testing.expectEqual(@as(usize, 0x103), entries[1].completion_key);

    // Empty wait times out cleanly with WAIT_TIMEOUT (258).
    os_thunks.thunkSetLastError(0);
    try std.testing.expectEqual(@as(i32, 0), kernel_rpc_thunks.thunkGetQueuedCompletionStatus(port, &bytes, &key, &ov, 5));
    try std.testing.expectEqual(@as(u32, 258), os_thunks.thunkGetLastError());

    // Worker thread post wakes blocked wait immediately.
    const th = try std.Thread.spawn(.{}, iocpPosterWorker, .{port});
    defer th.join();
    try std.testing.expectEqual(@as(i32, 1), kernel_rpc_thunks.thunkGetQueuedCompletionStatus(port, &bytes, &key, &ov, 2000));
    try std.testing.expectEqual(@as(u32, 77), bytes);
    try std.testing.expectEqual(@as(usize, 0xABCD), key);
    try std.testing.expectEqual(@as(usize, 0x5678), ov);
}
