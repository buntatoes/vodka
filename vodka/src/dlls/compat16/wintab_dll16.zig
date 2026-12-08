// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wintab.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Wintab Digitizer Tablet Interface.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_next_ctx = std.atomic.Value(u32).init(0x7100);
var g_queue_size = std.atomic.Value(u32).init(32);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn WTInfo16(category: u16, index: u16, out: ?*anyopaque) callconv(win_cc) u16 {
    if (category == 1 and index == 2) { // WTI_INTERFACE / IFC_SPECVERSION
        if (out) |p| {
            const v: *align(1) u16 = @ptrCast(p);
            v.* = 0x0101;
        }
        return 2;
    }
    return 0;
}

pub export fn WTOpen16(_: u16, _: ?*const anyopaque, _: u16) callconv(win_cc) u16 {
    return @truncate(g_next_ctx.fetchAdd(1, .monotonic));
}

pub export fn WTClose16(hctx: u16) callconv(win_cc) u16 {
    return if (hctx != 0) 1 else 0;
}

pub export fn WTPacketsGet16(_: u16, _: i16, _: ?*anyopaque) callconv(win_cc) i16 {
    return 0;
}

pub export fn WTPacketsPeek16(_: u16, _: i16, _: ?*anyopaque) callconv(win_cc) i16 {
    return 0;
}

pub export fn WTPacket16(_: u16, _: u16, _: ?*anyopaque) callconv(win_cc) u16 {
    return 0;
}

pub export fn WTEnable16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn WTOverlap16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn WTConfig16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn WTGet16(_: u16, _: ?*anyopaque) callconv(win_cc) u16 {
    return 1;
}

pub export fn WTSet16(_: u16, _: ?*const anyopaque) callconv(win_cc) u16 {
    return 1;
}

pub export fn WTQueuePackets16(_: u16) callconv(win_cc) u32 {
    return 0;
}

pub export fn WTQueueSizeGet16(_: u16) callconv(win_cc) i16 {
    return @intCast(g_queue_size.load(.monotonic));
}

pub export fn WTQueueSizeSet16(_: u16, sz: i16) callconv(win_cc) u16 {
    if (sz <= 0) return 0;
    g_queue_size.store(@intCast(sz), .monotonic);
    return 1;
}

pub export fn WTMgrOpen16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn WTMgrClose16(_: u16) callconv(win_cc) u16 {
    return 1;
}

test "wintab_dll16 context open and queue size" {
    var ver: u16 = 0;
    try std.testing.expectEqual(@as(u16, 2), WTInfo16(1, 2, &ver));
    try std.testing.expectEqual(@as(u16, 0x0101), ver);
    const ctx = WTOpen16(0, null, 1);
    try std.testing.expect(ctx != 0);
    try std.testing.expectEqual(@as(u16, 1), WTQueueSizeSet16(ctx, 64));
    try std.testing.expectEqual(@as(i16, 64), WTQueueSizeGet16(ctx));
    try std.testing.expectEqual(@as(u16, 1), WTClose16(ctx));
}
