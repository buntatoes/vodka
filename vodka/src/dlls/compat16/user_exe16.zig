// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE user.exe16 (x86_64, i386, aarch64).
// From-scratch 16-bit Windows User subsystem: window management, geometry,
// system metrics, timers, focus/capture/cursor state, and dialog/message stubs.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn InitApp16(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn MessageBox16(_: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u16) callconv(win_cc) i16 {
    return 1; // IDOK
}

pub export fn PostQuitMessage16(_: i16) callconv(win_cc) void {}

pub export fn ExitWindows16(_: u32, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn GetSystemMetrics16(index: i16) callconv(win_cc) i16 {
    return core.getSystemMetrics16(index);
}

pub export fn GetTickCount() callconv(win_cc) u32 {
    return core.nextTickMs();
}

pub export fn GetTimerResolution16() callconv(win_cc) u32 {
    return 1000;
}

pub export fn SetTimer16(_: u16, id: u16, _: u16, _: u32) callconv(win_cc) u16 {
    return if (id != 0) id else 1;
}

pub export fn KillTimer16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn RegisterClass16(_: ?*const anyopaque) callconv(win_cc) u16 {
    return core.globalAddAtom16("VodkaClass16");
}

pub export fn CreateWindow16(
    class_name: ?[*:0]const u8,
    title: ?[*:0]const u8,
    style: u32,
    x: i16,
    y: i16,
    w: i16,
    h: i16,
    parent: u16,
    _: u16,
    _: u16,
    _: u32,
) callconv(win_cc) u16 {
    return core.createWindow16(class_name, title, style, x, y, w, h, parent);
}

pub export fn DestroyWindow16(hwnd: u16) callconv(win_cc) u16 {
    return core.destroyWindow16(hwnd);
}

pub export fn IsWindow16(hwnd: u16) callconv(win_cc) u16 {
    return if (core.findWindowSlot16(hwnd) != null) 1 else 0;
}

pub export fn ShowWindow16(hwnd: u16, cmd: u16) callconv(win_cc) u16 {
    const w = core.findWindowSlot16(hwnd) orelse return 0;
    const was_vis: u16 = if (w.visible) 1 else 0;
    w.visible = (cmd != 0);
    return was_vis;
}

pub export fn IsWindowVisible16(hwnd: u16) callconv(win_cc) u16 {
    const w = core.findWindowSlot16(hwnd) orelse return 0;
    return if (w.visible) 1 else 0;
}

pub export fn EnableWindow16(hwnd: u16, enable: u16) callconv(win_cc) u16 {
    const w = core.findWindowSlot16(hwnd) orelse return 0;
    const was_disabled: u16 = if (!w.enabled) 1 else 0;
    w.enabled = (enable != 0);
    return was_disabled;
}

pub export fn IsWindowEnabled16(hwnd: u16) callconv(win_cc) u16 {
    const w = core.findWindowSlot16(hwnd) orelse return 0;
    return if (w.enabled) 1 else 0;
}

pub export fn SetWindowText16(hwnd: u16, text: ?[*:0]const u8) callconv(win_cc) void {
    const w = core.findWindowSlot16(hwnd) orelse return;
    w.title_len = @intCast(core.copyCString(&w.title, core.cStrSlice(text)));
}

pub export fn GetWindowText16(hwnd: u16, buf: ?[*]u8, max_len: i16) callconv(win_cc) i16 {
    const w = core.findWindowSlot16(hwnd) orelse return 0;
    const dst = buf orelse return 0;
    if (max_len <= 0) return 0;
    return @intCast(core.copyCString(dst[0..@intCast(max_len)], w.title[0..w.title_len]));
}

pub export fn GetWindowTextLength16(hwnd: u16) callconv(win_cc) i16 {
    const w = core.findWindowSlot16(hwnd) orelse return 0;
    return @intCast(w.title_len);
}

pub export fn GetWindowRect16(hwnd: u16, rc: ?*core.RECT16) callconv(win_cc) void {
    const w = core.findWindowSlot16(hwnd) orelse return;
    if (rc) |r| r.* = w.rect;
}

pub export fn GetClientRect16(hwnd: u16, rc: ?*core.RECT16) callconv(win_cc) void {
    const w = core.findWindowSlot16(hwnd) orelse return;
    if (rc) |r| {
        r.* = .{
            .left = 0,
            .top = 0,
            .right = w.rect.right -| w.rect.left,
            .bottom = w.rect.bottom -| w.rect.top,
        };
    }
}

pub export fn MoveWindow16(hwnd: u16, x: i16, y: i16, w: i16, h: i16, _: u16) callconv(win_cc) u16 {
    const win = core.findWindowSlot16(hwnd) orelse return 0;
    win.rect = .{ .left = x, .top = y, .right = x +| w, .bottom = y +| h };
    return 1;
}

pub export fn SetFocus16(hwnd: u16) callconv(win_cc) u16 {
    return core.setFocus16(hwnd);
}

pub export fn GetFocus16() callconv(win_cc) u16 {
    return core.getFocus16();
}

pub export fn SetActiveWindow16(hwnd: u16) callconv(win_cc) u16 {
    return core.setActiveWindow16(hwnd);
}

pub export fn GetActiveWindow16() callconv(win_cc) u16 {
    return core.getActiveWindow16();
}

pub export fn SetCapture16(hwnd: u16) callconv(win_cc) u16 {
    return core.setCapture16(hwnd);
}

pub export fn ReleaseCapture16() callconv(win_cc) u16 {
    return core.releaseCapture16();
}

pub export fn GetCursorPos16(pt: ?*core.POINT16) callconv(win_cc) void {
    core.getCursorPos16(pt);
}

pub export fn SetCursorPos16(x: i16, y: i16) callconv(win_cc) void {
    core.setCursorPos16(x, y);
}

pub export fn GetDoubleClickTime16() callconv(win_cc) u16 {
    return core.getDoubleClickTime16();
}

pub export fn SetDoubleClickTime16(ms: u16) callconv(win_cc) void {
    core.setDoubleClickTime16(ms);
}

pub export fn GetDC16(_: u16) callconv(win_cc) u16 {
    return core.createDC16();
}

pub export fn GetWindowDC16(_: u16) callconv(win_cc) u16 {
    return core.createDC16();
}

pub export fn ReleaseDC16(_: u16, hdc: u16) callconv(win_cc) i16 {
    return @intCast(core.deleteDC16(hdc));
}

// Win16 Rectangle Helpers
pub export fn SetRect16(rc: ?*core.RECT16, l: i16, t: i16, r: i16, b: i16) callconv(win_cc) void {
    if (rc) |p| p.* = .{ .left = l, .top = t, .right = r, .bottom = b };
}

pub export fn SetRectEmpty16(rc: ?*core.RECT16) callconv(win_cc) void {
    if (rc) |p| p.* = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
}

pub export fn CopyRect16(dst: ?*core.RECT16, src: ?*const core.RECT16) callconv(win_cc) void {
    if (dst != null and src != null) dst.?.* = src.?.*;
}

pub export fn IsRectEmpty16(rc: ?*const core.RECT16) callconv(win_cc) u16 {
    const r = rc orelse return 1;
    return if (r.left >= r.right or r.top >= r.bottom) 1 else 0;
}

pub export fn OffsetRect16(rc: ?*core.RECT16, dx: i16, dy: i16) callconv(win_cc) void {
    const r = rc orelse return;
    r.left +|= dx;
    r.right +|= dx;
    r.top +|= dy;
    r.bottom +|= dy;
}

pub export fn InflateRect16(rc: ?*core.RECT16, dx: i16, dy: i16) callconv(win_cc) void {
    const r = rc orelse return;
    r.left -|= dx;
    r.right +|= dx;
    r.top -|= dy;
    r.bottom +|= dy;
}

pub export fn IntersectRect16(dst: ?*core.RECT16, a: ?*const core.RECT16, b: ?*const core.RECT16) callconv(win_cc) u16 {
    const d = dst orelse return 0;
    const ra = a orelse return 0;
    const rb = b orelse return 0;
    const l = @max(ra.left, rb.left);
    const t = @max(ra.top, rb.top);
    const r = @min(ra.right, rb.right);
    const bt = @min(ra.bottom, rb.bottom);
    if (l >= r or t >= bt) {
        d.* = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        return 0;
    }
    d.* = .{ .left = l, .top = t, .right = r, .bottom = bt };
    return 1;
}

pub export fn UnionRect16(dst: ?*core.RECT16, a: ?*const core.RECT16, b: ?*const core.RECT16) callconv(win_cc) u16 {
    const d = dst orelse return 0;
    const ra = a orelse return 0;
    const rb = b orelse return 0;
    const ea = IsRectEmpty16(ra) != 0;
    const eb = IsRectEmpty16(rb) != 0;
    if (ea and eb) {
        SetRectEmpty16(d);
        return 0;
    }
    if (ea) {
        d.* = rb.*;
        return 1;
    }
    if (eb) {
        d.* = ra.*;
        return 1;
    }
    d.* = .{
        .left = @min(ra.left, rb.left),
        .top = @min(ra.top, rb.top),
        .right = @max(ra.right, rb.right),
        .bottom = @max(ra.bottom, rb.bottom),
    };
    return 1;
}

pub export fn PtInRect16(rc: ?*const core.RECT16, packed_pt: u32) callconv(win_cc) u16 {
    const r = rc orelse return 0;
    const x: i16 = @bitCast(@as(u16, @truncate(packed_pt & 0xFFFF)));
    const y: i16 = @bitCast(@as(u16, @truncate(packed_pt >> 16)));
    return if (x >= r.left and x < r.right and y >= r.top and y < r.bottom) 1 else 0;
}

pub export fn DefWindowProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn SendMessage16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn PostMessage16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u16 {
    return 1;
}

test "user_exe16 window lifecycle, metrics, focus, and rect geometry" {
    try std.testing.expectEqual(@as(i16, 1024), GetSystemMetrics16(0));
    try std.testing.expectEqual(@as(i16, 768), GetSystemMetrics16(1));

    const hwnd = CreateWindow16("Static", "Hello Win16", 0x10000000, 10, 20, 200, 100, 0, 0, 0, 0);
    try std.testing.expect(hwnd != 0);
    try std.testing.expectEqual(@as(u16, 1), IsWindow16(hwnd));
    try std.testing.expectEqual(@as(u16, 1), IsWindowVisible16(hwnd));

    var buf: [32]u8 = undefined;
    const n = GetWindowText16(hwnd, &buf, 32);
    try std.testing.expectEqualStrings("Hello Win16", buf[0..@intCast(n)]);

    _ = SetFocus16(hwnd);
    try std.testing.expectEqual(hwnd, GetFocus16());

    var r1: core.RECT16 = undefined;
    var r2: core.RECT16 = undefined;
    var ri: core.RECT16 = undefined;
    SetRect16(&r1, 0, 0, 100, 100);
    SetRect16(&r2, 50, 50, 150, 150);
    try std.testing.expectEqual(@as(u16, 1), IntersectRect16(&ri, &r1, &r2));
    try std.testing.expectEqual(@as(i16, 50), ri.left);
    try std.testing.expectEqual(@as(i16, 100), ri.right);

    try std.testing.expectEqual(@as(u16, 1), DestroyWindow16(hwnd));
    try std.testing.expectEqual(@as(u16, 0), IsWindow16(hwnd));
}
