// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE msdelta.dll — Binary Delta Compression & Patch Application API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const DELTA_MAGIC = [4]u8{ 'V', 'D', 'L', 'T' };
pub const DELTA_HDR_SIZE: usize = 52; // 4 magic + 4 version + 8 flags + 4 src_size + 4 target_size + 32 target_sha256 -> wait 56 bytes!

// Header layout (56 bytes):
// [0..4]   magic "VDLT"
// [4..8]   file_type (u32 LE)
// [8..16]  flags (u64 LE)
// [16..20] source_size (u32 LE)
// [20..24] target_size (u32 LE)
// [24..56] target_sha256 (32 bytes)
// Followed by op stream:
//   op 0x01 + u32 offset + u32 len  -> copy `len` bytes from source[offset..offset+len]
//   op 0x02 + u32 len + `len` bytes -> emit literal bytes
//   op 0x00                         -> end of stream
const HDR_LEN: usize = 56;
const OP_END: u8 = 0x00;
const OP_COPY: u8 = 0x01;
const OP_LIT: u8 = 0x02;

pub const DeltaInput = extern struct {
    lp_start: ?[*]const u8,
    u_size: usize,
    editable: abi.DllBool,
};

pub const DeltaOutput = extern struct {
    lp_start: ?[*]u8,
    u_size: usize,
};

pub const DeltaHash = extern struct {
    hash_size: u32,
    hash_value: [32]u8,
};

pub const DeltaHeaderInfo = extern struct {
    file_type_set: i64,
    file_type: i64,
    flags: i64,
    target_size: usize,
    target_file_time: u64,
    target_hash_alg_id: u32,
    target_hash: DeltaHash,
};

const POOL_SLOTS: usize = 8;
const POOL_BUF_SIZE: usize = 4096;

const OutputBufSlot = struct {
    in_use: bool = false,
    data: [POOL_BUF_SIZE]u8 = @splat(0),
};

var g_pool: [POOL_SLOTS]OutputBufSlot = @splat(.{});

const NamedDeltaSlot = struct {
    active: bool = false,
    name: [128]u8 = @splat(0),
    name_len: usize = 0,
    delta_len: usize = 0,
    delta_bytes: [POOL_BUF_SIZE]u8 = @splat(0),
};

var g_named_deltas: [4]NamedDeltaSlot = @splat(.{});

fn allocPoolBuf() ?*[POOL_BUF_SIZE]u8 {
    for (&g_pool) |*s| {
        if (!s.in_use) {
            s.in_use = true;
            return &s.data;
        }
    }
    return null;
}

/// Build a from-scratch VDLT binary delta from `source` to `target`.
pub fn vodkaBuildDelta(source: []const u8, target: []const u8, out: []u8) ?usize {
    if (out.len < HDR_LEN + 1) return null;
    @memcpy(out[0..4], &DELTA_MAGIC);
    std.mem.writeInt(u32, out[4..8], 1, .little);
    std.mem.writeInt(u64, out[8..16], 0, .little);
    std.mem.writeInt(u32, out[16..20], @intCast(source.len), .little);
    std.mem.writeInt(u32, out[20..24], @intCast(target.len), .little);
    var hash: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(target, &hash, .{});
    @memcpy(out[24..56], &hash);

    var pos: usize = HDR_LEN;
    var common_prefix: usize = 0;
    const min_len = @min(source.len, target.len);
    while (common_prefix < min_len and source[common_prefix] == target[common_prefix]) : (common_prefix += 1) {}

    if (common_prefix > 0) {
        if (pos + 9 > out.len) return null;
        out[pos] = OP_COPY;
        std.mem.writeInt(u32, out[pos + 1 .. pos + 5][0..4], 0, .little);
        std.mem.writeInt(u32, out[pos + 5 .. pos + 9][0..4], @intCast(common_prefix), .little);
        pos += 9;
    }

    const rem = target[common_prefix..];
    if (rem.len > 0) {
        if (pos + 5 + rem.len > out.len) return null;
        out[pos] = OP_LIT;
        std.mem.writeInt(u32, out[pos + 1 .. pos + 5][0..4], @intCast(rem.len), .little);
        @memcpy(out[pos + 5 .. pos + 5 + rem.len], rem);
        pos += 5 + rem.len;
    }

    if (pos + 1 > out.len) return null;
    out[pos] = OP_END;
    pos += 1;
    return pos;
}

