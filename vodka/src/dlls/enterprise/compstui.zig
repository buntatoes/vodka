// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE compstui.dll (x86_64, i386, aarch64).
// From-scratch Common Property Sheet UI (CPSUI) for printer/device drivers.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

const UserDataSlot = struct {
    hwnd: usize = 0,
    data: usize = 0,
};

var g_cpsui_lock = ec.SpinLock{};
var g_cpsui_slots: [16]UserDataSlot = @splat(.{});

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn CommonPropertySheetUIA(_: usize, _: ?*anyopaque, _: isize, result: ?*u32) callconv(win_cc) i32 {
    if (result) |r| r.* = 1; // CPSUI_OK
    return 1;
}

pub export fn CommonPropertySheetUIW(_: usize, _: ?*anyopaque, _: isize, result: ?*u32) callconv(win_cc) i32 {
    if (result) |r| r.* = 1;
    return 1;
}

pub export fn SetCPSUIUserData(hdlg: usize, data: usize) callconv(win_cc) DllBool {
    if (hdlg == 0) return ec.dllFalse();
    g_cpsui_lock.lock();
    defer g_cpsui_lock.unlock();
    for (0..g_cpsui_slots.len) |i| {
        if (g_cpsui_slots[i].hwnd == hdlg) {
            g_cpsui_slots[i].data = data;
            return ec.dllTrue();
        }
    }
    for (0..g_cpsui_slots.len) |i| {
        if (g_cpsui_slots[i].hwnd == 0) {
            g_cpsui_slots[i] = .{ .hwnd = hdlg, .data = data };
            return ec.dllTrue();
        }
    }
    return ec.dllFalse();
}

pub export fn GetCPSUIUserData(hdlg: usize) callconv(win_cc) usize {
    if (hdlg == 0) return 0;
    g_cpsui_lock.lock();
    defer g_cpsui_lock.unlock();
    for (g_cpsui_slots) |slot| {
        if (slot.hwnd == hdlg) return slot.data;
    }
    return 0;
}

test "compstui SetCPSUIUserData / GetCPSUIUserData roundtrip" {
    try std.testing.expectEqual(ec.dllTrue(), SetCPSUIUserData(0x1001, 0xCAFE));
    try std.testing.expectEqual(@as(usize, 0xCAFE), GetCPSUIUserData(0x1001));
}
