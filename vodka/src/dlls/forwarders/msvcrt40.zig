// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE msvcrt40.dll (MSVC 4.0 C Runtime).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

var g_errno: i32 = 0;

pub const InitFn = ?*const fn () callconv(.c) void;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn _errno() callconv(.c) *i32 {
    return &g_errno;
}

pub export fn _initterm(pfbegin: ?[*]const InitFn, pfend: ?[*]const InitFn) callconv(.c) void {
    const begin = pfbegin orelse return;
    const end = pfend orelse return;
    const b_addr = @intFromPtr(begin);
    const e_addr = @intFromPtr(end);
    if (e_addr <= b_addr) return;
    const count = (e_addr - b_addr) / @sizeOf(InitFn);
    for (0..count) |i| {
        if (begin[i]) |func| func();
    }
}

pub export fn memcpy(dst: ?*anyopaque, src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque {
    const d_ptr = dst orelse return null;
    const s_ptr = src orelse return dst;
    const vd: [*]volatile u8 = @ptrCast(d_ptr);
    const vs: [*]const volatile u8 = @ptrCast(s_ptr);
    for (0..n) |i| vd[i] = vs[i];
    return dst;
}

pub export fn memmove(dst: ?*anyopaque, src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque {
    const d_ptr = dst orelse return null;
    const s_ptr = src orelse return dst;
    const d_addr = @intFromPtr(d_ptr);
    const s_addr = @intFromPtr(s_ptr);
    const vd: [*]volatile u8 = @ptrCast(d_ptr);
    const vs: [*]const volatile u8 = @ptrCast(s_ptr);
    if (d_addr == s_addr or n == 0) return dst;
    if (d_addr < s_addr) {
        for (0..n) |i| vd[i] = vs[i];
    } else {
        var i = n;
        while (i > 0) {
            i -= 1;
            vd[i] = vs[i];
        }
    }
    return dst;
}

pub export fn memset(dst: ?*anyopaque, val: i32, n: usize) callconv(.c) ?*anyopaque {
    const d_ptr = dst orelse return null;
    const vd: [*]volatile u8 = @ptrCast(d_ptr);
    const byte: u8 = @truncate(@as(u32, @bitCast(val)));
    for (0..n) |i| vd[i] = byte;
    return dst;
}

pub export fn memcmp(a: ?*const anyopaque, b: ?*const anyopaque, n: usize) callconv(.c) i32 {
    if (n == 0) return 0;
    const pa: [*]const u8 = @ptrCast(a orelse return -1);
    const pb: [*]const u8 = @ptrCast(b orelse return 1);
    for (0..n) |i| {
        if (pa[i] != pb[i]) return @as(i32, pa[i]) - @as(i32, pb[i]);
    }
    return 0;
}

pub export fn strlen(s: ?[*:0]const u8) callconv(.c) usize {
    const p = s orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return i;
}

pub export fn strcmp(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(.c) i32 {
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (pa[i] != pb[i]) return @as(i32, pa[i]) - @as(i32, pb[i]);
        if (pa[i] == 0) return 0;
    }
}

pub export fn strcpy(dst: ?[*]u8, src: ?[*:0]const u8) callconv(.c) ?[*]u8 {
    const d = dst orelse return null;
    const s = src orelse return dst;
    var i: usize = 0;
    while (true) : (i += 1) {
        d[i] = s[i];
        if (s[i] == 0) break;
    }
    return dst;
}

pub export fn atoi(nptr: ?[*:0]const u8) callconv(.c) i32 {
    const s = nptr orelse return 0;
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
    if (neg) acc = -acc;
    return @truncate(acc);
}

test "msvcrt40 core CRT operations and _initterm" {
    var buf: [16]u8 = undefined;
    _ = memset(&buf, 0, 16);
    _ = strcpy(&buf, "msvc40");
    try std.testing.expectEqual(@as(usize, 6), strlen(@ptrCast(&buf)));
    try std.testing.expectEqual(@as(i32, 0), strcmp(@ptrCast(&buf), "msvc40"));
    try std.testing.expectEqual(@as(i32, 1995), atoi(" 1995 "));
    try std.testing.expectEqual(@as(i32, -7), atoi("-7"));

    _errno().* = 13;
    try std.testing.expectEqual(@as(i32, 13), _errno().*);

    const H = struct {
        var count: u32 = 0;
        fn run() callconv(.c) void {
            count += 1;
        }
    };
    const arr = [_]InitFn{ H.run, null };
    const base: [*]const InitFn = &arr;
    _initterm(base, base + arr.len);
    try std.testing.expectEqual(@as(u32, 1), H.count);
}
