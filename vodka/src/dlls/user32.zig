// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE user32.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// Full from-scratch Win32 User32 window manager, message queue, clipboard, timers,
// menus, display monitors, input state, and DPI awareness wired to win/win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win/win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

fn isIntResource(ptr: ?*const anyopaque) ?u16 {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    if (addr != 0 and addr <= 0xFFFF) return @truncate(addr);
    return null;
}

fn cStrAToSlice(ptr: ?[*:0]const u8) []const u8 {
    const p = ptr orelse return "";
    return p[0..utf16.lenA(p)];
}

fn cStrWToAsciiBuf(ptr: ?[*:0]const u16, buf: []u8) []const u8 {
    const p = ptr orelse return "";
    const wlen = utf16.lenW(p);
    const n = utf16.utf16ToAsciiBuf(p[0..wlen], buf);
    return buf[0..n];
}

// ============================================================================
// Window Class Registration
// ============================================================================

pub export fn RegisterClassA(wc: ?*const core.WNDCLASSA) callconv(win_cc) u16 {
    const c = wc orelse return 0;
    const name = cStrAToSlice(c.lpszClassName);
    return core.registerClassAscii(name, c.style, c.lpfnWndProc, c.cbClsExtra, c.cbWndExtra, c.hInstance, c.hIcon, c.hIcon, c.hCursor, c.hbrBackground);
}

pub export fn RegisterClassW(wc: ?*const core.WNDCLASSW) callconv(win_cc) u16 {
    const c = wc orelse return 0;
    var abuf: [64]u8 = @splat(0);
    const name = cStrWToAsciiBuf(c.lpszClassName, &abuf);
    return core.registerClassAscii(name, c.style, c.lpfnWndProc, c.cbClsExtra, c.cbWndExtra, c.hInstance, c.hIcon, c.hIcon, c.hCursor, c.hbrBackground);
}

pub export fn RegisterClassExA(wc: ?*const core.WNDCLASSEXA) callconv(win_cc) u16 {
    const c = wc orelse return 0;
    const name = cStrAToSlice(c.lpszClassName);
    return core.registerClassAscii(name, c.style, c.lpfnWndProc, c.cbClsExtra, c.cbWndExtra, c.hInstance, c.hIcon, c.hIconSm, c.hCursor, c.hbrBackground);
}

pub export fn RegisterClassExW(wc: ?*const core.WNDCLASSEXW) callconv(win_cc) u16 {
    const c = wc orelse return 0;
    var abuf: [64]u8 = @splat(0);
    const name = cStrWToAsciiBuf(c.lpszClassName, &abuf);
    return core.registerClassAscii(name, c.style, c.lpfnWndProc, c.cbClsExtra, c.cbWndExtra, c.hInstance, c.hIcon, c.hIconSm, c.hCursor, c.hbrBackground);
}

pub export fn UnregisterClassA(cls_name: ?[*:0]const u8, _: usize) callconv(win_cc) i32 {
    if (isIntResource(@ptrCast(cls_name)) != null) return 1;
    return core.unregisterClassAscii(cStrAToSlice(cls_name));
}

pub export fn UnregisterClassW(cls_name: ?[*:0]const u16, _: usize) callconv(win_cc) i32 {
    if (isIntResource(@ptrCast(cls_name)) != null) return 1;
    var abuf: [64]u8 = @splat(0);
    return core.unregisterClassAscii(cStrWToAsciiBuf(cls_name, &abuf));
}

// ============================================================================
// Window Creation, Lifecycle, Geometry, Text, Longs, Properties
// ============================================================================