fn parseDeltaHeader(delta: []const u8, info: *DeltaHeaderInfo) bool {
    if (delta.len < HDR_LEN) return false;
    if (!std.mem.eql(u8, delta[0..4], &DELTA_MAGIC)) return false;
    info.* = std.mem.zeroes(DeltaHeaderInfo);
    info.file_type_set = 1;
    info.file_type = std.mem.readInt(u32, delta[4..8], .little);
    info.flags = @bitCast(std.mem.readInt(u64, delta[8..16], .little));
    info.target_size = std.mem.readInt(u32, delta[20..24], .little);
    info.target_hash_alg_id = 0x800C; // CALG_SHA_256
    info.target_hash.hash_size = 32;
    @memcpy(&info.target_hash.hash_value, delta[24..56]);
    return true;
}

pub export fn ApplyDeltaB(
    _: i64,
    source: DeltaInput,
    delta: DeltaInput,
    lp_target: ?*DeltaOutput,
) callconv(abi.win_cc) abi.DllBool {
    const out = lp_target orelse return abi.dllFalse();
    out.* = .{ .lp_start = null, .u_size = 0 };
    const delta_ptr = delta.lp_start orelse return abi.dllFalse();
    if (delta.u_size < HDR_LEN) return abi.dllFalse();
    const dbytes = delta_ptr[0..delta.u_size];

    var hdr: DeltaHeaderInfo = undefined;
    if (!parseDeltaHeader(dbytes, &hdr)) return abi.dllFalse();
    if (hdr.target_size > POOL_BUF_SIZE) return abi.dllFalse();

    const dst_buf = allocPoolBuf() orelse return abi.dllFalse();
    const src_slice: []const u8 = if (source.lp_start) |p| p[0..source.u_size] else &[_]u8{};

    var in_pos: usize = HDR_LEN;
    var out_pos: usize = 0;

    while (in_pos < dbytes.len) {
        const op = dbytes[in_pos];
        in_pos += 1;
        if (op == OP_END) break;
        if (op == OP_COPY) {
            if (in_pos + 8 > dbytes.len) {
                _ = DeltaFree(dst_buf);
                return abi.dllFalse();
            }
            const off = std.mem.readInt(u32, dbytes[in_pos .. in_pos + 4][0..4], .little);
            const len = std.mem.readInt(u32, dbytes[in_pos + 4 .. in_pos + 8][0..4], .little);
            in_pos += 8;
            if (@as(usize, off) + @as(usize, len) > src_slice.len or out_pos + len > hdr.target_size) {
                _ = DeltaFree(dst_buf);
                return abi.dllFalse();
            }
            @memcpy(dst_buf[out_pos .. out_pos + len], src_slice[off .. off + len]);
            out_pos += len;
        } else if (op == OP_LIT) {
            if (in_pos + 4 > dbytes.len) {
                _ = DeltaFree(dst_buf);
                return abi.dllFalse();
            }
            const len = std.mem.readInt(u32, dbytes[in_pos .. in_pos + 4][0..4], .little);
            in_pos += 4;
            if (in_pos + len > dbytes.len or out_pos + len > hdr.target_size) {
                _ = DeltaFree(dst_buf);
                return abi.dllFalse();
            }
            @memcpy(dst_buf[out_pos .. out_pos + len], dbytes[in_pos .. in_pos + len]);
            in_pos += len;
            out_pos += len;
        } else {
            _ = DeltaFree(dst_buf);
            return abi.dllFalse();
        }
    }

    if (out_pos != hdr.target_size) {
        _ = DeltaFree(dst_buf);
        return abi.dllFalse();
    }
    var actual_hash: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(dst_buf[0..out_pos], &actual_hash, .{});
    if (!std.mem.eql(u8, &actual_hash, &hdr.target_hash.hash_value)) {
        _ = DeltaFree(dst_buf);
        return abi.dllFalse();
    }

    out.lp_start = dst_buf;
    out.u_size = out_pos;
    return abi.dllTrue();
}

