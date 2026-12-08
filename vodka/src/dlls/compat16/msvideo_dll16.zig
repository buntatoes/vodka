// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msvideo.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Video for Windows (DrawDib & Installable Compression Manager).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_next_hdd = std.atomic.Value(u32).init(0x6100);
var g_next_hic = std.atomic.Value(u32).init(0x6200);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VIDEO_LibMain(_: u32, _: u16, _: u16, _: u16, _: u32, _: u16) callconv(win_cc) u32 {
    return 1;
}

pub export fn VideoForWindowsVersion() callconv(win_cc) u32 {
    return 0x010A07C6; // VfW 1.1e
}

pub export fn DrawDibOpen16() callconv(win_cc) u16 {
    return @truncate(g_next_hdd.fetchAdd(1, .monotonic));
}

pub export fn DrawDibClose16(hdd: u16) callconv(win_cc) u16 {
    return if (hdd != 0) 1 else 0;
}

pub export fn DrawDibBegin16(hdd: u16, _: u16, _: i16, _: i16, _: ?*const anyopaque, _: i16, _: i16, _: u16) callconv(win_cc) u16 {
    return if (hdd != 0) 1 else 0;
}

pub export fn DrawDibEnd16(hdd: u16) callconv(win_cc) u16 {
    return if (hdd != 0) 1 else 0;
}

pub export fn DrawDibDraw16(hdd: u16, _: u16, _: i16, _: i16, _: i16, _: i16, _: ?*const anyopaque, _: ?*const anyopaque, _: i16, _: i16, _: i16, _: i16, _: u16) callconv(win_cc) u16 {
    return if (hdd != 0) 1 else 0;
}

pub export fn DrawDibGetPalette16(_: u16) callconv(win_cc) u16 {
    return 0;
}

pub export fn DrawDibSetPalette16(_: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn DrawDibRealize16(_: u16, _: u16, _: u16) callconv(win_cc) u16 {
    return 0;
}

pub export fn DrawDibProfileDisplay16(_: ?*const anyopaque) callconv(win_cc) u16 {
    return 0x001F;
}

pub export fn DrawDibStart16(_: u16, _: u32) callconv(win_cc) u16 {
    return 1;
}

pub export fn DrawDibStop16(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn ICOpen16(_: u32, _: u32, _: u16) callconv(win_cc) u16 {
    return @truncate(g_next_hic.fetchAdd(1, .monotonic));
}

pub export fn ICClose16(hic: u16) callconv(win_cc) u32 {
    return if (hic != 0) 0 else 1;
}

pub export fn ICSendMessage16(_: u16, _: u16, _: u32, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn ICInfo16(_: u32, _: u32, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn ICGetInfo16(_: u16, _: u32, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn ICLocate16(_: u32, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: u16) callconv(win_cc) u16 {
    return 0;
}

test "msvideo_dll16 version and DrawDib/IC lifecycle" {
    try std.testing.expectEqual(@as(u32, 0x010A07C6), VideoForWindowsVersion());
    const hdd = DrawDibOpen16();
    try std.testing.expect(hdd != 0);
    try std.testing.expectEqual(@as(u16, 1), DrawDibClose16(hdd));
}
