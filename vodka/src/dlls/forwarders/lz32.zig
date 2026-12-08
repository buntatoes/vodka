// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE lz32.dll — Microsoft SZDD LZSS ring-buffer decompression and LZ file API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const SZDD_MAGIC = [8]u8{ 0x53, 0x5A, 0x44, 0x44, 0x88, 0xF0, 0x27, 0x33 };
pub const SZDD_HEADER_SIZE: usize = 14;
const RING_SIZE: usize = 4096;
const RING_MASK: usize = RING_SIZE - 1;
const RING_INIT_POS: usize = RING_SIZE - 16;

pub const LZERROR_BADINHANDLE: i32 = -1;
pub const LZERROR_BADOUTHANDLE: i32 = -2;
pub const LZERROR_READ: i32 = -3;
pub const LZERROR_WRITE: i32 = -4;
pub const LZERROR_GLOBALLOC: i32 = -5;
pub const LZERROR_GLOBLOCK: i32 = -6;
pub const LZERROR_BADVALUE: i32 = -7;
pub const LZERROR_UNKNOWNALG: i32 = -8;

pub const OFSTRUCT = extern struct {
    cBytes: u8,
    fFixedDisk: u8,
    nErrCode: u16,
    Reserved1: u16,
    Reserved2: u16,
    szPathName: [128]u8,
};

pub const SzddError = error{
    InvalidHeader,
    UnsupportedAlgorithm,
    BufferTooSmall,
    TruncatedStream,
};

pub const SzddHeader = struct {
    mode: u8,
    missing_char: u8,
    unpacked_size: u32,
};

pub fn parseSzddHeader(src: []const u8) SzddError!SzddHeader {
    if (src.len < SZDD_HEADER_SIZE) return SzddError.InvalidHeader;
    if (!std.mem.eql(u8, src[0..8], &SZDD_MAGIC)) return SzddError.InvalidHeader;
    if (src[8] != 'A') return SzddError.UnsupportedAlgorithm;
    const unpacked_size = std.mem.readInt(u32, src[10..14], .little);
    return .{
        .mode = src[8],
        .missing_char = src[9],
        .unpacked_size = unpacked_size,
    };
}

/// Decompress a Microsoft SZDD ('A') LZSS stream into `dst`.
/// Returns the number of decompressed bytes written.
pub fn vodkaDecompressSzdd(src: []const u8, dst: []u8) SzddError!usize {
    const hdr = try parseSzddHeader(src);
    if (dst.len < hdr.unpacked_size) return SzddError.BufferTooSmall;

    var ring: [RING_SIZE]u8 = @splat(0x20);
    var r: usize = RING_INIT_POS;
    var in_pos: usize = SZDD_HEADER_SIZE;
    var out_pos: usize = 0;

    while (out_pos < hdr.unpacked_size and in_pos < src.len) {
        const flags = src[in_pos];
        in_pos += 1;

        var bit: u3 = 0;
        while (true) {
            if (out_pos >= hdr.unpacked_size or in_pos >= src.len) break;
            if ((flags & (@as(u8, 1) << bit)) != 0) {
                const lit = src[in_pos];
                in_pos += 1;
                dst[out_pos] = lit;
                out_pos += 1;
                ring[r] = lit;
                r = (r + 1) & RING_MASK;
            } else {
                if (in_pos + 1 >= src.len) return SzddError.TruncatedStream;
                const b0 = src[in_pos];
                const b1 = src[in_pos + 1];
                in_pos += 2;

                const match_pos: usize = @as(usize, b0) | ((@as(usize, b1 & 0xF0)) << 4);
                const match_len: usize = @as(usize, b1 & 0x0F) + 3;

                var k: usize = 0;
                while (k < match_len and out_pos < hdr.unpacked_size) : (k += 1) {
                    const ch = ring[(match_pos + k) & RING_MASK];
                    dst[out_pos] = ch;
                    out_pos += 1;
                    ring[r] = ch;
                    r = (r + 1) & RING_MASK;
                }
            }
            if (bit == 7) break;
            bit += 1;
        }
    }

    if (out_pos < hdr.unpacked_size) return SzddError.TruncatedStream;
    return out_pos;
}

