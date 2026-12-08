// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE cryptdll.dll — Kerberos crypto/checksum registry and MD5 API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const MD5_CTX = extern struct {
    i: [2]u32,
    buf: [4]u32,
    in: [64]u8,
    digest: [16]u8,
};

const MD5_SLOT_MAGIC: u32 = 0x4D44_3556;
const MAX_MD5_SLOTS: usize = 32;

const Md5Slot = struct {
    active: bool = false,
    hasher: std.crypto.hash.Md5 = undefined,
};

var g_md5_slots: [MAX_MD5_SLOTS]Md5Slot = @splat(.{});

pub export fn MD5Init(ctx: ?*MD5_CTX) callconv(abi.win_cc) void {
    const c = ctx orelse return;
    c.* = std.mem.zeroes(MD5_CTX);
    for (&g_md5_slots, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.active = true;
            slot.hasher = std.crypto.hash.Md5.init(.{});
            c.i[0] = @intCast(idx);
            c.i[1] = MD5_SLOT_MAGIC;
            return;
        }
    }
    // Fallback: overwrite slot 0 if pool exhausted
    g_md5_slots[0].active = true;
    g_md5_slots[0].hasher = std.crypto.hash.Md5.init(.{});
    c.i[0] = 0;
    c.i[1] = MD5_SLOT_MAGIC;
}

pub export fn MD5Update(ctx: ?*MD5_CTX, input: ?[*]const u8, in_len: u32) callconv(abi.win_cc) void {
    const c = ctx orelse return;
    if (c.i[1] != MD5_SLOT_MAGIC or c.i[0] >= MAX_MD5_SLOTS) return;
    const slot = &g_md5_slots[c.i[0]];
    if (!slot.active) return;
    if (in_len == 0) return;
    const data = input orelse return;
    slot.hasher.update(data[0..in_len]);
}

pub export fn MD5Final(ctx: ?*MD5_CTX) callconv(abi.win_cc) void {
    const c = ctx orelse return;
    if (c.i[1] != MD5_SLOT_MAGIC or c.i[0] >= MAX_MD5_SLOTS) return;
    const slot = &g_md5_slots[c.i[0]];
    if (!slot.active) return;
    slot.hasher.final(&c.digest);
    slot.active = false;
    c.i[1] = 0;
}

pub const CryptoSystem = extern struct {
    etype: i32,
    block_size: u32,
    exportable: u32,
    key_size: u32,
    header_size: u32,
    preferred_checksum: i32,
    attributes: u32,
    name: [*:0]const u16,
};

pub const CheckSumFunction = extern struct {
    checksum_type: i32,
    checksum_size: u32,
    attributes: u32,
    name: [*:0]const u16,
};

fn comptimeUtf16Z(comptime s: []const u8) [*:0]const u16 {
    comptime {
        var out: [s.len + 1]u16 = undefined;
        for (s, 0..) |c, i| out[i] = c;
        out[s.len] = 0;
        const final = out;
        return @ptrCast(&final);
    }
}

const g_csystems = [_]CryptoSystem{
    .{
        .etype = 23, // RC4-HMAC
        .block_size = 1,
        .exportable = 1,
        .key_size = 16,
        .header_size = 24,
        .preferred_checksum = -138,
        .attributes = 1,
        .name = comptimeUtf16Z("RSADSI RC4-HMAC"),
    },
    .{
        .etype = 17, // AES128-CTS-HMAC-SHA1-96
        .block_size = 16,
        .exportable = 1,
        .key_size = 16,
        .header_size = 16,
        .preferred_checksum = 15,
        .attributes = 1,
        .name = comptimeUtf16Z("Kerberos AES128-CTS-HMAC-SHA1-96"),
    },
    .{
        .etype = 18, // AES256-CTS-HMAC-SHA1-96
        .block_size = 16,
        .exportable = 1,
        .key_size = 32,
        .header_size = 16,
        .preferred_checksum = 16,
        .attributes = 1,
        .name = comptimeUtf16Z("Kerberos AES256-CTS-HMAC-SHA1-96"),
    },
    .{
        .etype = 3, // DES-CBC-MD5
        .block_size = 8,
        .exportable = 1,
        .key_size = 8,
        .header_size = 24,
        .preferred_checksum = 7,
        .attributes = 1,
        .name = comptimeUtf16Z("Kerberos DES-CBC-MD5"),
    },
};