pub export fn CreateWindowExA(
    ex_style: u32,
    cls_name: ?[*:0]const u8,
    wnd_name: ?[*:0]const u8,
    style: u32,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    parent: usize,
    menu: usize,
    instance: usize,
    _: ?*anyopaque,
) callconv(win_cc) usize {
    var title_w: [128]u16 = @splat(0);
    const tlen = if (wnd_name) |t| utf16.asciiToUtf16Buf(cStrAToSlice(t), &title_w) else 0;
    if (isIntResource(@ptrCast(cls_name))) |atom| {
        return core.createWindow(ex_style, .{ .atom = atom }, title_w[0..tlen], style, x, y, width, height, parent, menu, instance);
    }
    return core.createWindow(ex_style, .{ .name = cStrAToSlice(cls_name) }, title_w[0..tlen], style, x, y, width, height, parent, menu, instance);
}

pub export fn CreateWindowExW(
    ex_style: u32,
    cls_name: ?[*:0]const u16,
    wnd_name: ?[*:0]const u16,
    style: u32,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    parent: usize,
    menu: usize,
    instance: usize,
    _: ?*anyopaque,
) callconv(win_cc) usize {
    const title_slice: []const u16 = if (wnd_name) |t| t[0..utf16.lenW(t)] else &.{};
    if (isIntResource(@ptrCast(cls_name))) |atom| {
        return core.createWindow(ex_style, .{ .atom = atom }, title_slice, style, x, y, width, height, parent, menu, instance);
    }
    var abuf: [64]u8 = @splat(0);
    return core.createWindow(ex_style, .{ .name = cStrWToAsciiBuf(cls_name, &abuf) }, title_slice, style, x, y, width, height, parent, menu, instance);
}

pub export fn DestroyWindow(hwnd: usize) callconv(win_cc) i32 {
    return core.destroyWindow(hwnd);
}

pub export fn ShowWindow(hwnd: usize, cmd: i32) callconv(win_cc) i32 {
    return core.showWindow(hwnd, cmd);
}

pub export fn UpdateWindow(hwnd: usize) callconv(win_cc) i32 {
    return core.updateWindow(hwnd);
}

pub export fn IsWindow(hwnd: usize) callconv(win_cc) i32 {
    return core.isWindow(hwnd);
}

pub export fn IsWindowVisible(hwnd: usize) callconv(win_cc) i32 {
    return core.isWindowVisible(hwnd);
}

pub export fn EnableWindow(hwnd: usize, enable: i32) callconv(win_cc) i32 {
    return core.enableWindow(hwnd, enable);
}

pub export fn GetWindowRect(hwnd: usize, rect: ?*core.RECT) callconv(win_cc) i32 {
    return core.getWindowRect(hwnd, rect);
}

pub export fn GetClientRect(hwnd: usize, rect: ?*core.RECT) callconv(win_cc) i32 {
    return core.getClientRect(hwnd, rect);
}

pub export fn MoveWindow(hwnd: usize, x: i32, y: i32, w: i32, h: i32, repaint: i32) callconv(win_cc) i32 {
    return core.moveWindow(hwnd, x, y, w, h, repaint);
}

pub export fn SetWindowPos(hwnd: usize, insert_after: usize, x: i32, y: i32, cx: i32, cy: i32, flags: u32) callconv(win_cc) i32 {
    return core.setWindowPos(hwnd, insert_after, x, y, cx, cy, flags);
}

pub export fn GetWindowTextA(hwnd: usize, buf: ?[*]u8, max_count: i32) callconv(win_cc) i32 {
    return core.getWindowTextA(hwnd, buf, max_count);
}

pub export fn GetWindowTextW(hwnd: usize, buf: ?[*]u16, max_count: i32) callconv(win_cc) i32 {
    return core.getWindowTextW(hwnd, buf, max_count);
}

pub export fn SetWindowTextA(hwnd: usize, text: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.setWindowTextA(hwnd, text);
}

pub export fn SetWindowTextW(hwnd: usize, text: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.setWindowTextW(hwnd, text);
}

pub export fn GetWindowLongA(hwnd: usize, index: i32) callconv(win_cc) i32 {
    return @truncate(core.getWindowLongPtr(hwnd, index));
}

pub export fn GetWindowLongW(hwnd: usize, index: i32) callconv(win_cc) i32 {
    return @truncate(core.getWindowLongPtr(hwnd, index));
}

