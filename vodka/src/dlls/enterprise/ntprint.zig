// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ntprint.dll (x86_64, i386, aarch64).
// From-scratch Printer Setup Monitor Enumeration library.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

const g_monitors = [_][]const u8{
    "Local Port",
    "Standard TCP/IP Port",
};

const MONITOR_HANDLE_BASE: usize = 0x97100001;
var g_mon_lock = ec.SpinLock{};
var g_mon_used: [8]bool = @splat(false);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn PSetupCreateMonitorInfo(_: usize, _: ?[*:0]const u16) callconv(win_cc) usize {
    g_mon_lock.lock();
    defer g_mon_lock.unlock();
    for (0..g_mon_used.len) |i| {
        if (!g_mon_used[i]) {
            g_mon_used[i] = true;
            return MONITOR_HANDLE_BASE + i;
        }
    }
    return 0;
}

pub export fn PSetupDestroyMonitorInfo(h: usize) callconv(win_cc) void {
    if (h < MONITOR_HANDLE_BASE) return;
    const idx = h - MONITOR_HANDLE_BASE;
    if (idx >= g_mon_used.len) return;
    g_mon_lock.lock();
    defer g_mon_lock.unlock();
    g_mon_used[idx] = false;
}

pub export fn PSetupEnumMonitor(h: usize, index: u32, name_buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) DllBool {
    if (h < MONITOR_HANDLE_BASE) return ec.dllFalse();
    const slot = h - MONITOR_HANDLE_BASE;
    if (slot >= g_mon_used.len or !g_mon_used[slot]) return ec.dllFalse();
    if (index >= g_monitors.len) return ec.dllFalse();

    const mon = g_monitors[index];
    const needed: u32 = @intCast(mon.len + 1);
    const cch = pcch orelse return ec.dllFalse();
    if (name_buf == null or cch.* < needed) {
        cch.* = needed;
        return ec.dllFalse();
    }
    _ = ec.copyWStringFromAscii(name_buf.?[0..cch.*], mon);
    cch.* = needed;
    return ec.dllTrue();
}

test "ntprint monitor info creation and enumeration" {
    const h = PSetupCreateMonitorInfo(0, null);
    try std.testing.expect(h != 0);
    var buf: [64]u16 = undefined;
    var cch: u32 = 64;
    try std.testing.expectEqual(ec.dllTrue(), PSetupEnumMonitor(h, 0, &buf, &cch));
    try std.testing.expectEqual(ec.dllFalse(), PSetupEnumMonitor(h, 5, &buf, &cch));
    PSetupDestroyMonitorInfo(h);
}
