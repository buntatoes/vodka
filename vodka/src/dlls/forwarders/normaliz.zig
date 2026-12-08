// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE normaliz.dll — Unicode NFC/NFD/NFKC/NFKD normalization & IDNA Punycode.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const NORMALIZATION_OTHER: i32 = 0;
pub const NORMALIZATION_C: i32 = 1;
pub const NORMALIZATION_D: i32 = 2;
pub const NORMALIZATION_KC: i32 = 5;
pub const NORMALIZATION_KD: i32 = 6;

pub const IDN_ALLOW_UNASSIGNED: u32 = 0x01;
pub const IDN_USE_STD3_ASCII_RULES: u32 = 0x02;

const CanonDecomp = struct {
    composed: u16,
    base: u16,
    mark: u16,
};

// Canonical decompositions for Latin-1 Supplement diacritics (U+00C0..U+00FF)
const g_canon_table = [_]CanonDecomp{
    .{ .composed = 0x00C0, .base = 'A', .mark = 0x0300 }, // À
    .{ .composed = 0x00C1, .base = 'A', .mark = 0x0301 }, // Á
    .{ .composed = 0x00C2, .base = 'A', .mark = 0x0302 }, // Â
    .{ .composed = 0x00C3, .base = 'A', .mark = 0x0303 }, // Ã
    .{ .composed = 0x00C4, .base = 'A', .mark = 0x0308 }, // Ä
    .{ .composed = 0x00C5, .base = 'A', .mark = 0x030A }, // Å
    .{ .composed = 0x00C7, .base = 'C', .mark = 0x0327 }, // Ç
    .{ .composed = 0x00C8, .base = 'E', .mark = 0x0300 }, // È
    .{ .composed = 0x00C9, .base = 'E', .mark = 0x0301 }, // É
    .{ .composed = 0x00CA, .base = 'E', .mark = 0x0302 }, // Ê
    .{ .composed = 0x00CB, .base = 'E', .mark = 0x0308 }, // Ë
    .{ .composed = 0x00CC, .base = 'I', .mark = 0x0300 }, // Ì
    .{ .composed = 0x00CD, .base = 'I', .mark = 0x0301 }, // Í
    .{ .composed = 0x00CE, .base = 'I', .mark = 0x0302 }, // Î
    .{ .composed = 0x00CF, .base = 'I', .mark = 0x0308 }, // Ï
    .{ .composed = 0x00D1, .base = 'N', .mark = 0x0303 }, // Ñ
    .{ .composed = 0x00D2, .base = 'O', .mark = 0x0300 }, // Ò
    .{ .composed = 0x00D3, .base = 'O', .mark = 0x0301 }, // Ó
    .{ .composed = 0x00D4, .base = 'O', .mark = 0x0302 }, // Ô
    .{ .composed = 0x00D5, .base = 'O', .mark = 0x0303 }, // Õ
    .{ .composed = 0x00D6, .base = 'O', .mark = 0x0308 }, // Ö
    .{ .composed = 0x00D9, .base = 'U', .mark = 0x0300 }, // Ù
    .{ .composed = 0x00DA, .base = 'U', .mark = 0x0301 }, // Ú
    .{ .composed = 0x00DB, .base = 'U', .mark = 0x0302 }, // Û
    .{ .composed = 0x00DC, .base = 'U', .mark = 0x0308 }, // Ü
    .{ .composed = 0x00DD, .base = 'Y', .mark = 0x0301 }, // Ý
    .{ .composed = 0x00E0, .base = 'a', .mark = 0x0300 }, // à
    .{ .composed = 0x00E1, .base = 'a', .mark = 0x0301 }, // á
    .{ .composed = 0x00E2, .base = 'a', .mark = 0x0302 }, // â
    .{ .composed = 0x00E3, .base = 'a', .mark = 0x0303 }, // ã
    .{ .composed = 0x00E4, .base = 'a', .mark = 0x0308 }, // ä
    .{ .composed = 0x00E5, .base = 'a', .mark = 0x030A }, // å
    .{ .composed = 0x00E7, .base = 'c', .mark = 0x0327 }, // ç
    .{ .composed = 0x00E8, .base = 'e', .mark = 0x0300 }, // è
    .{ .composed = 0x00E9, .base = 'e', .mark = 0x0301 }, // é
    .{ .composed = 0x00EA, .base = 'e', .mark = 0x0302 }, // ê
    .{ .composed = 0x00EB, .base = 'e', .mark = 0x0308 }, // ë
    .{ .composed = 0x00EC, .base = 'i', .mark = 0x0300 }, // ì
    .{ .composed = 0x00ED, .base = 'i', .mark = 0x0301 }, // í
    .{ .composed = 0x00EE, .base = 'i', .mark = 0x0302 }, // î
    .{ .composed = 0x00EF, .base = 'i', .mark = 0x0308 }, // ï
    .{ .composed = 0x00F1, .base = 'n', .mark = 0x0303 }, // ñ
    .{ .composed = 0x00F2, .base = 'o', .mark = 0x0300 }, // ò
    .{ .composed = 0x00F3, .base = 'o', .mark = 0x0301 }, // ó
    .{ .composed = 0x00F4, .base = 'o', .mark = 0x0302 }, // ô
    .{ .composed = 0x00F5, .base = 'o', .mark = 0x0303 }, // õ
    .{ .composed = 0x00F6, .base = 'o', .mark = 0x0308 }, // ö
    .{ .composed = 0x00F9, .base = 'u', .mark = 0x0300 }, // ù
    .{ .composed = 0x00FA, .base = 'u', .mark = 0x0301 }, // ú
    .{ .composed = 0x00FB, .base = 'u', .mark = 0x0302 }, // û
    .{ .composed = 0x00FC, .base = 'u', .mark = 0x0308 }, // ü
    .{ .composed = 0x00FD, .base = 'y', .mark = 0x0301 }, // ý
    .{ .composed = 0x00FF, .base = 'y', .mark = 0x0308 }, // ÿ
};