pub export fn SetWindowLongA(hwnd: usize, index: i32, new_val: i32) callconv(win_cc) i32 {
    return @truncate(core.setWindowLongPtr(hwnd, index, new_val));
}

pub export fn SetWindowLongW(hwnd: usize, index: i32, new_val: i32) callconv(win_cc) i32 {
    return @truncate(core.setWindowLongPtr(hwnd, index, new_val));
}

pub export fn GetWindowLongPtrA(hwnd: usize, index: i32) callconv(win_cc) isize {
    return core.getWindowLongPtr(hwnd, index);
}

pub export fn GetWindowLongPtrW(hwnd: usize, index: i32) callconv(win_cc) isize {
    return core.getWindowLongPtr(hwnd, index);
}

pub export fn SetWindowLongPtrA(hwnd: usize, index: i32, new_val: isize) callconv(win_cc) isize {
    return core.setWindowLongPtr(hwnd, index, new_val);
}

pub export fn SetWindowLongPtrW(hwnd: usize, index: i32, new_val: isize) callconv(win_cc) isize {
    return core.setWindowLongPtr(hwnd, index, new_val);
}

fn formatAtomProp(atom: u16, buf: *[16]u8) []const u8 {
    buf[0] = '#';
    var v = atom;
    var tmp: [5]u8 = undefined;
    var n: usize = 0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = '0' + @as(u8, @intCast(v % 10));
            n += 1;
        }
    }
    for (0..n) |i| buf[1 + i] = tmp[n - 1 - i];
    return buf[0 .. 1 + n];
}

pub export fn GetPropA(hwnd: usize, name: ?[*:0]const u8) callconv(win_cc) usize {
    if (isIntResource(@ptrCast(name))) |atom| {
        var abuf: [16]u8 = undefined;
        return core.getPropAscii(hwnd, formatAtomProp(atom, &abuf));
    }
    return core.getPropAscii(hwnd, cStrAToSlice(name));
}

pub export fn GetPropW(hwnd: usize, name: ?[*:0]const u16) callconv(win_cc) usize {
    if (isIntResource(@ptrCast(name))) |atom| {
        var abuf: [16]u8 = undefined;
        return core.getPropAscii(hwnd, formatAtomProp(atom, &abuf));
    }
    var abuf: [48]u8 = @splat(0);
    return core.getPropAscii(hwnd, cStrWToAsciiBuf(name, &abuf));
}

pub export fn SetPropA(hwnd: usize, name: ?[*:0]const u8, data: usize) callconv(win_cc) i32 {
    if (isIntResource(@ptrCast(name))) |atom| {
        var abuf: [16]u8 = undefined;
        return core.setPropAscii(hwnd, formatAtomProp(atom, &abuf), data);
    }
    return core.setPropAscii(hwnd, cStrAToSlice(name), data);
}

pub export fn SetPropW(hwnd: usize, name: ?[*:0]const u16, data: usize) callconv(win_cc) i32 {
    if (isIntResource(@ptrCast(name))) |atom| {
        var abuf: [16]u8 = undefined;
        return core.setPropAscii(hwnd, formatAtomProp(atom, &abuf), data);
    }
    var abuf: [48]u8 = @splat(0);
    return core.setPropAscii(hwnd, cStrWToAsciiBuf(name, &abuf), data);
}

pub export fn RemovePropA(hwnd: usize, name: ?[*:0]const u8) callconv(win_cc) usize {
    if (isIntResource(@ptrCast(name))) |atom| {
        var abuf: [16]u8 = undefined;
        return core.removePropAscii(hwnd, formatAtomProp(atom, &abuf));
    }
    return core.removePropAscii(hwnd, cStrAToSlice(name));
}

pub export fn RemovePropW(hwnd: usize, name: ?[*:0]const u16) callconv(win_cc) usize {
    if (isIntResource(@ptrCast(name))) |atom| {
        var abuf: [16]u8 = undefined;
        return core.removePropAscii(hwnd, formatAtomProp(atom, &abuf));
    }
    var abuf: [48]u8 = @splat(0);
    return core.removePropAscii(hwnd, cStrWToAsciiBuf(name, &abuf));
}

