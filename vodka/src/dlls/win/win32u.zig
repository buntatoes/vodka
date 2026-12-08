// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch win32u.dll (Win32k NtUser* & NtGdi* system-call boundary).
// Exposes low-level Win32k entry points wired directly to win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// NtUser* Win32k System Boundary
// ============================================================================

pub export fn NtUserGetSystemMetrics(index: i32) callconv(win_cc) i32 {
    return core.getSystemMetrics(index);
}

pub export fn NtUserDestroyWindow(hwnd: usize) callconv(win_cc) i32 {
    return core.destroyWindow(hwnd);
}

pub export fn NtUserShowWindow(hwnd: usize, cmd: i32) callconv(win_cc) i32 {
    return core.showWindow(hwnd, cmd);
}

pub export fn NtUserMoveWindow(hwnd: usize, x: i32, y: i32, w: i32, h: i32, repaint: i32) callconv(win_cc) i32 {
    return core.moveWindow(hwnd, x, y, w, h, repaint);
}

pub export fn NtUserSetWindowPos(hwnd: usize, after: usize, x: i32, y: i32, cx: i32, cy: i32, flags: u32) callconv(win_cc) i32 {
    return core.setWindowPos(hwnd, after, x, y, cx, cy, flags);
}

pub export fn NtUserGetDC(hwnd: usize) callconv(win_cc) usize {
    return core.getDC(hwnd);
}

pub export fn NtUserReleaseDC(hwnd: usize, hdc: usize) callconv(win_cc) i32 {
    return core.releaseDC(hwnd, hdc);
}

pub export fn NtUserBeginPaint(hwnd: usize, ps: ?*core.PAINTSTRUCT) callconv(win_cc) usize {
    return core.beginPaint(hwnd, ps);
}

pub export fn NtUserEndPaint(hwnd: usize, ps: ?*const core.PAINTSTRUCT) callconv(win_cc) i32 {
    return core.endPaint(hwnd, ps);
}

pub export fn NtUserPeekMessage(msg: ?*core.MSG, hwnd: usize, min_f: u32, max_f: u32, remove: u32) callconv(win_cc) i32 {
    return core.peekMessage(msg, hwnd, min_f, max_f, remove);
}

pub export fn NtUserGetMessage(msg: ?*core.MSG, hwnd: usize, min_f: u32, max_f: u32) callconv(win_cc) i32 {
    return core.getMessage(msg, hwnd, min_f, max_f);
}

pub export fn NtUserPostMessage(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) i32 {
    return core.postMessage(hwnd, msg, wp, lp);
}

pub export fn NtUserSetTimer(hwnd: usize, id: usize, elapse: u32, proc: usize) callconv(win_cc) usize {
    return core.setTimer(hwnd, id, elapse, proc);
}

pub export fn NtUserKillTimer(hwnd: usize, id: usize) callconv(win_cc) i32 {
    return core.killTimer(hwnd, id);
}

pub export fn NtUserGetKeyState(vk: i32) callconv(win_cc) i16 {
    return core.getKeyState(vk);
}

pub export fn NtUserGetAsyncKeyState(vk: i32) callconv(win_cc) i16 {
    return core.getAsyncKeyState(vk);
}

pub export fn NtUserGetForegroundWindow() callconv(win_cc) usize {
    return core.getForegroundWindow();
}

pub export fn NtUserSetFocus(hwnd: usize) callconv(win_cc) usize {
    return core.setFocus(hwnd);
}

pub export fn NtUserSetCapture(hwnd: usize) callconv(win_cc) usize {
    return core.setCapture(hwnd);
}

pub export fn NtUserSetCursor(hcur: usize) callconv(win_cc) usize {
    return core.setCursor(hcur);
}

pub export fn NtUserSetCursorPos(x: i32, y: i32) callconv(win_cc) i32 {
    return core.setCursorPos(x, y);
}

pub export fn NtUserOpenClipboard(hwnd: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.openClipboard(hwnd);
}

pub export fn NtUserCloseClipboard() callconv(win_cc) i32 {
    return core.closeClipboard();
}

pub export fn NtUserEmptyClipboard() callconv(win_cc) i32 {
    return core.emptyClipboard();
}

pub export fn NtUserGetDpiForWindow(hwnd: usize) callconv(win_cc) u32 {
    return core.getDpiForWindow(hwnd);
}

// ============================================================================
// NtGdi* Win32k System Boundary
// ============================================================================

pub export fn NtGdiCreateCompatibleDC(hdc: usize) callconv(win_cc) usize {
    return core.createCompatibleDC(hdc);
}

pub export fn NtGdiDeleteObjectApp(obj: usize) callconv(win_cc) i32 {
    return core.deleteObject(obj);
}

pub export fn NtGdiSaveDC(hdc: usize) callconv(win_cc) i32 {
    return core.saveDC(hdc);
}

pub export fn NtGdiRestoreDC(hdc: usize, saved: i32) callconv(win_cc) i32 {
    return core.restoreDC(hdc, saved);
}

