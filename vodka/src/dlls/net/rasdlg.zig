// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch rasdlg.dll (Remote Access Common Dialog API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn RasEntryDlgA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn RasEntryDlgW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn RasDialDlgA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn RasDialDlgW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn RasPhonebookDlgA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn RasPhonebookDlgW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn RasMonitorDlgA(_: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn RasMonitorDlgW(_: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}
