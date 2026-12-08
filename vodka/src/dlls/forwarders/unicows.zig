// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Microsoft Layer for Unicode (unicows.dll) for Vodka.
// Implements UTF-16 string operations, character classification, comparison,
// and MultiByteToWideChar / WideCharToMultiByte UTF-8 and codepage transcoding.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CP_ACP: u32 = 0;
pub const CP_OEMCP: u32 = 1;
pub const CP_UTF8: u32 = 65001;

pub const NORM_IGNORECASE: u32 = 0x00000001;
pub const CSTR_LESS_THAN: i32 = 1;
pub const CSTR_EQUAL: i32 = 2;
pub const CSTR_GREATER_THAN: i32 = 3;

pub const CT_CTYPE1: u32 = 0x00000001;
pub const CT_CTYPE2: u32 = 0x00000002;
pub const CT_CTYPE3: u32 = 0x00000004;

pub const C1_UPPER: u16 = 0x0001;
pub const C1_LOWER: u16 = 0x0002;
pub const C1_DIGIT: u16 = 0x0004;
pub const C1_SPACE: u16 = 0x0008;
pub const C1_PUNCT: u16 = 0x0010;
pub const C1_CNTRL: u16 = 0x0020;
pub const C1_BLANK: u16 = 0x0040;
pub const C1_XDIGIT: u16 = 0x0080;
pub const C1_ALPHA: u16 = 0x0100;
pub const C1_DEFINED: u16 = 0x0200;

fn toLowerUnit(ch: u16) u16 {
    if (ch >= 'A' and ch <= 'Z') return ch + 32;
    if (ch >= 0x00C0 and ch <= 0x00DE and ch != 0x00D7) return ch + 32;
    return ch;
}

fn toUpperUnit(ch: u16) u16 {
    if (ch >= 'a' and ch <= 'z') return ch - 32;
    if (ch >= 0x00E0 and ch <= 0x00FE and ch != 0x00F7) return ch - 32;
    return ch;
}

fn isAlphaUnit(ch: u16) bool {
    if ((ch >= 'A' and ch <= 'Z') or (ch >= 'a' and ch <= 'z')) return true;
    if (ch >= 0x00C0 and ch <= 0x00FF and ch != 0x00D7 and ch != 0x00F7) return true;
    if (ch >= 0x0370 and ch <= 0x052F) return true;
    return false;
}

fn isDigitUnit(ch: u16) bool {
    return ch >= '0' and ch <= '9';
}

fn isHexDigitUnit(ch: u16) bool {
    return isDigitUnit(ch) or (ch >= 'a' and ch <= 'f') or (ch >= 'A' and ch <= 'F');
}

fn sliceLenW(ptr: [*]const u16, count: i32) usize {
    if (count < 0) {
        var i: usize = 0;
        while (ptr[i] != 0) : (i += 1) {}
        return i;
    }
    return @intCast(count);
}