fn findCanonDecomp(ch: u16) ?CanonDecomp {
    for (g_canon_table) |e| {
        if (e.composed == ch) return e;
    }
    return null;
}

fn findCanonCompose(base: u16, mark: u16) ?u16 {
    for (g_canon_table) |e| {
        if (e.base == base and e.mark == mark) return e.composed;
    }
    return null;
}

fn combiningClass(ch: u16) u8 {
    return switch (ch) {
        0x0327 => 202, // cedilla
        0x0300...0x0314 => 230, // marks above
        else => 0,
    };
}

fn pushCodeUnit(out: []u16, len: *usize, ch: u16) void {
    if (len.* < out.len) out[len.*] = ch;
    len.* += 1;
}

fn normalizeInto(form: i32, src: []const u16, out: []u16) ?usize {
    const compat = switch (form) {
        NORMALIZATION_C, NORMALIZATION_D => false,
        NORMALIZATION_KC, NORMALIZATION_KD => true,
        else => return null,
    };
    const compose = (form == NORMALIZATION_C or form == NORMALIZATION_KC);

    var tmp: [1024]u16 = undefined;
    var tmp_len: usize = 0;

    // Step 1: Decompose (canonical + optional compatibility)
    for (src) |ch| {
        if (compat) {
            if (ch == 0x00A0) {
                pushCodeUnit(&tmp, &tmp_len, ' ');
                continue;
            }
            if (ch >= 0xFF01 and ch <= 0xFF5E) {
                pushCodeUnit(&tmp, &tmp_len, ch - 0xFF01 + 0x0021);
                continue;
            }
            if (ch == 0xFB01) { // fi ligature
                pushCodeUnit(&tmp, &tmp_len, 'f');
                pushCodeUnit(&tmp, &tmp_len, 'i');
                continue;
            }
            if (ch == 0xFB02) { // fl ligature
                pushCodeUnit(&tmp, &tmp_len, 'f');
                pushCodeUnit(&tmp, &tmp_len, 'l');
                continue;
            }
            if (ch == 0x00B2) {
                pushCodeUnit(&tmp, &tmp_len, '2');
                continue;
            }
            if (ch == 0x00B3) {
                pushCodeUnit(&tmp, &tmp_len, '3');
                continue;
            }
            if (ch == 0x00B9) {
                pushCodeUnit(&tmp, &tmp_len, '1');
                continue;
            }
        }
        if (findCanonDecomp(ch)) |d| {
            pushCodeUnit(&tmp, &tmp_len, d.base);
            pushCodeUnit(&tmp, &tmp_len, d.mark);
        } else {
            pushCodeUnit(&tmp, &tmp_len, ch);
        }
    }

    const work_len = @min(tmp_len, tmp.len);

    // Step 2: Canonical ordering of combining marks
    var i: usize = 1;
    while (i < work_len) : (i += 1) {
        const ccc = combiningClass(tmp[i]);
        if (ccc == 0) continue;
        var j = i;
        while (j > 0) : (j -= 1) {
            const prev_ccc = combiningClass(tmp[j - 1]);
            if (prev_ccc == 0 or prev_ccc <= ccc) break;
            const swap = tmp[j];
            tmp[j] = tmp[j - 1];
            tmp[j - 1] = swap;
        }
    }

    // Step 3: Optional canonical composition
    var final_len: usize = 0;
    if (!compose) {
        for (0..work_len) |k| pushCodeUnit(out, &final_len, tmp[k]);
        return final_len;
    }

    var idx: usize = 0;
    while (idx < work_len) {
        if (idx + 1 < work_len) {
            if (findCanonCompose(tmp[idx], tmp[idx + 1])) |comp| {
                pushCodeUnit(out, &final_len, comp);
                idx += 2;
                continue;
            }
        }
        pushCodeUnit(out, &final_len, tmp[idx]);
        idx += 1;
    }
    return final_len;
}

