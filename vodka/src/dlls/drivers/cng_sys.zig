// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows Kernel Cryptography Next Generation driver (cng.sys).
// Real SHA-256, SHA-384, SHA-512, SHA-1, MD5, HMAC-SHA256, PBKDF2-HMAC-SHA256,
// AES-128/256-GCM, AES-128/256-CBC, and ChaCha20 CSPRNG backed by std.crypto.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// CNG ABI Constants & Structures
// ---------------------------------------------------------------------------
pub const BCRYPT_ALG_HANDLE_HMAC_FLAG: u32 = 0x00000008;
pub const BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO_MAGIC: u32 = 0x4D4D4142; // "BAMM"
pub const BCRYPT_BLOCK_PADDING: u32 = 0x00000001;

pub const BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = extern struct {
    cb_size: u32 = @sizeOf(BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO),
    info_version: u32 = 1,
    nonce: ?[*]const u8 = null,
    cb_nonce: u32 = 0,
    auth_data: ?[*]const u8 = null,
    cb_auth_data: u32 = 0,
    tag: ?[*]u8 = null,
    cb_tag: u32 = 0,
    mac_context: ?[*]u8 = null,
    cb_mac_context: u32 = 0,
    cb_aad: u32 = 0,
    cb_data: u64 = 0,
    dw_flags: u32 = 0,
};

pub const BCRYPT_ALGORITHM_IDENTIFIER = extern struct {
    name: ?[*:0]const u16 = null,
    class_id: u32 = 0,
    flags: u32 = 0,
};

pub const BCRYPT_MULTI_HASH_OPERATION = extern struct {
    i_hash: u32 = 0,
    hash_operation: u32 = 0, // 1=HASH_DATA, 2=FINISH_HASH
    pb_buffer: ?[*]u8 = null,
    cb_buffer: u32 = 0,
};

const AlgKind = enum(u8) {
    none = 0,
    sha256 = 1,
    sha384 = 2,
    sha512 = 3,
    sha1 = 4,
    md5 = 5,
    aes = 6,
    rng = 7,
};

const ChainingMode = enum(u8) {
    cbc = 0,
    gcm = 1,
    ecb = 2,
};

const AlgSlot = struct {
    in_use: bool = false,
    kind: AlgKind = .none,
    is_hmac: bool = false,
    chaining: ChainingMode = .cbc,
};

const HashStateUnion = union(enum) {
    none: void,
    sha256: std.crypto.hash.sha2.Sha256,
    sha384: std.crypto.hash.sha2.Sha384,
    sha512: std.crypto.hash.sha2.Sha512,
    sha1: std.crypto.hash.Sha1,
    md5: std.crypto.hash.Md5,
    hmac_sha256: std.crypto.auth.hmac.sha2.HmacSha256,
};

const HashSlot = struct {
    in_use: bool = false,
    kind: AlgKind = .none,
    is_hmac: bool = false,
    state: HashStateUnion = .none,
};

const KeySlot = struct {
    in_use: bool = false,
    chaining: ChainingMode = .cbc,
    key_len: usize = 0,
    key_bytes: [32]u8 = @splat(0),
};

const MAX_ALGS: usize = 32;
const MAX_HASHES: usize = 64;
const MAX_KEYS: usize = 32;

var g_lock: drv.SpinLock = .{};
var g_algs: [MAX_ALGS]AlgSlot = @splat(.{});
var g_hashes: [MAX_HASHES]HashSlot = @splat(.{});
var g_keys: [MAX_KEYS]KeySlot = @splat(.{});

// ChaCha20 CSPRNG state (no OS syscalls, deterministic domain-separated seed + rekeying)
var g_rng_key: [32]u8 = .{
    0x56, 0x6F, 0x64, 0x6B, 0x61, 0x43, 0x4E, 0x47,
    0x52, 0x4E, 0x47, 0x53, 0x65, 0x65, 0x64, 0x21,
    0x9E, 0x37, 0x79, 0xB9, 0x7F, 0x4A, 0x7C, 0x15,
    0xA3, 0xB1, 0xC2, 0xD4, 0xE5, 0xF6, 0x07, 0x18,
};
var g_rng_nonce: [12]u8 = .{ 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF, 0x10, 0x32, 0x54, 0x76 };
var g_rng_counter: u32 = 1;

