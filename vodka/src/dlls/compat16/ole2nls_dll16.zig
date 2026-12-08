// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ole2nls.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit OLE National Language Support (LCID, LangID, CompareString,
// LCMapString, GetLocaleInfo, and GetStringType).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GetUserDefaultLCID16() callconv(win_cc) u32 {
    return 0x0409; // en-US
}

pub export fn GetSystemDefaultLCID16() callconv(win_cc) u32 {
    return 0x0409;
}

pub export fn GetUserDefaultLangID16() callconv(win_cc) u16 {
    return 0x0409;
}

pub export fn GetSystemDefaultLangID16() callconv(win_cc) u16 {
    return 0x0409;
}

pub export fn GetLocaleInfo16(_: u32, lctype: u32, buf: ?[*]u8, len: i16) callconv(win_cc) i32 {
    const val: []const u8 = switch (lctype & 0xFFFF) {
        0x0001 => "0409", // LOCALE_ILANGUAGE
        0x0002 => "English (United States)", // LOCALE_SLANGUAGE
        0x0003 => "ENU", // LOCALE_SABBREVLANGNAME
        0x000E => ".", // LOCALE_SDECIMAL
        0x000F => ",", // LOCALE_STHOUSAND
        0x0014 => "$", // LOCALE_SCURRENCY
        0x001F => "M/d/yyyy", // LOCALE_SSHORTDATE
        0x1004 => "1252", // LOCALE_IDEFAULTANSICODEPAGE
        else => "",
    };
    if (buf == null or len <= 0) return @intCast(val.len + 1);
    return @intCast(core.copyCString(buf.?[0..@intCast(len)], val) + 1);
}

pub export fn CompareString16(_: u32, flags: u32, s1: ?[*]const u8, c1: i16, s2: ?[*]const u8, c2: i16) callconv(win_cc) i16 {
    if (s1 == null or s2 == null) return 0;
    const slice1 = if (c1 < 0) std.mem.span(@as([*:0]const u8, @ptrCast(s1.?))) else s1.?[0..@intCast(c1)];
    const slice2 = if (c2 < 0) std.mem.span(@as([*:0]const u8, @ptrCast(s2.?))) else s2.?[0..@intCast(c2)];
    const nocase = (flags & 1) != 0;
    const min_len = @min(slice1.len, slice2.len);
    for (0..min_len) |i| {
        const a = if (nocase) std.ascii.toLower(slice1[i]) else slice1[i];
        const b = if (nocase) std.ascii.toLower(slice2[i]) else slice2[i];
        if (a < b) return 1; // CSTR_LESS_THAN
        if (a > b) return 3; // CSTR_GREATER_THAN
    }
    if (slice1.len < slice2.len) return 1;
    if (slice1.len > slice2.len) return 3;
    return 2; // CSTR_EQUAL
}

pub export fn LCMapString16(_: u16, flags: u32, src: ?[*]const u8, srclen: i16, dst: ?[*]u8, dstlen: i16) callconv(win_cc) i16 {
    const s = src orelse return 0;
    const sl = if (srclen < 0) std.mem.span(@as([*:0]const u8, @ptrCast(s))) else s[0..@intCast(srclen)];
    if (dst == null or dstlen <= 0) return @intCast(sl.len);
    const n = @min(sl.len, @as(usize, @intCast(dstlen)));
    const d = dst.?;
    for (0..n) |i| {
        if ((flags & 0x0100) != 0) {
            d[i] = std.ascii.toLower(sl[i]);
        } else if ((flags & 0x0200) != 0) {
            d[i] = std.ascii.toUpper(sl[i]);
        } else {
            d[i] = sl[i];
        }
    }
    return @intCast(n);
}

pub export fn GetStringType16(_: u32, _: u32, src: ?[*]const u8, srclen: i16, out: ?[*]u16) callconv(win_cc) u16 {
    const s = src orelse return 0;
    const o = out orelse return 0;
    const sl = if (srclen < 0) std.mem.span(@as([*:0]const u8, @ptrCast(s))) else s[0..@intCast(srclen)];
    for (sl, 0..) |ch, i| {
        var mask: u16 = 0;
        if (std.ascii.isUpper(ch)) mask |= 0x0001;
        if (std.ascii.isLower(ch)) mask |= 0x0002;
        if (std.ascii.isDigit(ch)) mask |= 0x0004;
        if (std.ascii.isWhitespace(ch)) mask |= 0x0008;
        o[i] = mask;
    }
    return 1;
}

pub export fn RegisterNLSInfoChanged16(_: ?*const anyopaque) callconv(win_cc) u16 {
    return 1;
}

test "ole2nls_dll16 locale and string comparison" {
    try std.testing.expectEqual(@as(u32, 0x0409), GetUserDefaultLCID16());
    try std.testing.expectEqual(@as(i16, 2), CompareString16(0x0409, 1, "Hello", 5, "HELLO", 5));
    var buf: [16]u8 = undefined;
    const n = LCMapString16(0x0409, 0x0200, "vodka", 5, &buf, 16);
    try std.testing.expectEqualStrings("VODKA", buf[0..@intCast(n)]);
}
