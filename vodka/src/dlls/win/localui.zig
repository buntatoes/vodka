// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch localui.dll (Local Port Monitor UI DLL).
// Implements InitializePrintMonitorUI returning a from-scratch MONITORUI vtable
// managing virtual local printer ports ("FILE:", "LPT1:", "VODKA_PDF:").

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const MONITORUI = extern struct {
    dwMonitorUISize: u32 = @sizeOf(MONITORUI),
    pfnAddPortUI: *const fn (?[*:0]const u16, usize, ?[*:0]const u16, ?*?[*:0]u16) callconv(win_cc) i32,
    pfnConfigurePortUI: *const fn (?[*:0]const u16, usize, ?[*:0]const u16) callconv(win_cc) i32,
    pfnDeletePortUI: *const fn (?[*:0]const u16, usize, ?[*:0]const u16) callconv(win_cc) i32,
};

var g_port_ops_count: u32 = 0;
var g_default_port_w = [_:0]u16{ 'V', 'O', 'D', 'K', 'A', '_', 'P', 'D', 'F', ':' };

fn localAddPortUI(_: ?[*:0]const u16, _: usize, _: ?[*:0]const u16, out_port: ?*?[*:0]u16) callconv(win_cc) i32 {
    g_port_ops_count +%= 1;
    if (out_port) |p| p.* = &g_default_port_w;
    return 1;
}

fn localConfigurePortUI(_: ?[*:0]const u16, _: usize, port_name: ?[*:0]const u16) callconv(win_cc) i32 {
    if (port_name == null or utf16.lenW(port_name) == 0) return 0;
    g_port_ops_count +%= 1;
    return 1;
}

fn localDeletePortUI(_: ?[*:0]const u16, _: usize, port_name: ?[*:0]const u16) callconv(win_cc) i32 {
    if (port_name == null or utf16.lenW(port_name) == 0) return 0;
    g_port_ops_count +%= 1;
    return 1;
}

const g_monitor_ui = MONITORUI{
    .dwMonitorUISize = @sizeOf(MONITORUI),
    .pfnAddPortUI = localAddPortUI,
    .pfnConfigurePortUI = localConfigurePortUI,
    .pfnDeletePortUI = localDeletePortUI,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn InitializePrintMonitorUI() callconv(win_cc) *const MONITORUI {
    return &g_monitor_ui;
}

test "localui InitializePrintMonitorUI port operations" {
    const ui = InitializePrintMonitorUI();
    try std.testing.expectEqual(@as(u32, @sizeOf(MONITORUI)), ui.dwMonitorUISize);
    var out_port: ?[*:0]u16 = null;
    try std.testing.expectEqual(@as(i32, 1), ui.pfnAddPortUI(null, 0, null, &out_port));
    try std.testing.expect(out_port != null);
    try std.testing.expectEqual(@as(i32, 1), ui.pfnConfigurePortUI(null, 0, out_port));
    try std.testing.expectEqual(@as(i32, 1), ui.pfnDeletePortUI(null, 0, out_port));
}
