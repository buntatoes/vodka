// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE msvcr120_app.dll (C12 AppContainer CRT).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const ERANGE: i32 = 34;
const EINVAL: i32 = 22;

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

pub export fn strncmp(a: ?[*]const u8, b: ?[*]const u8, n: usize) callconv(.c) i32 {
    if (n == 0) return 0;
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    for (0..n) |i| {
        if (pa[i] != pb[i]) return @as(i32, pa[i]) - @as(i32, pb[i]);
        if (pa[i] == 0) return 0;
    }
    return 0;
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

pub export fn strncpy(dst: ?[*]u8, src: ?[*]const u8, n: usize) callconv(.c) ?[*]u8 {
    const d = dst orelse return null;
    const s = src orelse return dst;
    var i: usize = 0;
    while (i < n and s[i] != 0) : (i += 1) d[i] = s[i];
    while (i < n) : (i += 1) d[i] = 0;
    return dst;
}

pub export fn strchr(s: ?[*:0]const u8, c: i32) callconv(.c) ?[*:0]const u8 {
    const p = s orelse return null;
    const target: u8 = @truncate(@as(u32, @bitCast(c)));
    var i: usize = 0;
    while (true) : (i += 1) {
        if (p[i] == target) return p + i;
        if (p[i] == 0) return null;
    }
}

pub export fn strstr(haystack: ?[*:0]const u8, needle: ?[*:0]const u8) callconv(.c) ?[*:0]const u8 {
    const h = haystack orelse return null;
    const ndl = needle orelse return h;
    if (ndl[0] == 0) return h;
    var i: usize = 0;
    while (h[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (ndl[j] != 0 and h[i + j] == ndl[j]) : (j += 1) {}
        if (ndl[j] == 0) return h + i;
    }
    return null;
}

fn digitVal(c: u8) ?u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'z') return 10 + (c - 'a');
    if (c >= 'A' and c <= 'Z') return 10 + (c - 'A');
    return null;
}

pub export fn strtol(nptr: ?[*:0]const u8, endptr: ?*?[*]const u8, base_in: i32) callconv(.c) i32 {
    const s = nptr orelse {
        if (endptr) |ep| ep.* = null;
        g_errno = EINVAL;
        return 0;
    };
    if (base_in != 0 and (base_in < 2 or base_in > 36)) {
        if (endptr) |ep| ep.* = s;
        g_errno = EINVAL;
        return 0;
    }

    var i: usize = 0;
    while (s[i] == ' ' or s[i] == '\t' or s[i] == '\n' or s[i] == '\r' or s[i] == 0x0B or s[i] == 0x0C) : (i += 1) {}

    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    var base: u32 = @intCast(base_in);
    if (base == 0) {
        if (s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
            base = 16;
            i += 2;
        } else if (s[i] == '0') {
            base = 8;
        } else {
            base = 10;
        }
    } else if (base == 16 and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
        i += 2;
    }

    var acc: u64 = 0;
    var any = false;
    var overflow = false;
    const limit: u64 = if (neg) 0x8000_0000 else 0x7FFF_FFFF;

    while (s[i] != 0) : (i += 1) {
        const d = digitVal(s[i]) orelse break;
        if (d >= base) break;
        any = true;
        if (!overflow) {
            const next = acc * base + d;
            if (next > limit) {
                overflow = true;
                acc = limit;
            } else {
                acc = next;
            }
        }
    }

    if (endptr) |ep| ep.* = if (any) s + i else s;
    if (overflow) {
        g_errno = ERANGE;
        return if (neg) std.math.minInt(i32) else std.math.maxInt(i32);
    }
    if (!any) return 0;
    if (neg) {
        if (acc == 0x8000_0000) return std.math.minInt(i32);
        return -@as(i32, @intCast(acc));
    }
    return @intCast(acc);
}

pub export fn atoi(nptr: ?[*:0]const u8) callconv(.c) i32 {
    return strtol(nptr, null, 10);
}

test "msvcr120_app memory, string, strtol, atoi, errno, and _initterm" {
    var buf: [16]u8 = undefined;
    _ = memset(&buf, 'A', 16);
    try std.testing.expectEqual(@as(u8, 'A'), buf[0]);
    _ = strcpy(&buf, "hello world");
    try std.testing.expectEqual(@as(usize, 11), strlen(@ptrCast(&buf)));
    try std.testing.expectEqual(@as(i32, 0), strcmp(@ptrCast(&buf), "hello world"));
    try std.testing.expectEqual(@as(i32, 0), strncmp(&buf, "hello", 5));
    try std.testing.expect(strchr(@ptrCast(&buf), 'w') != null);
    try std.testing.expect(strstr(@ptrCast(&buf), "world") != null);

    // Overlapping memmove
    _ = memmove(@ptrCast(&buf[2]), @ptrCast(&buf[0]), 5);
    try std.testing.expectEqual(@as(i32, 0), memcmp(&buf[2], "hello", 5));

    try std.testing.expectEqual(@as(i32, -42), atoi("  -42abc"));
    var endp: ?[*]const u8 = null;
    try std.testing.expectEqual(@as(i32, 255), strtol("0xFF!", &endp, 0));
    try std.testing.expectEqual(@as(u8, '!'), endp.?[0]);

    _errno().* = 0;
    try std.testing.expectEqual(std.math.maxInt(i32), strtol("99999999999999", null, 10));
    try std.testing.expectEqual(ERANGE, _errno().*);

    const S = struct {
        var hits: u32 = 0;
        fn initOne() callconv(.c) void {
            hits += 1;
        }
    };
    const tbl = [_]InitFn{ null, S.initOne, S.initOne };
    const base: [*]const InitFn = &tbl;
    _initterm(base, base + tbl.len);
    try std.testing.expectEqual(@as(u32, 2), S.hits);
}
