// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 10: Clean-room C11 CRT engine (snprintf formatter, strtol/strtoul/strtod,
// qsort/bsearch, strstr/memchr/strtok_r, and IEEE-754 math routines).

const std = @import("std");

pub const CmpFn = *const fn (*const anyopaque, *const anyopaque) callconv(.c) c_int;

pub fn memchrImpl(ptr: [*]const u8, ch: c_int, n: usize) ?[*]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| {
        if (ptr[i] == target) return ptr + i;
    }
    return null;
}

pub fn strstrImpl(haystack: [*:0]const u8, needle: [*:0]const u8) ?[*:0]const u8 {
    if (needle[0] == 0) return haystack;
    var i: usize = 0;
    while (haystack[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (needle[j] != 0 and haystack[i + j] == needle[j]) : (j += 1) {}
        if (needle[j] == 0) return @ptrCast(haystack + i);
    }
    return null;
}

pub fn strtokRImpl(str_opt: ?[*:0]u8, delim: [*:0]const u8, save_ptr: *?[*:0]u8) ?[*:0]u8 {
    var cur = str_opt orelse (save_ptr.* orelse return null);
    while (cur[0] != 0 and isInSet(cur[0], delim)) : (cur += 1) {}
    if (cur[0] == 0) {
        save_ptr.* = null;
        return null;
    }
    const token_start = cur;
    while (cur[0] != 0 and !isInSet(cur[0], delim)) : (cur += 1) {}
    if (cur[0] != 0) {
        cur[0] = 0;
        save_ptr.* = cur + 1;
    } else {
        save_ptr.* = null;
    }
    return token_start;
}

fn isInSet(ch: u8, set: [*:0]const u8) bool {
    var i: usize = 0;
    while (set[i] != 0) : (i += 1) {
        if (set[i] == ch) return true;
    }
    return false;
}

fn digitValue(c: u8) ?u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'z') return 10 + (c - 'a');
    if (c >= 'A' and c <= 'Z') return 10 + (c - 'A');
    return null;
}

pub fn strtollImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base_in: c_int) i64 {
    var i: usize = 0;
    while (s[i] == ' ' or s[i] == '\t' or s[i] == '\n' or s[i] == '\r' or s[i] == 0x0B or s[i] == 0x0C) : (i += 1) {}

    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    var base: u32 = if (base_in == 0) blk: {
        if (s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
            i += 2;
            break :blk 16;
        }
        if (s[i] == '0') break :blk 8;
        break :blk 10;
    } else @intCast(base_in);

    if (base == 16 and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) i += 2;
    if (base < 2 or base > 36) base = 10;

    var acc: u64 = 0;
    const start_digits = i;
    while (s[i] != 0) : (i += 1) {
        const dv = digitValue(s[i]) orelse break;
        if (dv >= base) break;
        acc = acc *| base +| dv;
    }
    if (endptr) |ep| ep.* = if (i == start_digits) s else @ptrCast(s + i);
    if (neg) {
        if (acc >= @as(u64, 1) << 63) return std.math.minInt(i64);
        return -@as(i64, @intCast(acc));
    }
    if (acc >= @as(u64, 1) << 63) return std.math.maxInt(i64);
    return @intCast(acc);
}

pub fn strtodImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8) f64 {
    var i: usize = 0;
    while (s[i] == ' ' or s[i] == '\t' or s[i] == '\n' or s[i] == '\r') : (i += 1) {}
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    var val: f64 = 0.0;
    var any = false;
    while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
        val = val * 10.0 + @as(f64, @floatFromInt(s[i] - '0'));
        any = true;
    }
    if (s[i] == '.') {
        i += 1;
        var scale: f64 = 0.1;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            val += @as(f64, @floatFromInt(s[i] - '0')) * scale;
            scale *= 0.1;
            any = true;
        }
    }
    if (any and (s[i] == 'e' or s[i] == 'E')) {
        i += 1;
        var eneg = false;
        if (s[i] == '-') {
            eneg = true;
            i += 1;
        } else if (s[i] == '+') {
            i += 1;
        }
        var exp: i32 = 0;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            exp = exp * 10 + @as(i32, s[i] - '0');
        }
        if (eneg) exp = -exp;
        val *= std.math.pow(f64, 10.0, @floatFromInt(exp));
    }
    if (endptr) |ep| ep.* = if (!any) s else @ptrCast(s + i);
    return if (neg) -val else val;
}

fn swapBytes(a: [*]u8, b: [*]u8, size: usize) void {
    for (0..size) |i| {
        const tmp = a[i];
        a[i] = b[i];
        b[i] = tmp;
    }
}