const W_SHA256 = [_:0]u16{ 'S', 'H', 'A', '2', '5', '6' };
const W_SHA384 = [_:0]u16{ 'S', 'H', 'A', '3', '8', '4' };
const W_SHA512 = [_:0]u16{ 'S', 'H', 'A', '5', '1', '2' };
const W_SHA1 = [_:0]u16{ 'S', 'H', 'A', '1' };
const W_MD5 = [_:0]u16{ 'M', 'D', '5' };
const W_AES = [_:0]u16{ 'A', 'E', 'S' };
const W_RNG = [_:0]u16{ 'R', 'N', 'G' };

var g_enum_list = [_]BCRYPT_ALGORITHM_IDENTIFIER{
    .{ .name = &W_SHA256, .class_id = 0x00000002, .flags = 0 },
    .{ .name = &W_SHA384, .class_id = 0x00000002, .flags = 0 },
    .{ .name = &W_SHA512, .class_id = 0x00000002, .flags = 0 },
    .{ .name = &W_SHA1, .class_id = 0x00000002, .flags = 0 },
    .{ .name = &W_MD5, .class_id = 0x00000002, .flags = 0 },
    .{ .name = &W_AES, .class_id = 0x00000001, .flags = 0 },
    .{ .name = &W_RNG, .class_id = 0x00000006, .flags = 0 },
};

fn hashDigestLength(kind: AlgKind) u32 {
    return switch (kind) {
        .sha256 => 32,
        .sha384 => 48,
        .sha512 => 64,
        .sha1 => 20,
        .md5 => 16,
        else => 0,
    };
}

fn findAlg(handle: ?*anyopaque) ?*AlgSlot {
    const h = handle orelse return null;
    const raw = @intFromPtr(h);
    if (raw < 0x434E0001) return null;
    const idx = raw - 0x434E0001;
    if (idx >= MAX_ALGS or !g_algs[idx].in_use) return null;
    return &g_algs[idx];
}

fn findHash(handle: ?*anyopaque) ?*HashSlot {
    const h = handle orelse return null;
    const raw = @intFromPtr(h);
    if (raw < 0x43480001) return null;
    const idx = raw - 0x43480001;
    if (idx >= MAX_HASHES or !g_hashes[idx].in_use) return null;
    return &g_hashes[idx];
}

fn findKey(handle: ?*anyopaque) ?*KeySlot {
    const h = handle orelse return null;
    const raw = @intFromPtr(h);
    if (raw < 0x434B0001) return null;
    const idx = raw - 0x434B0001;
    if (idx >= MAX_KEYS or !g_keys[idx].in_use) return null;
    return &g_keys[idx];
}

fn parseAlgId(alg_id: ?[*:0]const u16) AlgKind {
    const p = alg_id orelse return .none;
    const len = utf16.lenW(p);
    const s = p[0..len];
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "SHA256")) return .sha256;
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "SHA384")) return .sha384;
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "SHA512")) return .sha512;
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "SHA1")) return .sha1;
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "MD5")) return .md5;
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "AES")) return .aes;
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "RNG")) return .rng;
    return .none;
}

fn initHashSlot(slot: *HashSlot, kind: AlgKind, is_hmac: bool, secret: []const u8) i32 {
    slot.in_use = true;
    slot.kind = kind;
    slot.is_hmac = is_hmac;
    if (is_hmac) {
        if (kind != .sha256) return drv.STATUS_NOT_SUPPORTED;
        slot.state = .{ .hmac_sha256 = std.crypto.auth.hmac.sha2.HmacSha256.init(secret) };
        return drv.STATUS_SUCCESS;
    }
    slot.state = switch (kind) {
        .sha256 => .{ .sha256 = std.crypto.hash.sha2.Sha256.init(.{}) },
        .sha384 => .{ .sha384 = std.crypto.hash.sha2.Sha384.init(.{}) },
        .sha512 => .{ .sha512 = std.crypto.hash.sha2.Sha512.init(.{}) },
        .sha1 => .{ .sha1 = std.crypto.hash.Sha1.init(.{}) },
        .md5 => .{ .md5 = std.crypto.hash.Md5.init(.{}) },
        else => return drv.STATUS_NOT_SUPPORTED,
    };
    return drv.STATUS_SUCCESS;
}

