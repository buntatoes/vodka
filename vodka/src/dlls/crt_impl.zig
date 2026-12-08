// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Shared C runtime routines for msvcrt.dll and ucrtbase.dll.

pub fn memcpyImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    // Volatile writes prevent LLVM loop-idiom pass from emitting recursive memcpy calls.
    const vdst: [*]volatile u8 = @ptrCast(dst);
    for (0..n) |i| vdst[i] = src[i];
    return dst;
}

pub fn memmoveImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    const vdst: [*]volatile u8 = @ptrCast(dst);
    if (@intFromPtr(dst) < @intFromPtr(src)) {
        for (0..n) |i| vdst[i] = src[i];
    } else if (@intFromPtr(dst) > @intFromPtr(src)) {
        var i: usize = n;
        while (i > 0) {
            i -= 1;
            vdst[i] = src[i];
        }
    }
    return dst;
}

pub fn memsetImpl(dst: [*]u8, ch: c_int, n: usize) [*]u8 {
    const vdst: [*]volatile u8 = @ptrCast(dst);
    const b: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| vdst[i] = b;
    return dst;
}

pub fn memcmpImpl(a: [*]const u8, b: [*]const u8, n: usize) c_int {
    for (0..n) |i| {
        if (a[i] != b[i]) return @as(c_int, a[i]) - @as(c_int, b[i]);
    }
    return 0;
}

pub fn strlenImpl(s: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

pub fn strcmpImpl(a: [*:0]const u8, b: [*:0]const u8) c_int {
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(c_int, a[i]) - @as(c_int, b[i]);
}

pub fn strncmpImpl(a: [*]const u8, b: [*]const u8, n: usize) c_int {
    for (0..n) |i| {
        if (a[i] != b[i] or a[i] == 0) return @as(c_int, a[i]) - @as(c_int, b[i]);
    }
    return 0;
}

pub fn strcpyImpl(dst: [*]u8, src: [*:0]const u8) [*]u8 {
    var i: usize = 0;
    while (true) : (i += 1) {
        dst[i] = src[i];
        if (src[i] == 0) break;
    }
    return dst;
}

pub fn strncpyImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) dst[i] = src[i];
    while (i < n) : (i += 1) dst[i] = 0;
    return dst;
}

pub fn strchrImpl(s: [*:0]const u8, ch: c_int) ?[*:0]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == target) return @ptrCast(s + i);
        if (s[i] == 0) return null;
    }
}

pub fn wcslenImpl(s: [*:0]const u16) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

pub fn wcscmpImpl(a: [*:0]const u16, b: [*:0]const u16) c_int {
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(c_int, a[i]) - @as(c_int, b[i]);
}

pub fn wcsncmpImpl(a: [*]const u16, b: [*]const u16, n: usize) c_int {
    for (0..n) |i| {
        if (a[i] != b[i] or a[i] == 0) return @as(c_int, a[i]) - @as(c_int, b[i]);
    }
    return 0;
}

pub fn atoiImpl(s: [*:0]const u8) c_int {
    var i: usize = 0;
    while (s[i] == ' ' or s[i] == '\t' or s[i] == '\n' or s[i] == '\r') : (i += 1) {}
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }
    var acc: i64 = 0;
    while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
        acc = acc * 10 + (s[i] - '0');
    }
    return @intCast(if (neg) -acc else acc);
}

pub fn inittermImpl(start: [*]const ?*const fn () callconv(.c) void, end: [*]const ?*const fn () callconv(.c) void) void {
    var p = @intFromPtr(start);
    const e = @intFromPtr(end);
    while (p < e) : (p += @sizeOf(usize)) {
        const slot: *const ?*const fn () callconv(.c) void = @ptrFromInt(p);
        if (slot.*) |f| f();
    }
}
