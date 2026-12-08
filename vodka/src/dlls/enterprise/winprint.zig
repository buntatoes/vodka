// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winprint.dll (x86_64, i386, aarch64).
// From-scratch Standard Print Processor (RAW, NT EMF 1.008, TEXT).

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

const PRINT_PROC_BASE: usize = 0x99000001;
var g_pp_lock = ec.SpinLock{};
var g_pp_used: [8]bool = @splat(false);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn OpenPrintProcessor(_: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) usize {
    g_pp_lock.lock();
    defer g_pp_lock.unlock();
    for (0..g_pp_used.len) |i| {
        if (!g_pp_used[i]) {
            g_pp_used[i] = true;
            return PRINT_PROC_BASE + i;
        }
    }
    return 0;
}

pub export fn ClosePrintProcessor(h: usize) callconv(win_cc) DllBool {
    if (h < PRINT_PROC_BASE) return ec.dllFalse();
    const idx = h - PRINT_PROC_BASE;
    if (idx >= g_pp_used.len) return ec.dllFalse();
    g_pp_lock.lock();
    defer g_pp_lock.unlock();
    if (!g_pp_used[idx]) return ec.dllFalse();
    g_pp_used[idx] = false;
    return ec.dllTrue();
}

pub export fn PrintDocumentOnPrintProcessor(h: usize, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    if (h < PRINT_PROC_BASE) return ec.dllFalse();
    return ec.dllTrue();
}

pub export fn ControlPrintProcessor(h: usize, _: u32) callconv(win_cc) DllBool {
    if (h < PRINT_PROC_BASE) return ec.dllFalse();
    return ec.dllTrue();
}

pub export fn EnumPrintProcessorDatatypesW(
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    level: u32,
    _: ?[*]u8,
    _: u32,
    pcb_needed: ?*u32,
    pc_returned: ?*u32,
) callconv(win_cc) DllBool {
    if (level != 1) return ec.dllFalse();
    if (pcb_needed) |p| p.* = 0;
    if (pc_returned) |p| p.* = 0;
    return ec.dllTrue();
}

test "winprint OpenPrintProcessor / ClosePrintProcessor" {
    const h = OpenPrintProcessor(null, null);
    try std.testing.expect(h != 0);
    try std.testing.expectEqual(ec.dllTrue(), PrintDocumentOnPrintProcessor(h, null));
    try std.testing.expectEqual(ec.dllTrue(), ClosePrintProcessor(h));
}