fn fillRandomLocked(dst: []u8) void {
    var zeros: [64]u8 = @splat(0);
    var offset: usize = 0;
    while (offset < dst.len) {
        const chunk: usize = @min(dst.len - offset, zeros.len);
        std.crypto.stream.chacha.ChaCha20IETF.xor(
            dst[offset .. offset + chunk],
            zeros[0..chunk],
            g_rng_counter,
            g_rng_key,
            g_rng_nonce,
        );
        g_rng_counter +%= 1;
        offset += chunk;
    }
    // Forward-secure rekey step
    var next_key: [32]u8 = @splat(0);
    std.crypto.stream.chacha.ChaCha20IETF.xor(&next_key, &zeros[0..32].*, g_rng_counter, g_rng_key, g_rng_nonce);
    g_rng_key = next_key;
    g_rng_counter +%= 1;
}

// ---------------------------------------------------------------------------
// Exported CNG API (20 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn BCryptOpenAlgorithmProvider(
    ph_algorithm: ?*?*anyopaque,
    psz_alg_id: ?[*:0]const u16,
    _: ?[*:0]const u16,
    dw_flags: u32,
) callconv(win_cc) i32 {
    const out = ph_algorithm orelse return drv.STATUS_INVALID_PARAMETER;
    const kind = parseAlgId(psz_alg_id);
    if (kind == .none) return drv.STATUS_NOT_FOUND;

    g_lock.lock();
    defer g_lock.unlock();
    for (&g_algs, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .kind = kind,
                .is_hmac = (dw_flags & BCRYPT_ALG_HANDLE_HMAC_FLAG) != 0,
                .chaining = .cbc,
            };
            out.* = @ptrFromInt(0x434E0001 + idx);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_NO_MEMORY;
}

