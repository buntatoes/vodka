// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Zero-allocation UTF-8 / UTF-16LE helpers shared by Vodka native PE DLLs.

const std = @import("std");

pub fn lenW(ptr: ?[*:0]const u16) usize {
    const p = ptr orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return i;
}

pub fn lenA(ptr: ?[*:0]const u8) usize {
    const p = ptr orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return i;
}

pub fn asciiToUtf16Buf(src: []const u8, dst: []u16) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = src[i];
    dst[n] = 0;
    return n;
}

pub fn utf16ToAsciiBuf(src: []const u16, dst: []u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = if (src[i] < 0x80) @truncate(src[i]) else '?';
    dst[n] = 0;
    return n;
}

pub fn eqlAsciiIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

pub fn eqlUtf16IgnoreCaseAscii(w: []const u16, ascii: []const u8) bool {
    if (w.len != ascii.len) return false;
    for (w, ascii) |cw, ca| {
        if (cw >= 0x80) return false;
        if (std.ascii.toLower(@as(u8, @truncate(cw))) != std.ascii.toLower(ca)) return false;
    }
    return true;
}

test "utf16 conversion and case-insensitive match" {
    var wbuf: [16]u16 = undefined;
    const wn = asciiToUtf16Buf("Vodka", &wbuf);
    try std.testing.expectEqual(@as(usize, 5), wn);
    try std.testing.expect(eqlUtf16IgnoreCaseAscii(wbuf[0..wn], "vodka"));

    // In my restless dreams, I see that town...
    var town_w: [16]u16 = undefined;
    const tn = asciiToUtf16Buf("TolucaLake", &town_w);
    try std.testing.expect(eqlUtf16IgnoreCaseAscii(town_w[0..tn], "tolucalake"));

    var abuf: [16]u8 = undefined;
    const an = utf16ToAsciiBuf(wbuf[0..wn], &abuf);
    try std.testing.expectEqualStrings("Vodka", abuf[0..an]);
}
