// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win16 Input Method Manager (imm.dll16) for Vodka.
// Maintains per-window IME contexts with open state and conversion/sentence modes.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const MAX_CONTEXTS = 32;
const HIMC_BASE: u32 = 0x1601;

const ImeContext16 = struct {
    in_use: bool = false,
    hwnd: u16 = 0,
    himc: u32 = 0,
    ref_count: u32 = 0,
    open: bool = false,
    conversion: u32 = 0,
    sentence: u32 = 0,
};

var g_contexts: [MAX_CONTEXTS]ImeContext16 = @splat(.{});

fn findByHimc(himc: u32) ?*ImeContext16 {
    if (himc == 0) return null;
    for (&g_contexts) |*ctx| {
        if (ctx.in_use and ctx.himc == himc) return ctx;
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn ImmGetContext16(hwnd: u16) callconv(abi.win_cc) u32 {
    if (hwnd == 0) return 0;
    for (&g_contexts) |*ctx| {
        if (ctx.in_use and ctx.hwnd == hwnd) {
            ctx.ref_count += 1;
            return ctx.himc;
        }
    }
    for (&g_contexts, 0..) |*ctx, idx| {
        if (!ctx.in_use) {
            ctx.* = .{
                .in_use = true,
                .hwnd = hwnd,
                .himc = HIMC_BASE + @as(u32, @intCast(idx)),
                .ref_count = 1,
                .open = false,
                .conversion = 0,
                .sentence = 0,
            };
            return ctx.himc;
        }
    }
    return 0;
}

pub export fn ImmReleaseContext16(hwnd: u16, himc: u32) callconv(abi.win_cc) abi.DllBool {
    const ctx = findByHimc(himc) orelse return abi.dllFalse();
    if (ctx.hwnd != hwnd) return abi.dllFalse();
    if (ctx.ref_count > 0) ctx.ref_count -= 1;
    return abi.dllTrue();
}

pub export fn ImmGetOpenStatus16(himc: u32) callconv(abi.win_cc) abi.DllBool {
    const ctx = findByHimc(himc) orelse return abi.dllFalse();
    return if (ctx.open) abi.dllTrue() else abi.dllFalse();
}

pub export fn ImmSetOpenStatus16(himc: u32, fOpen: abi.DllBool) callconv(abi.win_cc) abi.DllBool {
    const ctx = findByHimc(himc) orelse return abi.dllFalse();
    ctx.open = (fOpen != abi.dllFalse());
    return abi.dllTrue();
}

pub export fn ImmGetConversionStatus16(
    himc: u32,
    lpdwConversion: ?*u32,
    lpdwSentence: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    const ctx = findByHimc(himc) orelse return abi.dllFalse();
    if (lpdwConversion) |p| p.* = ctx.conversion;
    if (lpdwSentence) |p| p.* = ctx.sentence;
    return abi.dllTrue();
}

pub export fn ImmSetConversionStatus16(
    himc: u32,
    dwConversion: u32,
    dwSentence: u32,
) callconv(abi.win_cc) abi.DllBool {
    const ctx = findByHimc(himc) orelse return abi.dllFalse();
    ctx.conversion = dwConversion;
    ctx.sentence = dwSentence;
    return abi.dllTrue();
}

test "imm_dll16 context lifecycle, open status, and conversion modes" {
    const hwnd: u16 = 0x0402;
    const himc = ImmGetContext16(hwnd);
    try std.testing.expect(himc != 0);
    try std.testing.expectEqual(himc, ImmGetContext16(hwnd));

    try std.testing.expectEqual(abi.dllFalse(), ImmGetOpenStatus16(himc));
    try std.testing.expectEqual(abi.dllTrue(), ImmSetOpenStatus16(himc, abi.dllTrue()));
    try std.testing.expectEqual(abi.dllTrue(), ImmGetOpenStatus16(himc));

    try std.testing.expectEqual(abi.dllTrue(), ImmSetConversionStatus16(himc, 0x0009, 0x0004));
    var conv: u32 = 0;
    var sent: u32 = 0;
    try std.testing.expectEqual(abi.dllTrue(), ImmGetConversionStatus16(himc, &conv, &sent));
    try std.testing.expectEqual(@as(u32, 0x0009), conv);
    try std.testing.expectEqual(@as(u32, 0x0004), sent);

    try std.testing.expectEqual(abi.dllTrue(), ImmReleaseContext16(hwnd, himc));
    try std.testing.expectEqual(abi.dllFalse(), ImmGetOpenStatus16(0));
}