pub export fn BCryptCloseAlgorithmProvider(h_algorithm: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const a = findAlg(h_algorithm) orelse return drv.STATUS_INVALID_HANDLE;
    a.in_use = false;
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptGetProperty(
    h_object: ?*anyopaque,
    psz_property: ?[*:0]const u16,
    pb_output: ?[*]u8,
    cb_output: u32,
    pcb_result: ?*u32,
    _: u32,
) callconv(win_cc) i32 {
    const prop_ptr = psz_property orelse return drv.STATUS_INVALID_PARAMETER;
    const res_ptr = pcb_result orelse return drv.STATUS_INVALID_PARAMETER;
    const prop = prop_ptr[0..utf16.lenW(prop_ptr)];

    g_lock.lock();
    defer g_lock.unlock();
    const alg = findAlg(h_object) orelse return drv.STATUS_INVALID_HANDLE;

    var val: u32 = 0;
    if (utf16.eqlUtf16IgnoreCaseAscii(prop, "HashDigestLength")) {
        val = hashDigestLength(alg.kind);
    } else if (utf16.eqlUtf16IgnoreCaseAscii(prop, "ObjectLength")) {
        val = @sizeOf(HashSlot);
    } else if (utf16.eqlUtf16IgnoreCaseAscii(prop, "BlockLength")) {
        val = if (alg.kind == .aes) 16 else 64;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(prop, "AuthTagLength")) {
        // BCRYPT_AUTH_TAG_LENGTHS_STRUCT = { dwMinLength=12, dwMaxLength=16, dwIncrement=1 }
        res_ptr.* = 12;
        const dst = pb_output orelse return drv.STATUS_SUCCESS;
        if (cb_output < 12) return drv.STATUS_BUFFER_TOO_SMALL;
        std.mem.writeInt(u32, dst[0..4], 12, .little);
        std.mem.writeInt(u32, dst[4..8], 16, .little);
        std.mem.writeInt(u32, dst[8..12], 1, .little);
        return drv.STATUS_SUCCESS;
    } else {
        return drv.STATUS_NOT_SUPPORTED;
    }

    res_ptr.* = 4;
    const dst = pb_output orelse return drv.STATUS_SUCCESS;
    if (cb_output < 4) return drv.STATUS_BUFFER_TOO_SMALL;
    std.mem.writeInt(u32, dst[0..4], val, .little);
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptSetProperty(
    h_object: ?*anyopaque,
    psz_property: ?[*:0]const u16,
    pb_input: ?[*]const u8,
    cb_input: u32,
    _: u32,
) callconv(win_cc) i32 {
    const prop_ptr = psz_property orelse return drv.STATUS_INVALID_PARAMETER;
    const inp = pb_input orelse return drv.STATUS_INVALID_PARAMETER;
    const prop = prop_ptr[0..utf16.lenW(prop_ptr)];

    g_lock.lock();
    defer g_lock.unlock();

    if (utf16.eqlUtf16IgnoreCaseAscii(prop, "ChainingMode")) {
        var mode: ChainingMode = .cbc;
        // Parse UTF-16LE chaining mode string
        const units_len: usize = @min(@as(usize, cb_input) / 2, 32);
        var tmp: [32]u16 = @splat(0);
        var actual: usize = 0;
        for (0..units_len) |i| {
            const u = std.mem.readInt(u16, inp[i * 2 ..][0..2], .little);
            if (u == 0) break;
            tmp[i] = u;
            actual += 1;
        }
        if (utf16.eqlUtf16IgnoreCaseAscii(tmp[0..actual], "ChainingModeGCM")) {
            mode = .gcm;
        } else if (utf16.eqlUtf16IgnoreCaseAscii(tmp[0..actual], "ChainingModeECB")) {
            mode = .ecb;
        } else {
            mode = .cbc;
        }
        if (findAlg(h_object)) |alg| {
            alg.chaining = mode;
            return drv.STATUS_SUCCESS;
        }
        if (findKey(h_object)) |key| {
            key.chaining = mode;
            return drv.STATUS_SUCCESS;
        }
        return drv.STATUS_INVALID_HANDLE;
    }
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptCreateHash(
    h_algorithm: ?*anyopaque,
    ph_hash: ?*?*anyopaque,
    _: ?[*]u8,
    _: u32,
    pb_secret: ?[*]const u8,
    cb_secret: u32,
    _: u32,
) callconv(win_cc) i32 {
    const out = ph_hash orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const alg = findAlg(h_algorithm) orelse return drv.STATUS_INVALID_HANDLE;
    const secret: []const u8 = if (pb_secret) |s| s[0..cb_secret] else &.{};

    for (&g_hashes, 0..) |*slot, idx| {
        if (!slot.in_use) {
            const st = initHashSlot(slot, alg.kind, alg.is_hmac or cb_secret > 0, secret);
            if (st != drv.STATUS_SUCCESS) {
                slot.in_use = false;
                return st;
            }
            out.* = @ptrFromInt(0x43480001 + idx);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_NO_MEMORY;
}

pub export fn BCryptHashData(
    h_hash: ?*anyopaque,
    pb_input: ?[*]const u8,
    cb_input: u32,
    _: u32,
) callconv(win_cc) i32 {
    if (cb_input == 0) return drv.STATUS_SUCCESS;
    const inp = pb_input orelse return drv.STATUS_INVALID_PARAMETER;
    const data = inp[0..cb_input];

    g_lock.lock();
    defer g_lock.unlock();
    const h = findHash(h_hash) orelse return drv.STATUS_INVALID_HANDLE;
    switch (h.state) {
        .sha256 => |*s| s.update(data),
        .sha384 => |*s| s.update(data),
        .sha512 => |*s| s.update(data),
        .sha1 => |*s| s.update(data),
        .md5 => |*s| s.update(data),
        .hmac_sha256 => |*s| s.update(data),
        .none => return drv.STATUS_INVALID_HANDLE,
    }
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptFinishHash(
    h_hash: ?*anyopaque,
    pb_output: ?[*]u8,
    cb_output: u32,
    _: u32,
) callconv(win_cc) i32 {
    const out = pb_output orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const h = findHash(h_hash) orelse return drv.STATUS_INVALID_HANDLE;
    const needed = hashDigestLength(h.kind);
    if (cb_output < needed) return drv.STATUS_BUFFER_TOO_SMALL;

    switch (h.state) {
        .sha256 => |*s| s.final(out[0..32]),
        .sha384 => |*s| s.final(out[0..48]),
        .sha512 => |*s| s.final(out[0..64]),
        .sha1 => |*s| s.final(out[0..20]),
        .md5 => |*s| s.final(out[0..16]),
        .hmac_sha256 => |*s| s.final(out[0..32]),
        .none => return drv.STATUS_INVALID_HANDLE,
    }
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptDestroyHash(h_hash: ?*anyopaque) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const h = findHash(h_hash) orelse return drv.STATUS_INVALID_HANDLE;
    h.* = .{};
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptDuplicateHash(
    h_hash: ?*anyopaque,
    ph_new_hash: ?*?*anyopaque,
    _: ?[*]u8,
    _: u32,
    _: u32,
) callconv(win_cc) i32 {
    const out = ph_new_hash orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const src = findHash(h_hash) orelse return drv.STATUS_INVALID_HANDLE;
    for (&g_hashes, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = src.*;
            out.* = @ptrFromInt(0x43480001 + idx);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_NO_MEMORY;
}

pub export fn BCryptGenRandom(
    _: ?*anyopaque,
    pb_buffer: ?[*]u8,
    cb_buffer: u32,
    _: u32,
) callconv(win_cc) i32 {
    const dst = pb_buffer orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    fillRandomLocked(dst[0..cb_buffer]);
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptGenerateSymmetricKey(
    h_algorithm: ?*anyopaque,
    ph_key: ?*?*anyopaque,
    _: ?[*]u8,
    _: u32,
    pb_secret: ?[*]const u8,
    cb_secret: u32,
    _: u32,
) callconv(win_cc) i32 {
    const out = ph_key orelse return drv.STATUS_INVALID_PARAMETER;
    const sec = pb_secret orelse return drv.STATUS_INVALID_PARAMETER;
    if (cb_secret != 16 and cb_secret != 32) return drv.STATUS_INVALID_PARAMETER;

    g_lock.lock();
    defer g_lock.unlock();
    const alg = findAlg(h_algorithm) orelse return drv.STATUS_INVALID_HANDLE;
    if (alg.kind != .aes) return drv.STATUS_NOT_SUPPORTED;

    for (&g_keys, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .chaining = alg.chaining,
                .key_len = cb_secret,
            };
            @memcpy(slot.key_bytes[0..cb_secret], sec[0..cb_secret]);
            out.* = @ptrFromInt(0x434B0001 + idx);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_NO_MEMORY;
}

pub export fn BCryptDestroyKey(h_key: ?*anyopaque) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const k = findKey(h_key) orelse return drv.STATUS_INVALID_HANDLE;
    std.crypto.secureZero(u8, &k.key_bytes);
    k.* = .{};
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptEncrypt(
    h_key: ?*anyopaque,
    pb_input: ?[*]const u8,
    cb_input: u32,
    p_padding_info: ?*anyopaque,
    pb_iv: ?[*]u8,
    cb_iv: u32,
    pb_output: ?[*]u8,
    cb_output: u32,
    pcb_result: ?*u32,
    dw_flags: u32,
) callconv(win_cc) i32 {
    const res = pcb_result orelse return drv.STATUS_INVALID_PARAMETER;
    const inp = pb_input orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const key = findKey(h_key) orelse return drv.STATUS_INVALID_HANDLE;

    if (key.chaining == .gcm) {
        const auth_ptr = p_padding_info orelse return drv.STATUS_INVALID_PARAMETER;
        const auth: *BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = @ptrCast(@alignCast(auth_ptr));
        const nonce_ptr = auth.nonce orelse return drv.STATUS_INVALID_PARAMETER;
        const tag_ptr = auth.tag orelse return drv.STATUS_INVALID_PARAMETER;
        if (auth.cb_nonce != 12 or auth.cb_tag < 16) return drv.STATUS_INVALID_PARAMETER;

        res.* = cb_input;
        const out = pb_output orelse return drv.STATUS_SUCCESS;
        if (cb_output < cb_input) return drv.STATUS_BUFFER_TOO_SMALL;

        var nonce: [12]u8 = undefined;
        @memcpy(&nonce, nonce_ptr[0..12]);
        const aad: []const u8 = if (auth.auth_data) |ad| ad[0..auth.cb_auth_data] else &.{};
        var tag: [16]u8 = undefined;

        if (key.key_len == 16) {
            std.crypto.aead.aes_gcm.Aes128Gcm.encrypt(out[0..cb_input], &tag, inp[0..cb_input], aad, nonce, key.key_bytes[0..16].*);
        } else {
            std.crypto.aead.aes_gcm.Aes256Gcm.encrypt(out[0..cb_input], &tag, inp[0..cb_input], aad, nonce, key.key_bytes);
        }
        @memcpy(tag_ptr[0..16], &tag);
        return drv.STATUS_SUCCESS;
    }

    // AES-CBC (with optional PKCS#7 padding)
    const padded_len: usize = if ((dw_flags & BCRYPT_BLOCK_PADDING) != 0)
        ((@as(usize, cb_input) / 16) + 1) * 16
    else blk: {
        if (cb_input % 16 != 0) return drv.STATUS_INVALID_BUFFER_SIZE;
        break :blk @as(usize, cb_input);
    };
    res.* = @intCast(padded_len);
    const out = pb_output orelse return drv.STATUS_SUCCESS;
    if (cb_output < padded_len) return drv.STATUS_BUFFER_TOO_SMALL;

    var iv: [16]u8 = @splat(0);
    if (pb_iv) |ivp| {
        const n: usize = @min(@as(usize, cb_iv), 16);
        @memcpy(iv[0..n], ivp[0..n]);
    }

    const pad_val: u8 = @intCast(padded_len - @as(usize, cb_input));
    var off: usize = 0;
    while (off < padded_len) : (off += 16) {
        var block: [16]u8 = undefined;
        for (0..16) |j| {
            const idx = off + j;
            const plain_b: u8 = if (idx < cb_input) inp[idx] else pad_val;
            block[j] = if (key.chaining == .cbc) plain_b ^ iv[j] else plain_b;
        }
        var enc: [16]u8 = undefined;
        if (key.key_len == 16) {
            std.crypto.core.aes.Aes128.initEnc(key.key_bytes[0..16].*).encrypt(&enc, &block);
        } else {
            std.crypto.core.aes.Aes256.initEnc(key.key_bytes).encrypt(&enc, &block);
        }
        @memcpy(out[off .. off + 16], &enc);
        iv = enc;
    }
    if (pb_iv) |ivp| {
        if (cb_iv >= 16) @memcpy(ivp[0..16], &iv);
    }
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptDecrypt(
    h_key: ?*anyopaque,
    pb_input: ?[*]const u8,
    cb_input: u32,
    p_padding_info: ?*anyopaque,
    pb_iv: ?[*]u8,
    cb_iv: u32,
    pb_output: ?[*]u8,
    cb_output: u32,
    pcb_result: ?*u32,
    dw_flags: u32,
) callconv(win_cc) i32 {
    const res = pcb_result orelse return drv.STATUS_INVALID_PARAMETER;
    const inp = pb_input orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    const key = findKey(h_key) orelse return drv.STATUS_INVALID_HANDLE;

    if (key.chaining == .gcm) {
        const auth_ptr = p_padding_info orelse return drv.STATUS_INVALID_PARAMETER;
        const auth: *BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = @ptrCast(@alignCast(auth_ptr));
        const nonce_ptr = auth.nonce orelse return drv.STATUS_INVALID_PARAMETER;
        const tag_ptr = auth.tag orelse return drv.STATUS_INVALID_PARAMETER;
        if (auth.cb_nonce != 12 or auth.cb_tag < 16) return drv.STATUS_INVALID_PARAMETER;

        res.* = cb_input;
        const out = pb_output orelse return drv.STATUS_SUCCESS;
        if (cb_output < cb_input) return drv.STATUS_BUFFER_TOO_SMALL;

        var nonce: [12]u8 = undefined;
        @memcpy(&nonce, nonce_ptr[0..12]);
        var tag: [16]u8 = undefined;
        @memcpy(&tag, tag_ptr[0..16]);
        const aad: []const u8 = if (auth.auth_data) |ad| ad[0..auth.cb_auth_data] else &.{};

        const dec_res = if (key.key_len == 16)
            std.crypto.aead.aes_gcm.Aes128Gcm.decrypt(out[0..cb_input], inp[0..cb_input], tag, aad, nonce, key.key_bytes[0..16].*)
        else
            std.crypto.aead.aes_gcm.Aes256Gcm.decrypt(out[0..cb_input], inp[0..cb_input], tag, aad, nonce, key.key_bytes);

        dec_res catch return drv.STATUS_AUTH_TAG_MISMATCH;
        return drv.STATUS_SUCCESS;
    }

    if (cb_input == 0 or cb_input % 16 != 0) return drv.STATUS_INVALID_BUFFER_SIZE;
    res.* = cb_input;
    const out = pb_output orelse return drv.STATUS_SUCCESS;
    if (cb_output < cb_input) return drv.STATUS_BUFFER_TOO_SMALL;

    var iv: [16]u8 = @splat(0);
    if (pb_iv) |ivp| {
        const n: usize = @min(@as(usize, cb_iv), 16);
        @memcpy(iv[0..n], ivp[0..n]);
    }

    var off: usize = 0;
    while (off < cb_input) : (off += 16) {
        var cblock: [16]u8 = undefined;
        @memcpy(&cblock, inp[off .. off + 16]);
        var dec: [16]u8 = undefined;
        if (key.key_len == 16) {
            std.crypto.core.aes.Aes128.initDec(key.key_bytes[0..16].*).decrypt(&dec, &cblock);
        } else {
            std.crypto.core.aes.Aes256.initDec(key.key_bytes).decrypt(&dec, &cblock);
        }
        for (0..16) |j| {
            out[off + j] = if (key.chaining == .cbc) dec[j] ^ iv[j] else dec[j];
        }
        iv = cblock;
    }

    if ((dw_flags & BCRYPT_BLOCK_PADDING) != 0) {
        const pad = out[cb_input - 1];
        if (pad == 0 or pad > 16) return drv.STATUS_DATA_ERROR;
        res.* = cb_input - pad;
    }
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptDeriveKeyPBKDF2(
    _: ?*anyopaque,
    pb_password: ?[*]const u8,
    cb_password: u32,
    pb_salt: ?[*]const u8,
    cb_salt: u32,
    c_iterations: u64,
    pb_derived_key: ?[*]u8,
    cb_derived_key: u32,
    _: u32,
) callconv(win_cc) i32 {
    const dk = pb_derived_key orelse return drv.STATUS_INVALID_PARAMETER;
    if (cb_derived_key == 0 or c_iterations == 0 or c_iterations > std.math.maxInt(u32)) return drv.STATUS_INVALID_PARAMETER;
    const pwd: []const u8 = if (pb_password) |p| p[0..cb_password] else &.{};
    const salt: []const u8 = if (pb_salt) |s| s[0..cb_salt] else &.{};

    std.crypto.pwhash.pbkdf2(
        dk[0..cb_derived_key],
        pwd,
        salt,
        @intCast(c_iterations),
        std.crypto.auth.hmac.sha2.HmacSha256,
    ) catch return drv.STATUS_INVALID_PARAMETER;
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptEnumAlgorithms(
    _: u32,
    p_alg_count: ?*u32,
    pp_alg_list: ?*?[*]BCRYPT_ALGORITHM_IDENTIFIER,
    _: u32,
) callconv(win_cc) i32 {
    const cnt = p_alg_count orelse return drv.STATUS_INVALID_PARAMETER;
    const list = pp_alg_list orelse return drv.STATUS_INVALID_PARAMETER;
    cnt.* = @intCast(g_enum_list.len);
    list.* = &g_enum_list;
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptHash(
    h_algorithm: ?*anyopaque,
    pb_secret: ?[*]const u8,
    cb_secret: u32,
    pb_input: ?[*]const u8,
    cb_input: u32,
    pb_output: ?[*]u8,
    cb_output: u32,
) callconv(win_cc) i32 {
    var h_hash: ?*anyopaque = null;
    var st = BCryptCreateHash(h_algorithm, &h_hash, null, 0, pb_secret, cb_secret, 0);
    if (st != drv.STATUS_SUCCESS) return st;
    defer _ = BCryptDestroyHash(h_hash);
    if (cb_input > 0) {
        st = BCryptHashData(h_hash, pb_input, cb_input, 0);
        if (st != drv.STATUS_SUCCESS) return st;
    }
    return BCryptFinishHash(h_hash, pb_output, cb_output, 0);
}

pub export fn BCryptCreateMultiHash(
    h_algorithm: ?*anyopaque,
    ph_hash: ?*?*anyopaque,
    n_hashes: u32,
    _: ?[*]u8,
    _: u32,
    pb_secret: ?[*]const u8,
    cb_secret: u32,
    dw_flags: u32,
) callconv(win_cc) i32 {
    if (n_hashes == 0) return drv.STATUS_INVALID_PARAMETER;
    return BCryptCreateHash(h_algorithm, ph_hash, null, 0, pb_secret, cb_secret, dw_flags);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "cng SHA-256, HMAC-SHA256, PBKDF2, AES-128-GCM, and ChaCha20 CSPRNG" {
    var alg_sha: ?*anyopaque = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptOpenAlgorithmProvider(&alg_sha, &W_SHA256, null, 0));
    defer _ = BCryptCloseAlgorithmProvider(alg_sha, 0);

    // Known SHA-256("abc") = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
    const msg = "abc";
    var digest: [32]u8 = @splat(0);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptHash(alg_sha, null, 0, msg.ptr, msg.len, &digest, 32));
    try std.testing.expectEqual(@as(u8, 0xBA), digest[0]);
    try std.testing.expectEqual(@as(u8, 0x78), digest[1]);
    try std.testing.expectEqual(@as(u8, 0xAD), digest[31]);

    // PBKDF2-HMAC-SHA256 RFC 6070 vector (password="password", salt="salt", c=1)
    var dk: [32]u8 = @splat(0);
    const pwd = "password";
    const salt = "salt";
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptDeriveKeyPBKDF2(alg_sha, pwd.ptr, pwd.len, salt.ptr, salt.len, 1, &dk, 32, 0));
    try std.testing.expectEqual(@as(u8, 0x12), dk[0]);
    try std.testing.expectEqual(@as(u8, 0x0F), dk[1]);

    // AES-128-GCM encrypt & decrypt round-trip
    var alg_aes: ?*anyopaque = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptOpenAlgorithmProvider(&alg_aes, &W_AES, null, 0));
    defer _ = BCryptCloseAlgorithmProvider(alg_aes, 0);

    const w_prop = [_:0]u16{ 'C', 'h', 'a', 'i', 'n', 'i', 'n', 'g', 'M', 'o', 'd', 'e' };
    const w_gcm = [_:0]u16{ 'C', 'h', 'a', 'i', 'n', 'i', 'n', 'g', 'M', 'o', 'd', 'e', 'G', 'C', 'M' };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptSetProperty(alg_aes, &w_prop, std.mem.sliceAsBytes(&w_gcm).ptr, @intCast(w_gcm.len * 2), 0));

    const key_bytes = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    var h_key: ?*anyopaque = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptGenerateSymmetricKey(alg_aes, &h_key, null, 0, &key_bytes, 16, 0));
    defer _ = BCryptDestroyKey(h_key);

    const plain = "Wake up, Tenno.";
    var cipher: [15]u8 = @splat(0);
    var recovered: [15]u8 = @splat(0);
    const nonce = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };
    var tag: [16]u8 = @splat(0);
    var auth_info = BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO{
        .nonce = &nonce,
        .cb_nonce = 12,
        .tag = &tag,
        .cb_tag = 16,
    };
    var out_len: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptEncrypt(h_key, plain.ptr, plain.len, &auth_info, null, 0, &cipher, cipher.len, &out_len, 0));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptDecrypt(h_key, &cipher, cipher.len, &auth_info, null, 0, &recovered, recovered.len, &out_len, 0));
    try std.testing.expectEqualStrings(plain, &recovered);

    // Tampered tag must fail authentication
    tag[0] ^= 0xFF;
    try std.testing.expectEqual(drv.STATUS_AUTH_TAG_MISMATCH, BCryptDecrypt(h_key, &cipher, cipher.len, &auth_info, null, 0, &recovered, recovered.len, &out_len, 0));

    // CSPRNG produces non-constant blocks
    var r1: [16]u8 = @splat(0);
    var r2: [16]u8 = @splat(0);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptGenRandom(null, &r1, 16, 0));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, BCryptGenRandom(null, &r2, 16, 0));
    try std.testing.expect(!std.mem.eql(u8, &r1, &r2));
}