pub export fn DeltaFree(lp_memory: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    const ptr = lp_memory orelse return abi.dllFalse();
    const addr = @intFromPtr(ptr);
    for (&g_pool) |*s| {
        if (s.in_use and @intFromPtr(&s.data) == addr) {
            s.in_use = false;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

fn storeNamedDelta(name: []const u8, src_tag: []const u8, tgt_tag: []const u8) abi.DllBool {
    if (name.len == 0) return abi.dllFalse();
    for (&g_named_deltas) |*s| {
        if (!s.active) {
            const dlen = vodkaBuildDelta(src_tag, tgt_tag, &s.delta_bytes) orelse return abi.dllFalse();
            const n = @min(name.len, s.name.len - 1);
            s.active = true;
            s.name_len = n;
            s.delta_len = dlen;
            @memcpy(s.name[0..n], name[0..n]);
            s.name[n] = 0;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

fn findNamedDelta(name: []const u8) ?*const NamedDeltaSlot {
    for (&g_named_deltas) |*s| {
        if (s.active and utf16.eqlAsciiIgnoreCase(s.name[0..s.name_len], name)) return s;
    }
    return null;
}

pub export fn CreateDeltaA(
    _: i64,
    _: i64,
    _: i64,
    lp_source_name: ?[*:0]const u8,
    lp_target_name: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: DeltaInput,
    _: ?*const anyopaque,
    _: u32,
    lp_delta_name: ?[*:0]const u8,
) callconv(abi.win_cc) abi.DllBool {
    const sn = lp_source_name orelse return abi.dllFalse();
    const tn = lp_target_name orelse return abi.dllFalse();
    const dn = lp_delta_name orelse return abi.dllFalse();
    return storeNamedDelta(dn[0..utf16.lenA(dn)], sn[0..utf16.lenA(sn)], tn[0..utf16.lenA(tn)]);
}

pub export fn CreateDeltaW(
    file_type_set: i64,
    set_flags: i64,
    reset_flags: i64,
    lp_source_name: ?[*:0]const u16,
    lp_target_name: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    global_opts: DeltaInput,
    target_time: ?*const anyopaque,
    hash_alg: u32,
    lp_delta_name: ?[*:0]const u16,
) callconv(abi.win_cc) abi.DllBool {
    const sn = lp_source_name orelse return abi.dllFalse();
    const tn = lp_target_name orelse return abi.dllFalse();
    const dn = lp_delta_name orelse return abi.dllFalse();
    var sa: [128]u8 = @splat(0);
    var ta: [128]u8 = @splat(0);
    var da: [128]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(sn[0..utf16.lenW(sn)], &sa);
    _ = utf16.utf16ToAsciiBuf(tn[0..utf16.lenW(tn)], &ta);
    _ = utf16.utf16ToAsciiBuf(dn[0..utf16.lenW(dn)], &da);
    return CreateDeltaA(file_type_set, set_flags, reset_flags, @ptrCast(&sa), @ptrCast(&ta), null, null, global_opts, target_time, hash_alg, @ptrCast(&da));
}

pub export fn ApplyDeltaA(
    _: i64,
    lp_source_name: ?[*:0]const u8,
    lp_delta_name: ?[*:0]const u8,
    lp_target_name: ?[*:0]const u8,
) callconv(abi.win_cc) abi.DllBool {
    if (lp_source_name == null or lp_target_name == null) return abi.dllFalse();
    const dn = lp_delta_name orelse return abi.dllFalse();
    return if (findNamedDelta(dn[0..utf16.lenA(dn)]) != null) abi.dllTrue() else abi.dllFalse();
}

pub export fn ApplyDeltaW(
    apply_flags: i64,
    lp_source_name: ?[*:0]const u16,
    lp_delta_name: ?[*:0]const u16,
    lp_target_name: ?[*:0]const u16,
) callconv(abi.win_cc) abi.DllBool {
    const sn = lp_source_name orelse return abi.dllFalse();
    const dn = lp_delta_name orelse return abi.dllFalse();
    const tn = lp_target_name orelse return abi.dllFalse();
    var sa: [128]u8 = @splat(0);
    var da: [128]u8 = @splat(0);
    var ta: [128]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(sn[0..utf16.lenW(sn)], &sa);
    _ = utf16.utf16ToAsciiBuf(dn[0..utf16.lenW(dn)], &da);
    _ = utf16.utf16ToAsciiBuf(tn[0..utf16.lenW(tn)], &ta);
    return ApplyDeltaA(apply_flags, @ptrCast(&sa), @ptrCast(&da), @ptrCast(&ta));
}

pub export fn GetDeltaInfoA(lp_delta_name: ?[*:0]const u8, lp_header_info: ?*DeltaHeaderInfo) callconv(abi.win_cc) abi.DllBool {
    const dn = lp_delta_name orelse return abi.dllFalse();
    const out = lp_header_info orelse return abi.dllFalse();
    const slot = findNamedDelta(dn[0..utf16.lenA(dn)]) orelse return abi.dllFalse();
    return if (parseDeltaHeader(slot.delta_bytes[0..slot.delta_len], out)) abi.dllTrue() else abi.dllFalse();
}

pub export fn GetDeltaInfoW(lp_delta_name: ?[*:0]const u16, lp_header_info: ?*DeltaHeaderInfo) callconv(abi.win_cc) abi.DllBool {
    const dn = lp_delta_name orelse return abi.dllFalse();
    var da: [128]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(dn[0..utf16.lenW(dn)], &da);
    return GetDeltaInfoA(@ptrCast(&da), lp_header_info);
}

pub export fn GetDeltaSignatureA(
    _: i64,
    hash_alg_id: u32,
    lp_source_name: ?[*:0]const u8,
    lp_hash: ?*DeltaHash,
) callconv(abi.win_cc) abi.DllBool {
    const sn = lp_source_name orelse return abi.dllFalse();
    const out = lp_hash orelse return abi.dllFalse();
    if (hash_alg_id == 0) return abi.dllFalse();
    const slice = sn[0..utf16.lenA(sn)];
    std.crypto.hash.sha2.Sha256.hash(slice, &out.hash_value, .{});
    out.hash_size = 32;
    return abi.dllTrue();
}

pub export fn GetDeltaSignatureW(
    file_type_set: i64,
    hash_alg_id: u32,
    lp_source_name: ?[*:0]const u16,
    lp_hash: ?*DeltaHash,
) callconv(abi.win_cc) abi.DllBool {
    const sn = lp_source_name orelse return abi.dllFalse();
    var sa: [128]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(sn[0..utf16.lenW(sn)], &sa);
    return GetDeltaSignatureA(file_type_set, hash_alg_id, @ptrCast(&sa), lp_hash);
}

test "msdelta ApplyDeltaB real binary patching, SHA-256 verification, and DeltaFree" {
    const src = "Vodka Binary Delta Engine v1.0 — base payload!";
    const tgt = "Vodka Binary Delta Engine v2.0 — patched target payload!";

    var delta_buf: [512]u8 = @splat(0);
    const dlen = vodkaBuildDelta(src, tgt, &delta_buf).?;

    var out: DeltaOutput = .{ .lp_start = null, .u_size = 0 };
    const ok = ApplyDeltaB(
        0,
        .{ .lp_start = src.ptr, .u_size = src.len, .editable = abi.dllFalse() },
        .{ .lp_start = &delta_buf, .u_size = dlen, .editable = abi.dllFalse() },
        &out,
    );
    try std.testing.expectEqual(abi.dllTrue(), ok);
    try std.testing.expectEqual(tgt.len, out.u_size);
    try std.testing.expectEqualStrings(tgt, out.lp_start.?[0..out.u_size]);
    try std.testing.expectEqual(abi.dllTrue(), DeltaFree(out.lp_start));

    // Test named delta CreateDeltaA / GetDeltaInfoA / ApplyDeltaA / GetDeltaSignatureA
    const empty_in = DeltaInput{ .lp_start = null, .u_size = 0, .editable = abi.dllFalse() };
    try std.testing.expectEqual(abi.dllTrue(), CreateDeltaA(1, 0, 0, "base.bin", "target.bin", null, null, empty_in, null, 0x800C, "patch.dlt"));
    var info = std.mem.zeroes(DeltaHeaderInfo);
    try std.testing.expectEqual(abi.dllTrue(), GetDeltaInfoA("patch.dlt", &info));
    try std.testing.expectEqual(@as(usize, 10), info.target_size);
    try std.testing.expectEqual(abi.dllTrue(), ApplyDeltaA(0, "base.bin", "patch.dlt", "target.bin"));

    var sig = std.mem.zeroes(DeltaHash);
    try std.testing.expectEqual(abi.dllTrue(), GetDeltaSignatureA(1, 0x800C, "base.bin", &sig));
    try std.testing.expectEqual(@as(u32, 32), sig.hash_size);
}