// ============================================================================
// Message Loop & Dispatch
// ============================================================================

pub export fn DefWindowProcA(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) isize {
    return core.defWindowProc(hwnd, msg, wp, lp);
}

pub export fn DefWindowProcW(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) isize {
    return core.defWindowProc(hwnd, msg, wp, lp);
}

pub export fn GetMessageA(msg: ?*core.MSG, hwnd: usize, min_f: u32, max_f: u32) callconv(win_cc) i32 {
    return core.getMessage(msg, hwnd, min_f, max_f);
}

pub export fn GetMessageW(msg: ?*core.MSG, hwnd: usize, min_f: u32, max_f: u32) callconv(win_cc) i32 {
    return core.getMessage(msg, hwnd, min_f, max_f);
}

pub export fn PeekMessageA(msg: ?*core.MSG, hwnd: usize, min_f: u32, max_f: u32, remove: u32) callconv(win_cc) i32 {
    return core.peekMessage(msg, hwnd, min_f, max_f, remove);
}

pub export fn PeekMessageW(msg: ?*core.MSG, hwnd: usize, min_f: u32, max_f: u32, remove: u32) callconv(win_cc) i32 {
    return core.peekMessage(msg, hwnd, min_f, max_f, remove);
}

pub export fn TranslateMessage(msg: ?*const core.MSG) callconv(win_cc) i32 {
    return core.translateMessage(msg);
}

pub export fn DispatchMessageA(msg: ?*const core.MSG) callconv(win_cc) isize {
    return core.dispatchMessage(msg);
}

pub export fn DispatchMessageW(msg: ?*const core.MSG) callconv(win_cc) isize {
    return core.dispatchMessage(msg);
}

pub export fn PostMessageA(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) i32 {
    return core.postMessage(hwnd, msg, wp, lp);
}

pub export fn PostMessageW(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) i32 {
    return core.postMessage(hwnd, msg, wp, lp);
}

pub export fn PostQuitMessage(exit_code: i32) callconv(win_cc) void {
    core.postQuitMessage(exit_code);
}

pub export fn SendMessageA(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) isize {
    return core.sendMessage(hwnd, msg, wp, lp);
}

pub export fn SendMessageW(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) isize {
    return core.sendMessage(hwnd, msg, wp, lp);
}

// ============================================================================
// Painting & Device Contexts
// ============================================================================

pub export fn GetDC(hwnd: usize) callconv(win_cc) usize {
    return core.getDC(hwnd);
}

pub export fn GetWindowDC(hwnd: usize) callconv(win_cc) usize {
    return core.getDC(hwnd);
}

pub export fn ReleaseDC(hwnd: usize, hdc: usize) callconv(win_cc) i32 {
    return core.releaseDC(hwnd, hdc);
}

pub export fn BeginPaint(hwnd: usize, ps: ?*core.PAINTSTRUCT) callconv(win_cc) usize {
    return core.beginPaint(hwnd, ps);
}

pub export fn EndPaint(hwnd: usize, ps: ?*const core.PAINTSTRUCT) callconv(win_cc) i32 {
    return core.endPaint(hwnd, ps);
}

pub export fn InvalidateRect(hwnd: usize, rect: ?*const core.RECT, erase: i32) callconv(win_cc) i32 {
    return core.invalidateRect(hwnd, rect, erase);
}

pub export fn FillRect(hdc: usize, rect: ?*const core.RECT, hbr: usize) callconv(win_cc) i32 {
    return core.fillRectBrush(hdc, rect, hbr);
}

pub export fn FrameRect(hdc: usize, rect: ?*const core.RECT, hbr: usize) callconv(win_cc) i32 {
    return core.frameRectBrush(hdc, rect, hbr);
}

// ============================================================================
// System Metrics, Parameters, Timers, Clipboard
// ============================================================================