pub export fn NtGdiSelectObject(hdc: usize, obj: usize) callconv(win_cc) usize {
    return core.selectObject(hdc, obj);
}

pub export fn NtGdiGetStockObject(idx: i32) callconv(win_cc) usize {
    return core.getStockObject(idx);
}

pub export fn NtGdiCreateSolidBrush(color: u32, _: usize) callconv(win_cc) usize {
    return core.createSolidBrush(color);
}

pub export fn NtGdiCreatePen(style: i32, width: i32, color: u32, _: usize) callconv(win_cc) usize {
    return core.createPen(style, width, color);
}

pub export fn NtGdiCreateCompatibleBitmap(_: usize, cx: i32, cy: i32) callconv(win_cc) usize {
    return core.createBitmapSurface(cx, cy, true, null);
}

pub export fn NtGdiBitBlt(dst: usize, dx: i32, dy: i32, w: i32, h: i32, src: usize, sx: i32, sy: i32, rop: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return core.bitBlt(dst, dx, dy, w, h, src, sx, sy, rop);
}

pub export fn NtGdiStretchBlt(dst: usize, dx: i32, dy: i32, dw: i32, dh: i32, src: usize, sx: i32, sy: i32, sw: i32, sh: i32, rop: u32, _: u32) callconv(win_cc) i32 {
    return core.stretchBlt(dst, dx, dy, dw, dh, src, sx, sy, sw, sh, rop);
}

pub export fn NtGdiAlphaBlend(dst: usize, dx: i32, dy: i32, dw: i32, dh: i32, src: usize, sx: i32, sy: i32, sw: i32, sh: i32, bf: core.BLENDFUNCTION, _: usize) callconv(win_cc) i32 {
    return core.alphaBlend(dst, dx, dy, dw, dh, src, sx, sy, sw, sh, bf);
}

pub export fn NtGdiTransparentBlt(dst: usize, dx: i32, dy: i32, dw: i32, dh: i32, src: usize, sx: i32, sy: i32, sw: i32, sh: i32, key: u32) callconv(win_cc) i32 {
    return core.transparentBlt(dst, dx, dy, dw, dh, src, sx, sy, sw, sh, key);
}

pub export fn NtGdiGradientFill(hdc: usize, verts: ?[*]const core.TRIVERTEX, n_vert: u32, mesh: ?*const anyopaque, n_mesh: u32, mode: u32) callconv(win_cc) i32 {
    return core.gradientFill(hdc, verts, n_vert, mesh, n_mesh, mode);
}

pub export fn NtGdiSetPixel(hdc: usize, x: i32, y: i32, color: u32) callconv(win_cc) u32 {
    return core.setPixel(hdc, x, y, color);
}

pub export fn NtGdiGetPixel(hdc: usize, x: i32, y: i32) callconv(win_cc) u32 {
    return core.getPixel(hdc, x, y);
}

pub export fn NtGdiRectangle(hdc: usize, l: i32, t: i32, r: i32, b: i32) callconv(win_cc) i32 {
    return core.rectangle(hdc, l, t, r, b);
}

pub export fn NtGdiEllipse(hdc: usize, l: i32, t: i32, r: i32, b: i32) callconv(win_cc) i32 {
    return core.ellipse(hdc, l, t, r, b);
}

pub export fn NtGdiLineTo(hdc: usize, x: i32, y: i32) callconv(win_cc) i32 {
    return core.lineTo(hdc, x, y);
}

pub export fn NtGdiCreateRectRgn(l: i32, t: i32, r: i32, b: i32) callconv(win_cc) usize {
    return core.createRectRgn(l, t, r, b);
}

pub export fn NtGdiCombineRgn(dst: usize, s1: usize, s2: usize, mode: i32) callconv(win_cc) i32 {
    return core.combineRgn(dst, s1, s2, mode);
}

pub export fn NtGdiPtInRegion(hrgn: usize, x: i32, y: i32) callconv(win_cc) i32 {
    return core.ptInRegion(hrgn, x, y);
}

pub export fn NtGdiGetDeviceCaps(hdc: usize, index: i32) callconv(win_cc) i32 {
    return core.getDeviceCaps(hdc, index);
}

pub export fn NtGdiFlush() callconv(win_cc) i32 {
    return 1;
}

test "win32u NtUser and NtGdi system boundary" {
    try std.testing.expectEqual(@as(i32, 1920), NtUserGetSystemMetrics(0));
    try std.testing.expectEqual(@as(i32, 96), NtGdiGetDeviceCaps(0, 88));

    const dc = NtGdiCreateCompatibleDC(0);
    const bmp = NtGdiCreateCompatibleBitmap(dc, 16, 16);
    defer _ = core.deleteDC(dc);
    defer _ = NtGdiDeleteObjectApp(bmp);

    _ = NtGdiSelectObject(dc, bmp);
    _ = NtGdiSetPixel(dc, 3, 4, 0x00AABBCC);
    try std.testing.expectEqual(@as(u32, 0x00AABBCC), NtGdiGetPixel(dc, 3, 4));
}
