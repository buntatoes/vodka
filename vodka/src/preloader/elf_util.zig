// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Pure freestanding ELF hashing, string, and VODKAPRELOADRESERVE parsing helpers
// shared by vodka-preloader and unit-tested under `zig build test`.

const std = @import("std");

pub const ReserveRange = struct {
    start: usize,
    end: usize,
};

pub fn elfHash(name: [*:0]const u8) u32 {
    var hash: u32 = 0;
    var i: usize = 0;
    while (name[i] != 0) : (i += 1) {
        hash = (hash << 4) +% @as(u32, name[i]);
        const hi = hash & 0xf0000000;
        hash ^= hi;
        hash ^= hi >> 24;
    }
    return hash;
}

pub fn gnuHash(name: [*:0]const u8) u32 {
    var h: u32 = 5381;
    var i: usize = 0;
    while (name[i] != 0) : (i += 1) {
        h = h *% 33 +% @as(u32, name[i]);
    }
    return h;
}

pub fn cStrEql(a: [*:0]const u8, b: [*:0]const u8) bool {
    var i: usize = 0;
    while (true) : (i += 1) {
        if (a[i] != b[i]) return false;
        if (a[i] == 0) return true;
    }
}

pub fn cStrStartsWith(str: [*:0]const u8, prefix: []const u8) bool {
    for (prefix, 0..) |ch, i| {
        if (str[i] != ch) return false;
    }
    return true;
}

pub fn cStrLen(s: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

pub const ParseReserveError = error{
    InvalidSyntax,
};

/// Parse a VODKAPRELOADRESERVE string (`<hex>-<hex>` or `0`) into a page-aligned range.
/// Returns `null` for `0` or an empty/reversed range.
pub fn parsePreloadReserve(str: [*:0]const u8, page_mask: usize) ParseReserveError!?ReserveRange {
    var result: usize = 0;
    var start: usize = 0;
    var end: usize = 0;
    var first = true;

    var i: usize = 0;
    while (str[i] != 0) : (i += 1) {
        const ch = str[i];
        if (ch >= '0' and ch <= '9') {
            result = result *% 16 +% (ch - '0');
        } else if (ch >= 'a' and ch <= 'f') {
            result = result *% 16 +% (ch - 'a' + 10);
        } else if (ch >= 'A' and ch <= 'F') {
            result = result *% 16 +% (ch - 'A' + 10);
        } else if (ch == '-') {
            if (!first) return error.InvalidSyntax;
            start = result & ~page_mask;
            result = 0;
            first = false;
        } else {
            return error.InvalidSyntax;
        }
    }

    if (!first) {
        end = (result +% page_mask) & ~page_mask;
    } else if (result != 0) {
        return error.InvalidSyntax; // Single value '0' is allowed; any other single value is invalid.
    }

    if (end <= start) return null;
    return .{ .start = start, .end = end };
}

test "elfHash and gnuHash match standard ELF symbol hashes" {
    try std.testing.expectEqual(@as(u32, 0x00000000), elfHash(""));
    try std.testing.expectEqual(@as(u32, 0x077905a6), elfHash("printf"));
    try std.testing.expect(elfHash("vodka_r_debug") != 0);
    try std.testing.expectEqual(@as(u32, 0x156b2bb8), gnuHash("printf"));
    try std.testing.expectEqual(@as(u32, 0x00001505), gnuHash(""));
}

test "parsePreloadReserve handles hex ranges, alignment, zero, and errors" {
    const mask: usize = 4096 - 1;

    const r1 = (try parsePreloadReserve("00400000-00801234", mask)).?;
    try std.testing.expectEqual(@as(usize, 0x00400000), r1.start);
    try std.testing.expectEqual(@as(usize, 0x00802000), r1.end);

    const r2 = try parsePreloadReserve("0", mask);
    try std.testing.expect(r2 == null);

    const r3 = try parsePreloadReserve("00500000-00400000", mask);
    try std.testing.expect(r3 == null);

    try std.testing.expectError(error.InvalidSyntax, parsePreloadReserve("1234", mask));
    try std.testing.expectError(error.InvalidSyntax, parsePreloadReserve("1000-2000-3000", mask));
    try std.testing.expectError(error.InvalidSyntax, parsePreloadReserve("xyz-1000", mask));
}

test "c string helpers" {
    try std.testing.expect(cStrEql("vodka_r_debug", "vodka_r_debug"));
    try std.testing.expect(!cStrEql("vodka_r_debug", "vodka_r_debug2"));
    try std.testing.expect(cStrStartsWith("VODKAPRELOADRESERVE=1000-2000", "VODKAPRELOADRESERVE="));
    try std.testing.expect(!cStrStartsWith("VODKADEBUG=1", "VODKAPRELOADRESERVE="));
    try std.testing.expectEqual(@as(usize, 5), cStrLen("vodka"));
}
