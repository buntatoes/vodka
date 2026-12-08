// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch imm32.dll (Input Method Manager).
// Implements HIMC input contexts, composition string storage, conversion/open status,
// and composition/candidate window placement backed by win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn ImmCreateContext() callconv(win_cc) usize {
    return core.immCreateContext();
}

pub export fn ImmDestroyContext(himc: usize) callconv(win_cc) i32 {
    return core.immDestroyContext(himc);
}

pub export fn ImmGetContext(hwnd: usize) callconv(win_cc) usize {
    return core.immGetContext(hwnd);
}

pub export fn ImmReleaseContext(_: usize, _: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn ImmAssociateContext(hwnd: usize, himc: usize) callconv(win_cc) usize {
    return core.immAssociateContext(hwnd, himc);
}

pub export fn ImmAssociateContextEx(hwnd: usize, himc: usize, _: u32) callconv(win_cc) i32 {
    _ = core.immAssociateContext(hwnd, himc);
    return 1;
}

pub export fn ImmGetOpenStatus(himc: usize) callconv(win_cc) i32 {
    return core.immGetOpenStatus(himc);
}

pub export fn ImmSetOpenStatus(himc: usize, open: i32) callconv(win_cc) i32 {
    return core.immSetOpenStatus(himc, open);
}

pub export fn ImmGetConversionStatus(himc: usize, conv: ?*u32, sent: ?*u32) callconv(win_cc) i32 {
    return core.immGetConversionStatus(himc, conv, sent);
}

pub export fn ImmSetConversionStatus(himc: usize, conv: u32, sent: u32) callconv(win_cc) i32 {
    return core.immSetConversionStatus(himc, conv, sent);
}

pub export fn ImmGetCompositionStringA(himc: usize, index: u32, buf: ?*anyopaque, buf_len: u32) callconv(win_cc) i32 {
    return core.immGetCompositionStringA(himc, index, buf, buf_len);
}

pub export fn ImmGetCompositionStringW(himc: usize, index: u32, buf: ?*anyopaque, buf_len: u32) callconv(win_cc) i32 {
    return core.immGetCompositionStringW(himc, index, buf, buf_len);
}

pub export fn ImmSetCompositionStringA(himc: usize, _: u32, comp: ?[*]const u8, comp_len: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    const src = comp orelse return 0;
    var wbuf: [128]u16 = @splat(0);
    const n: usize = @min(@as(usize, comp_len), wbuf.len - 1);
    for (0..n) |i| wbuf[i] = src[i];
    return core.immSetCompositionStringW(himc, &wbuf, @intCast(n * 2));
}

pub export fn ImmSetCompositionStringW(himc: usize, _: u32, comp: ?[*]const u16, comp_len: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return core.immSetCompositionStringW(himc, comp, comp_len);
}

pub export fn ImmSetCompositionWindow(himc: usize, form: ?*const core.COMPOSITIONFORM) callconv(win_cc) i32 {
    return core.immSetCompositionWindow(himc, form);
}

pub export fn ImmGetCompositionWindow(himc: usize, form: ?*core.COMPOSITIONFORM) callconv(win_cc) i32 {
    return core.immGetCompositionWindow(himc, form);
}

pub export fn ImmSetCandidateWindow(himc: usize, form: ?*const core.CANDIDATEFORM) callconv(win_cc) i32 {
    return core.immSetCandidateWindow(himc, form);
}

pub export fn ImmGetCandidateWindow(himc: usize, _: u32, form: ?*core.CANDIDATEFORM) callconv(win_cc) i32 {
    return core.immGetCandidateWindow(himc, form);
}

pub export fn ImmNotifyIME(himc: usize, action: u32, _: u32, _: u32) callconv(win_cc) i32 {
    const NI_COMPOSITIONSTR: u32 = 0x0015;
    if (action == NI_COMPOSITIONSTR) {
        return core.immSetCompositionStringW(himc, null, 0);
    }
    return 1;
}

pub export fn ImmDisableIME(_: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn ImmIsIME(_: usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn ImmGetDefaultIMEWnd(hwnd: usize) callconv(win_cc) usize {
    return hwnd;
}

test "imm32 context lifecycle, composition string A/W, and window forms" {
    const imc = ImmCreateContext();
    defer _ = ImmDestroyContext(imc);
    try std.testing.expect(imc != 0);

    try std.testing.expectEqual(@as(i32, 1), ImmSetOpenStatus(imc, 1));
    try std.testing.expectEqual(@as(i32, 1), ImmGetOpenStatus(imc));
    try std.testing.expectEqual(@as(i32, 1), ImmSetConversionStatus(imc, 0x01, 0x08));

    var conv: u32 = 0;
    var sent: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), ImmGetConversionStatus(imc, &conv, &sent));
    try std.testing.expectEqual(@as(u32, 0x01), conv);
    try std.testing.expectEqual(@as(u32, 0x08), sent);

    try std.testing.expectEqual(@as(i32, 1), ImmSetCompositionStringA(imc, 1, "nihongo", 7, null, 0));
    var out: [16]u8 = @splat(0);
    const n = ImmGetCompositionStringA(imc, 0x0008, &out, 16);
    try std.testing.expectEqual(@as(i32, 7), n);
    try std.testing.expectEqualStrings("nihongo", out[0..7]);

    var cf = core.COMPOSITIONFORM{ .dwStyle = 2, .ptCurrentPos = .{ .x = 42, .y = 84 } };
    try std.testing.expectEqual(@as(i32, 1), ImmSetCompositionWindow(imc, &cf));
    var cf_out = core.COMPOSITIONFORM{};
    try std.testing.expectEqual(@as(i32, 1), ImmGetCompositionWindow(imc, &cf_out));
    try std.testing.expectEqual(@as(i32, 42), cf_out.ptCurrentPos.x);
}