pub export fn GetSystemMetrics(index: i32) callconv(win_cc) i32 {
    return core.getSystemMetrics(index);
}

pub export fn SystemParametersInfoA(action: u32, _: u32, pv_param: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const SPI_GETWORKAREA: u32 = 0x0030;
    if (action == SPI_GETWORKAREA) {
        if (pv_param) |p| {
            const r: *core.RECT = @ptrCast(@alignCast(p));
            r.* = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1040 };
        }
    }
    return 1;
}

pub export fn SystemParametersInfoW(action: u32, ui_param: u32, pv_param: ?*anyopaque, f_win_ini: u32) callconv(win_cc) i32 {
    return SystemParametersInfoA(action, ui_param, pv_param, f_win_ini);
}

pub export fn SetTimer(hwnd: usize, id: usize, elapse_ms: u32, proc: usize) callconv(win_cc) usize {
    return core.setTimer(hwnd, id, elapse_ms, proc);
}

pub export fn KillTimer(hwnd: usize, id: usize) callconv(win_cc) i32 {
    return core.killTimer(hwnd, id);
}

pub export fn OpenClipboard(hwnd: usize) callconv(win_cc) i32 {
    return core.openClipboard(hwnd);
}

pub export fn CloseClipboard() callconv(win_cc) i32 {
    return core.closeClipboard();
}

pub export fn EmptyClipboard() callconv(win_cc) i32 {
    return core.emptyClipboard();
}

pub export fn SetClipboardData(format: u32, hmem: usize) callconv(win_cc) usize {
    return core.setClipboardData(format, hmem);
}

pub export fn GetClipboardData(format: u32) callconv(win_cc) usize {
    return core.getClipboardData(format);
}

pub export fn IsClipboardFormatAvailable(format: u32) callconv(win_cc) i32 {
    return core.isClipboardFormatAvailable(format);
}

pub export fn RegisterClipboardFormatA(name: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.registerClipboardFormatAscii(cStrAToSlice(name));
}

pub export fn RegisterClipboardFormatW(name: ?[*:0]const u16) callconv(win_cc) u32 {
    var abuf: [64]u8 = @splat(0);
    return core.registerClipboardFormatAscii(cStrWToAsciiBuf(name, &abuf));
}

// ============================================================================
// Input, Cursors, Icons, Dialogs, Window Search & Focus
// ============================================================================

pub export fn GetKeyState(vk: i32) callconv(win_cc) i16 {
    return core.getKeyState(vk);
}

pub export fn GetAsyncKeyState(vk: i32) callconv(win_cc) i16 {
    return core.getAsyncKeyState(vk);
}

pub export fn GetCursorPos(pt: ?*core.POINT) callconv(win_cc) i32 {
    return core.getCursorPos(pt);
}

pub export fn SetCursorPos(x: i32, y: i32) callconv(win_cc) i32 {
    return core.setCursorPos(x, y);
}

pub export fn LoadCursorA(_: usize, name: ?*const anyopaque) callconv(win_cc) usize {
    const id = isIntResource(name) orelse 32512;
    return 0x00040000 | @as(usize, id);
}

pub export fn LoadCursorW(inst: usize, name: ?*const anyopaque) callconv(win_cc) usize {
    return LoadCursorA(inst, name);
}

pub export fn SetCursor(hcursor: usize) callconv(win_cc) usize {
    return core.setCursor(hcursor);
}

pub export fn LoadIconA(_: usize, name: ?*const anyopaque) callconv(win_cc) usize {
    const id = isIntResource(name) orelse 32512;
    return 0x00050000 | @as(usize, id);
}

pub export fn LoadIconW(inst: usize, name: ?*const anyopaque) callconv(win_cc) usize {
    return LoadIconA(inst, name);
}

pub export fn MessageBoxA(_: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, u_type: u32) callconv(win_cc) i32 {
    const mb_mask = u_type & 0x0F;
    return if (mb_mask == 4 or mb_mask == 3) 6 else 1; // IDYES (6) or IDOK (1)
}