/// In-place guaranteed O(n log n) heapsort with zero stack-overflow risk.
pub fn qsortImpl(base_ptr: [*]u8, count: usize, size: usize, cmp: CmpFn) void {
    if (count < 2 or size == 0) return;

    // Build max-heap
    var start: usize = count / 2;
    while (start > 0) {
        start -= 1;
        siftDown(base_ptr, start, count, size, cmp);
    }

    // Extract elements
    var end: usize = count;
    while (end > 1) {
        end -= 1;
        swapBytes(base_ptr, base_ptr + end * size, size);
        siftDown(base_ptr, 0, end, size, cmp);
    }
}

fn siftDown(base_ptr: [*]u8, root_in: usize, end: usize, size: usize, cmp: CmpFn) void {
    var root = root_in;
    while (root * 2 + 1 < end) {
        const left = root * 2 + 1;
        var swap_idx = root;
        if (cmp(base_ptr + swap_idx * size, base_ptr + left * size) < 0) swap_idx = left;
        if (left + 1 < end and cmp(base_ptr + swap_idx * size, base_ptr + (left + 1) * size) < 0) swap_idx = left + 1;
        if (swap_idx == root) return;
        swapBytes(base_ptr + root * size, base_ptr + swap_idx * size, size);
        root = swap_idx;
    }
}

pub fn bsearchImpl(key: *const anyopaque, base_ptr: [*]const u8, count: usize, size: usize, cmp: CmpFn) ?*const anyopaque {
    var lo: usize = 0;
    var hi: usize = count;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const elem: *const anyopaque = @ptrCast(base_ptr + mid * size);
        const c = cmp(key, elem);
        if (c == 0) return elem;
        if (c < 0) hi = mid else lo = mid + 1;
    }
    return null;
}

pub const FmtArg = union(enum) {
    int: i64,
    uint: u64,
    str: []const u8,
    char: u8,
    ptr: usize,
};

/// Clean-room C-compatible printf-style formatter supporting %d/%i/%u/%x/%X/%s/%c/%p/%%,
/// width specifiers, and zero-padding.
pub fn formatSlice(dst: []u8, fmt: []const u8, args: []const FmtArg) usize {
    var out_pos: usize = 0;
    var arg_idx: usize = 0;

    const emit = struct {
        fn put(buf: []u8, pos: *usize, c: u8) void {
            if (buf.len > 0 and pos.* + 1 < buf.len) buf[pos.*] = c;
            pos.* += 1;
        }
    }.put;

    var i: usize = 0;
    while (i < fmt.len) {
        if (fmt[i] != '%') {
            emit(dst, &out_pos, fmt[i]);
            i += 1;
            continue;
        }
        i += 1;
        if (i >= fmt.len) break;
        if (fmt[i] == '%') {
            emit(dst, &out_pos, '%');
            i += 1;
            continue;
        }

        var pad_char: u8 = ' ';
        if (fmt[i] == '0') {
            pad_char = '0';
            i += 1;
        }
        var width: usize = 0;
        while (i < fmt.len and fmt[i] >= '0' and fmt[i] <= '9') : (i += 1) {
            width = width * 10 + (fmt[i] - '0');
        }
        while (i < fmt.len and (fmt[i] == 'l' or fmt[i] == 'z' or fmt[i] == 'h')) : (i += 1) {}
        if (i >= fmt.len) break;

        const spec = fmt[i];
        i += 1;
        const arg: FmtArg = if (arg_idx < args.len) blk: {
            const a = args[arg_idx];
            arg_idx += 1;
            break :blk a;
        } else .{ .uint = 0 };

        switch (spec) {
            's' => {
                const s = switch (arg) {
                    .str => |v| v,
                    else => "(null)",
                };
                if (width > s.len) {
                    for (0..width - s.len) |_| emit(dst, &out_pos, ' ');
                }
                for (s) |c| emit(dst, &out_pos, c);
            },
            'c' => {
                const ch = switch (arg) {
                    .char => |v| v,
                    .int => |v| @as(u8, @truncate(@as(u64, @bitCast(v)))),
                    else => '?',
                };
                emit(dst, &out_pos, ch);
            },
            'd', 'i' => {
                const v = switch (arg) {
                    .int => |n| n,
                    .uint => |n| @as(i64, @bitCast(n)),
                    else => 0,
                };
                var num_buf: [32]u8 = undefined;
                const neg = v < 0;
                const mag: u64 = if (neg) @intCast(-@as(i128, v)) else @intCast(v);
                const digits = formatUint(&num_buf, mag, 10, false);
                const total = digits.len + @as(usize, if (neg) 1 else 0);
                if (neg and pad_char == '0') emit(dst, &out_pos, '-');
                if (width > total) {
                    for (0..width - total) |_| emit(dst, &out_pos, pad_char);
                }
                if (neg and pad_char != '0') emit(dst, &out_pos, '-');
                for (digits) |c| emit(dst, &out_pos, c);
            },
            'u', 'x', 'X', 'p' => {
                const v: u64 = switch (arg) {
                    .uint => |n| n,
                    .int => |n| @bitCast(n),
                    .ptr => |p| @intCast(p),
                    else => 0,
                };
                const base: u64 = if (spec == 'u') 10 else 16;
                var num_buf: [32]u8 = undefined;
                const digits = formatUint(&num_buf, v, base, spec == 'X');
                if (spec == 'p') {
                    emit(dst, &out_pos, '0');
                    emit(dst, &out_pos, 'x');
                }
                if (width > digits.len) {
                    for (0..width - digits.len) |_| emit(dst, &out_pos, pad_char);
                }
                for (digits) |c| emit(dst, &out_pos, c);
            },
            else => emit(dst, &out_pos, spec),
        }
    }
    if (dst.len > 0) {
        dst[@min(out_pos, dst.len - 1)] = 0;
    }
    return out_pos;
}

