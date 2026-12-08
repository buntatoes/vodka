// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ver.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Version Information Library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GetFileResourceSize16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, out_off: ?*u32) callconv(win_cc) u32 {
    if (out_off) |o| o.* = 0;
    return 0;
}

pub export fn GetFileResource16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn GetFileVersionInfoSize16(_: ?[*:0]const u8, out_handle: ?*u32) callconv(win_cc) u32 {
    if (out_handle) |h| h.* = 0;
    return 0;
}

pub export fn GetFileVersionInfo16(_: ?[*:0]const u8, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn VerFindFile16(_: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, cur_dir: ?[*]u8, cur_len: ?*u16, dst_dir: ?[*]u8, dst_len: ?*u16) callconv(win_cc) u32 {
    if (cur_dir != null and cur_len != null and cur_len.?.* > 0) {
        cur_len.?.* = core.copyCString(cur_dir.?[0..cur_len.?.*], "C:\\WINDOWS\\SYSTEM");
    }
    if (dst_dir != null and dst_len != null and dst_len.?.* > 0) {
        dst_len.?.* = core.copyCString(dst_dir.?[0..dst_len.?.*], "C:\\WINDOWS\\SYSTEM");
    }
    return 0;
}

pub export fn VerInstallFile16(_: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*]u8, _: ?*u16) callconv(win_cc) u32 {
    return 0;
}

pub export fn VerLanguageName16(lang: u16, buf: ?[*]u8, size: u16) callconv(win_cc) u32 {
    const dst = buf orelse return 0;
    if (size == 0) return 0;
    const name: []const u8 = switch (lang) {
        0x0409 => "English (United States)",
        0x0809 => "English (United Kingdom)",
        0x0407 => "German (Germany)",
        0x040C => "French (France)",
        0x0411 => "Japanese",
        else => "Language Neutral",
    };
    return core.copyCString(dst[0..size], name);
}

pub export fn VerQueryValue16(_: u32, _: ?[*:0]const u8, out_buf: ?*u32, out_len: ?*u16) callconv(win_cc) u32 {
    if (out_buf) |b| b.* = 0;
    if (out_len) |l| l.* = 0;
    return 0;
}

test "ver_dll16 VerLanguageName16" {
    var buf: [64]u8 = undefined;
    const n = VerLanguageName16(0x0409, &buf, 64);
    try std.testing.expectEqualStrings("English (United States)", buf[0..n]);
}