pub export fn MessageBoxW(hwnd: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, u_type: u32) callconv(win_cc) i32 {
    return MessageBoxA(hwnd, null, null, u_type);
}

pub export fn EnumWindows(cb: ?core.WNDENUMPROC, lparam: isize) callconv(win_cc) i32 {
    return core.enumWindows(cb, lparam);
}

pub export fn FindWindowA(cls_name: ?[*:0]const u8, wnd_name: ?[*:0]const u8) callconv(win_cc) usize {
    const c_opt: ?[]const u8 = if (cls_name != null) cStrAToSlice(cls_name) else null;
    const t_opt: ?[]const u8 = if (wnd_name != null) cStrAToSlice(wnd_name) else null;
    return core.findWindowAscii(c_opt, t_opt);
}

pub export fn FindWindowW(cls_name: ?[*:0]const u16, wnd_name: ?[*:0]const u16) callconv(win_cc) usize {
    var cb: [64]u8 = @splat(0);
    var tb: [128]u8 = @splat(0);
    const c_opt: ?[]const u8 = if (cls_name != null) cStrWToAsciiBuf(cls_name, &cb) else null;
    const t_opt: ?[]const u8 = if (wnd_name != null) cStrWToAsciiBuf(wnd_name, &tb) else null;
    return core.findWindowAscii(c_opt, t_opt);
}

pub export fn GetDesktopWindow() callconv(win_cc) usize {
    return core.DESKTOP_HWND;
}

pub export fn GetForegroundWindow() callconv(win_cc) usize {
    return core.getForegroundWindow();
}

pub export fn SetForegroundWindow(hwnd: usize) callconv(win_cc) i32 {
    return core.setForegroundWindow(hwnd);
}

pub export fn GetFocus() callconv(win_cc) usize {
    return core.getFocus();
}

pub export fn SetFocus(hwnd: usize) callconv(win_cc) usize {
    return core.setFocus(hwnd);
}

pub export fn SetCapture(hwnd: usize) callconv(win_cc) usize {
    return core.setCapture(hwnd);
}

pub export fn ReleaseCapture() callconv(win_cc) i32 {
    return core.releaseCapture();
}

// ============================================================================
// Monitors, Menus, DPI Awareness
// ============================================================================

pub export fn MonitorFromWindow(_: usize, _: u32) callconv(win_cc) usize {
    return core.PRIMARY_HMONITOR;
}

pub export fn MonitorFromPoint(_: core.POINT, _: u32) callconv(win_cc) usize {
    return core.PRIMARY_HMONITOR;
}

pub export fn GetMonitorInfoA(hmon: usize, info: ?*core.MONITORINFO) callconv(win_cc) i32 {
    return core.getMonitorInfoA(hmon, info);
}

pub export fn GetMonitorInfoW(hmon: usize, info: ?*core.MONITORINFO) callconv(win_cc) i32 {
    return core.getMonitorInfoW(hmon, info);
}

pub export fn EnumDisplayMonitors(hdc: usize, clip: ?*const core.RECT, cb: ?core.MONITORENUMPROC, data: isize) callconv(win_cc) i32 {
    return core.enumDisplayMonitors(hdc, clip, cb, data);
}

pub export fn EnumDisplaySettingsA(_: ?[*:0]const u8, mode_num: u32, dm: ?*core.DEVMODEA) callconv(win_cc) i32 {
    return core.enumDisplaySettingsA(mode_num, dm);
}

pub export fn EnumDisplaySettingsW(_: ?[*:0]const u16, mode_num: u32, dm: ?*core.DEVMODEW) callconv(win_cc) i32 {
    return core.enumDisplaySettingsW(mode_num, dm);
}

pub export fn CreateMenu() callconv(win_cc) usize {
    return core.createMenu(false);
}

pub export fn CreatePopupMenu() callconv(win_cc) usize {
    return core.createMenu(true);
}