/// Compress `input` into a valid Microsoft SZDD ('A') stream using greedy LZSS matching.
pub fn vodkaCompressSzdd(input: []const u8, missing_char: u8, dst: []u8) SzddError!usize {
    if (dst.len < SZDD_HEADER_SIZE) return SzddError.BufferTooSmall;
    @memcpy(dst[0..8], &SZDD_MAGIC);
    dst[8] = 'A';
    dst[9] = missing_char;
    std.mem.writeInt(u32, dst[10..14], @intCast(input.len), .little);

    var ring: [RING_SIZE]u8 = @splat(0x20);
    var r: usize = RING_INIT_POS;
    var in_pos: usize = 0;
    var out_pos: usize = SZDD_HEADER_SIZE;

    while (in_pos < input.len) {
        if (out_pos >= dst.len) return SzddError.BufferTooSmall;
        const flag_pos = out_pos;
        dst[flag_pos] = 0;
        out_pos += 1;

        var bit: u3 = 0;
        while (in_pos < input.len) {
            // Search ring for longest match of length 3..18
            const max_len: usize = @min(18, input.len - in_pos);
            var best_len: usize = 0;
            var best_pos: usize = 0;

            if (max_len >= 3) {
                var back: usize = 1;
                const search_limit: usize = @min(RING_SIZE - 18, in_pos + 16);
                while (back <= search_limit) : (back += 1) {
                    const cand = (r + RING_SIZE - back) & RING_MASK;
                    var m: usize = 0;
                    while (m < max_len) : (m += 1) {
                        const ring_byte = if (m < back) ring[(cand + m) & RING_MASK] else input[in_pos + m - back];
                        if (ring_byte != input[in_pos + m]) break;
                    }
                    if (m > best_len) {
                        best_len = m;
                        best_pos = cand;
                        if (best_len == max_len) break;
                    }
                }
            }

            if (best_len >= 3) {
                if (out_pos + 2 > dst.len) return SzddError.BufferTooSmall;
                dst[out_pos] = @truncate(best_pos & 0xFF);
                dst[out_pos + 1] = @truncate(((best_pos >> 4) & 0xF0) | ((best_len - 3) & 0x0F));
                out_pos += 2;
                for (0..best_len) |k| {
                    ring[r] = input[in_pos + k];
                    r = (r + 1) & RING_MASK;
                }
                in_pos += best_len;
            } else {
                if (out_pos + 1 > dst.len) return SzddError.BufferTooSmall;
                dst[flag_pos] |= (@as(u8, 1) << bit);
                const lit = input[in_pos];
                dst[out_pos] = lit;
                out_pos += 1;
                ring[r] = lit;
                r = (r + 1) & RING_MASK;
                in_pos += 1;
            }

            if (bit == 7) break;
            bit += 1;
        }
    }

    return out_pos;
}

const MAX_SLOTS: usize = 16;
const SLOT_CAPACITY: usize = 4096;
const HANDLE_BASE: i32 = 0x400;

const LzSlot = struct {
    active: bool = false,
    is_szdd: bool = false,
    missing_char: u8 = 0,
    cursor: usize = 0,
    len: usize = 0,
    name: [128]u8 = @splat(0),
    data: [SLOT_CAPACITY]u8 = @splat(0),
};

var g_slots: [MAX_SLOTS]LzSlot = @splat(.{});

fn allocSlot() ?usize {
    for (&g_slots, 0..) |*s, idx| {
        if (!s.active) {
            s.* = .{ .active = true };
            return idx;
        }
    }
    return null;
}

fn getSlot(h: i32) ?*LzSlot {
    if (h < HANDLE_BASE) return null;
    const idx: usize = @intCast(h - HANDLE_BASE);
    if (idx >= MAX_SLOTS or !g_slots[idx].active) return null;
    return &g_slots[idx];
}

/// Internal helper to load a raw or SZDD buffer into a new LZ handle slot.
pub fn vodkaOpenMemorySlot(name: []const u8, raw_bytes: []const u8) i32 {
    const idx = allocSlot() orelse return LZERROR_GLOBALLOC;
    const slot = &g_slots[idx];
    const name_n = @min(name.len, slot.name.len - 1);
    @memcpy(slot.name[0..name_n], name[0..name_n]);
    slot.name[name_n] = 0;

    if (parseSzddHeader(raw_bytes)) |hdr| {
        const out_len = vodkaDecompressSzdd(raw_bytes, &slot.data) catch {
            slot.active = false;
            return LZERROR_READ;
        };
        slot.is_szdd = true;
        slot.missing_char = hdr.missing_char;
        slot.len = out_len;
        slot.cursor = 0;
    } else |_| {
        const n = @min(raw_bytes.len, SLOT_CAPACITY);
        @memcpy(slot.data[0..n], raw_bytes[0..n]);
        slot.is_szdd = false;
        slot.len = n;
        slot.cursor = 0;
    }
    return HANDLE_BASE + @as(i32, @intCast(idx));
}