pub export fn NormalizeString(
    norm_form: i32,
    lp_src: ?[*]const u16,
    cw_src_len: i32,
    lp_dst: ?[*]u16,
    cw_dst_len: i32,
) callconv(abi.win_cc) i32 {
    const src_ptr = lp_src orelse return 0;
    if (cw_dst_len < 0) return 0;
    const nul_term = (cw_src_len == -1);
    const src_len: usize = if (nul_term) utf16.lenW(@ptrCast(src_ptr)) + 1 else if (cw_src_len >= 0) @intCast(cw_src_len) else return 0;

    var scratch: [1024]u16 = undefined;
    const req_len = normalizeInto(norm_form, src_ptr[0..src_len], &scratch) orelse return 0;

    if (cw_dst_len == 0) {
        return @intCast(req_len);
    }
    const dst_ptr = lp_dst orelse return 0;
    if (@as(usize, @intCast(cw_dst_len)) < req_len) {
        return -@as(i32, @intCast(req_len));
    }
    const copy_n = @min(req_len, scratch.len);
    @memcpy(dst_ptr[0..copy_n], scratch[0..copy_n]);
    return @intCast(copy_n);
}

pub export fn IsNormalizedString(
    norm_form: i32,
    lp_str: ?[*]const u16,
    cw_len: i32,
) callconv(abi.win_cc) abi.DllBool {
    const src_ptr = lp_str orelse return abi.dllFalse();
    const src_len: usize = if (cw_len == -1) utf16.lenW(@ptrCast(src_ptr)) else if (cw_len >= 0) @intCast(cw_len) else return abi.dllFalse();
    var scratch: [1024]u16 = undefined;
    const out_len = normalizeInto(norm_form, src_ptr[0..src_len], &scratch) orelse return abi.dllFalse();
    if (out_len != src_len) return abi.dllFalse();
    for (0..src_len) |i| {
        if (src_ptr[i] != scratch[i]) return abi.dllFalse();
    }
    return abi.dllTrue();
}

// RFC 3492 Punycode constants
const PUNY_BASE: u32 = 36;
const PUNY_TMIN: u32 = 1;
const PUNY_TMAX: u32 = 26;
const PUNY_SKEW: u32 = 38;
const PUNY_DAMP: u32 = 700;
const PUNY_INIT_BIAS: u32 = 72;
const PUNY_INIT_N: u32 = 128;

fn punyAdapt(delta_in: u32, num_points: u32, first_time: bool) u32 {
    var delta = if (first_time) delta_in / PUNY_DAMP else delta_in >> 1;
    delta += delta / num_points;
    var k: u32 = 0;
    while (delta > ((PUNY_BASE - PUNY_TMIN) * PUNY_TMAX) / 2) {
        delta /= (PUNY_BASE - PUNY_TMIN);
        k += PUNY_BASE;
    }
    return k + (((PUNY_BASE - PUNY_TMIN + 1) * delta) / (delta + PUNY_SKEW));
}