pub export fn AppendMenuA(hmenu: usize, flags: u32, id: usize, item: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.appendMenuAscii(hmenu, flags, id, cStrAToSlice(item));
}

pub export fn AppendMenuW(hmenu: usize, flags: u32, id: usize, item: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [64]u8 = @splat(0);
    return core.appendMenuAscii(hmenu, flags, id, cStrWToAsciiBuf(item, &abuf));
}

pub export fn DestroyMenu(hmenu: usize) callconv(win_cc) i32 {
    return core.destroyMenu(hmenu);
}

pub export fn SetProcessDPIAware() callconv(win_cc) i32 {
    return core.setProcessDpiAware();
}

pub export fn SetProcessDpiAwarenessContext(ctx: isize) callconv(win_cc) i32 {
    return core.setProcessDpiAwarenessContext(ctx);
}

pub export fn GetDpiForWindow(hwnd: usize) callconv(win_cc) u32 {
    return core.getDpiForWindow(hwnd);
}

// ============================================================================
// Tests (Preserving existing test + deep User32 coverage)
// ============================================================================

test "Vodka PE user32 system metrics" {
    try std.testing.expectEqual(@as(i32, 1920), GetSystemMetrics(0));
    try std.testing.expectEqual(@as(i32, 1080), GetSystemMetrics(1));
}

test "Vodka PE user32 window lifecycle, messages, monitors, menus, and DPI" {
    var wc = core.WNDCLASSEXA{
        .lpfnWndProc = @intFromPtr(&DefWindowProcA),
        .lpszClassName = "VodkaUser32Test",
    };
    const atom = RegisterClassExA(&wc);
    try std.testing.expect(atom != 0);

    const hwnd = CreateWindowExA(0, "VodkaUser32Test", "Toluca View", core.WS_VISIBLE | core.WS_CAPTION, 20, 30, 640, 480, 0, 0, 0, null);
    try std.testing.expect(hwnd != 0);
    try std.testing.expectEqual(@as(i32, 1), IsWindow(hwnd));
    try std.testing.expectEqual(@as(i32, 1), IsWindowVisible(hwnd));
    try std.testing.expectEqual(hwnd, FindWindowA("VodkaUser32Test", "Toluca View"));

    var title: [64]u8 = @splat(0);
    const n = GetWindowTextA(hwnd, &title, 64);
    try std.testing.expectEqualStrings("Toluca View", title[0..@intCast(n)]);

    var r = core.RECT{};
    try std.testing.expectEqual(@as(i32, 1), GetWindowRect(hwnd, &r));
    try std.testing.expectEqual(@as(i32, 640), r.right - r.left);

    // Monitor & display settings
    const hmon = MonitorFromWindow(hwnd, 0);
    var mi = core.MONITORINFO{};
    try std.testing.expectEqual(@as(i32, 1), GetMonitorInfoA(hmon, &mi));
    try std.testing.expectEqual(@as(i32, 1920), mi.rcMonitor.right);

    var dm = core.DEVMODEA{};
    try std.testing.expectEqual(@as(i32, 1), EnumDisplaySettingsA(null, 0xFFFFFFFF, &dm));
    try std.testing.expectEqual(@as(u32, 60), dm.dmDisplayFrequency);

    // Menu & DPI
    const menu = CreateMenu();
    try std.testing.expect(menu != 0);
    try std.testing.expectEqual(@as(i32, 1), AppendMenuA(menu, 0, 101, "&File"));
    try std.testing.expectEqual(@as(i32, 1), DestroyMenu(menu));
    try std.testing.expectEqual(@as(i32, 1), SetProcessDPIAware());
    try std.testing.expectEqual(@as(u32, 96), GetDpiForWindow(hwnd));

    try std.testing.expectEqual(@as(i32, 1), DestroyWindow(hwnd));
    try std.testing.expectEqual(@as(i32, 0), IsWindow(hwnd));
    try std.testing.expectEqual(@as(i32, 1), UnregisterClassA("VodkaUser32Test", 0));
}