fn sliceLenA(ptr: [*]const u8, count: i32) usize {
    if (count < 0) {
        var i: usize = 0;
        while (ptr[i] != 0) : (i += 1) {}
        return i + 1; // include terminating NUL per Win32 MultiByteToWideChar
    }
    return @intCast(count);
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn lstrlenW(lpString: ?[*:0]const u16) callconv(abi.win_cc) i32 {
    const p = lpString orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return @intCast(i);
}

pub export fn lstrcpyW(lpString1: ?[*]u16, lpString2: ?[*:0]const u16) callconv(abi.win_cc) ?[*]u16 {
    const dst = lpString1 orelse return null;
    const src = lpString2 orelse return null;
    var i: usize = 0;
    while (true) : (i += 1) {
        dst[i] = src[i];
        if (src[i] == 0) break;
    }
    return dst;
}

pub export fn lstrcpynW(lpString1: ?[*]u16, lpString2: ?[*:0]const u16, iMaxLength: i32) callconv(abi.win_cc) ?[*]u16 {
    const dst = lpString1 orelse return null;
    const src = lpString2 orelse return null;
    if (iMaxLength <= 0) return dst;
    const max_len: usize = @intCast(iMaxLength);
    var i: usize = 0;
    while (i + 1 < max_len and src[i] != 0) : (i += 1) {
        dst[i] = src[i];
    }
    dst[i] = 0;
    return dst;
}

pub export fn lstrcatW(lpString1: ?[*]u16, lpString2: ?[*:0]const u16) callconv(abi.win_cc) ?[*]u16 {
    const dst = lpString1 orelse return null;
    const src = lpString2 orelse return null;
    var end: usize = 0;
    while (dst[end] != 0) : (end += 1) {}
    var i: usize = 0;
    while (true) : (i += 1) {
        dst[end + i] = src[i];
        if (src[i] == 0) break;
    }
    return dst;
}

pub export fn lstrcmpW(lpString1: ?[*:0]const u16, lpString2: ?[*:0]const u16) callconv(abi.win_cc) i32 {
    if (lpString1 == null and lpString2 == null) return 0;
    const a = lpString1 orelse return -1;
    const b = lpString2 orelse return 1;
    var i: usize = 0;
    while (a[i] != 0 and b[i] != 0) : (i += 1) {
        if (a[i] != b[i]) return if (a[i] < b[i]) -1 else 1;
    }
    if (a[i] == b[i]) return 0;
    return if (a[i] < b[i]) -1 else 1;
}

pub export fn lstrcmpiW(lpString1: ?[*:0]const u16, lpString2: ?[*:0]const u16) callconv(abi.win_cc) i32 {
    if (lpString1 == null and lpString2 == null) return 0;
    const a = lpString1 orelse return -1;
    const b = lpString2 orelse return 1;
    var i: usize = 0;
    while (a[i] != 0 and b[i] != 0) : (i += 1) {
        const ca = toLowerUnit(a[i]);
        const cb = toLowerUnit(b[i]);
        if (ca != cb) return if (ca < cb) -1 else 1;
    }
    const ca = toLowerUnit(a[i]);
    const cb = toLowerUnit(b[i]);
    if (ca == cb) return 0;
    return if (ca < cb) -1 else 1;
}

pub export fn CharLowerW(lpsz: ?[*]u16) callconv(abi.win_cc) ?[*]u16 {
    const p = lpsz orelse return null;
    const raw = @intFromPtr(p);
    if ((raw >> 16) == 0) {
        const lowered: usize = toLowerUnit(@truncate(raw));
        return if (lowered == 0) null else @ptrFromInt(lowered);
    }
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        p[i] = toLowerUnit(p[i]);
    }
    return p;
}

pub export fn CharUpperW(lpsz: ?[*]u16) callconv(abi.win_cc) ?[*]u16 {
    const p = lpsz orelse return null;
    const raw = @intFromPtr(p);
    if ((raw >> 16) == 0) {
        const uppered: usize = toUpperUnit(@truncate(raw));
        return if (uppered == 0) null else @ptrFromInt(uppered);
    }
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        p[i] = toUpperUnit(p[i]);
    }
    return p;
}

pub export fn CharLowerBuffW(lpsz: ?[*]u16, cchLength: u32) callconv(abi.win_cc) u32 {
    const p = lpsz orelse return 0;
    var i: u32 = 0;
    while (i < cchLength) : (i += 1) {
        p[i] = toLowerUnit(p[i]);
    }
    return cchLength;
}

pub export fn CharUpperBuffW(lpsz: ?[*]u16, cchLength: u32) callconv(abi.win_cc) u32 {
    const p = lpsz orelse return 0;
    var i: u32 = 0;
    while (i < cchLength) : (i += 1) {
        p[i] = toUpperUnit(p[i]);
    }
    return cchLength;
}

pub export fn IsCharAlphaW(ch: u16) callconv(abi.win_cc) abi.DllBool {
    return if (isAlphaUnit(ch)) abi.dllTrue() else abi.dllFalse();
}

pub export fn IsCharAlphaNumericW(ch: u16) callconv(abi.win_cc) abi.DllBool {
    return if (isAlphaUnit(ch) or isDigitUnit(ch)) abi.dllTrue() else abi.dllFalse();
}