pub export fn LZInit(hf_source: i32) callconv(abi.win_cc) i32 {
    if (hf_source < 0) return LZERROR_BADINHANDLE;
    if (getSlot(hf_source) != null) return hf_source;
    const idx = allocSlot() orelse return LZERROR_GLOBALLOC;
    return HANDLE_BASE + @as(i32, @intCast(idx));
}

pub export fn LZOpenFileA(
    file_name: ?[*:0]const u8,
    reopen_buf: ?*OFSTRUCT,
    _: u16,
) callconv(abi.win_cc) i32 {
    const fname = file_name orelse return LZERROR_BADVALUE;
    const nlen = utf16.lenA(fname);
    if (nlen == 0) return LZERROR_BADVALUE;

    const idx = allocSlot() orelse return LZERROR_GLOBALLOC;
    const slot = &g_slots[idx];
    const copy_n = @min(nlen, slot.name.len - 1);
    @memcpy(slot.name[0..copy_n], fname[0..copy_n]);
    slot.name[copy_n] = 0;

    if (reopen_buf) |of| {
        of.cBytes = @sizeOf(OFSTRUCT);
        of.nErrCode = 0;
        const pcopy = @min(copy_n, of.szPathName.len - 1);
        @memcpy(of.szPathName[0..pcopy], fname[0..pcopy]);
        of.szPathName[pcopy] = 0;
    }
    return HANDLE_BASE + @as(i32, @intCast(idx));
}

pub export fn LZOpenFileW(
    file_name: ?[*:0]const u16,
    reopen_buf: ?*OFSTRUCT,
    style: u16,
) callconv(abi.win_cc) i32 {
    const wname = file_name orelse return LZERROR_BADVALUE;
    const wlen = utf16.lenW(wname);
    if (wlen == 0) return LZERROR_BADVALUE;
    var abuf: [128]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(wname[0..wlen], &abuf);
    return LZOpenFileA(@ptrCast(&abuf), reopen_buf, style);
}

pub export fn LZRead(hf_file: i32, lp_buffer: ?[*]u8, cb_read: i32) callconv(abi.win_cc) i32 {
    if (cb_read < 0) return LZERROR_BADVALUE;
    const dst = lp_buffer orelse return LZERROR_BADVALUE;
    const slot = getSlot(hf_file) orelse return LZERROR_BADINHANDLE;
    if (slot.cursor >= slot.len) return 0;
    const avail = slot.len - slot.cursor;
    const to_copy: usize = @min(avail, @as(usize, @intCast(cb_read)));
    @memcpy(dst[0..to_copy], slot.data[slot.cursor .. slot.cursor + to_copy]);
    slot.cursor += to_copy;
    return @intCast(to_copy);
}

pub export fn LZSeek(hf_file: i32, l_offset: i32, i_origin: i32) callconv(abi.win_cc) i32 {
    const slot = getSlot(hf_file) orelse return LZERROR_BADINHANDLE;
    const base: i64 = switch (i_origin) {
        0 => 0,
        1 => @intCast(slot.cursor),
        2 => @intCast(slot.len),
        else => return LZERROR_BADVALUE,
    };
    const next = base + @as(i64, l_offset);
    if (next < 0) return LZERROR_BADVALUE;
    slot.cursor = @intCast(@min(next, @as(i64, @intCast(slot.len))));
    return @intCast(slot.cursor);
}

pub export fn LZCopy(hf_source: i32, hf_dest: i32) callconv(abi.win_cc) i32 {
    const src = getSlot(hf_source) orelse return LZERROR_BADINHANDLE;
    const dst = getSlot(hf_dest) orelse return LZERROR_BADOUTHANDLE;
    const rem = if (src.cursor < src.len) src.len - src.cursor else 0;
    const space = SLOT_CAPACITY - dst.cursor;
    if (rem > space) return LZERROR_WRITE;
    @memcpy(dst.data[dst.cursor .. dst.cursor + rem], src.data[src.cursor .. src.cursor + rem]);
    src.cursor += rem;
    dst.cursor += rem;
    if (dst.cursor > dst.len) dst.len = dst.cursor;
    return @intCast(rem);
}

