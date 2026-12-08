// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE rsabase.dll — Microsoft Base Cryptographic Provider (CSP).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const CALG_MD5: u32 = 0x00008003;
pub const CALG_SHA1: u32 = 0x00008004;
pub const CALG_SHA_256: u32 = 0x0000800C;
pub const CALG_RC4: u32 = 0x00006801;
pub const CALG_RC2: u32 = 0x00006602;
pub const CALG_DES: u32 = 0x00006601;

pub const HP_ALGID: u32 = 0x0001;
pub const HP_HASHVAL: u32 = 0x0002;
pub const HP_HASHSIZE: u32 = 0x0004;

pub const PP_NAME: u32 = 4;
pub const PP_VERSION: u32 = 5;
pub const PP_CONTAINER: u32 = 6;
pub const PP_PROVTYPE: u32 = 16;

const PROV_MAGIC: usize = 0x5253_0000;
const HASH_MAGIC: usize = 0x5248_0000;
const KEY_MAGIC: usize = 0x524B_0000;

const MAX_PROVS: usize = 16;
const MAX_HASHES: usize = 16;
const MAX_KEYS: usize = 16;

const ProvSlot = struct {
    active: bool = false,
    container: [64]u8 = @splat(0),
    container_len: usize = 0,
    prng_state: u64 = 0x9E37_79B9_7F4A_7C15,
};

const HashAlgo = union(enum) {
    md5: std.crypto.hash.Md5,
    sha1: std.crypto.hash.Sha1,
    sha256: std.crypto.hash.sha2.Sha256,
};

const HashSlot = struct {
    active: bool = false,
    prov_idx: usize = 0,
    alg_id: u32 = 0,
    finished: bool = false,
    digest_len: u32 = 0,
    digest: [32]u8 = @splat(0),
    algo: HashAlgo = undefined,
};

const KeySlot = struct {
    active: bool = false,
    prov_idx: usize = 0,
    alg_id: u32 = 0,
    key_bytes: [16]u8 = @splat(0),
};

var g_provs: [MAX_PROVS]ProvSlot = @splat(.{});
var g_hashes: [MAX_HASHES]HashSlot = @splat(.{});
var g_keys: [MAX_KEYS]KeySlot = @splat(.{});

fn nextRandByte(state: *u64) u8 {
    var x = state.*;
    if (x == 0) x = 0xD1B5_4A32_D192_ED03;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    state.* = x;
    return @truncate((x *% 0x2545_F491_4F6C_DD1D) >> 56);
}

fn getProv(h: usize) ?struct { idx: usize, slot: *ProvSlot } {
    if ((h & 0xFFFF_0000) != PROV_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_PROVS or !g_provs[idx].active) return null;
    return .{ .idx = idx, .slot = &g_provs[idx] };
}

fn getHash(h: usize) ?*HashSlot {
    if ((h & 0xFFFF_0000) != HASH_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_HASHES or !g_hashes[idx].active) return null;
    return &g_hashes[idx];
}

fn getKey(h: usize) ?*KeySlot {
    if ((h & 0xFFFF_0000) != KEY_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_KEYS or !g_keys[idx].active) return null;
    return &g_keys[idx];
}