fn encodeDigit(d: u32) u16 {
    return if (d < 26) @intCast('a' + d) else @intCast('0' + (d - 26));
}

fn decodeDigit(ch: u16) ?u32 {
    if (ch >= 'a' and ch <= 'z') return ch - 'a';
    if (ch >= 'A' and ch <= 'Z') return ch - 'A';
    if (ch >= '0' and ch <= '9') return (ch - '0') + 26;
    return null;
}

fn toLowerBasic(ch: u16) u16 {
    if (ch >= 'A' and ch <= 'Z') return ch + 32;
    if (ch >= 0x00C0 and ch <= 0x00D6) return ch + 32;
    if (ch >= 0x00D8 and ch <= 0x00DE) return ch + 32;
    return ch;
}

fn isStd3ValidAsciiLabel(label: []const u16) bool {
    if (label.len == 0 or label.len > 63) return false;
    if (label[0] == '-' or label[label.len - 1] == '-') return false;
    for (label) |c| {
        const ok = (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '-';
        if (!ok) return false;
    }
    return true;
}

fn encodePunycodeLabel(label: []const u16, out: []u16, out_len: *usize) bool {
    var norm: [128]u16 = undefined;
    if (label.len > norm.len) return false;
    for (label, 0..) |c, i| norm[i] = toLowerBasic(c);
    const input = norm[0..label.len];

    var has_non_ascii = false;
    for (input) |c| {
        if (c >= 0x80) {
            has_non_ascii = true;
            break;
        }
    }
    if (!has_non_ascii) {
        for (input) |c| pushCodeUnit(out, out_len, c);
        return true;
    }

    // Emit "xn--" prefix
    const pfx = "xn--";
    for (pfx) |c| pushCodeUnit(out, out_len, c);

    var basic_count: u32 = 0;
    for (input) |c| {
        if (c < 0x80) {
            pushCodeUnit(out, out_len, c);
            basic_count += 1;
        }
    }
    var h: u32 = basic_count;
    if (basic_count > 0) pushCodeUnit(out, out_len, '-');

    var n: u32 = PUNY_INIT_N;
    var delta: u32 = 0;
    var bias: u32 = PUNY_INIT_BIAS;

    while (h < input.len) {
        var m: u32 = 0xFFFF_FFFF;
        for (input) |c| {
            if (@as(u32, c) >= n and @as(u32, c) < m) m = c;
        }
        delta += (m - n) * (h + 1);
        n = m;

        for (input) |c| {
            if (@as(u32, c) < n) {
                delta += 1;
            } else if (@as(u32, c) == n) {
                var q = delta;
                var k: u32 = PUNY_BASE;
                while (true) : (k += PUNY_BASE) {
                    const t: u32 = if (k <= bias) PUNY_TMIN else if (k >= bias + PUNY_TMAX) PUNY_TMAX else k - bias;
                    if (q < t) break;
                    pushCodeUnit(out, out_len, encodeDigit(t + ((q - t) % (PUNY_BASE - t))));
                    q = (q - t) / (PUNY_BASE - t);
                }
                pushCodeUnit(out, out_len, encodeDigit(q));
                bias = punyAdapt(delta, h + 1, h == basic_count);
                delta = 0;
                h += 1;
            }
        }
        delta += 1;
        n += 1;
    }
    return true;
}

fn decodePunycodeLabel(label: []const u16, out: []u16, out_len: *usize) bool {
    if (label.len < 4 or !utf16.eqlUtf16IgnoreCaseAscii(label[0..4], "xn--")) {
        for (label) |c| pushCodeUnit(out, out_len, c);
        return true;
    }

    const encoded = label[4..];
    var work: [128]u16 = undefined;
    var work_len: usize = 0;

    var delim: ?usize = null;
    for (encoded, 0..) |c, idx| {
        if (c == '-') delim = idx;
    }

    var in_idx: usize = 0;
    if (delim) |d| {
        if (d > work.len) return false;
        for (0..d) |j| {
            work[work_len] = encoded[j];
            work_len += 1;
        }
        in_idx = d + 1;
    }

    var n: u32 = PUNY_INIT_N;
    var i: u32 = 0;
    var bias: u32 = PUNY_INIT_BIAS;

    while (in_idx < encoded.len) {
        const old_i = i;
        var w: u32 = 1;
        var k: u32 = PUNY_BASE;
        while (true) : (k += PUNY_BASE) {
            if (in_idx >= encoded.len) return false;
            const digit = decodeDigit(encoded[in_idx]) orelse return false;
            in_idx += 1;
            i += digit * w;
            const t: u32 = if (k <= bias) PUNY_TMIN else if (k >= bias + PUNY_TMAX) PUNY_TMAX else k - bias;
            if (digit < t) break;
            w *= (PUNY_BASE - t);
        }
        const next_len: u32 = @intCast(work_len + 1);
        bias = punyAdapt(i - old_i, next_len, old_i == 0);
        n += i / next_len;
        i %= next_len;

        if (work_len >= work.len or n > 0xFFFF) return false;
        var shift = work_len;
        while (shift > i) : (shift -= 1) {
            work[shift] = work[shift - 1];
        }
        work[i] = @intCast(n);
        work_len += 1;
        i += 1;
    }

    for (0..work_len) |j| pushCodeUnit(out, out_len, work[j]);
    return true;
}

pub export fn IdnToAscii(
    dw_flags: u32,
    lp_unicode: ?[*]const u16,
    cch_unicode: i32,
    lp_ascii: ?[*]u16,
    cch_ascii: i32,
) callconv(abi.win_cc) i32 {
    const src_ptr = lp_unicode orelse return 0;
    if (cch_ascii < 0) return 0;
    const nul_term = (cch_unicode == -1);
    const raw_len: usize = if (nul_term) utf16.lenW(@ptrCast(src_ptr)) else if (cch_unicode >= 0) @intCast(cch_unicode) else return 0;
    if (raw_len == 0) return 0;

    var scratch: [512]u16 = undefined;
    var out_len: usize = 0;

    var start: usize = 0;
    var pos: usize = 0;
    while (pos <= raw_len) : (pos += 1) {
        const at_end = (pos == raw_len);
        const is_dot = !at_end and (src_ptr[pos] == '.' or src_ptr[pos] == 0x3002);
        if (at_end or is_dot) {
            const label = src_ptr[start..pos];
            if (label.len > 0) {
                const label_start = out_len;
                if (!encodePunycodeLabel(label, &scratch, &out_len)) return 0;
                if ((dw_flags & IDN_USE_STD3_ASCII_RULES) != 0) {
                    const enc_end = @min(out_len, scratch.len);
                    if (!isStd3ValidAsciiLabel(scratch[label_start..enc_end])) return 0;
                }
            }
            if (is_dot) pushCodeUnit(&scratch, &out_len, '.');
            start = pos + 1;
        }
    }
    if (nul_term) pushCodeUnit(&scratch, &out_len, 0);

    if (cch_ascii == 0) return @intCast(out_len);
    const dst_ptr = lp_ascii orelse return 0;
    if (@as(usize, @intCast(cch_ascii)) < out_len) return 0;
    const copy_n = @min(out_len, scratch.len);
    @memcpy(dst_ptr[0..copy_n], scratch[0..copy_n]);
    return @intCast(copy_n);
}

pub export fn IdnToNameprepUnicode(
    _: u32,
    lp_unicode: ?[*]const u16,
    cch_unicode: i32,
    lp_out: ?[*]u16,
    cch_out: i32,
) callconv(abi.win_cc) i32 {
    const src_ptr = lp_unicode orelse return 0;
    if (cch_out < 0) return 0;
    const nul_term = (cch_unicode == -1);
    const src_len: usize = if (nul_term) utf16.lenW(@ptrCast(src_ptr)) + 1 else if (cch_unicode >= 0) @intCast(cch_unicode) else return 0;

    var scratch: [512]u16 = undefined;
    const nlen = normalizeInto(NORMALIZATION_KC, src_ptr[0..src_len], &scratch) orelse return 0;
    const work_n = @min(nlen, scratch.len);
    for (0..work_n) |i| scratch[i] = toLowerBasic(scratch[i]);

    if (cch_out == 0) return @intCast(work_n);
    const dst_ptr = lp_out orelse return 0;
    if (@as(usize, @intCast(cch_out)) < work_n) return 0;
    @memcpy(dst_ptr[0..work_n], scratch[0..work_n]);
    return @intCast(work_n);
}

pub export fn IdnToUnicode(
    _: u32,
    lp_ascii: ?[*]const u16,
    cch_ascii: i32,
    lp_unicode: ?[*]u16,
    cch_unicode: i32,
) callconv(abi.win_cc) i32 {
    const src_ptr = lp_ascii orelse return 0;
    if (cch_unicode < 0) return 0;
    const nul_term = (cch_ascii == -1);
    const raw_len: usize = if (nul_term) utf16.lenW(@ptrCast(src_ptr)) else if (cch_ascii >= 0) @intCast(cch_ascii) else return 0;
    if (raw_len == 0) return 0;

    var scratch: [512]u16 = undefined;
    var out_len: usize = 0;

    var start: usize = 0;
    var pos: usize = 0;
    while (pos <= raw_len) : (pos += 1) {
        const at_end = (pos == raw_len);
        const is_dot = !at_end and src_ptr[pos] == '.';
        if (at_end or is_dot) {
            const label = src_ptr[start..pos];
            if (label.len > 0) {
                if (!decodePunycodeLabel(label, &scratch, &out_len)) return 0;
            }
            if (is_dot) pushCodeUnit(&scratch, &out_len, '.');
            start = pos + 1;
        }
    }
    if (nul_term) pushCodeUnit(&scratch, &out_len, 0);

    if (cch_unicode == 0) return @intCast(out_len);
    const dst_ptr = lp_unicode orelse return 0;
    if (@as(usize, @intCast(cch_unicode)) < out_len) return 0;
    const copy_n = @min(out_len, scratch.len);
    @memcpy(dst_ptr[0..copy_n], scratch[0..copy_n]);
    return @intCast(copy_n);
}

test "normaliz NFC/NFD/NFKC and IDNA Punycode round-trip" {
    // "café" precomposed (0x00E9) <-> decomposed ('e' + 0x0301)
    const cafe_nfc = [_]u16{ 'c', 'a', 'f', 0x00E9 };
    const cafe_nfd = [_]u16{ 'c', 'a', 'f', 'e', 0x0301 };

    var out: [32]u16 = @splat(0);
    const nfd_len = NormalizeString(NORMALIZATION_D, &cafe_nfc, cafe_nfc.len, &out, out.len);
    try std.testing.expectEqual(@as(i32, 5), nfd_len);
    try std.testing.expectEqualSlices(u16, &cafe_nfd, out[0..5]);

    try std.testing.expectEqual(abi.dllTrue(), IsNormalizedString(NORMALIZATION_C, &cafe_nfc, cafe_nfc.len));
    try std.testing.expectEqual(abi.dllFalse(), IsNormalizedString(NORMALIZATION_D, &cafe_nfc, cafe_nfc.len));

    const nfc_len = NormalizeString(NORMALIZATION_C, &cafe_nfd, cafe_nfd.len, &out, out.len);
    try std.testing.expectEqual(@as(i32, 4), nfc_len);
    try std.testing.expectEqualSlices(u16, &cafe_nfc, out[0..4]);

    // NFKC fullwidth 'Ａ' (0xFF21) + fi ligature (0xFB01) -> "Afi"
    const compat_in = [_]u16{ 0xFF21, 0xFB01 };
    const nfkc_len = NormalizeString(NORMALIZATION_KC, &compat_in, compat_in.len, &out, out.len);
    try std.testing.expectEqual(@as(i32, 3), nfkc_len);
    try std.testing.expectEqualSlices(u16, &[_]u16{ 'A', 'f', 'i' }, out[0..3]);

    // Punycode: "münchen.de" -> "xn--mnchen-3ya.de" -> "münchen.de"
    const domain = [_]u16{ 'm', 0x00FC, 'n', 'c', 'h', 'e', 'n', '.', 'd', 'e', 0 };
    var ascii_out: [64]u16 = @splat(0);
    const alen = IdnToAscii(IDN_USE_STD3_ASCII_RULES, &domain, -1, &ascii_out, ascii_out.len);
    try std.testing.expect(alen > 0);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(ascii_out[0..@intCast(alen - 1)], "xn--mnchen-3ya.de"));

    var uni_out: [64]u16 = @splat(0);
    const ulen = IdnToUnicode(0, &ascii_out, -1, &uni_out, uni_out.len);
    try std.testing.expectEqual(@as(i32, domain.len), ulen);
    try std.testing.expectEqualSlices(u16, &domain, uni_out[0..@intCast(ulen)]);
}