pub export fn CompareStringW(
    _: u32,
    dwCmpFlags: u32,
    lpString1: ?[*]const u16,
    cchCount1: i32,
    lpString2: ?[*]const u16,
    cchCount2: i32,
) callconv(abi.win_cc) i32 {
    const s1 = lpString1 orelse return 0;
    const s2 = lpString2 orelse return 0;
    const len1 = sliceLenW(s1, cchCount1);
    const len2 = sliceLenW(s2, cchCount2);
    const ignore_case = (dwCmpFlags & NORM_IGNORECASE) != 0;
    const min_len = @min(len1, len2);

    for (0..min_len) |i| {
        const c1 = if (ignore_case) toLowerUnit(s1[i]) else s1[i];
        const c2 = if (ignore_case) toLowerUnit(s2[i]) else s2[i];
        if (c1 < c2) return CSTR_LESS_THAN;
        if (c1 > c2) return CSTR_GREATER_THAN;
    }
    if (len1 < len2) return CSTR_LESS_THAN;
    if (len1 > len2) return CSTR_GREATER_THAN;
    return CSTR_EQUAL;
}

pub export fn GetStringTypeW(
    dwInfoType: u32,
    lpSrcStr: ?[*]const u16,
    cchSrc: i32,
    lpCharType: ?[*]u16,
) callconv(abi.win_cc) abi.DllBool {
    const src = lpSrcStr orelse return abi.dllFalse();
    const out = lpCharType orelse return abi.dllFalse();
    const len = if (cchSrc < 0) sliceLenW(src, -1) + 1 else @as(usize, @intCast(cchSrc));

    for (0..len) |i| {
        const ch = src[i];
        out[i] = switch (dwInfoType) {
            CT_CTYPE1 => blk: {
                var mask: u16 = C1_DEFINED;
                if (ch >= 'A' and ch <= 'Z') mask |= C1_UPPER | C1_ALPHA;
                if (ch >= 'a' and ch <= 'z') mask |= C1_LOWER | C1_ALPHA;
                if (ch >= 0x00C0 and ch <= 0x00DE and ch != 0x00D7) mask |= C1_UPPER | C1_ALPHA;
                if (ch >= 0x00E0 and ch <= 0x00FE and ch != 0x00F7) mask |= C1_LOWER | C1_ALPHA;
                if (isDigitUnit(ch)) mask |= C1_DIGIT;
                if (isHexDigitUnit(ch)) mask |= C1_XDIGIT;
                if (ch == ' ' or ch == '\t') mask |= C1_SPACE | C1_BLANK;
                if (ch == '\r' or ch == '\n' or ch == 0x0B or ch == 0x0C) mask |= C1_SPACE | C1_CNTRL;
                if (ch < 0x20 or ch == 0x7F) mask |= C1_CNTRL;
                if ((ch >= 0x21 and ch <= 0x2F) or (ch >= 0x3A and ch <= 0x40) or
                    (ch >= 0x5B and ch <= 0x60) or (ch >= 0x7B and ch <= 0x7E))
                {
                    mask |= C1_PUNCT;
                }
                break :blk mask;
            },
            CT_CTYPE2 => if (isDigitUnit(ch)) 0x0002 else if (ch == ' ' or ch == '\t') 0x0006 else 0x0001,
            CT_CTYPE3 => if (isAlphaUnit(ch)) 0x8000 else 0,
            else => return abi.dllFalse(),
        };
    }
    return abi.dllTrue();
}