fn formatUint(buf: *[32]u8, val: u64, base: u64, upper: bool) []const u8 {
    const alphabet = if (upper) "0123456789ABCDEF" else "0123456789abcdef";
    if (val == 0) {
        buf[31] = '0';
        return buf[31..32];
    }
    var v = val;
    var pos: usize = 32;
    while (v > 0 and pos > 0) : (v /= base) {
        pos -= 1;
        buf[pos] = alphabet[@intCast(v % base)];
    }
    return buf[pos..32];
}

// IEEE-754 math helpers
pub fn sinImpl(x: f64) f64 {
    return @sin(x);
}
pub fn cosImpl(x: f64) f64 {
    return @cos(x);
}
pub fn sqrtImpl(x: f64) f64 {
    return @sqrt(x);
}
pub fn floorImpl(x: f64) f64 {
    return @floor(x);
}
pub fn ceilImpl(x: f64) f64 {
    return @ceil(x);
}
pub fn fabsImpl(x: f64) f64 {
    return @abs(x);
}
pub fn powImpl(x: f64, y: f64) f64 {
    return std.math.pow(f64, x, y);
}
pub fn atan2Impl(y: f64, x: f64) f64 {
    return std.math.atan2(y, x);
}

test "crt_extended strtoll, strtod, qsort, bsearch, strtok_r, printf formatter, and math" {
    try std.testing.expectEqual(@as(i64, 0x1A2B), strtollImpl("0x1a2b", null, 0));
    try std.testing.expectEqual(@as(i64, -12345), strtollImpl("  -12345", null, 10));
    try std.testing.expectApproxEqAbs(@as(f64, -3.14159), strtodImpl(" -3.14159e0", null), 1e-6);

    const cmpI32 = struct {
        fn cmp(a: *const anyopaque, b: *const anyopaque) callconv(.c) c_int {
            const va: *const i32 = @ptrCast(@alignCast(a));
            const vb: *const i32 = @ptrCast(@alignCast(b));
            return if (va.* < vb.*) -1 else if (va.* > vb.*) 1 else 0;
        }
    }.cmp;

    var arr = [_]i32{ 42, -5, 17, 0, 99, 3, -5 };
    qsortImpl(@ptrCast(&arr), arr.len, @sizeOf(i32), cmpI32);
    try std.testing.expectEqualSlices(i32, &.{ -5, -5, 0, 3, 17, 42, 99 }, &arr);
    const key: i32 = 17;
    const found = bsearchImpl(&key, @ptrCast(&arr), arr.len, @sizeOf(i32), cmpI32);
    try std.testing.expect(found != null);

    var out: [128]u8 = @splat(0);
    const n = formatSlice(&out, "Vodka %s #%04X (%d)", &.{ .{ .str = "CRT" }, .{ .uint = 0x2A }, .{ .int = -7 } });
    try std.testing.expectEqualStrings("Vodka CRT #002A (-7)", out[0..n]);

    try std.testing.expectApproxEqAbs(@as(f64, 5.0), sqrtImpl(25.0), 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 8.0), powImpl(2.0, 3.0), 1e-9);
}
