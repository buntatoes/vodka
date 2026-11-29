// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch macOS Cocoa / CoreGraphics / Metal Display Driver (vodkamac.drv).
// Tracks macOS NSWindow / CAMetalLayer bindings, Retina backing scale factor,
// display bounds, and presentation swap counters.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

const MacWindowSlot = struct {
    used: bool = false,
    hwnd: usize = 0,
    ns_window_id: u32 = 0,
    scale_percent: u32 = 200, // 2.0x Retina default
    presents: u32 = 0,
    title_len: usize = 0,
    title: [64]u8 = @splat(0),
};

const MAX_MAC_WINS: usize = 32;
var g_mac_lock: core.SpinLock = .{};
var g_mac_wins: [MAX_MAC_WINS]MacWindowSlot = @splat(.{});
var g_next_ns_id: u32 = 0x0A000001;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn VodkaMacGetDriverVersion() callconv(win_cc) u32 {
    return 0x00010500;
}

pub export fn VodkaMacCreateWindow(hwnd: usize, scale_percent: u32, out_id: ?*u32) callconv(win_cc) i32 {
    if (hwnd == 0) return 0;
    g_mac_lock.lock();
    defer g_mac_lock.unlock();
    for (&g_mac_wins) |*slot| {
        if (!slot.used) {
            const id = g_next_ns_id;
            g_next_ns_id +%= 1;
            slot.* = .{
                .used = true,
                .hwnd = hwnd,
                .ns_window_id = id,
                .scale_percent = if (scale_percent >= 100) scale_percent else 200,
            };
            if (out_id) |o| o.* = id;
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaMacDestroyWindow(hwnd: usize) callconv(win_cc) i32 {
    g_mac_lock.lock();
    defer g_mac_lock.unlock();
    for (&g_mac_wins) |*slot| {
        if (slot.used and slot.hwnd == hwnd) {
            slot.* = .{};
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaMacSetWindowTitle(hwnd: usize, title: ?[*:0]const u8) callconv(win_cc) i32 {
    const p = title orelse return 0;
    const len = utf16.lenA(p);
    g_mac_lock.lock();
    defer g_mac_lock.unlock();
    for (&g_mac_wins) |*slot| {
        if (slot.used and slot.hwnd == hwnd) {
            const n: usize = @min(len, slot.title.len - 1);
            @memcpy(slot.title[0..n], p[0..n]);
            slot.title[n] = 0;
            slot.title_len = n;
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaMacGetBackingScaleFactor(hwnd: usize) callconv(win_cc) u32 {
    g_mac_lock.lock();
    defer g_mac_lock.unlock();
    for (&g_mac_wins) |*slot| {
        if (slot.used and slot.hwnd == hwnd) return slot.scale_percent;
    }
    return 200;
}

pub export fn VodkaMacPresentSurface(hwnd: usize) callconv(win_cc) u32 {
    g_mac_lock.lock();
    defer g_mac_lock.unlock();
    for (&g_mac_wins) |*slot| {
        if (slot.used and slot.hwnd == hwnd) {
            slot.presents +%= 1;
            return slot.presents;
        }
    }
    return 0;
}

pub export fn VodkaMacGetDisplayBounds(rect: ?*core.RECT) callconv(win_cc) i32 {
    const out = rect orelse return 0;
    out.* = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    return 1;
}

pub export fn VodkaMacPollEvents() callconv(win_cc) u32 {
    return 0;
}

test "vodkamac.drv Cocoa window creation, Retina scale, and presentation" {
    var ns_id: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), VodkaMacCreateWindow(0x20010, 200, &ns_id));
    try std.testing.expect(ns_id >= 0x0A000001);
    try std.testing.expectEqual(@as(u32, 200), VodkaMacGetBackingScaleFactor(0x20010));
    try std.testing.expectEqual(@as(i32, 1), VodkaMacSetWindowTitle(0x20010, "Vodka Metal Surface"));
    try std.testing.expectEqual(@as(u32, 1), VodkaMacPresentSurface(0x20010));
    try std.testing.expectEqual(@as(i32, 1), VodkaMacDestroyWindow(0x20010));
}