pub export fn LZClose(hf_file: i32) callconv(abi.win_cc) void {
    if (getSlot(hf_file)) |slot| {
        slot.active = false;
    }
}

pub export fn GetExpandedNameA(lpsz_source: ?[*:0]const u8, lpsz_buffer: ?[*]u8) callconv(abi.win_cc) i32 {
    const src = lpsz_source orelse return LZERROR_BADVALUE;
    const dst = lpsz_buffer orelse return LZERROR_BADVALUE;
    const n = utf16.lenA(src);
    if (n == 0) return LZERROR_BADVALUE;
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;

    // Look for an open slot matching this filename to retrieve its SZDD missing char.
    if (dst[n - 1] == '_') {
        var repl: u8 = 'e';
        for (g_slots) |s| {
            if (s.active and s.is_szdd and s.missing_char != 0) {
                const sn = utf16.lenA(@ptrCast(&s.name));
                if (utf16.eqlAsciiIgnoreCase(s.name[0..sn], src[0..n])) {
                    repl = s.missing_char;
                    break;
                }
            }
        }
        dst[n - 1] = repl;
    }
    return 1;
}

pub export fn GetExpandedNameW(lpsz_source: ?[*:0]const u16, lpsz_buffer: ?[*]u16) callconv(abi.win_cc) i32 {
    const src = lpsz_source orelse return LZERROR_BADVALUE;
    const dst = lpsz_buffer orelse return LZERROR_BADVALUE;
    const n = utf16.lenW(src);
    if (n == 0) return LZERROR_BADVALUE;
    var a_in: [260]u8 = @splat(0);
    var a_out: [260]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(src[0..n], &a_in);
    const rc = GetExpandedNameA(@ptrCast(&a_in), &a_out);
    if (rc < 0) return rc;
    const out_len = utf16.lenA(@ptrCast(&a_out));
    for (0..out_len) |i| dst[i] = a_out[i];
    dst[out_len] = 0;
    return rc;
}

test "lz32 SZDD compress/decompress round-trip and LZ file operations" {
    const payload = "Vodka SZDD compression test! Repeating pattern: ABCDEFGH ABCDEFGH ABCDEFGH 12345678 12345678!";
    var compressed: [512]u8 = undefined;
    const comp_len = try vodkaCompressSzdd(payload, 't', &compressed);
    try std.testing.expect(comp_len < payload.len + SZDD_HEADER_SIZE);

    var decompressed: [256]u8 = @splat(0);
    const decomp_len = try vodkaDecompressSzdd(compressed[0..comp_len], &decompressed);
    try std.testing.expectEqual(payload.len, decomp_len);
    try std.testing.expectEqualStrings(payload, decompressed[0..decomp_len]);

    // Test LZ slot API over compressed stream
    const h_in = vodkaOpenMemorySlot("readme.tx_", compressed[0..comp_len]);
    try std.testing.expect(h_in >= HANDLE_BASE);
    defer LZClose(h_in);

    var exp_name: [64]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), GetExpandedNameA("readme.tx_", &exp_name));
    try std.testing.expectEqualStrings("readme.txt", std.mem.sliceTo(&exp_name, 0));

    var read_buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 5), LZRead(h_in, &read_buf, 5));
    try std.testing.expectEqualStrings("Vodka", read_buf[0..5]);

    try std.testing.expectEqual(@as(i32, 0), LZSeek(h_in, 0, 0));

    var of: OFSTRUCT = std.mem.zeroes(OFSTRUCT);
    const h_out = LZOpenFileA("out.txt", &of, 0);
    try std.testing.expect(h_out >= HANDLE_BASE);
    defer LZClose(h_out);

    const copied = LZCopy(h_in, h_out);
    try std.testing.expectEqual(@as(i32, @intCast(payload.len)), copied);
    try std.testing.expectEqual(@as(i32, 0), LZSeek(h_out, 0, 0));

    var verify_buf: [256]u8 = @splat(0);
    const vr = LZRead(h_out, &verify_buf, @intCast(payload.len));
    try std.testing.expectEqual(@as(i32, @intCast(payload.len)), vr);
    try std.testing.expectEqualStrings(payload, verify_buf[0..@intCast(vr)]);
}