const g_checksums = [_]CheckSumFunction{
    .{
        .checksum_type = 7, // RSA-MD5
        .checksum_size = 16,
        .attributes = 0,
        .name = comptimeUtf16Z("RSA-MD5"),
    },
    .{
        .checksum_type = -138, // HMAC-MD5
        .checksum_size = 16,
        .attributes = 1,
        .name = comptimeUtf16Z("KERB-CHECKSUM-HMAC-MD5"),
    },
    .{
        .checksum_type = 15, // HMAC-SHA1-96-AES128
        .checksum_size = 12,
        .attributes = 1,
        .name = comptimeUtf16Z("HMAC-SHA1-96-AES128"),
    },
    .{
        .checksum_type = 16, // HMAC-SHA1-96-AES256
        .checksum_size = 12,
        .attributes = 1,
        .name = comptimeUtf16Z("HMAC-SHA1-96-AES256"),
    },
};

pub export fn CDLocateCSystem(
    etype: i32,
    out_csystem: ?*?*const CryptoSystem,
) callconv(abi.win_cc) i32 {
    const out = out_csystem orelse return abi.STATUS_INVALID_PARAMETER;
    out.* = null;
    for (&g_csystems) |*cs| {
        if (cs.etype == etype) {
            out.* = cs;
            return abi.STATUS_SUCCESS;
        }
    }
    return abi.STATUS_OBJECT_NAME_NOT_FOUND;
}

pub export fn CDLocateCheckSum(
    csum_type: i32,
    out_csum: ?*?*const CheckSumFunction,
) callconv(abi.win_cc) i32 {
    const out = out_csum orelse return abi.STATUS_INVALID_PARAMETER;
    out.* = null;
    for (&g_checksums) |*ck| {
        if (ck.checksum_type == csum_type) {
            out.* = ck;
            return abi.STATUS_SUCCESS;
        }
    }
    return abi.STATUS_OBJECT_NAME_NOT_FOUND;
}

pub export fn CDBuildIntegrityVect(
    count: ?*u32,
    data: ?[*]const u8,
    data_len: u32,
    out_vect: ?[*]u8,
) callconv(abi.win_cc) i32 {
    const cnt = count orelse return abi.STATUS_INVALID_PARAMETER;
    const src = data orelse return abi.STATUS_INVALID_PARAMETER;
    if (out_vect == null or cnt.* < 16) {
        cnt.* = 16;
        return abi.STATUS_BUFFER_TOO_SMALL;
    }
    var digest: [16]u8 = undefined;
    std.crypto.hash.Md5.hash(src[0..data_len], &digest, .{});
    @memcpy(out_vect.?[0..16], &digest);
    cnt.* = 16;
    return abi.STATUS_SUCCESS;
}

pub export fn CDVerifyIntegrityVect(
    data: ?[*]const u8,
    data_len: u32,
    vect: ?[*]const u8,
    vect_len: u32,
) callconv(abi.win_cc) i32 {
    const src = data orelse return abi.STATUS_INVALID_PARAMETER;
    const v = vect orelse return abi.STATUS_INVALID_PARAMETER;
    if (vect_len != 16) return abi.STATUS_INVALID_PARAMETER;
    var expected: [16]u8 = undefined;
    std.crypto.hash.Md5.hash(src[0..data_len], &expected, .{});
    if (!std.mem.eql(u8, &expected, v[0..16])) return abi.STATUS_ACCESS_DENIED;
    return abi.STATUS_SUCCESS;
}

test "cryptdll MD5 RFC 1321 vectors, Kerberos locate, and integrity vector" {
    var ctx: MD5_CTX = undefined;
    MD5Init(&ctx);
    MD5Update(&ctx, "abc", 3);
    MD5Final(&ctx);
    const expected_abc = [_]u8{
        0x90, 0x01, 0x50, 0x98, 0x3c, 0xd2, 0x4f, 0xb0,
        0xd6, 0x96, 0x3f, 0x7d, 0x28, 0xe1, 0x7f, 0x72,
    };
    try std.testing.expectEqualSlices(u8, &expected_abc, &ctx.digest);

    var cs: ?*const CryptoSystem = null;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, CDLocateCSystem(18, &cs));
    try std.testing.expectEqual(@as(u32, 32), cs.?.key_size);
    try std.testing.expectEqual(abi.STATUS_OBJECT_NAME_NOT_FOUND, CDLocateCSystem(999, &cs));

    var ck: ?*const CheckSumFunction = null;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, CDLocateCheckSum(-138, &ck));
    try std.testing.expectEqual(@as(u32, 16), ck.?.checksum_size);

    var iv: [16]u8 = @splat(0);
    var iv_len: u32 = 16;
    const msg = "KerberosIntegrityTest";
    try std.testing.expectEqual(abi.STATUS_SUCCESS, CDBuildIntegrityVect(&iv_len, msg, msg.len, &iv));
    try std.testing.expectEqual(abi.STATUS_SUCCESS, CDVerifyIntegrityVect(msg, msg.len, &iv, iv_len));
    iv[0] ^= 0xFF;
    try std.testing.expectEqual(abi.STATUS_ACCESS_DENIED, CDVerifyIntegrityVect(msg, msg.len, &iv, iv_len));
}
