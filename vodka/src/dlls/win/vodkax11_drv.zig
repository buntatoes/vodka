// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch X11 / Wayland Display & Windowing Driver (vodkax11.drv).
// Bridges Win32 HWNDs and GDI surfaces to X11/Wayland compositor windows,
// display modes, presentation counters, and clipboard synchronization.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const X11WindowRecord = extern struct {
    hwnd: usize = 0,
    xid: u32 = 0,
    width: i32 = 0,
    height: i32 = 0,
    present_count: u32 = 0,
    mapped: u8 = 0,
};

const MAX_X11_WINS: usize = 32;
var g_x11_lock: core.SpinLock = .{};
var g_x11_wins: [MAX_X11_WINS]X11WindowRecord = @splat(.{});
var g_next_xid: u32 = 0x04000001;
var g_clip_serial: u32 = 0;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn VodkaX11GetDriverVersion() callconv(win_cc) u32 {
    return 0x00010500; // 1.5.0
}

pub export fn VodkaX11CreateWindow(hwnd: usize, width: i32, height: i32, out_xid: ?*u32) callconv(win_cc) i32 {
    if (hwnd == 0) return 0;
    g_x11_lock.lock();
    defer g_x11_lock.unlock();
    for (&g_x11_wins) |*slot| {
        if (slot.hwnd == 0) {
            const xid = g_next_xid;
            g_next_xid +%= 1;
            slot.* = .{
                .hwnd = hwnd,
                .xid = xid,
                .width = @max(1, width),
                .height = @max(1, height),
                .present_count = 0,
                .mapped = 1,
            };
            if (out_xid) |ox| ox.* = xid;
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaX11DestroyWindow(hwnd: usize) callconv(win_cc) i32 {
    g_x11_lock.lock();
    defer g_x11_lock.unlock();
    for (&g_x11_wins) |*slot| {
        if (slot.hwnd == hwnd) {
            slot.* = .{};
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaX11SetWindowRect(hwnd: usize, rect: ?*const core.RECT) callconv(win_cc) i32 {
    const r = rect orelse return 0;
    g_x11_lock.lock();
    defer g_x11_lock.unlock();
    for (&g_x11_wins) |*slot| {
        if (slot.hwnd == hwnd) {
            slot.width = @max(1, r.right - r.left);
            slot.height = @max(1, r.bottom - r.top);
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaX11PresentSurface(hwnd: usize, _: usize) callconv(win_cc) u32 {
    g_x11_lock.lock();
    defer g_x11_lock.unlock();
    for (&g_x11_wins) |*slot| {
        if (slot.hwnd == hwnd) {
            slot.present_count +%= 1;
            return slot.present_count;
        }
    }
    return 0;
}

pub export fn VodkaX11GetDisplayMode(mode_num: u32, dm: ?*core.DEVMODEA) callconv(win_cc) i32 {
    return core.enumDisplaySettingsA(mode_num, dm);
}

pub export fn VodkaX11GetMonitorRect(rect: ?*core.RECT) callconv(win_cc) i32 {
    const out = rect orelse return 0;
    out.* = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    return 1;
}

pub export fn VodkaX11ProcessEvents() callconv(win_cc) u32 {
    return 0;
}

pub export fn VodkaX11SyncClipboard() callconv(win_cc) u32 {
    g_x11_lock.lock();
    defer g_x11_lock.unlock();
    g_clip_serial +%= 1;
    return g_clip_serial;
}

test "vodkax11.drv window lifecycle, presentation, and display mode query" {
    var xid: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), VodkaX11CreateWindow(0x10010, 1280, 720, &xid));
    try std.testing.expect(xid >= 0x04000001);
    try std.testing.expectEqual(@as(u32, 1), VodkaX11PresentSurface(0x10010, 0));
    try std.testing.expectEqual(@as(u32, 2), VodkaX11PresentSurface(0x10010, 0));

    var dm = core.DEVMODEA{};
    try std.testing.expectEqual(@as(i32, 1), VodkaX11GetDisplayMode(0, &dm));
    try std.testing.expectEqual(@as(u32, 1920), dm.dmPelsWidth);
    try std.testing.expectEqual(@as(i32, 1), VodkaX11DestroyWindow(0x10010));
}
