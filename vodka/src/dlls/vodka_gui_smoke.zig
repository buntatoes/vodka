// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 3 live PE64 GUI verification binary (vodka_gui_smoke.exe).
// Registers a Win32 window class, creates a 640x400 window backed by libvodkawayland.so,
// paints via BeginPaint / FillRect / EndPaint, pumps messages, and exits cleanly.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const WM_PAINT: u32 = 0x000F;

const Rect = extern struct { left: i32, top: i32, right: i32, bottom: i32 };
const PaintStruct = extern struct {
    hdc: usize,
    fErase: i32,
    rcPaint: Rect,
    fRestore: i32,
    fIncUpdate: i32,
    rgbReserved: [32]u8,
};
const Msg = extern struct {
    hwnd: usize,
    message: u32,
    _pad0: u32,
    wParam: usize,
    lParam: isize,
    time: u32,
    pt_x: i32,
    pt_y: i32,
    lPrivate: u32,
};
const WndClassExW = extern struct {
    cbSize: u32,
    style: u32,
    lpfnWndProc: usize,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: usize,
    hIcon: usize,
    hCursor: usize,
    hbrBackground: usize,
    lpszMenuName: ?[*:0]const u16,
    lpszClassName: ?[*:0]const u16,
    hIconSm: usize,
};

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "gdi32" fn CreateSolidBrush(colorref: u32) callconv(.winapi) usize;
extern "gdi32" fn DeleteObject(h: usize) callconv(.winapi) i32;

extern "user32" fn RegisterClassExW(wc: *const WndClassExW) callconv(.winapi) u16;
extern "user32" fn CreateWindowExW(ex: u32, cls: [*:0]const u16, title: [*:0]const u16, style: u32, x: i32, y: i32, w: i32, h: i32, parent: usize, menu: usize, inst: usize, param: ?*anyopaque) callconv(.winapi) usize;
extern "user32" fn ShowWindow(hwnd: usize, cmd: i32) callconv(.winapi) i32;
extern "user32" fn UpdateWindow(hwnd: usize) callconv(.winapi) i32;
extern "user32" fn DestroyWindow(hwnd: usize) callconv(.winapi) i32;
extern "user32" fn BeginPaint(hwnd: usize, ps: *PaintStruct) callconv(.winapi) usize;
extern "user32" fn FillRect(hdc: usize, rect: *const Rect, brush: usize) callconv(.winapi) i32;
extern "user32" fn EndPaint(hwnd: usize, ps: *const PaintStruct) callconv(.winapi) i32;
extern "user32" fn PeekMessageW(msg: *Msg, hwnd: usize, min_f: u32, max_f: u32, rem: u32) callconv(.winapi) i32;
extern "user32" fn DispatchMessageW(msg: *const Msg) callconv(.winapi) isize;
extern "user32" fn DefWindowProcW(hwnd: usize, m: u32, wp: usize, lp: isize) callconv(.winapi) isize;
extern "user32" fn GetSystemMetrics(idx: i32) callconv(.winapi) i32;

var g_painted: bool = false;

fn wndProc(hwnd: usize, message: u32, wParam: usize, lParam: isize) callconv(.winapi) isize {
    if (message == WM_PAINT) {
        var ps: PaintStruct = std.mem.zeroes(PaintStruct);
        const hdc = BeginPaint(hwnd, &ps);
        const bg = CreateSolidBrush(0x0017110D); // Obsidian
        const accent = CreateSolidBrush(0x00F8BD38); // Vodka icy cyan
        _ = FillRect(hdc, &ps.rcPaint, bg);
        const bar = Rect{ .left = 40, .top = 160, .right = 600, .bottom = 240 };
        _ = FillRect(hdc, &bar, accent);
        _ = DeleteObject(bg);
        _ = DeleteObject(accent);
        _ = EndPaint(hwnd, &ps);
        g_painted = true;
        return 0;
    }
    return DefWindowProcW(hwnd, message, wParam, lParam);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    if (GetSystemMetrics(0) != 1920) ExitProcess(30);

    const cls_name = [_:0]u16{ 'V', 'o', 'd', 'k', 'a', 'W', 'n', 'd' };
    const title = [_:0]u16{ 'V', 'o', 'd', 'k', 'a', ' ', 'W', 'a', 'y', 'l', 'a', 'n', 'd' };

    const wc = WndClassExW{
        .cbSize = @sizeOf(WndClassExW),
        .style = 0,
        .lpfnWndProc = @intFromPtr(&wndProc),
        .cbClsExtra = 0,
        .cbWndExtra = 0,
        .hInstance = 0,
        .hIcon = 0,
        .hCursor = 0,
        .hbrBackground = 0,
        .lpszMenuName = null,
        .lpszClassName = &cls_name,
        .hIconSm = 0,
    };
    if (RegisterClassExW(&wc) == 0) ExitProcess(31);

    const hwnd = CreateWindowExW(0, &cls_name, &title, 0, 0, 0, 640, 400, 0, 0, 0, null);
    if (hwnd == 0) ExitProcess(32);

    _ = ShowWindow(hwnd, 5);
    _ = UpdateWindow(hwnd);

    var msg: Msg = std.mem.zeroes(Msg);
    while (PeekMessageW(&msg, hwnd, 0, 0, 1) != 0) {
        _ = DispatchMessageW(&msg);
    }

    if (!g_painted) ExitProcess(33);
    _ = DestroyWindow(hwnd);

    const ok = "VODKA_GUI_SMOKE_OK (user32.dll + gdi32.dll -> libvodkawayland.so)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &written, null);
    ExitProcess(0);
}
