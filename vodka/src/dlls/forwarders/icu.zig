// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE icu.dll (Windows 10+ Unified ICU C-API).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const U_ZERO_ERROR: i32 = 0;
pub const U_STRING_NOT_TERMINATED_WARNING: i32 = -124;
pub const U_ILLEGAL_ARGUMENT_ERROR: i32 = 1;
pub const U_MEMORY_ALLOCATION_ERROR: i32 = 7;
pub const U_INVALID_CHAR_FOUND: i32 = 10;
pub const U_BUFFER_OVERFLOW_ERROR: i32 = 15;

pub const UCOL_EQUAL: i32 = 0;
pub const UCOL_GREATER: i32 = 1;
pub const UCOL_LESS: i32 = -1;

const MAX_COLLATORS = 16;

const Collator = struct {
    active: bool = false,
    locale: [32]u8 = @splat(0),
};

var g_collators: [MAX_COLLATORS]Collator = @splat(.{});

fn cStrLen(s: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

fn foldLower(cp: i32) i32 {
    if (cp >= 'A' and cp <= 'Z') return cp + 32;
    if (cp >= 0xC0 and cp <= 0xDE and cp != 0xD7) return cp + 32;
    return cp;
}

fn foldUpper(cp: i32) i32 {
    if (cp >= 'a' and cp <= 'z') return cp - 32;
    if (cp >= 0xE0 and cp <= 0xFE and cp != 0xF7) return cp - 32;
    return cp;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn u_getVersion(versionArray: ?*[4]u8) callconv(.c) void {
    const arr = versionArray orelse return;
    arr.* = .{ 74, 2, 0, 0 };
}

pub export fn u_errorName(code: i32) callconv(.c) [*:0]const u8 {
    return switch (code) {
        U_ZERO_ERROR => "U_ZERO_ERROR",
        U_STRING_NOT_TERMINATED_WARNING => "U_STRING_NOT_TERMINATED_WARNING",
        U_ILLEGAL_ARGUMENT_ERROR => "U_ILLEGAL_ARGUMENT_ERROR",
        U_MEMORY_ALLOCATION_ERROR => "U_MEMORY_ALLOCATION_ERROR",
        U_INVALID_CHAR_FOUND => "U_INVALID_CHAR_FOUND",
        U_BUFFER_OVERFLOW_ERROR => "U_BUFFER_OVERFLOW_ERROR",
        else => "U_STANDARD_ERROR",
    };
}

pub export fn u_strlen(s: ?[*:0]const u16) callconv(.c) i32 {
    const ptr = s orelse return 0;
    var i: usize = 0;
    while (ptr[i] != 0) : (i += 1) {}
    return @intCast(i);
}

pub export fn u_strcpy(dst: ?[*]u16, src: ?[*:0]const u16) callconv(.c) ?[*]u16 {
    const d = dst orelse return null;
    const s = src orelse return d;
    var i: usize = 0;
    while (true) : (i += 1) {
        d[i] = s[i];
        if (s[i] == 0) break;
    }
    return d;
}

pub export fn u_strcmp(s1: ?[*:0]const u16, s2: ?[*:0]const u16) callconv(.c) i32 {
    const a = s1 orelse return if (s2 == null) 0 else -1;
    const b = s2 orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (a[i] != b[i]) return @as(i32, a[i]) - @as(i32, b[i]);
        if (a[i] == 0) return 0;
    }
}

pub export fn u_tolower(c: i32) callconv(.c) i32 {
    return foldLower(c);
}

pub export fn u_toupper(c: i32) callconv(.c) i32 {
    return foldUpper(c);
}

pub export fn u_isalpha(c: i32) callconv(.c) i8 {
    if ((c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z')) return 1;
    if ((c >= 0xC0 and c <= 0xFF) and c != 0xD7 and c != 0xF7) return 1;
    return 0;
}

pub export fn u_isdigit(c: i32) callconv(.c) i8 {
    return if (c >= '0' and c <= '9') 1 else 0;
}

pub export fn u_isspace(c: i32) callconv(.c) i8 {
    return switch (c) {
        ' ', '\t', '\n', '\r', 0x0B, 0x0C, 0xA0 => 1,
        else => 0,
    };
}

pub export fn u_strToUTF8(
    dest: ?[*]u8,
    destCapacity: i32,
    pDestLength: ?*i32,
    src: ?[*]const u16,
    srcLength: i32,
    pErrorCode: ?*i32,
) callconv(.c) ?[*]u8 {
    const err = pErrorCode orelse return dest;
    if (err.* > 0) return dest;
    if (destCapacity < 0 or (destCapacity > 0 and dest == null)) {
        err.* = U_ILLEGAL_ARGUMENT_ERROR;
        return dest;
    }
    const s = src orelse {
        if (pDestLength) |l| l.* = 0;
        if (dest != null and destCapacity > 0) dest.?[0] = 0;
        return dest;
    };

    var slen: usize = 0;
    if (srcLength < 0) {
        while (s[slen] != 0) : (slen += 1) {}
    } else {
        slen = @intCast(srcLength);
    }

    var total: usize = 0;
    const cap: usize = @intCast(destCapacity);
    var i: usize = 0;
    while (i < slen) {
        var cp: u21 = s[i];
        i += 1;
        if (cp >= 0xD800 and cp <= 0xDBFF and i < slen) {
            const low = s[i];
            if (low >= 0xDC00 and low <= 0xDFFF) {
                cp = 0x10000 + ((@as(u21, cp - 0xD800) << 10) | @as(u21, low - 0xDC00));
                i += 1;
            }
        }
        var enc: [4]u8 = undefined;
        const elen: usize = if (cp < 0x80) blk: {
            enc[0] = @intCast(cp);
            break :blk 1;
        } else if (cp < 0x800) blk: {
            enc[0] = @intCast(0xC0 | (cp >> 6));
            enc[1] = @intCast(0x80 | (cp & 0x3F));
            break :blk 2;
        } else if (cp < 0x10000) blk: {
            enc[0] = @intCast(0xE0 | (cp >> 12));
            enc[1] = @intCast(0x80 | ((cp >> 6) & 0x3F));
            enc[2] = @intCast(0x80 | (cp & 0x3F));
            break :blk 3;
        } else blk: {
            enc[0] = @intCast(0xF0 | (cp >> 18));
            enc[1] = @intCast(0x80 | ((cp >> 12) & 0x3F));
            enc[2] = @intCast(0x80 | ((cp >> 6) & 0x3F));
            enc[3] = @intCast(0x80 | (cp & 0x3F));
            break :blk 4;
        };

        if (dest) |d| {
            for (0..elen) |k| {
                if (total + k < cap) d[total + k] = enc[k];
            }
        }
        total += elen;
    }

    if (pDestLength) |l| l.* = @intCast(total);
    if (total > cap) {
        err.* = U_BUFFER_OVERFLOW_ERROR;
    } else if (total == cap) {
        err.* = U_STRING_NOT_TERMINATED_WARNING;
    } else if (dest) |d| {
        d[total] = 0;
    }
    return dest;
}

pub export fn u_strFromUTF8(
    dest: ?[*]u16,
    destCapacity: i32,
    pDestLength: ?*i32,
    src: ?[*]const u8,
    srcLength: i32,
    pErrorCode: ?*i32,
) callconv(.c) ?[*]u16 {
    const err = pErrorCode orelse return dest;
    if (err.* > 0) return dest;
    if (destCapacity < 0 or (destCapacity > 0 and dest == null)) {
        err.* = U_ILLEGAL_ARGUMENT_ERROR;
        return dest;
    }
    const s = src orelse {
        if (pDestLength) |l| l.* = 0;
        if (dest != null and destCapacity > 0) dest.?[0] = 0;
        return dest;
    };

    var slen: usize = 0;
    if (srcLength < 0) {
        while (s[slen] != 0) : (slen += 1) {}
    } else {
        slen = @intCast(srcLength);
    }

    var total: usize = 0;
    const cap: usize = @intCast(destCapacity);
    var i: usize = 0;
    while (i < slen) {
        const b0 = s[i];
        var cp: u21 = 0xFFFD;
        if (b0 < 0x80) {
            cp = b0;
            i += 1;
        } else if ((b0 & 0xE0) == 0xC0 and i + 1 < slen) {
            cp = (@as(u21, b0 & 0x1F) << 6) | @as(u21, s[i + 1] & 0x3F);
            i += 2;
        } else if ((b0 & 0xF0) == 0xE0 and i + 2 < slen) {
            cp = (@as(u21, b0 & 0x0F) << 12) | (@as(u21, s[i + 1] & 0x3F) << 6) | @as(u21, s[i + 2] & 0x3F);
            i += 3;
        } else if ((b0 & 0xF8) == 0xF0 and i + 3 < slen) {
            cp = (@as(u21, b0 & 0x07) << 18) | (@as(u21, s[i + 1] & 0x3F) << 12) |
                (@as(u21, s[i + 2] & 0x3F) << 6) | @as(u21, s[i + 3] & 0x3F);
            i += 4;
        } else {
            err.* = U_INVALID_CHAR_FOUND;
            i += 1;
        }

        if (cp <= 0xFFFF) {
            if (dest) |d| {
                if (total < cap) d[total] = @intCast(cp);
            }
            total += 1;
        } else {
            const adj = cp - 0x10000;
            const hi: u16 = @intCast(0xD800 | (adj >> 10));
            const lo: u16 = @intCast(0xDC00 | (adj & 0x3FF));
            if (dest) |d| {
                if (total < cap) d[total] = hi;
                if (total + 1 < cap) d[total + 1] = lo;
            }
            total += 2;
        }
    }

    if (pDestLength) |l| l.* = @intCast(total);
    if (err.* <= 0) {
        if (total > cap) {
            err.* = U_BUFFER_OVERFLOW_ERROR;
        } else if (total == cap) {
            err.* = U_STRING_NOT_TERMINATED_WARNING;
        } else if (dest) |d| {
            d[total] = 0;
        }
    }
    return dest;
}

pub export fn uloc_getDefault() callconv(.c) [*:0]const u8 {
    return "en_US";
}

pub export fn uloc_getName(
    localeID: ?[*:0]const u8,
    name: ?[*]u8,
    nameCapacity: i32,
    err: ?*i32,
) callconv(.c) i32 {
    const ec = err orelse return 0;
    if (ec.* > 0) return 0;
    const src = localeID orelse uloc_getDefault();
    const len = cStrLen(src);
    const cap: usize = if (nameCapacity > 0) @intCast(nameCapacity) else 0;
    if (name) |dst| {
        const n = @min(len, cap);
        for (0..n) |i| {
            dst[i] = if (src[i] == '-') '_' else src[i];
        }
        if (len < cap) {
            dst[len] = 0;
        } else if (len == cap) {
            ec.* = U_STRING_NOT_TERMINATED_WARNING;
        } else {
            ec.* = U_BUFFER_OVERFLOW_ERROR;
        }
    } else if (len > 0) {
        ec.* = U_BUFFER_OVERFLOW_ERROR;
    }
    return @intCast(len);
}

pub export fn ucnv_getDefaultName() callconv(.c) [*:0]const u8 {
    return "UTF-8";
}

pub export fn ucol_open(loc: ?[*:0]const u8, status: ?*i32) callconv(.c) ?*anyopaque {
    const st = status orelse return null;
    if (st.* > 0) return null;
    for (&g_collators) |*c| {
        if (!c.active) {
            c.* = .{ .active = true };
            const src = loc orelse uloc_getDefault();
            const len = @min(cStrLen(src), c.locale.len - 1);
            @memcpy(c.locale[0..len], src[0..len]);
            c.locale[len] = 0;
            return c;
        }
    }
    st.* = U_MEMORY_ALLOCATION_ERROR;
    return null;
}

pub export fn ucol_close(coll: ?*anyopaque) callconv(.c) void {
    const ptr = coll orelse return;
    for (&g_collators) |*c| {
        if (@intFromPtr(c) == @intFromPtr(ptr)) {
            c.active = false;
            return;
        }
    }
}

pub export fn ucol_strcoll(
    _: ?*const anyopaque,
    source: ?[*]const u16,
    sourceLength: i32,
    target: ?[*]const u16,
    targetLength: i32,
) callconv(.c) i32 {
    const a = source orelse return if (target == null) UCOL_EQUAL else UCOL_LESS;
    const b = target orelse return UCOL_GREATER;

    var alen: usize = 0;
    if (sourceLength < 0) {
        while (a[alen] != 0) : (alen += 1) {}
    } else {
        alen = @intCast(sourceLength);
    }

    var blen: usize = 0;
    if (targetLength < 0) {
        while (b[blen] != 0) : (blen += 1) {}
    } else {
        blen = @intCast(targetLength);
    }

    const common = @min(alen, blen);
    var first_case_diff: i32 = 0;
    for (0..common) |i| {
        const la = foldLower(a[i]);
        const lb = foldLower(b[i]);
        if (la != lb) return if (la < lb) UCOL_LESS else UCOL_GREATER;
        if (first_case_diff == 0 and a[i] != b[i]) {
            first_case_diff = if (a[i] < b[i]) UCOL_GREATER else UCOL_LESS;
        }
    }
    if (alen != blen) return if (alen < blen) UCOL_LESS else UCOL_GREATER;
    return first_case_diff;
}

test "icu UTF-8/UTF-16 roundtrip with surrogate pairs, locale normalization, and collation" {
    var ver: [4]u8 = undefined;
    u_getVersion(&ver);
    try std.testing.expectEqual(@as(u8, 74), ver[0]);
    try std.testing.expectEqualStrings("U_ZERO_ERROR", std.mem.span(u_errorName(U_ZERO_ERROR)));

    // UTF-8 string containing ASCII + 2-byte 'é' + 4-byte emoji U+1F600
    const utf8_in = "Caf\xC3\xA9 \xF0\x9F\x98\x80";
    var u16_buf: [16]u16 = @splat(0);
    var u16_len: i32 = 0;
    var err: i32 = U_ZERO_ERROR;
    _ = u_strFromUTF8(&u16_buf, 16, &u16_len, utf8_in.ptr, @intCast(utf8_in.len), &err);
    try std.testing.expectEqual(U_ZERO_ERROR, err);
    try std.testing.expectEqual(@as(i32, 7), u16_len); // C a f é ' ' hi lo
    try std.testing.expectEqual(@as(u16, 0xD83D), u16_buf[5]);
    try std.testing.expectEqual(@as(u16, 0xDE00), u16_buf[6]);

    var utf8_out: [32]u8 = @splat(0);
    var utf8_len: i32 = 0;
    _ = u_strToUTF8(&utf8_out, 32, &utf8_len, &u16_buf, u16_len, &err);
    try std.testing.expectEqual(U_ZERO_ERROR, err);
    try std.testing.expectEqualStrings(utf8_in, utf8_out[0..@intCast(utf8_len)]);

    var loc_buf: [16]u8 = @splat(0);
    const loc_len = uloc_getName("en-US", &loc_buf, 16, &err);
    try std.testing.expectEqual(@as(i32, 5), loc_len);
    try std.testing.expectEqualStrings("en_US", loc_buf[0..5]);

    const coll = ucol_open("en_US", &err);
    try std.testing.expect(coll != null);
    const w_apple = [_]u16{ 'a', 'p', 'p', 'l', 'e', 0 };
    const w_banana = [_]u16{ 'B', 'a', 'n', 'a', 'n', 'a', 0 };
    try std.testing.expectEqual(UCOL_LESS, ucol_strcoll(coll, &w_apple, -1, &w_banana, -1));
    ucol_close(coll);
}
