// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wintab32.dll (x86_64, i386, aarch64).
// From-scratch Wacom Wintab 1.4 pen tablet context & packet queue APIs.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const WTI_INTERFACE: u32 = 1;
pub const WTI_DEFCONTEXT: u32 = 3;
pub const WTI_DEFSYSCTX: u32 = 4;
pub const WTI_DEVICES: u32 = 100;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn WTInfoA(wCategory: u32, nIndex: u32, lpOutput: ?*anyopaque) callconv(win_cc) u32 {
    switch (wCategory) {
        WTI_INTERFACE => {
            if (nIndex == 1) { // IFC_WINTABID
                const s = "Vodka Wintab 1.4";
                if (lpOutput) |p| {
                    const out: [*]u8 = @ptrCast(p);
                    _ = core.copyAscii(s, out[0 .. s.len + 1]);
                }
                return s.len + 1;
            }
            if (lpOutput) |p| {
                const u: *u16 = @ptrCast(@alignCast(p));
                u.* = 0x0104; // Wintab 1.4
            }
            return 2;
        },
        WTI_DEFCONTEXT, WTI_DEFSYSCTX => {
            if (lpOutput) |p| {
                const ctx: *core.WtLogContextA = @ptrCast(@alignCast(p));
                ctx.* = std.mem.zeroes(core.WtLogContextA);
                _ = core.copyAscii("Vodka Tablet Context", &ctx.lcName);
                ctx.lcInExtX = 32767;
                ctx.lcInExtY = 32767;
                ctx.lcOutExtX = 1920;
                ctx.lcOutExtY = 1080;
                ctx.lcPktRate = 200;
            }
            return @sizeOf(core.WtLogContextA);
        },
        WTI_DEVICES => {
            if (lpOutput) |p| {
                const u: *u32 = @ptrCast(@alignCast(p));
                u.* = 1;
            }
            return 4;
        },
        else => return 0,
    }
}

pub export fn WTInfoW(wCategory: u32, nIndex: u32, lpOutput: ?*anyopaque) callconv(win_cc) u32 {
    if (wCategory == WTI_DEFCONTEXT or wCategory == WTI_DEFSYSCTX) {
        if (lpOutput) |p| {
            const ctx: *core.WtLogContextW = @ptrCast(@alignCast(p));
            ctx.* = std.mem.zeroes(core.WtLogContextW);
            _ = core.copyUtf16("Vodka Tablet Context", &ctx.lcName);
            ctx.lcInExtX = 32767;
            ctx.lcInExtY = 32767;
            ctx.lcOutExtX = 1920;
            ctx.lcOutExtY = 1080;
            ctx.lcPktRate = 200;
        }
        return @sizeOf(core.WtLogContextW);
    }
    if (wCategory == WTI_INTERFACE and nIndex == 1) {
        const s = "Vodka Wintab 1.4";
        if (lpOutput) |p| {
            const out: [*]u16 = @ptrCast(@alignCast(p));
            _ = core.copyUtf16(s, out[0 .. s.len + 1]);
        }
        return (s.len + 1) * 2;
    }
    return WTInfoA(wCategory, nIndex, lpOutput);
}

pub export fn WTOpenA(_: usize, lpLogCtx: ?*const core.WtLogContextA, fEnable: i32) callconv(win_cc) usize {
    return core.wtOpenContext(lpLogCtx, fEnable);
}

pub export fn WTOpenW(_: usize, _: ?*const core.WtLogContextW, fEnable: i32) callconv(win_cc) usize {
    return core.wtOpenContext(null, fEnable);
}

pub export fn WTClose(hCtx: usize) callconv(win_cc) i32 {
    return core.wtCloseContext(hCtx);
}

pub export fn WTPacketsGet(hCtx: usize, cMaxPkts: i32, lpPkts: ?[*]core.WtPacket) callconv(win_cc) i32 {
    return core.wtPopPackets(hCtx, cMaxPkts, lpPkts, true);
}

pub export fn WTPacketsPeek(hCtx: usize, cMaxPkts: i32, lpPkts: ?[*]core.WtPacket) callconv(win_cc) i32 {
    return core.wtPopPackets(hCtx, cMaxPkts, lpPkts, false);
}

pub export fn WTPacket(hCtx: usize, _: u32, lpPkt: ?*core.WtPacket) callconv(win_cc) i32 {
    const out = lpPkt orelse return 0;
    var tmp: [1]core.WtPacket = undefined;
    if (core.wtPopPackets(hCtx, 1, &tmp, true) == 1) {
        out.* = tmp[0];
        return 1;
    }
    return 0;
}

pub export fn WTEnable(hCtx: usize, fEnable: i32) callconv(win_cc) i32 {
    return core.wtEnableContext(hCtx, fEnable);
}

pub export fn WTOverlap(hCtx: usize, _: i32) callconv(win_cc) i32 {
    return if (hCtx != 0) 1 else 0;
}

pub export fn WTConfig(hCtx: usize, _: usize) callconv(win_cc) i32 {
    return if (hCtx != 0) 1 else 0;
}

pub export fn WTGetA(hCtx: usize, lpLogCtx: ?*core.WtLogContextA) callconv(win_cc) i32 {
    if (hCtx == 0) return 0;
    const out = lpLogCtx orelse return 0;
    _ = WTInfoA(WTI_DEFCONTEXT, 0, out);
    return 1;
}

pub export fn WTGetW(hCtx: usize, lpLogCtx: ?*core.WtLogContextW) callconv(win_cc) i32 {
    if (hCtx == 0) return 0;
    const out = lpLogCtx orelse return 0;
    _ = WTInfoW(WTI_DEFCONTEXT, 0, out);
    return 1;
}

pub export fn WTSetA(hCtx: usize, lpLogCtx: ?*const core.WtLogContextA) callconv(win_cc) i32 {
    return if (hCtx != 0 and lpLogCtx != null) 1 else 0;
}

pub export fn WTSetW(hCtx: usize, lpLogCtx: ?*const core.WtLogContextW) callconv(win_cc) i32 {
    return if (hCtx != 0 and lpLogCtx != null) 1 else 0;
}

pub export fn WTQueueSizeGet(hCtx: usize) callconv(win_cc) i32 {
    return if (hCtx != 0) 32 else 0;
}

pub export fn WTQueueSizeSet(hCtx: usize, nPkts: i32) callconv(win_cc) i32 {
    return if (hCtx != 0 and nPkts > 0 and nPkts <= 128) 1 else 0;
}

test "Vodka PE wintab32 context open, packet push/pop, and close" {
    var ctx: core.WtLogContextA = undefined;
    try std.testing.expectEqual(@as(u32, @sizeOf(core.WtLogContextA)), WTInfoA(WTI_DEFCONTEXT, 0, &ctx));
    const h = WTOpenA(0, &ctx, 1);
    try std.testing.expect(h != 0);

    var pkt = std.mem.zeroes(core.WtPacket);
    pkt.pkX = 4096;
    pkt.pkY = 2048;
    pkt.pkNormalPressure = 512;
    try std.testing.expect(core.wtPushPacket(h, pkt));

    var out: [4]core.WtPacket = undefined;
    try std.testing.expectEqual(@as(i32, 1), WTPacketsGet(h, 4, &out));
    try std.testing.expectEqual(@as(i32, 4096), out[0].pkX);
    try std.testing.expectEqual(@as(u32, 512), out[0].pkNormalPressure);
    try std.testing.expectEqual(@as(i32, 1), WTClose(h));
}