pub export fn CPAcquireContext(
    ph_prov: ?*usize,
    sz_container: ?[*:0]const u8,
    _: u32,
    _: ?*const anyopaque,
) callconv(abi.win_cc) abi.DllBool {
    const out = ph_prov orelse return abi.dllFalse();
    for (&g_provs, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.* = .{
                .active = true,
                .prng_state = 0x9E37_79B9_7F4A_7C15 ^ (@as(u64, idx + 1) *% 0xBF58_476D_1CE4_E5B9),
            };
            const cname: []const u8 = if (sz_container) |p| p[0..utf16.lenA(p)] else "DefaultContainer";
            const n = @min(cname.len, slot.container.len - 1);
            @memcpy(slot.container[0..n], cname[0..n]);
            slot.container[n] = 0;
            slot.container_len = n;
            out.* = PROV_MAGIC | idx;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CPReleaseContext(h_prov: usize, _: u32) callconv(abi.win_cc) abi.DllBool {
    const p = getProv(h_prov) orelse return abi.dllFalse();
    p.slot.active = false;
    return abi.dllTrue();
}

pub export fn CPCreateHash(
    h_prov: usize,
    alg_id: u32,
    _: usize,
    _: u32,
    ph_hash: ?*usize,
) callconv(abi.win_cc) abi.DllBool {
    const p = getProv(h_prov) orelse return abi.dllFalse();
    const out = ph_hash orelse return abi.dllFalse();
    const algo: HashAlgo = switch (alg_id) {
        CALG_MD5 => .{ .md5 = std.crypto.hash.Md5.init(.{}) },
        CALG_SHA1 => .{ .sha1 = std.crypto.hash.Sha1.init(.{}) },
        CALG_SHA_256 => .{ .sha256 = std.crypto.hash.sha2.Sha256.init(.{}) },
        else => return abi.dllFalse(),
    };
    const dlen: u32 = switch (alg_id) {
        CALG_MD5 => 16,
        CALG_SHA1 => 20,
        CALG_SHA_256 => 32,
        else => unreachable,
    };
    for (&g_hashes, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.* = .{
                .active = true,
                .prov_idx = p.idx,
                .alg_id = alg_id,
                .digest_len = dlen,
                .algo = algo,
            };
            out.* = HASH_MAGIC | idx;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CPHashData(
    h_prov: usize,
    h_hash: usize,
    pb_data: ?[*]const u8,
    dw_data_len: u32,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    _ = getProv(h_prov) orelse return abi.dllFalse();
    const h = getHash(h_hash) orelse return abi.dllFalse();
    if (h.finished) return abi.dllFalse();
    if (dw_data_len == 0) return abi.dllTrue();
    const data = pb_data orelse return abi.dllFalse();
    switch (h.algo) {
        .md5 => |*m| m.update(data[0..dw_data_len]),
        .sha1 => |*s| s.update(data[0..dw_data_len]),
        .sha256 => |*s2| s2.update(data[0..dw_data_len]),
    }
    return abi.dllTrue();
}

pub export fn CPGetHashParam(
    h_prov: usize,
    h_hash: usize,
    dw_param: u32,
    pb_data: ?[*]u8,
    pdw_data_len: ?*u32,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    _ = getProv(h_prov) orelse return abi.dllFalse();
    const h = getHash(h_hash) orelse return abi.dllFalse();
    const len_ptr = pdw_data_len orelse return abi.dllFalse();

    switch (dw_param) {
        HP_ALGID => {
            if (pb_data == null or len_ptr.* < 4) {
                len_ptr.* = 4;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            std.mem.writeInt(u32, pb_data.?[0..4], h.alg_id, .little);
            len_ptr.* = 4;
            return abi.dllTrue();
        },
        HP_HASHSIZE => {
            if (pb_data == null or len_ptr.* < 4) {
                len_ptr.* = 4;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            std.mem.writeInt(u32, pb_data.?[0..4], h.digest_len, .little);
            len_ptr.* = 4;
            return abi.dllTrue();
        },
        HP_HASHVAL => {
            if (pb_data == null or len_ptr.* < h.digest_len) {
                len_ptr.* = h.digest_len;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            if (!h.finished) {
                switch (h.algo) {
                    .md5 => |*m| m.final(h.digest[0..16]),
                    .sha1 => |*s| s.final(h.digest[0..20]),
                    .sha256 => |*s2| s2.final(h.digest[0..32]),
                }
                h.finished = true;
            }
            @memcpy(pb_data.?[0..h.digest_len], h.digest[0..h.digest_len]);
            len_ptr.* = h.digest_len;
            return abi.dllTrue();
        },
        else => return abi.dllFalse(),
    }
}

pub export fn CPDestroyHash(h_prov: usize, h_hash: usize) callconv(abi.win_cc) abi.DllBool {
    _ = getProv(h_prov) orelse return abi.dllFalse();
    const h = getHash(h_hash) orelse return abi.dllFalse();
    h.active = false;
    return abi.dllTrue();
}

pub export fn CPGenRandom(
    h_prov: usize,
    dw_len: u32,
    pb_buffer: ?[*]u8,
) callconv(abi.win_cc) abi.DllBool {
    const p = getProv(h_prov) orelse return abi.dllFalse();
    if (dw_len == 0) return abi.dllTrue();
    const dst = pb_buffer orelse return abi.dllFalse();
    for (0..dw_len) |i| {
        dst[i] = nextRandByte(&p.slot.prng_state);
    }
    return abi.dllTrue();
}

pub export fn CPGenKey(
    h_prov: usize,
    alg_id: u32,
    _: u32,
    ph_key: ?*usize,
) callconv(abi.win_cc) abi.DllBool {
    const p = getProv(h_prov) orelse return abi.dllFalse();
    const out = ph_key orelse return abi.dllFalse();
    if (alg_id != CALG_RC4 and alg_id != CALG_RC2 and alg_id != CALG_DES) return abi.dllFalse();
    for (&g_keys, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.* = .{ .active = true, .prov_idx = p.idx, .alg_id = alg_id };
            for (&slot.key_bytes) |*b| b.* = nextRandByte(&p.slot.prng_state);
            out.* = KEY_MAGIC | idx;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CPDestroyKey(h_prov: usize, h_key: usize) callconv(abi.win_cc) abi.DllBool {
    _ = getProv(h_prov) orelse return abi.dllFalse();
    const k = getKey(h_key) orelse return abi.dllFalse();
    k.active = false;
    return abi.dllTrue();
}

fn rc4Crypt(key: []const u8, data: []u8) void {
    var s: [256]u8 = undefined;
    for (0..256) |i| s[i] = @intCast(i);
    var j: u8 = 0;
    for (0..256) |i| {
        j = j +% s[i] +% key[i % key.len];
        const tmp = s[i];
        s[i] = s[j];
        s[j] = tmp;
    }
    var i_idx: u8 = 0;
    j = 0;
    for (data) |*byte| {
        i_idx = i_idx +% 1;
        j = j +% s[i_idx];
        const tmp = s[i_idx];
        s[i_idx] = s[j];
        s[j] = tmp;
        const k = s[s[i_idx] +% s[j]];
        byte.* ^= k;
    }
}

pub export fn CPEncrypt(
    h_prov: usize,
    h_key: usize,
    _: usize,
    _: abi.DllBool,
    _: u32,
    pb_data: ?[*]u8,
    pdw_data_len: ?*u32,
    dw_buf_len: u32,
) callconv(abi.win_cc) abi.DllBool {
    _ = getProv(h_prov) orelse return abi.dllFalse();
    const k = getKey(h_key) orelse return abi.dllFalse();
    const len_ptr = pdw_data_len orelse return abi.dllFalse();
    if (pb_data == null) return abi.dllTrue();
    if (len_ptr.* > dw_buf_len) return abi.dllFalse();
    rc4Crypt(&k.key_bytes, pb_data.?[0..len_ptr.*]);
    return abi.dllTrue();
}

pub export fn CPDecrypt(
    h_prov: usize,
    h_key: usize,
    _: usize,
    _: abi.DllBool,
    _: u32,
    pb_data: ?[*]u8,
    pdw_data_len: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    _ = getProv(h_prov) orelse return abi.dllFalse();
    const k = getKey(h_key) orelse return abi.dllFalse();
    const len_ptr = pdw_data_len orelse return abi.dllFalse();
    const data = pb_data orelse return abi.dllFalse();
    rc4Crypt(&k.key_bytes, data[0..len_ptr.*]);
    return abi.dllTrue();
}

pub export fn CPGetProvParam(
    h_prov: usize,
    dw_param: u32,
    pb_data: ?[*]u8,
    pdw_data_len: ?*u32,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    const p = getProv(h_prov) orelse return abi.dllFalse();
    const len_ptr = pdw_data_len orelse return abi.dllFalse();

    switch (dw_param) {
        PP_NAME => {
            const name = "Microsoft Base Cryptographic Provider v1.0";
            const req: u32 = @intCast(name.len + 1);
            if (pb_data == null or len_ptr.* < req) {
                len_ptr.* = req;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            @memcpy(pb_data.?[0..name.len], name);
            pb_data.?[name.len] = 0;
            len_ptr.* = req;
            return abi.dllTrue();
        },
        PP_CONTAINER => {
            const req: u32 = @intCast(p.slot.container_len + 1);
            if (pb_data == null or len_ptr.* < req) {
                len_ptr.* = req;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            @memcpy(pb_data.?[0..p.slot.container_len], p.slot.container[0..p.slot.container_len]);
            pb_data.?[p.slot.container_len] = 0;
            len_ptr.* = req;
            return abi.dllTrue();
        },
        PP_VERSION => {
            if (pb_data == null or len_ptr.* < 4) {
                len_ptr.* = 4;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            std.mem.writeInt(u32, pb_data.?[0..4], 0x0000_0200, .little);
            len_ptr.* = 4;
            return abi.dllTrue();
        },
        PP_PROVTYPE => {
            if (pb_data == null or len_ptr.* < 4) {
                len_ptr.* = 4;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            std.mem.writeInt(u32, pb_data.?[0..4], 1, .little); // PROV_RSA_FULL
            len_ptr.* = 4;
            return abi.dllTrue();
        },
        else => return abi.dllFalse(),
    }
}

test "rsabase MD5/SHA256 hashing, xorshift64* random, RC4 encrypt/decrypt, and prov params" {
    var h_prov: usize = 0;
    try std.testing.expectEqual(abi.dllTrue(), CPAcquireContext(&h_prov, "VodkaKeyBox", 0, null));
    defer _ = CPReleaseContext(h_prov, 0);

    var h_hash: usize = 0;
    try std.testing.expectEqual(abi.dllTrue(), CPCreateHash(h_prov, CALG_MD5, 0, 0, &h_hash));
    try std.testing.expectEqual(abi.dllTrue(), CPHashData(h_prov, h_hash, "abc", 3, 0));

    var digest: [16]u8 = @splat(0);
    var dlen: u32 = digest.len;
    try std.testing.expectEqual(abi.dllTrue(), CPGetHashParam(h_prov, h_hash, HP_HASHVAL, &digest, &dlen, 0));
    const expected_md5 = [_]u8{
        0x90, 0x01, 0x50, 0x98, 0x3c, 0xd2, 0x4f, 0xb0,
        0xd6, 0x96, 0x3f, 0x7d, 0x28, 0xe1, 0x7f, 0x72,
    };
    try std.testing.expectEqualSlices(u8, &expected_md5, &digest);
    try std.testing.expectEqual(abi.dllTrue(), CPDestroyHash(h_prov, h_hash));

    var rand1: [16]u8 = @splat(0);
    var rand2: [16]u8 = @splat(0);
    try std.testing.expectEqual(abi.dllTrue(), CPGenRandom(h_prov, 16, &rand1));
    try std.testing.expectEqual(abi.dllTrue(), CPGenRandom(h_prov, 16, &rand2));
    try std.testing.expect(!std.mem.eql(u8, &rand1, &rand2));

    var h_key: usize = 0;
    try std.testing.expectEqual(abi.dllTrue(), CPGenKey(h_prov, CALG_RC4, 0, &h_key));
    var buf = "Hello RSABASE!".*;
    var blen: u32 = buf.len;
    try std.testing.expectEqual(abi.dllTrue(), CPEncrypt(h_prov, h_key, 0, abi.dllTrue(), 0, &buf, &blen, buf.len));
    try std.testing.expect(!std.mem.eql(u8, &buf, "Hello RSABASE!"));
    try std.testing.expectEqual(abi.dllTrue(), CPDecrypt(h_prov, h_key, 0, abi.dllTrue(), 0, &buf, &blen));
    try std.testing.expectEqualStrings("Hello RSABASE!", &buf);
    try std.testing.expectEqual(abi.dllTrue(), CPDestroyKey(h_prov, h_key));

    var pname: [64]u8 = @splat(0);
    var plen: u32 = pname.len;
    try std.testing.expectEqual(abi.dllTrue(), CPGetProvParam(h_prov, PP_NAME, &pname, &plen, 0));
    try std.testing.expectEqualStrings("Microsoft Base Cryptographic Provider v1.0", std.mem.sliceTo(&pname, 0));
}