pub export fn MultiByteToWideChar(
    CodePage: u32,
    _: u32,
    lpMultiByteStr: ?[*]const u8,
    cbMultiByte: i32,
    lpWideCharStr: ?[*]u16,
    cchWideChar: i32,
) callconv(abi.win_cc) i32 {
    const src = lpMultiByteStr orelse return 0;
    if (cbMultiByte == 0 or cchWideChar < 0) return 0;
    const src_len = sliceLenA(src, cbMultiByte);
    const out_cap: usize = @intCast(cchWideChar);
    const writing = lpWideCharStr != null and out_cap > 0;

    var out_idx: usize = 0;
    if (CodePage == CP_UTF8) {
        var i: usize = 0;
        while (i < src_len) {
            const b0 = src[i];
            var cp: u21 = 0xFFFD;
            if (b0 < 0x80) {
                cp = b0;
                i += 1;
            } else if ((b0 & 0xE0) == 0xC0 and i + 1 < src_len) {
                cp = (@as(u21, b0 & 0x1F) << 6) | @as(u21, src[i + 1] & 0x3F);
                i += 2;
            } else if ((b0 & 0xF0) == 0xE0 and i + 2 < src_len) {
                cp = (@as(u21, b0 & 0x0F) << 12) | (@as(u21, src[i + 1] & 0x3F) << 6) | @as(u21, src[i + 2] & 0x3F);
                i += 3;
            } else if ((b0 & 0xF8) == 0xF0 and i + 3 < src_len) {
                cp = (@as(u21, b0 & 0x07) << 18) | (@as(u21, src[i + 1] & 0x3F) << 12) |
                    (@as(u21, src[i + 2] & 0x3F) << 6) | @as(u21, src[i + 3] & 0x3F);
                i += 4;
            } else {
                i += 1;
            }

            if (cp <= 0xFFFF) {
                if (writing) {
                    if (out_idx >= out_cap) return 0;
                    lpWideCharStr.?[out_idx] = @intCast(cp);
                }
                out_idx += 1;
            } else {
                const adj = cp - 0x10000;
                const hi: u16 = @intCast(0xD800 + (adj >> 10));
                const lo: u16 = @intCast(0xDC00 + (adj & 0x3FF));
                if (writing) {
                    if (out_idx + 1 >= out_cap) return 0;
                    lpWideCharStr.?[out_idx] = hi;
                    lpWideCharStr.?[out_idx + 1] = lo;
                }
                out_idx += 2;
            }
        }
    } else {
        for (0..src_len) |i| {
            if (writing) {
                if (out_idx >= out_cap) return 0;
                lpWideCharStr.?[out_idx] = src[i];
            }
            out_idx += 1;
        }
    }
    return @intCast(out_idx);
}

pub export fn WideCharToMultiByte(
    CodePage: u32,
    _: u32,
    lpWideCharStr: ?[*]const u16,
    cchWideChar: i32,
    lpMultiByteStr: ?[*]u8,
    cbMultiByte: i32,
    lpDefaultChar: ?[*:0]const u8,
    lpUsedDefaultChar: ?*i32,
) callconv(abi.win_cc) i32 {
    const src = lpWideCharStr orelse return 0;
    if (cchWideChar == 0 or cbMultiByte < 0) return 0;
    const src_len: usize = if (cchWideChar < 0) sliceLenW(src, -1) + 1 else @intCast(cchWideChar);
    const out_cap: usize = @intCast(cbMultiByte);
    const writing = lpMultiByteStr != null and out_cap > 0;
    const def_ch: u8 = if (lpDefaultChar) |d| (if (d[0] != 0) d[0] else '?') else '?';
    var used_def: i32 = 0;

    var out_idx: usize = 0;
    if (CodePage == CP_UTF8) {
        var i: usize = 0;
        while (i < src_len) {
            var cp: u21 = src[i];
            if (cp >= 0xD800 and cp <= 0xDBFF and i + 1 < src_len and src[i + 1] >= 0xDC00 and src[i + 1] <= 0xDFFF) {
                cp = 0x10000 + ((@as(u21, src[i] - 0xD800) << 10) | @as(u21, src[i + 1] - 0xDC00));
                i += 2;
            } else {
                i += 1;
            }

            if (cp < 0x80) {
                if (writing) {
                    if (out_idx >= out_cap) return 0;
                    lpMultiByteStr.?[out_idx] = @intCast(cp);
                }
                out_idx += 1;
            } else if (cp < 0x800) {
                if (writing) {
                    if (out_idx + 1 >= out_cap) return 0;
                    lpMultiByteStr.?[out_idx] = @intCast(0xC0 | (cp >> 6));
                    lpMultiByteStr.?[out_idx + 1] = @intCast(0x80 | (cp & 0x3F));
                }
                out_idx += 2;
            } else if (cp < 0x10000) {
                if (writing) {
                    if (out_idx + 2 >= out_cap) return 0;
                    lpMultiByteStr.?[out_idx] = @intCast(0xE0 | (cp >> 12));
                    lpMultiByteStr.?[out_idx + 1] = @intCast(0x80 | ((cp >> 6) & 0x3F));
                    lpMultiByteStr.?[out_idx + 2] = @intCast(0x80 | (cp & 0x3F));
                }
                out_idx += 3;
            } else {
                if (writing) {
                    if (out_idx + 3 >= out_cap) return 0;
                    lpMultiByteStr.?[out_idx] = @intCast(0xF0 | (cp >> 18));
                    lpMultiByteStr.?[out_idx + 1] = @intCast(0x80 | ((cp >> 12) & 0x3F));
                    lpMultiByteStr.?[out_idx + 2] = @intCast(0x80 | ((cp >> 6) & 0x3F));
                    lpMultiByteStr.?[out_idx + 3] = @intCast(0x80 | (cp & 0x3F));
                }
                out_idx += 4;
            }
        }
    } else {
        for (0..src_len) |i| {
            const b: u8 = if (src[i] <= 0xFF) @intCast(src[i]) else blk: {
                used_def = 1;
                break :blk def_ch;
            };
            if (writing) {
                if (out_idx >= out_cap) return 0;
                lpMultiByteStr.?[out_idx] = b;
            }
            out_idx += 1;
        }
        if (lpUsedDefaultChar) |p| p.* = used_def;
    }
    return @intCast(out_idx);
}

test "unicows UTF-16 string ops, classification, and UTF-8 transcoding" {
    var buf: [32]u16 = @splat(0);
    const hello = [_:0]u16{ 'H', 'e', 'l', 'l', 'o', 0 };
    const world = [_:0]u16{ ' ', 'W', 'o', 'r', 'l', 'd', 0 };

    try std.testing.expectEqual(@as(i32, 5), lstrlenW(&hello));
    _ = lstrcpyW(&buf, &hello);
    _ = lstrcatW(&buf, &world);
    try std.testing.expectEqual(@as(i32, 11), lstrlenW(@ptrCast(&buf)));

    var lower = buf;
    _ = CharLowerW(&lower);
    try std.testing.expectEqual(@as(i32, 0), lstrcmpiW(@ptrCast(&buf), @ptrCast(&lower)));
    try std.testing.expect(lstrcmpW(@ptrCast(&buf), @ptrCast(&lower)) != 0);
    try std.testing.expectEqual(CSTR_EQUAL, CompareStringW(0, NORM_IGNORECASE, &buf, 11, &lower, 11));

    try std.testing.expectEqual(abi.dllTrue(), IsCharAlphaW('Z'));
    try std.testing.expectEqual(abi.dllFalse(), IsCharAlphaW('7'));
    try std.testing.expectEqual(abi.dllTrue(), IsCharAlphaNumericW('7'));

    var ctypes: [3]u16 = undefined;
    const sample = [_]u16{ 'A', '5', ' ' };
    try std.testing.expectEqual(abi.dllTrue(), GetStringTypeW(CT_CTYPE1, &sample, 3, &ctypes));
    try std.testing.expect((ctypes[0] & C1_UPPER) != 0);
    try std.testing.expect((ctypes[1] & C1_DIGIT) != 0);
    try std.testing.expect((ctypes[2] & C1_SPACE) != 0);

    // UTF-8 <-> UTF-16 round-trip with ASCII, 2-byte, and 4-byte surrogate pair
    const utf8_in = "Hi\xC3\xA9\xF0\x9F\x9A\x80";
    var wout: [16]u16 = @splat(0);
    const wlen = MultiByteToWideChar(CP_UTF8, 0, utf8_in.ptr, @intCast(utf8_in.len), &wout, 16);
    try std.testing.expectEqual(@as(i32, 5), wlen);
    try std.testing.expectEqual(@as(u16, 0x00E9), wout[2]);
    try std.testing.expectEqual(@as(u16, 0xD83D), wout[3]);
    try std.testing.expectEqual(@as(u16, 0xDE80), wout[4]);

    var u8out: [16]u8 = @splat(0);
    const u8len = WideCharToMultiByte(CP_UTF8, 0, &wout, wlen, &u8out, 16, null, null);
    try std.testing.expectEqual(@as(i32, @intCast(utf8_in.len)), u8len);
    try std.testing.expectEqualStrings(utf8_in, u8out[0..@intCast(u8len)]);
}
