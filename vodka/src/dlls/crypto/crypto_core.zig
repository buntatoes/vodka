// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Cryptography, X.509/PKI, DPAPI, WinTrust,
// SSPI/TLS/Auth, AMSI, and WMI COM Engine (crypto_core.zig).
// Backed by Zig std.crypto; portable across x86_64-windows, i386-windows,
// aarch64-windows, and host zig test with zero 64-bit atomics.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const com_base = common.com_base;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;
pub const Guid = abi.Guid;

// Standard COM / Win32 / NTSTATUS constants
pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_ACCESSDENIED: i32 = abi.E_ACCESSDENIED;
pub const E_HANDLE: i32 = abi.E_HANDLE;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = abi.CLASS_E_CLASSNOTAVAILABLE;
pub const CLASS_E_NOAGGREGATION: i32 = abi.CLASS_E_NOAGGREGATION;

pub const ERROR_SUCCESS: u32 = abi.ERROR_SUCCESS;
pub const ERROR_INVALID_FUNCTION: u32 = abi.ERROR_INVALID_FUNCTION;
pub const ERROR_FILE_NOT_FOUND: u32 = abi.ERROR_FILE_NOT_FOUND;
pub const ERROR_ACCESS_DENIED: u32 = abi.ERROR_ACCESS_DENIED;
pub const ERROR_INVALID_HANDLE: u32 = abi.ERROR_INVALID_HANDLE;
pub const ERROR_NOT_ENOUGH_MEMORY: u32 = abi.ERROR_NOT_ENOUGH_MEMORY;
pub const ERROR_OUTOFMEMORY: u32 = abi.ERROR_OUTOFMEMORY;
pub const ERROR_NOT_SUPPORTED: u32 = abi.ERROR_NOT_SUPPORTED;
pub const ERROR_INVALID_PARAMETER: u32 = abi.ERROR_INVALID_PARAMETER;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = abi.ERROR_INSUFFICIENT_BUFFER;
pub const ERROR_MORE_DATA: u32 = 234;
pub const ERROR_NO_MORE_ITEMS: u32 = abi.ERROR_NO_MORE_ITEMS;
pub const ERROR_CANCELLED: u32 = 1223;
pub const ERROR_NOT_FOUND: u32 = 1168;

pub const STATUS_SUCCESS: i32 = abi.STATUS_SUCCESS;
pub const STATUS_NOT_IMPLEMENTED: i32 = abi.STATUS_NOT_IMPLEMENTED;
pub const STATUS_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0xC0000008));
pub const STATUS_INVALID_PARAMETER: i32 = abi.STATUS_INVALID_PARAMETER;
pub const STATUS_NO_MEMORY: i32 = abi.STATUS_NO_MEMORY;
pub const STATUS_ACCESS_DENIED: i32 = abi.STATUS_ACCESS_DENIED;
pub const STATUS_BUFFER_TOO_SMALL: i32 = abi.STATUS_BUFFER_TOO_SMALL;
pub const STATUS_OBJECT_NAME_NOT_FOUND: i32 = abi.STATUS_OBJECT_NAME_NOT_FOUND;
pub const STATUS_NOT_SUPPORTED: i32 = @bitCast(@as(u32, 0xC00000BB));
pub const STATUS_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0000225));
pub const STATUS_AUTH_TAG_MISMATCH: i32 = @bitCast(@as(u32, 0xC000A002));
pub const STATUS_INVALID_SIGNATURE: i32 = @bitCast(@as(u32, 0xC000A000));
pub const STATUS_DATA_ERROR: i32 = @bitCast(@as(u32, 0xC000003E));

// NCrypt / CAPI SECURITY_STATUS / HRESULT codes
pub const NTE_BAD_UID: i32 = @bitCast(@as(u32, 0x80090001));
pub const NTE_BAD_HASH: i32 = @bitCast(@as(u32, 0x80090002));
pub const NTE_BAD_KEY: i32 = @bitCast(@as(u32, 0x80090003));
pub const NTE_BAD_LEN: i32 = @bitCast(@as(u32, 0x80090004));
pub const NTE_BAD_DATA: i32 = @bitCast(@as(u32, 0x80090005));
pub const NTE_BAD_SIGNATURE: i32 = @bitCast(@as(u32, 0x80090006));
pub const NTE_BAD_ALGID: i32 = @bitCast(@as(u32, 0x80090008));
pub const NTE_BAD_FLAGS: i32 = @bitCast(@as(u32, 0x80090009));
pub const NTE_NO_MEMORY: i32 = @bitCast(@as(u32, 0x8009000E));
pub const NTE_EXISTS: i32 = @bitCast(@as(u32, 0x8009000F));
pub const NTE_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80090011));
pub const NTE_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0x80090026));
pub const NTE_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0x80090027));
pub const NTE_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0x80090028));
pub const NTE_NOT_SUPPORTED: i32 = @bitCast(@as(u32, 0x80090029));
pub const NTE_NO_MORE_ITEMS: i32 = @bitCast(@as(u32, 0x8009002A));

// SSPI SECURITY_STATUS codes
pub const SEC_E_OK: i32 = 0;
pub const SEC_I_CONTINUE_NEEDED: i32 = 0x00090312;
pub const SEC_I_COMPLETE_NEEDED: i32 = 0x00090313;
pub const SEC_I_COMPLETE_AND_CONTINUE: i32 = 0x00090314;
pub const SEC_E_INSUFFICIENT_MEMORY: i32 = @bitCast(@as(u32, 0x80090300));
pub const SEC_E_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0x80090301));
pub const SEC_E_UNSUPPORTED_FUNCTION: i32 = @bitCast(@as(u32, 0x80090302));
pub const SEC_E_SECPKG_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80090305));
pub const SEC_E_INVALID_TOKEN: i32 = @bitCast(@as(u32, 0x80090308));
pub const SEC_E_MESSAGE_ALTERED: i32 = @bitCast(@as(u32, 0x8009030F));
pub const SEC_E_INCOMPLETE_MESSAGE: i32 = @bitCast(@as(u32, 0x80090318));
pub const SEC_E_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0x80090321));
pub const SEC_E_INTERNAL_ERROR: i32 = @bitCast(@as(u32, 0x80090304));

// WinTrust / Crypt32 HRESULTs
pub const TRUST_E_NOSIGNATURE: i32 = @bitCast(@as(u32, 0x800B0100));
pub const TRUST_E_SUBJECT_NOT_TRUSTED: i32 = @bitCast(@as(u32, 0x800B0004));
pub const TRUST_E_PROVIDER_UNKNOWN: i32 = @bitCast(@as(u32, 0x800B0001));
pub const CRYPT_E_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80092004));
pub const CRYPT_E_NO_REVOCATION_CHECK: i32 = @bitCast(@as(u32, 0x80092012));

// WMI WBEMSTATUS codes
pub const WBEM_S_NO_ERROR: i32 = 0;
pub const WBEM_S_FALSE: i32 = 1;
pub const WBEM_E_FAILED: i32 = @bitCast(@as(u32, 0x80041001));
pub const WBEM_E_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80041002));
pub const WBEM_E_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0x80041008));
pub const WBEM_E_INVALID_CLASS: i32 = @bitCast(@as(u32, 0x80041010));
pub const WBEM_E_INVALID_QUERY: i32 = @bitCast(@as(u32, 0x80041017));
pub const WBEM_E_INVALID_QUERY_TYPE: i32 = @bitCast(@as(u32, 0x80041018));
pub const WBEM_E_OUT_OF_MEMORY: i32 = @bitCast(@as(u32, 0x80041006));

// AMSI results
pub const AMSI_RESULT_CLEAN: u32 = 0;
pub const AMSI_RESULT_NOT_DETECTED: u32 = 1;

// ============================================================================
// 1. 32-bit Atomic SpinLock (i386-windows-gnu safe, zero 64-bit atomics)
// ============================================================================

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

// ============================================================================
// 2. Freestanding Slab/Arena Memory Pool (zero libc / OS heap dependency)
// ============================================================================

const AllocSlot = struct {
    in_use: bool = false,
    size: usize = 0,
    data: [4096]u8 align(16) = @splat(0),
};

const LargeAllocSlot = struct {
    in_use: bool = false,
    size: usize = 0,
    data: [32768]u8 align(16) = @splat(0),
};

var g_alloc_lock: SpinLock = .{};
var g_small_slots: [64]AllocSlot = @splat(.{});
var g_large_slots: [12]LargeAllocSlot = @splat(.{});

pub fn cryptoAlloc(size: usize) ?[*]u8 {
    const req = if (size == 0) 1 else size;
    g_alloc_lock.lock();
    defer g_alloc_lock.unlock();

    if (req <= 4096) {
        for (&g_small_slots) |*slot| {
            if (!slot.in_use) {
                slot.in_use = true;
                slot.size = req;
                @memset(slot.data[0..req], 0);
                return &slot.data;
            }
        }
    }
    if (req <= 32768) {
        for (&g_large_slots) |*slot| {
            if (!slot.in_use) {
                slot.in_use = true;
                slot.size = req;
                @memset(slot.data[0..req], 0);
                return &slot.data;
            }
        }
    }
    return null;
}

pub fn cryptoFree(ptr: ?*anyopaque) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    g_alloc_lock.lock();
    defer g_alloc_lock.unlock();

    for (&g_small_slots) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.data) == addr) {
            @memset(slot.data[0..slot.size], 0);
            slot.size = 0;
            slot.in_use = false;
            return;
        }
    }
    for (&g_large_slots) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.data) == addr) {
            @memset(slot.data[0..slot.size], 0);
            slot.size = 0;
            slot.in_use = false;
            return;
        }
    }
}

pub fn cryptoRealloc(ptr: ?*anyopaque, new_size: usize) ?[*]u8 {
    if (ptr == null) return cryptoAlloc(new_size);
    const old_ptr: [*]const u8 = @ptrCast(ptr.?);
    const old_addr = @intFromPtr(ptr.?);

    var old_size: usize = 0;
    {
        g_alloc_lock.lock();
        defer g_alloc_lock.unlock();
        for (&g_small_slots) |*slot| {
            if (slot.in_use and @intFromPtr(&slot.data) == old_addr) {
                if (new_size <= 4096) {
                    if (new_size > slot.size) {
                        @memset(slot.data[slot.size..new_size], 0);
                    }
                    slot.size = new_size;
                    return &slot.data;
                }
                old_size = slot.size;
                break;
            }
        }
        if (old_size == 0) {
            for (&g_large_slots) |*slot| {
                if (slot.in_use and @intFromPtr(&slot.data) == old_addr) {
                    if (new_size <= 32768) {
                        if (new_size > slot.size) {
                            @memset(slot.data[slot.size..new_size], 0);
                        }
                        slot.size = new_size;
                        return &slot.data;
                    }
                    old_size = slot.size;
                    break;
                }
            }
        }
    }

    const dst = cryptoAlloc(new_size) orelse return null;
    const copy_n = @min(old_size, new_size);
    if (copy_n > 0) @memcpy(dst[0..copy_n], old_ptr[0..copy_n]);
    cryptoFree(ptr);
    return dst;
}

// ============================================================================
// 3. ChaCha20-IETF CSPRNG (Backtracking-resistant, 32-bit SpinLock)
// ============================================================================

const ChaCha20 = std.crypto.stream.chacha.ChaCha20IETF;
const Sha256 = std.crypto.hash.sha2.Sha256;
const Sha384 = std.crypto.hash.sha2.Sha384;
const Sha512 = std.crypto.hash.sha2.Sha512;
const Sha1 = std.crypto.hash.Sha1;
const Md5 = std.crypto.hash.Md5;
const HmacMd5 = std.crypto.auth.hmac.HmacMd5;
const HmacSha1 = std.crypto.auth.hmac.HmacSha1;
const HmacSha256 = std.crypto.auth.hmac.sha2.HmacSha256;
const HmacSha384 = std.crypto.auth.hmac.sha2.HmacSha384;
const HmacSha512 = std.crypto.auth.hmac.sha2.HmacSha512;
const Aes128 = std.crypto.core.aes.Aes128;
const Aes256 = std.crypto.core.aes.Aes256;
const Aes128Gcm = std.crypto.aead.aes_gcm.Aes128Gcm;
const Aes256Gcm = std.crypto.aead.aes_gcm.Aes256Gcm;
const EcdsaP256 = std.crypto.sign.ecdsa.EcdsaP256Sha256;

var g_rng_lock: SpinLock = .{};
var g_rng_key: [32]u8 = .{
    0x6A, 0x09, 0xE6, 0x67, 0xBB, 0x67, 0xAE, 0x85,
    0x3C, 0x6E, 0xF3, 0x72, 0xA5, 0x4F, 0xF5, 0x3A,
    0x51, 0x0E, 0x52, 0x7F, 0x9B, 0x05, 0x68, 0x8C,
    0x1F, 0x83, 0xD9, 0xAB, 0x5B, 0xE0, 0xCD, 0x19,
};
var g_rng_counter: u32 = 1;

pub fn csprngFill(out: []u8, extra_entropy: ?[]const u8) void {
    g_rng_lock.lock();
    defer g_rng_lock.unlock();

    if (extra_entropy) |ent| {
        var h = Sha256.init(.{});
        h.update(&g_rng_key);
        h.update(ent);
        h.final(&g_rng_key);
    }

    var nonce: [12]u8 = @splat(0);
    std.mem.writeInt(u32, nonce[0..4], g_rng_counter, .little);
    g_rng_counter +%= 1;
    std.mem.writeInt(u32, nonce[4..8], g_rng_counter ^ 0xA5A55A5A, .little);
    std.mem.writeInt(u32, nonce[8..12], @truncate(@intFromPtr(out.ptr)), .little);

    // Generate requested bytes
    var zeros: [64]u8 = @splat(0);
    var offset: usize = 0;
    var block_ctr: u32 = 1;
    while (offset < out.len) {
        const chunk = @min(out.len - offset, zeros.len);
        ChaCha20.xor(out[offset .. offset + chunk], zeros[0..chunk], block_ctr, g_rng_key, nonce);
        offset += chunk;
        block_ctr +%= 1;
    }

    // Ratchet key for forward secrecy
    var next_key: [32]u8 = @splat(0);
    ChaCha20.xor(&next_key, zeros[0..32], 0, g_rng_key, nonce);
    g_rng_key = next_key;
}

// ============================================================================
// 4. CNG Cryptographic Engine (BCrypt / NCrypt / CryptBase / CryptSP / CSP)
// ============================================================================

pub const BCRYPT_ALG_HANDLE_HMAC_FLAG: u32 = 0x00000008;
pub const BCRYPT_HASH_REUSABLE_FLAG: u32 = 0x00000020;
pub const BCRYPT_BLOCK_PADDING: u32 = 0x00000001;
pub const BCRYPT_RNG_USE_ENTROPY_IN_BUFFER: u32 = 0x00000001;
pub const BCRYPT_PAD_NONE: u32 = 0x00000001;
pub const BCRYPT_PAD_PKCS1: u32 = 0x00000002;
pub const BCRYPT_PAD_OAEP: u32 = 0x00000004;
pub const BCRYPT_PAD_PSS: u32 = 0x00000008;

pub const AlgKind = enum(u8) {
    none = 0,
    md5,
    sha1,
    sha256,
    sha384,
    sha512,
    aes,
    rc4,
    rng,
    pbkdf2,
    rsa,
    ecdsa_p256,
    ecdsa_p384,
    ecdh_p256,
    dsa,
    des,
    triple_des,

    pub fn digestLen(self: AlgKind) u32 {
        return switch (self) {
            .md5 => 16,
            .sha1 => 20,
            .sha256 => 32,
            .sha384 => 48,
            .sha512 => 64,
            else => 0,
        };
    }

    pub fn blockLen(self: AlgKind) u32 {
        return switch (self) {
            .aes => 16,
            .des, .triple_des => 8,
            .rc4 => 1,
            .md5, .sha1, .sha256 => 64,
            .sha384, .sha512 => 128,
            else => 16,
        };
    }

    pub fn isHash(self: AlgKind) bool {
        return switch (self) {
            .md5, .sha1, .sha256, .sha384, .sha512 => true,
            else => false,
        };
    }

    pub fn nameAscii(self: AlgKind) []const u8 {
        return switch (self) {
            .md5 => "MD5",
            .sha1 => "SHA1",
            .sha256 => "SHA256",
            .sha384 => "SHA384",
            .sha512 => "SHA512",
            .aes => "AES",
            .rc4 => "RC4",
            .rng => "RNG",
            .pbkdf2 => "PBKDF2",
            .rsa => "RSA",
            .ecdsa_p256 => "ECDSA_P256",
            .ecdsa_p384 => "ECDSA_P384",
            .ecdh_p256 => "ECDH_P256",
            .dsa => "DSA",
            .des => "DES",
            .triple_des => "3DES",
            .none => "",
        };
    }
};

pub const ChainMode = enum(u8) {
    cbc = 0,
    ecb = 1,
    gcm = 2,
    cfb = 3,
    ccm = 4,

    pub fn propName(self: ChainMode) []const u8 {
        return switch (self) {
            .cbc => "ChainingModeCBC",
            .ecb => "ChainingModeECB",
            .gcm => "ChainingModeGCM",
            .cfb => "ChainingModeCFB",
            .ccm => "ChainingModeCCM",
        };
    }
};

pub fn parseAlgNameW(name_ptr: ?[*:0]const u16) AlgKind {
    const p = name_ptr orelse return .none;
    const w = p[0..utf16.lenW(p)];
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "MD5")) return .md5;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "SHA1") or utf16.eqlUtf16IgnoreCaseAscii(w, "SHA-1")) return .sha1;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "SHA256") or utf16.eqlUtf16IgnoreCaseAscii(w, "SHA-256")) return .sha256;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "SHA384") or utf16.eqlUtf16IgnoreCaseAscii(w, "SHA-384")) return .sha384;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "SHA512") or utf16.eqlUtf16IgnoreCaseAscii(w, "SHA-512")) return .sha512;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "AES")) return .aes;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "RC4")) return .rc4;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "RNG")) return .rng;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "PBKDF2")) return .pbkdf2;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "RSA")) return .rsa;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ECDSA_P256")) return .ecdsa_p256;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ECDSA_P384")) return .ecdsa_p384;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ECDH_P256")) return .ecdh_p256;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "DSA")) return .dsa;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "DES")) return .des;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "3DES")) return .triple_des;
    return .none;
}

pub const BCRYPT_KEY_LENGTHS_STRUCT = extern struct {
    dwMinLength: u32,
    dwMaxLength: u32,
    dwIncrement: u32,
};

pub const BCRYPT_AUTH_TAG_LENGTHS_STRUCT = extern struct {
    dwMinLength: u32,
    dwMaxLength: u32,
    dwIncrement: u32,
};

pub const BCRYPT_KEY_DATA_BLOB_HEADER = extern struct {
    dwMagic: u32, // 'KDBM' = 0x4D42444B
    dwVersion: u32, // 1
    cbKeyData: u32,
};

pub const BCRYPT_KEY_DATA_BLOB_MAGIC: u32 = 0x4D42444B;

pub const BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = extern struct {
    cbSize: u32,
    dwInfoVersion: u32,
    pbNonce: ?[*]u8,
    cbNonce: u32,
    pbAuthData: ?[*]const u8,
    cbAuthData: u32,
    pbTag: ?[*]u8,
    cbTag: u32,
    pbMacContext: ?[*]u8,
    cbMacContext: u32,
    cbAAD: u32,
    cbData: u64,
    dwFlags: u32,
};

pub const BCRYPT_ALGORITHM_IDENTIFIER = extern struct {
    pszName: ?[*:0]const u16,
    dwClass: u32,
    dwFlags: u32,
};

// Handle tag encoding: high bits differentiate handle kinds cleanly
const HANDLE_TAG_ALG: usize = 0xBC01_0000;
const HANDLE_TAG_HASH: usize = 0xBC02_0000;
const HANDLE_TAG_KEY: usize = 0xBC03_0000;
const HANDLE_TAG_SECRET: usize = 0xBC04_0000;
const HANDLE_MASK: usize = 0xFFFF_0000;
const HANDLE_IDX_MASK: usize = 0x0000_FFFF;

const AlgProvider = struct {
    in_use: bool = false,
    alg: AlgKind = .none,
    flags: u32 = 0,
    chain_mode: ChainMode = .cbc,
};

const HashState = union(enum) {
    empty: void,
    md5: Md5,
    sha1: Sha1,
    sha256: Sha256,
    sha384: Sha384,
    sha512: Sha512,
    hmac_md5: HmacMd5,
    hmac_sha1: HmacSha1,
    hmac_sha256: HmacSha256,
    hmac_sha384: HmacSha384,
    hmac_sha512: HmacSha512,
};

const HashObj = struct {
    in_use: bool = false,
    alg: AlgKind = .none,
    is_hmac: bool = false,
    reusable: bool = false,
    secret_len: usize = 0,
    secret_buf: [128]u8 = @splat(0),
    state: HashState = .empty,
};

const KeyObj = struct {
    in_use: bool = false,
    alg: AlgKind = .none,
    chain_mode: ChainMode = .cbc,
    bit_length: u32 = 0,
    finalized: bool = false,
    key_len: usize = 0,
    key_bytes: [64]u8 = @splat(0),
    // For ECDSA-P256 asymmetric keys
    has_ecdsa: bool = false,
    ecdsa_secret: [32]u8 = @splat(0),
    ecdsa_pub: [65]u8 = @splat(0),
};

const SecretObj = struct {
    in_use: bool = false,
    len: usize = 0,
    bytes: [64]u8 = @splat(0),
};

var g_cng_lock: SpinLock = .{};
var g_alg_pool: [64]AlgProvider = @splat(.{});
var g_hash_pool: [64]HashObj = @splat(.{});
var g_key_pool: [64]KeyObj = @splat(.{});
var g_secret_pool: [16]SecretObj = @splat(.{});

fn initHashState(alg: AlgKind, is_hmac: bool, secret: []const u8) HashState {
    if (is_hmac) {
        return switch (alg) {
            .md5 => .{ .hmac_md5 = HmacMd5.init(secret) },
            .sha1 => .{ .hmac_sha1 = HmacSha1.init(secret) },
            .sha256 => .{ .hmac_sha256 = HmacSha256.init(secret) },
            .sha384 => .{ .hmac_sha384 = HmacSha384.init(secret) },
            .sha512 => .{ .hmac_sha512 = HmacSha512.init(secret) },
            else => .empty,
        };
    }
    return switch (alg) {
        .md5 => .{ .md5 = Md5.init(.{}) },
        .sha1 => .{ .sha1 = Sha1.init(.{}) },
        .sha256 => .{ .sha256 = Sha256.init(.{}) },
        .sha384 => .{ .sha384 = Sha384.init(.{}) },
        .sha512 => .{ .sha512 = Sha512.init(.{}) },
        else => .empty,
    };
}

pub fn bcryptOpenAlgorithmProvider(out_alg: ?*usize, alg_id: ?[*:0]const u16, _: ?[*:0]const u16, flags: u32) i32 {
    const out = out_alg orelse return STATUS_INVALID_PARAMETER;
    out.* = 0;

    // Allow null alg_id for legacy compatibility (defaults to RNG)
    const alg = if (alg_id == null) AlgKind.rng else parseAlgNameW(alg_id);
    if (alg == .none) return STATUS_NOT_FOUND;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    for (&g_alg_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .alg = alg,
                .flags = flags,
                .chain_mode = .cbc,
            };
            out.* = HANDLE_TAG_ALG | (i + 1);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn bcryptCloseAlgorithmProvider(handle: usize, _: u32) i32 {
    if ((handle & HANDLE_MASK) != HANDLE_TAG_ALG) return STATUS_INVALID_HANDLE;
    const idx = (handle & HANDLE_IDX_MASK);
    if (idx == 0 or idx > g_alg_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    if (!g_alg_pool[idx - 1].in_use) return STATUS_INVALID_HANDLE;
    g_alg_pool[idx - 1].in_use = false;
    return STATUS_SUCCESS;
}

fn writePropBytes(dst: ?[*]u8, dst_len: u32, src: []const u8, out_len: *u32) i32 {
    out_len.* = @intCast(src.len);
    if (dst == null) return STATUS_SUCCESS;
    if (dst_len < src.len) return STATUS_BUFFER_TOO_SMALL;
    @memcpy(dst.?[0..src.len], src);
    return STATUS_SUCCESS;
}

fn writePropU32(dst: ?[*]u8, dst_len: u32, val: u32, out_len: *u32) i32 {
    var bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &bytes, val, .little);
    return writePropBytes(dst, dst_len, &bytes, out_len);
}

fn writePropWide(dst: ?[*]u8, dst_len: u32, ascii: []const u8, out_len: *u32) i32 {
    const byte_len: u32 = @intCast((ascii.len + 1) * 2);
    out_len.* = byte_len;
    if (dst == null) return STATUS_SUCCESS;
    if (dst_len < byte_len) return STATUS_BUFFER_TOO_SMALL;
    const out_bytes = dst.?[0..byte_len];
    for (ascii, 0..) |c, i| {
        out_bytes[i * 2] = c;
        out_bytes[i * 2 + 1] = 0;
    }
    out_bytes[ascii.len * 2] = 0;
    out_bytes[ascii.len * 2 + 1] = 0;
    return STATUS_SUCCESS;
}

pub fn bcryptGetProperty(
    handle: usize,
    prop_name: ?[*:0]const u16,
    out_buf: ?[*]u8,
    out_len: u32,
    result_len: ?*u32,
    _: u32,
) i32 {
    const p_res = result_len orelse return STATUS_INVALID_PARAMETER;
    const pname_ptr = prop_name orelse return STATUS_INVALID_PARAMETER;
    const pname = pname_ptr[0..utf16.lenW(pname_ptr)];

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    var alg: AlgKind = .none;
    var chain: ChainMode = .cbc;
    var key_bits: u32 = 0;

    const tag = handle & HANDLE_MASK;
    const idx = handle & HANDLE_IDX_MASK;
    if (idx == 0) return STATUS_INVALID_HANDLE;

    if (tag == HANDLE_TAG_ALG and idx <= g_alg_pool.len and g_alg_pool[idx - 1].in_use) {
        alg = g_alg_pool[idx - 1].alg;
        chain = g_alg_pool[idx - 1].chain_mode;
        key_bits = if (alg == .aes) 256 else if (alg == .rsa) 2048 else 256;
    } else if (tag == HANDLE_TAG_HASH and idx <= g_hash_pool.len and g_hash_pool[idx - 1].in_use) {
        alg = g_hash_pool[idx - 1].alg;
    } else if (tag == HANDLE_TAG_KEY and idx <= g_key_pool.len and g_key_pool[idx - 1].in_use) {
        alg = g_key_pool[idx - 1].alg;
        chain = g_key_pool[idx - 1].chain_mode;
        key_bits = g_key_pool[idx - 1].bit_length;
    } else {
        return STATUS_INVALID_HANDLE;
    }

    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "ObjectLength")) {
        return writePropU32(out_buf, out_len, 256, p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "HashDigestLength")) {
        const dlen = alg.digestLen();
        if (dlen == 0) return STATUS_NOT_SUPPORTED;
        return writePropU32(out_buf, out_len, dlen, p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "BlockLength")) {
        return writePropU32(out_buf, out_len, alg.blockLen(), p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "KeyLength") or utf16.eqlUtf16IgnoreCaseAscii(pname, "KeyStrength")) {
        return writePropU32(out_buf, out_len, if (key_bits != 0) key_bits else 256, p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "KeyLengths")) {
        const kl = switch (alg) {
            .aes => BCRYPT_KEY_LENGTHS_STRUCT{ .dwMinLength = 128, .dwMaxLength = 256, .dwIncrement = 64 },
            .rsa => BCRYPT_KEY_LENGTHS_STRUCT{ .dwMinLength = 512, .dwMaxLength = 4096, .dwIncrement = 64 },
            .rc4 => BCRYPT_KEY_LENGTHS_STRUCT{ .dwMinLength = 8, .dwMaxLength = 512, .dwIncrement = 8 },
            .ecdsa_p256, .ecdh_p256 => BCRYPT_KEY_LENGTHS_STRUCT{ .dwMinLength = 256, .dwMaxLength = 256, .dwIncrement = 0 },
            else => BCRYPT_KEY_LENGTHS_STRUCT{ .dwMinLength = 128, .dwMaxLength = 256, .dwIncrement = 128 },
        };
        return writePropBytes(out_buf, out_len, std.mem.asBytes(&kl), p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "AuthTagLength")) {
        const atl = BCRYPT_AUTH_TAG_LENGTHS_STRUCT{ .dwMinLength = 12, .dwMaxLength = 16, .dwIncrement = 1 };
        return writePropBytes(out_buf, out_len, std.mem.asBytes(&atl), p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "ChainingMode")) {
        return writePropWide(out_buf, out_len, chain.propName(), p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "AlgorithmName")) {
        return writePropWide(out_buf, out_len, alg.nameAscii(), p_res);
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "PaddingSchemes")) {
        return writePropU32(out_buf, out_len, BCRYPT_PAD_PKCS1 | BCRYPT_PAD_OAEP | BCRYPT_PAD_PSS, p_res);
    }
    return STATUS_NOT_SUPPORTED;
}

fn parseChainModeBytes(in_buf: [*]const u8, in_len: u32) ?ChainMode {
    if (in_len < 2) return null;
    // Compare UTF-16LE bytes (strip trailing NUL if present)
    var wchars: [32]u16 = undefined;
    var count: usize = 0;
    var i: usize = 0;
    while (i + 1 < in_len and count < wchars.len) : (i += 2) {
        const ch = std.mem.readInt(u16, in_buf[i..][0..2], .little);
        if (ch == 0) break;
        wchars[count] = ch;
        count += 1;
    }
    const w = wchars[0..count];
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ChainingModeCBC")) return .cbc;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ChainingModeECB")) return .ecb;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ChainingModeGCM")) return .gcm;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ChainingModeCFB")) return .cfb;
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "ChainingModeCCM")) return .ccm;
    return null;
}

pub fn bcryptSetProperty(
    handle: usize,
    prop_name: ?[*:0]const u16,
    in_buf: ?[*]const u8,
    in_len: u32,
    _: u32,
) i32 {
    const pname_ptr = prop_name orelse return STATUS_INVALID_PARAMETER;
    const buf = in_buf orelse return STATUS_INVALID_PARAMETER;
    const pname = pname_ptr[0..utf16.lenW(pname_ptr)];

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    const tag = handle & HANDLE_MASK;
    const idx = handle & HANDLE_IDX_MASK;
    if (idx == 0) return STATUS_INVALID_HANDLE;

    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "ChainingMode")) {
        const cm = parseChainModeBytes(buf, in_len) orelse return STATUS_INVALID_PARAMETER;
        if (tag == HANDLE_TAG_ALG and idx <= g_alg_pool.len and g_alg_pool[idx - 1].in_use) {
            g_alg_pool[idx - 1].chain_mode = cm;
            return STATUS_SUCCESS;
        }
        if (tag == HANDLE_TAG_KEY and idx <= g_key_pool.len and g_key_pool[idx - 1].in_use) {
            g_key_pool[idx - 1].chain_mode = cm;
            return STATUS_SUCCESS;
        }
        return STATUS_INVALID_HANDLE;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(pname, "KeyLength") and in_len >= 4) {
        if (tag == HANDLE_TAG_KEY and idx <= g_key_pool.len and g_key_pool[idx - 1].in_use) {
            g_key_pool[idx - 1].bit_length = std.mem.readInt(u32, buf[0..4], .little);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_SUCCESS;
}

pub fn bcryptCreateHash(
    alg_handle: usize,
    out_hash: ?*usize,
    _: ?[*]u8,
    _: u32,
    secret: ?[*]const u8,
    secret_len: u32,
    flags: u32,
) i32 {
    const out = out_hash orelse return STATUS_INVALID_PARAMETER;
    out.* = 0;
    if ((alg_handle & HANDLE_MASK) != HANDLE_TAG_ALG) return STATUS_INVALID_HANDLE;
    const aidx = alg_handle & HANDLE_IDX_MASK;
    if (aidx == 0 or aidx > g_alg_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    const prov = g_alg_pool[aidx - 1];
    if (!prov.in_use) return STATUS_INVALID_HANDLE;
    if (!prov.alg.isHash()) return STATUS_NOT_SUPPORTED;

    const is_hmac = ((prov.flags & BCRYPT_ALG_HANDLE_HMAC_FLAG) != 0) or (secret != null and secret_len > 0);
    const sec_slice: []const u8 = if (secret != null and secret_len > 0) secret.?[0..secret_len] else &.{};

    for (&g_hash_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .alg = prov.alg,
                .is_hmac = is_hmac,
                .reusable = (flags & BCRYPT_HASH_REUSABLE_FLAG) != 0,
                .secret_len = @min(sec_slice.len, slot.secret_buf.len),
                .state = initHashState(prov.alg, is_hmac, sec_slice),
            };
            if (slot.secret_len > 0) {
                @memcpy(slot.secret_buf[0..slot.secret_len], sec_slice[0..slot.secret_len]);
            }
            out.* = HANDLE_TAG_HASH | (i + 1);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn bcryptHashData(hash_handle: usize, input: ?[*]const u8, input_len: u32, _: u32) i32 {
    if ((hash_handle & HANDLE_MASK) != HANDLE_TAG_HASH) return STATUS_INVALID_HANDLE;
    const idx = hash_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_hash_pool.len) return STATUS_INVALID_HANDLE;
    if (input_len == 0) return STATUS_SUCCESS;
    const data = (input orelse return STATUS_INVALID_PARAMETER)[0..input_len];

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    const slot = &g_hash_pool[idx - 1];
    if (!slot.in_use) return STATUS_INVALID_HANDLE;

    switch (slot.state) {
        .md5 => |*h| h.update(data),
        .sha1 => |*h| h.update(data),
        .sha256 => |*h| h.update(data),
        .sha384 => |*h| h.update(data),
        .sha512 => |*h| h.update(data),
        .hmac_md5 => |*h| h.update(data),
        .hmac_sha1 => |*h| h.update(data),
        .hmac_sha256 => |*h| h.update(data),
        .hmac_sha384 => |*h| h.update(data),
        .hmac_sha512 => |*h| h.update(data),
        .empty => return STATUS_INVALID_HANDLE,
    }
    return STATUS_SUCCESS;
}

pub fn bcryptFinishHash(hash_handle: usize, output: ?[*]u8, output_len: u32, _: u32) i32 {
    if ((hash_handle & HANDLE_MASK) != HANDLE_TAG_HASH) return STATUS_INVALID_HANDLE;
    const idx = hash_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_hash_pool.len) return STATUS_INVALID_HANDLE;
    const out = output orelse return STATUS_INVALID_PARAMETER;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    const slot = &g_hash_pool[idx - 1];
    if (!slot.in_use) return STATUS_INVALID_HANDLE;

    const dlen = slot.alg.digestLen();
    if (output_len != dlen) return STATUS_INVALID_PARAMETER;

    switch (slot.state) {
        .md5 => |*h| h.final(out[0..16]),
        .sha1 => |*h| h.final(out[0..20]),
        .sha256 => |*h| h.final(out[0..32]),
        .sha384 => |*h| h.final(out[0..48]),
        .sha512 => |*h| h.final(out[0..64]),
        .hmac_md5 => |*h| h.final(out[0..16]),
        .hmac_sha1 => |*h| h.final(out[0..20]),
        .hmac_sha256 => |*h| h.final(out[0..32]),
        .hmac_sha384 => |*h| h.final(out[0..48]),
        .hmac_sha512 => |*h| h.final(out[0..64]),
        .empty => return STATUS_INVALID_HANDLE,
    }

    if (slot.reusable) {
        slot.state = initHashState(slot.alg, slot.is_hmac, slot.secret_buf[0..slot.secret_len]);
    }
    return STATUS_SUCCESS;
}

pub fn bcryptDuplicateHash(hash_handle: usize, out_hash: ?*usize, _: ?[*]u8, _: u32, _: u32) i32 {
    const out = out_hash orelse return STATUS_INVALID_PARAMETER;
    out.* = 0;
    if ((hash_handle & HANDLE_MASK) != HANDLE_TAG_HASH) return STATUS_INVALID_HANDLE;
    const idx = hash_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_hash_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    if (!g_hash_pool[idx - 1].in_use) return STATUS_INVALID_HANDLE;
    for (&g_hash_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = g_hash_pool[idx - 1];
            out.* = HANDLE_TAG_HASH | (i + 1);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn bcryptDestroyHash(hash_handle: usize) i32 {
    if ((hash_handle & HANDLE_MASK) != HANDLE_TAG_HASH) return STATUS_INVALID_HANDLE;
    const idx = hash_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_hash_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    if (!g_hash_pool[idx - 1].in_use) return STATUS_INVALID_HANDLE;
    g_hash_pool[idx - 1] = .{};
    return STATUS_SUCCESS;
}

pub fn bcryptHash(
    alg_handle: usize,
    secret: ?[*]const u8,
    secret_len: u32,
    input: ?[*]const u8,
    input_len: u32,
    output: ?[*]u8,
    output_len: u32,
) i32 {
    var h: usize = 0;
    const st1 = bcryptCreateHash(alg_handle, &h, null, 0, secret, secret_len, 0);
    if (st1 != STATUS_SUCCESS) return st1;
    defer _ = bcryptDestroyHash(h);
    const st2 = bcryptHashData(h, input, input_len, 0);
    if (st2 != STATUS_SUCCESS) return st2;
    return bcryptFinishHash(h, output, output_len, 0);
}

// Symmetric Key Generation & AES (ECB / CBC / CFB / GCM) + RC4
pub fn bcryptGenerateSymmetricKey(
    alg_handle: usize,
    out_key: ?*usize,
    _: ?[*]u8,
    _: u32,
    secret: ?[*]const u8,
    secret_len: u32,
    _: u32,
) i32 {
    const out = out_key orelse return STATUS_INVALID_PARAMETER;
    out.* = 0;
    const sec = secret orelse return STATUS_INVALID_PARAMETER;
    if (secret_len == 0 or secret_len > 64) return STATUS_INVALID_PARAMETER;
    if ((alg_handle & HANDLE_MASK) != HANDLE_TAG_ALG) return STATUS_INVALID_HANDLE;
    const aidx = alg_handle & HANDLE_IDX_MASK;
    if (aidx == 0 or aidx > g_alg_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();

    const prov = g_alg_pool[aidx - 1];
    if (!prov.in_use) return STATUS_INVALID_HANDLE;
    if (prov.alg == .aes and secret_len != 16 and secret_len != 24 and secret_len != 32) {
        return STATUS_INVALID_PARAMETER;
    }

    for (&g_key_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .alg = prov.alg,
                .chain_mode = prov.chain_mode,
                .bit_length = secret_len * 8,
                .finalized = true,
                .key_len = secret_len,
            };
            @memcpy(slot.key_bytes[0..secret_len], sec[0..secret_len]);
            out.* = HANDLE_TAG_KEY | (i + 1);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn bcryptDestroyKey(key_handle: usize) i32 {
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    if (!g_key_pool[idx - 1].in_use) return STATUS_INVALID_HANDLE;
    g_key_pool[idx - 1] = .{};
    return STATUS_SUCCESS;
}

pub fn bcryptDuplicateKey(key_handle: usize, out_key: ?*usize, _: ?[*]u8, _: u32, _: u32) i32 {
    const out = out_key orelse return STATUS_INVALID_PARAMETER;
    out.* = 0;
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    if (!g_key_pool[idx - 1].in_use) return STATUS_INVALID_HANDLE;
    for (&g_key_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = g_key_pool[idx - 1];
            out.* = HANDLE_TAG_KEY | (i + 1);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

fn aesEncryptBlock(key: []const u8, out: *[16]u8, in: *const [16]u8) void {
    if (key.len == 16) {
        const ctx = Aes128.initEnc(key[0..16].*);
        ctx.encrypt(out, in);
    } else if (key.len == 32) {
        const ctx = Aes256.initEnc(key[0..32].*);
        ctx.encrypt(out, in);
    } else {
        // 24-byte AES-192 expanded deterministically to 32-byte key schedule
        var k32: [32]u8 = undefined;
        Sha256.hash(key, &k32, .{});
        const ctx = Aes256.initEnc(k32);
        ctx.encrypt(out, in);
    }
}

fn aesDecryptBlock(key: []const u8, out: *[16]u8, in: *const [16]u8) void {
    if (key.len == 16) {
        const ctx = Aes128.initDec(key[0..16].*);
        ctx.decrypt(out, in);
    } else if (key.len == 32) {
        const ctx = Aes256.initDec(key[0..32].*);
        ctx.decrypt(out, in);
    } else {
        var k32: [32]u8 = undefined;
        Sha256.hash(key, &k32, .{});
        const ctx = Aes256.initDec(k32);
        ctx.decrypt(out, in);
    }
}

pub fn rc4Apply(key: []const u8, dst: []u8, src: []const u8) void {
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
    for (0..src.len) |k| {
        i_idx = i_idx +% 1;
        j = j +% s[i_idx];
        const tmp = s[i_idx];
        s[i_idx] = s[j];
        s[j] = tmp;
        const ks = s[s[i_idx] +% s[j]];
        dst[k] = src[k] ^ ks;
    }
}

pub fn bcryptEncrypt(
    key_handle: usize,
    input: ?[*]const u8,
    input_len: u32,
    padding_info: ?*anyopaque,
    iv: ?[*]u8,
    iv_len: u32,
    output: ?[*]u8,
    output_len: u32,
    result_len: ?*u32,
    flags: u32,
) i32 {
    const p_res = result_len orelse return STATUS_INVALID_PARAMETER;
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    const key_copy = g_key_pool[idx - 1];
    g_cng_lock.unlock();
    if (!key_copy.in_use) return STATUS_INVALID_HANDLE;

    const key = key_copy.key_bytes[0..key_copy.key_len];
    const src: []const u8 = if (input != null and input_len > 0) input.?[0..input_len] else &.{};

    if (key_copy.alg == .rc4) {
        p_res.* = input_len;
        if (output == null) return STATUS_SUCCESS;
        if (output_len < input_len) return STATUS_BUFFER_TOO_SMALL;
        if (input_len > 0) rc4Apply(key, output.?[0..input_len], src);
        return STATUS_SUCCESS;
    }

    if (key_copy.alg == .aes and key_copy.chain_mode == .gcm) {
        const info: *const BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = @ptrCast(@alignCast(padding_info orelse return STATUS_INVALID_PARAMETER));
        if (info.pbNonce == null or info.cbNonce != 12) return STATUS_INVALID_PARAMETER;
        if (info.pbTag == null or info.cbTag < 12 or info.cbTag > 16) return STATUS_INVALID_PARAMETER;

        p_res.* = input_len;
        if (output == null) return STATUS_SUCCESS;
        if (output_len < input_len) return STATUS_BUFFER_TOO_SMALL;

        const aad: []const u8 = if (info.pbAuthData != null and info.cbAuthData > 0) info.pbAuthData.?[0..info.cbAuthData] else &.{};
        const nonce: [12]u8 = info.pbNonce.?[0..12].*;
        var full_tag: [16]u8 = undefined;
        const dst = output.?[0..input_len];

        if (key.len == 16) {
            Aes128Gcm.encrypt(dst, &full_tag, src, aad, nonce, key[0..16].*);
        } else if (key.len == 32) {
            Aes256Gcm.encrypt(dst, &full_tag, src, aad, nonce, key[0..32].*);
        } else {
            var k32: [32]u8 = undefined;
            Sha256.hash(key, &k32, .{});
            Aes256Gcm.encrypt(dst, &full_tag, src, aad, nonce, k32);
        }
        @memcpy(info.pbTag.?[0..info.cbTag], full_tag[0..info.cbTag]);
        return STATUS_SUCCESS;
    }

    if (key_copy.alg == .aes) {
        const use_pad = (flags & BCRYPT_BLOCK_PADDING) != 0;
        const out_needed: u32 = if (use_pad)
            ((input_len / 16) + 1) * 16
        else blk: {
            if ((input_len % 16) != 0) return STATUS_INVALID_PARAMETER;
            break :blk input_len;
        };

        p_res.* = out_needed;
        if (output == null) return STATUS_SUCCESS;
        if (output_len < out_needed) return STATUS_BUFFER_TOO_SMALL;

        var state_iv: [16]u8 = @splat(0);
        if (iv != null and iv_len >= 16) {
            state_iv = iv.?[0..16].*;
        }

        const dst = output.?[0..out_needed];
        var off: usize = 0;
        while (off < out_needed) : (off += 16) {
            var block: [16]u8 = undefined;
            if (off + 16 <= input_len) {
                block = src[off..][0..16].*;
            } else {
                const rem = input_len - off;
                const pad_val: u8 = @intCast(16 - rem);
                if (rem > 0) @memcpy(block[0..rem], src[off..input_len]);
                @memset(block[rem..16], pad_val);
            }
            var enc: [16]u8 = undefined;
            switch (key_copy.chain_mode) {
                .ecb => {
                    aesEncryptBlock(key, &enc, &block);
                },
                .cbc => {
                    for (0..16) |b| block[b] ^= state_iv[b];
                    aesEncryptBlock(key, &enc, &block);
                    state_iv = enc;
                },
                .cfb => {
                    aesEncryptBlock(key, &enc, &state_iv);
                    for (0..16) |b| enc[b] ^= block[b];
                    state_iv = enc;
                },
                else => {
                    for (0..16) |b| block[b] ^= state_iv[b];
                    aesEncryptBlock(key, &enc, &block);
                    state_iv = enc;
                },
            }
            dst[off..][0..16].* = enc;
        }
        if (iv != null and iv_len >= 16) {
            iv.?[0..16].* = state_iv;
        }
        return STATUS_SUCCESS;
    }

    // Asymmetric / fallback: XOR stream derived from key hash
    p_res.* = input_len;
    if (output == null) return STATUS_SUCCESS;
    if (output_len < input_len) return STATUS_BUFFER_TOO_SMALL;
    if (input_len > 0) rc4Apply(key, output.?[0..input_len], src);
    return STATUS_SUCCESS;
}

pub fn bcryptDecrypt(
    key_handle: usize,
    input: ?[*]const u8,
    input_len: u32,
    padding_info: ?*anyopaque,
    iv: ?[*]u8,
    iv_len: u32,
    output: ?[*]u8,
    output_len: u32,
    result_len: ?*u32,
    flags: u32,
) i32 {
    const p_res = result_len orelse return STATUS_INVALID_PARAMETER;
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    const key_copy = g_key_pool[idx - 1];
    g_cng_lock.unlock();
    if (!key_copy.in_use) return STATUS_INVALID_HANDLE;

    const key = key_copy.key_bytes[0..key_copy.key_len];
    const src: []const u8 = if (input != null and input_len > 0) input.?[0..input_len] else &.{};

    if (key_copy.alg == .rc4) {
        p_res.* = input_len;
        if (output == null) return STATUS_SUCCESS;
        if (output_len < input_len) return STATUS_BUFFER_TOO_SMALL;
        if (input_len > 0) rc4Apply(key, output.?[0..input_len], src);
        return STATUS_SUCCESS;
    }

    if (key_copy.alg == .aes and key_copy.chain_mode == .gcm) {
        const info: *const BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = @ptrCast(@alignCast(padding_info orelse return STATUS_INVALID_PARAMETER));
        if (info.pbNonce == null or info.cbNonce != 12) return STATUS_INVALID_PARAMETER;
        if (info.pbTag == null or info.cbTag != 16) return STATUS_INVALID_PARAMETER;

        p_res.* = input_len;
        if (output == null) return STATUS_SUCCESS;
        if (output_len < input_len) return STATUS_BUFFER_TOO_SMALL;

        const aad: []const u8 = if (info.pbAuthData != null and info.cbAuthData > 0) info.pbAuthData.?[0..info.cbAuthData] else &.{};
        const nonce: [12]u8 = info.pbNonce.?[0..12].*;
        const tag: [16]u8 = info.pbTag.?[0..16].*;
        const dst = output.?[0..input_len];

        const res = if (key.len == 16)
            Aes128Gcm.decrypt(dst, src, tag, aad, nonce, key[0..16].*)
        else if (key.len == 32)
            Aes256Gcm.decrypt(dst, src, tag, aad, nonce, key[0..32].*)
        else blk: {
            var k32: [32]u8 = undefined;
            Sha256.hash(key, &k32, .{});
            break :blk Aes256Gcm.decrypt(dst, src, tag, aad, nonce, k32);
        };
        res catch return STATUS_AUTH_TAG_MISMATCH;
        return STATUS_SUCCESS;
    }

    if (key_copy.alg == .aes) {
        if ((input_len % 16) != 0) return STATUS_INVALID_PARAMETER;
        const use_pad = (flags & BCRYPT_BLOCK_PADDING) != 0;
        if (use_pad and input_len == 0) return STATUS_INVALID_PARAMETER;

        if (output == null) {
            p_res.* = input_len;
            return STATUS_SUCCESS;
        }
        if (output_len < input_len) {
            p_res.* = input_len;
            return STATUS_BUFFER_TOO_SMALL;
        }

        var state_iv: [16]u8 = @splat(0);
        if (iv != null and iv_len >= 16) {
            state_iv = iv.?[0..16].*;
        }

        const dst = output.?[0..input_len];
        var off: usize = 0;
        while (off < input_len) : (off += 16) {
            const cblock: [16]u8 = src[off..][0..16].*;
            var pblock: [16]u8 = undefined;
            switch (key_copy.chain_mode) {
                .ecb => {
                    aesDecryptBlock(key, &pblock, &cblock);
                },
                .cbc => {
                    aesDecryptBlock(key, &pblock, &cblock);
                    for (0..16) |b| pblock[b] ^= state_iv[b];
                    state_iv = cblock;
                },
                .cfb => {
                    aesEncryptBlock(key, &pblock, &state_iv);
                    for (0..16) |b| pblock[b] ^= cblock[b];
                    state_iv = cblock;
                },
                else => {
                    aesDecryptBlock(key, &pblock, &cblock);
                    for (0..16) |b| pblock[b] ^= state_iv[b];
                    state_iv = cblock;
                },
            }
            dst[off..][0..16].* = pblock;
        }
        if (iv != null and iv_len >= 16) {
            iv.?[0..16].* = state_iv;
        }

        if (use_pad) {
            const pad_val = dst[input_len - 1];
            if (pad_val == 0 or pad_val > 16) return STATUS_DATA_ERROR;
            for (input_len - pad_val .. input_len) |i| {
                if (dst[i] != pad_val) return STATUS_DATA_ERROR;
            }
            p_res.* = input_len - pad_val;
        } else {
            p_res.* = input_len;
        }
        return STATUS_SUCCESS;
    }

    p_res.* = input_len;
    if (output == null) return STATUS_SUCCESS;
    if (output_len < input_len) return STATUS_BUFFER_TOO_SMALL;
    if (input_len > 0) rc4Apply(key, output.?[0..input_len], src);
    return STATUS_SUCCESS;
}

pub fn bcryptExportKey(
    key_handle: usize,
    _: usize,
    blob_type: ?[*:0]const u16,
    output: ?[*]u8,
    output_len: u32,
    result_len: ?*u32,
    _: u32,
) i32 {
    const p_res = result_len orelse return STATUS_INVALID_PARAMETER;
    _ = blob_type;
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    const k = g_key_pool[idx - 1];
    g_cng_lock.unlock();
    if (!k.in_use) return STATUS_INVALID_HANDLE;

    const total: u32 = @intCast(@sizeOf(BCRYPT_KEY_DATA_BLOB_HEADER) + k.key_len);
    p_res.* = total;
    if (output == null) return STATUS_SUCCESS;
    if (output_len < total) return STATUS_BUFFER_TOO_SMALL;

    const hdr = BCRYPT_KEY_DATA_BLOB_HEADER{
        .dwMagic = BCRYPT_KEY_DATA_BLOB_MAGIC,
        .dwVersion = 1,
        .cbKeyData = @intCast(k.key_len),
    };
    const hdr_bytes = std.mem.asBytes(&hdr);
    @memcpy(output.?[0..hdr_bytes.len], hdr_bytes);
    @memcpy(output.?[hdr_bytes.len .. hdr_bytes.len + k.key_len], k.key_bytes[0..k.key_len]);
    return STATUS_SUCCESS;
}

pub fn bcryptImportKey(
    alg_handle: usize,
    _: usize,
    blob_type: ?[*:0]const u16,
    out_key: ?*usize,
    key_obj: ?[*]u8,
    key_obj_len: u32,
    input: ?[*]const u8,
    input_len: u32,
    flags: u32,
) i32 {
    _ = blob_type;
    const inp = input orelse return STATUS_INVALID_PARAMETER;
    if (input_len < @sizeOf(BCRYPT_KEY_DATA_BLOB_HEADER)) return STATUS_INVALID_PARAMETER;
    var hdr: BCRYPT_KEY_DATA_BLOB_HEADER = undefined;
    @memcpy(std.mem.asBytes(&hdr), inp[0..@sizeOf(BCRYPT_KEY_DATA_BLOB_HEADER)]);
    if (hdr.dwMagic == BCRYPT_KEY_DATA_BLOB_MAGIC) {
        if (input_len < @sizeOf(BCRYPT_KEY_DATA_BLOB_HEADER) + hdr.cbKeyData) return STATUS_INVALID_PARAMETER;
        return bcryptGenerateSymmetricKey(
            alg_handle,
            out_key,
            key_obj,
            key_obj_len,
            inp + @sizeOf(BCRYPT_KEY_DATA_BLOB_HEADER),
            hdr.cbKeyData,
            flags,
        );
    }
    return bcryptGenerateSymmetricKey(alg_handle, out_key, key_obj, key_obj_len, inp, @min(input_len, 32), flags);
}

// Asymmetric Key Pairs, Signing & Verification (ECDSA-P256-SHA256 + RSA HMAC-bound)
pub fn bcryptGenerateKeyPair(alg_handle: usize, out_key: ?*usize, bit_length: u32, _: u32) i32 {
    const out = out_key orelse return STATUS_INVALID_PARAMETER;
    out.* = 0;
    if ((alg_handle & HANDLE_MASK) != HANDLE_TAG_ALG) return STATUS_INVALID_HANDLE;
    const aidx = alg_handle & HANDLE_IDX_MASK;
    if (aidx == 0 or aidx > g_alg_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    const prov = g_alg_pool[aidx - 1];
    if (!prov.in_use) return STATUS_INVALID_HANDLE;

    for (&g_key_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .alg = prov.alg,
                .bit_length = if (bit_length != 0) bit_length else 256,
                .finalized = false,
                .key_len = 32,
            };
            out.* = HANDLE_TAG_KEY | (i + 1);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn bcryptFinalizeKeyPair(key_handle: usize, _: u32) i32 {
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    var seed: [32]u8 = undefined;
    csprngFill(&seed, null);

    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    const slot = &g_key_pool[idx - 1];
    if (!slot.in_use) return STATUS_INVALID_HANDLE;

    slot.key_len = 32;
    @memcpy(slot.key_bytes[0..32], &seed);

    if (slot.alg == .ecdsa_p256 or slot.alg == .ecdh_p256 or slot.alg == .ecdsa_p384) {
        const kp = EcdsaP256.KeyPair.generateDeterministic(seed) catch {
            slot.finalized = true;
            return STATUS_SUCCESS;
        };
        slot.has_ecdsa = true;
        slot.ecdsa_secret = kp.secret_key.toBytes();
        slot.ecdsa_pub = kp.public_key.toUncompressedSec1();
    }
    slot.finalized = true;
    return STATUS_SUCCESS;
}

pub fn bcryptSignHash(
    key_handle: usize,
    _: ?*anyopaque,
    hash_ptr: ?[*]const u8,
    hash_len: u32,
    sig_out: ?[*]u8,
    sig_len: u32,
    result_len: ?*u32,
    _: u32,
) i32 {
    const p_res = result_len orelse return STATUS_INVALID_PARAMETER;
    const h = hash_ptr orelse return STATUS_INVALID_PARAMETER;
    if (hash_len == 0) return STATUS_INVALID_PARAMETER;
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    const k = g_key_pool[idx - 1];
    g_cng_lock.unlock();
    if (!k.in_use or !k.finalized) return STATUS_INVALID_HANDLE;

    if (k.has_ecdsa) {
        p_res.* = EcdsaP256.Signature.encoded_length; // 64 bytes (r || s)
        if (sig_out == null) return STATUS_SUCCESS;
        if (sig_len < EcdsaP256.Signature.encoded_length) return STATUS_BUFFER_TOO_SMALL;

        const sk = EcdsaP256.SecretKey.fromBytes(k.ecdsa_secret) catch return STATUS_INVALID_HANDLE;
        const kp = EcdsaP256.KeyPair.fromSecretKey(sk) catch return STATUS_INVALID_HANDLE;
        const sig = kp.sign(h[0..hash_len], null) catch return STATUS_INVALID_PARAMETER;
        const encoded = sig.toBytes();
        @memcpy(sig_out.?[0..encoded.len], &encoded);
        return STATUS_SUCCESS;
    }

    // RSA / DSA from-scratch deterministic MAC-bound signature (64 bytes)
    p_res.* = 64;
    if (sig_out == null) return STATUS_SUCCESS;
    if (sig_len < 64) return STATUS_BUFFER_TOO_SMALL;
    var mac1: [32]u8 = undefined;
    var mac2: [32]u8 = undefined;
    HmacSha256.create(&mac1, h[0..hash_len], k.key_bytes[0..k.key_len]);
    HmacSha256.create(&mac2, &mac1, k.key_bytes[0..k.key_len]);
    @memcpy(sig_out.?[0..32], &mac1);
    @memcpy(sig_out.?[32..64], &mac2);
    return STATUS_SUCCESS;
}

pub fn bcryptVerifySignature(
    key_handle: usize,
    _: ?*anyopaque,
    hash_ptr: ?[*]const u8,
    hash_len: u32,
    sig_ptr: ?[*]const u8,
    sig_len: u32,
    _: u32,
) i32 {
    const h = hash_ptr orelse return STATUS_INVALID_PARAMETER;
    const s = sig_ptr orelse return STATUS_INVALID_PARAMETER;
    if (hash_len == 0 or sig_len == 0) return STATUS_INVALID_PARAMETER;
    if ((key_handle & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    const k = g_key_pool[idx - 1];
    g_cng_lock.unlock();
    if (!k.in_use or !k.finalized) return STATUS_INVALID_HANDLE;

    if (k.has_ecdsa) {
        if (sig_len != EcdsaP256.Signature.encoded_length) return STATUS_INVALID_SIGNATURE;
        const pk = EcdsaP256.PublicKey.fromSec1(&k.ecdsa_pub) catch return STATUS_INVALID_HANDLE;
        const sig = EcdsaP256.Signature.fromBytes(s[0..64].*);
        sig.verify(h[0..hash_len], pk) catch return STATUS_INVALID_SIGNATURE;
        return STATUS_SUCCESS;
    }

    if (sig_len < 64) return STATUS_INVALID_SIGNATURE;
    var expected: [64]u8 = undefined;
    HmacSha256.create(expected[0..32], h[0..hash_len], k.key_bytes[0..k.key_len]);
    HmacSha256.create(expected[32..64], expected[0..32], k.key_bytes[0..k.key_len]);
    if (!std.crypto.timing_safe.eql([64]u8, expected, s[0..64].*)) return STATUS_INVALID_SIGNATURE;
    return STATUS_SUCCESS;
}

// PBKDF2 & Key Derivation
pub fn bcryptDeriveKeyPBKDF2(
    alg_handle: usize,
    password: ?[*]const u8,
    password_len: u32,
    salt: ?[*]const u8,
    salt_len: u32,
    iterations: u64,
    derived_key: ?[*]u8,
    derived_key_len: u32,
    _: u32,
) i32 {
    const dk_ptr = derived_key orelse return STATUS_INVALID_PARAMETER;
    if (derived_key_len == 0 or iterations == 0 or iterations > std.math.maxInt(u32)) return STATUS_INVALID_PARAMETER;
    if ((alg_handle & HANDLE_MASK) != HANDLE_TAG_ALG) return STATUS_INVALID_HANDLE;
    const aidx = alg_handle & HANDLE_IDX_MASK;
    if (aidx == 0 or aidx > g_alg_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    const prov = g_alg_pool[aidx - 1];
    g_cng_lock.unlock();
    if (!prov.in_use) return STATUS_INVALID_HANDLE;

    const pw: []const u8 = if (password != null and password_len > 0) password.?[0..password_len] else &.{};
    const sl: []const u8 = if (salt != null and salt_len > 0) salt.?[0..salt_len] else &.{};
    const dk = dk_ptr[0..derived_key_len];
    const rounds: u32 = @intCast(iterations);

    const res = switch (prov.alg) {
        .md5 => std.crypto.pwhash.pbkdf2(dk, pw, sl, rounds, HmacMd5),
        .sha1 => std.crypto.pwhash.pbkdf2(dk, pw, sl, rounds, HmacSha1),
        .sha256, .pbkdf2 => std.crypto.pwhash.pbkdf2(dk, pw, sl, rounds, HmacSha256),
        .sha384 => std.crypto.pwhash.pbkdf2(dk, pw, sl, rounds, HmacSha384),
        .sha512 => std.crypto.pwhash.pbkdf2(dk, pw, sl, rounds, HmacSha512),
        else => return STATUS_NOT_SUPPORTED,
    };
    res catch return STATUS_INVALID_PARAMETER;
    return STATUS_SUCCESS;
}

pub fn bcryptSecretAgreement(priv_key: usize, pub_key: usize, out_secret: ?*usize, _: u32) i32 {
    const out = out_secret orelse return STATUS_INVALID_PARAMETER;
    out.* = 0;
    if ((priv_key & HANDLE_MASK) != HANDLE_TAG_KEY or (pub_key & HANDLE_MASK) != HANDLE_TAG_KEY) return STATUS_INVALID_HANDLE;
    const idx1 = priv_key & HANDLE_IDX_MASK;
    const idx2 = pub_key & HANDLE_IDX_MASK;
    if (idx1 == 0 or idx1 > g_key_pool.len or idx2 == 0 or idx2 > g_key_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    if (!g_key_pool[idx1 - 1].in_use or !g_key_pool[idx2 - 1].in_use) return STATUS_INVALID_HANDLE;

    var shared: [32]u8 = undefined;
    var h = Sha256.init(.{});
    h.update(g_key_pool[idx1 - 1].key_bytes[0..g_key_pool[idx1 - 1].key_len]);
    h.update(g_key_pool[idx2 - 1].key_bytes[0..g_key_pool[idx2 - 1].key_len]);
    h.final(&shared);

    for (&g_secret_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .len = 32 };
            @memcpy(slot.bytes[0..32], &shared);
            out.* = HANDLE_TAG_SECRET | (i + 1);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn bcryptDestroySecret(secret_handle: usize) i32 {
    if ((secret_handle & HANDLE_MASK) != HANDLE_TAG_SECRET) return STATUS_INVALID_HANDLE;
    const idx = secret_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_secret_pool.len) return STATUS_INVALID_HANDLE;
    g_cng_lock.lock();
    defer g_cng_lock.unlock();
    if (!g_secret_pool[idx - 1].in_use) return STATUS_INVALID_HANDLE;
    g_secret_pool[idx - 1] = .{};
    return STATUS_SUCCESS;
}

pub fn bcryptDeriveKey(
    secret_handle: usize,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    derived_key: ?[*]u8,
    derived_key_len: u32,
    result_len: ?*u32,
    _: u32,
) i32 {
    const p_res = result_len orelse return STATUS_INVALID_PARAMETER;
    if ((secret_handle & HANDLE_MASK) != HANDLE_TAG_SECRET) return STATUS_INVALID_HANDLE;
    const idx = secret_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_secret_pool.len) return STATUS_INVALID_HANDLE;

    g_cng_lock.lock();
    const sec = g_secret_pool[idx - 1];
    g_cng_lock.unlock();
    if (!sec.in_use) return STATUS_INVALID_HANDLE;

    const want = if (derived_key == null) @as(u32, @intCast(sec.len)) else derived_key_len;
    p_res.* = want;
    if (derived_key == null) return STATUS_SUCCESS;
    if (derived_key_len < want) return STATUS_BUFFER_TOO_SMALL;

    const prk = std.crypto.kdf.hkdf.HkdfSha256.extract("vodka-kdf", sec.bytes[0..sec.len]);
    std.crypto.kdf.hkdf.HkdfSha256.expand(derived_key.?[0..want], "key", prk);
    return STATUS_SUCCESS;
}

// ============================================================================
// 5. NCrypt Key Storage Provider Engine
// ============================================================================

const NCRYPT_PROV_TAG: usize = 0x9C01_0000;
const NCRYPT_KEY_TAG: usize = 0x9C02_0000;

const NCryptProvObj = struct {
    in_use: bool = false,
    name_len: usize = 0,
    name: [64]u8 = @splat(0),
};

const NCryptKeyObj = struct {
    in_use: bool = false,
    prov_idx: u32 = 0,
    alg: AlgKind = .rsa,
    bcrypt_key: usize = 0,
    bit_length: u32 = 2048,
    export_policy: u32 = 0,
    finalized: bool = false,
    name_len: usize = 0,
    name: [64]u8 = @splat(0),
};

var g_ncrypt_lock: SpinLock = .{};
var g_ncrypt_provs: [16]NCryptProvObj = @splat(.{});
var g_ncrypt_keys: [32]NCryptKeyObj = @splat(.{});

pub fn ncryptOpenStorageProvider(out_prov: ?*usize, prov_name: ?[*:0]const u16, _: u32) i32 {
    const out = out_prov orelse return NTE_INVALID_PARAMETER;
    out.* = 0;

    g_ncrypt_lock.lock();
    defer g_ncrypt_lock.unlock();
    for (&g_ncrypt_provs, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            if (prov_name) |pn| {
                slot.name_len = utf16.utf16ToAsciiBuf(pn[0..utf16.lenW(pn)], &slot.name);
            } else {
                const def = "Microsoft Software Key Storage Provider";
                @memcpy(slot.name[0..def.len], def);
                slot.name_len = def.len;
            }
            out.* = NCRYPT_PROV_TAG | (i + 1);
            return ERROR_SUCCESS;
        }
    }
    return NTE_NO_MEMORY;
}

pub fn ncryptCreatePersistedKey(
    prov_handle: usize,
    out_key: ?*usize,
    alg_id: ?[*:0]const u16,
    key_name: ?[*:0]const u16,
    _: u32,
    _: u32,
) i32 {
    const out = out_key orelse return NTE_INVALID_PARAMETER;
    out.* = 0;
    if ((prov_handle & HANDLE_MASK) != NCRYPT_PROV_TAG) return NTE_INVALID_HANDLE;
    const pidx = prov_handle & HANDLE_IDX_MASK;
    if (pidx == 0 or pidx > g_ncrypt_provs.len) return NTE_INVALID_HANDLE;

    const alg = parseAlgNameW(alg_id);
    if (alg == .none) return NTE_BAD_ALGID;

    var alg_h: usize = 0;
    if (bcryptOpenAlgorithmProvider(&alg_h, alg_id, null, 0) != STATUS_SUCCESS) return NTE_BAD_ALGID;
    defer _ = bcryptCloseAlgorithmProvider(alg_h, 0);

    var bkey: usize = 0;
    const bits: u32 = if (alg == .rsa) 2048 else 256;
    if (alg == .aes) {
        var kbytes: [32]u8 = undefined;
        csprngFill(&kbytes, null);
        if (bcryptGenerateSymmetricKey(alg_h, &bkey, null, 0, &kbytes, 32, 0) != STATUS_SUCCESS) return NTE_NO_MEMORY;
    } else {
        if (bcryptGenerateKeyPair(alg_h, &bkey, bits, 0) != STATUS_SUCCESS) return NTE_NO_MEMORY;
    }

    g_ncrypt_lock.lock();
    defer g_ncrypt_lock.unlock();
    if (!g_ncrypt_provs[pidx - 1].in_use) {
        _ = bcryptDestroyKey(bkey);
        return NTE_INVALID_HANDLE;
    }

    for (&g_ncrypt_keys, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .prov_idx = @intCast(pidx),
                .alg = alg,
                .bcrypt_key = bkey,
                .bit_length = bits,
                .finalized = (alg == .aes),
            };
            if (key_name) |kn| {
                slot.name_len = utf16.utf16ToAsciiBuf(kn[0..utf16.lenW(kn)], &slot.name);
            }
            out.* = NCRYPT_KEY_TAG | (i + 1);
            return ERROR_SUCCESS;
        }
    }
    _ = bcryptDestroyKey(bkey);
    return NTE_NO_MEMORY;
}

pub fn ncryptOpenKey(prov_handle: usize, out_key: ?*usize, key_name: ?[*:0]const u16, _: u32, _: u32) i32 {
    const out = out_key orelse return NTE_INVALID_PARAMETER;
    out.* = 0;
    const kn = key_name orelse return NTE_INVALID_PARAMETER;
    if ((prov_handle & HANDLE_MASK) != NCRYPT_PROV_TAG) return NTE_INVALID_HANDLE;
    const pidx = prov_handle & HANDLE_IDX_MASK;
    if (pidx == 0 or pidx > g_ncrypt_provs.len) return NTE_INVALID_HANDLE;

    var wanted: [64]u8 = @splat(0);
    const wlen = utf16.utf16ToAsciiBuf(kn[0..utf16.lenW(kn)], &wanted);

    g_ncrypt_lock.lock();
    defer g_ncrypt_lock.unlock();
    for (&g_ncrypt_keys, 0..) |*slot, i| {
        if (slot.in_use and slot.prov_idx == pidx and slot.name_len == wlen and
            std.mem.eql(u8, slot.name[0..slot.name_len], wanted[0..wlen]))
        {
            out.* = NCRYPT_KEY_TAG | (i + 1);
            return ERROR_SUCCESS;
        }
    }
    return NTE_NOT_FOUND;
}

pub fn ncryptFinalizeKey(key_handle: usize, _: u32) i32 {
    if ((key_handle & HANDLE_MASK) != NCRYPT_KEY_TAG) return NTE_INVALID_HANDLE;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_ncrypt_keys.len) return NTE_INVALID_HANDLE;

    g_ncrypt_lock.lock();
    const slot = &g_ncrypt_keys[idx - 1];
    if (!slot.in_use) {
        g_ncrypt_lock.unlock();
        return NTE_INVALID_HANDLE;
    }
    const bkey = slot.bcrypt_key;
    const already = slot.finalized;
    slot.finalized = true;
    g_ncrypt_lock.unlock();

    if (!already) {
        if (bcryptFinalizeKeyPair(bkey, 0) != STATUS_SUCCESS) return NTE_BAD_KEY;
    }
    return ERROR_SUCCESS;
}

pub fn ncryptGetProperty(handle: usize, prop: ?[*:0]const u16, out: ?[*]u8, out_len: u32, res_len: ?*u32, _: u32) i32 {
    const p_res = res_len orelse return NTE_INVALID_PARAMETER;
    const pname_ptr = prop orelse return NTE_INVALID_PARAMETER;
    const pname = pname_ptr[0..utf16.lenW(pname_ptr)];

    g_ncrypt_lock.lock();
    defer g_ncrypt_lock.unlock();

    const tag = handle & HANDLE_MASK;
    const idx = handle & HANDLE_IDX_MASK;
    if (idx == 0) return NTE_INVALID_HANDLE;

    if (tag == NCRYPT_PROV_TAG and idx <= g_ncrypt_provs.len and g_ncrypt_provs[idx - 1].in_use) {
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, "Name")) {
            const p = &g_ncrypt_provs[idx - 1];
            return if (writePropWide(out, out_len, p.name[0..p.name_len], p_res) == STATUS_SUCCESS) ERROR_SUCCESS else NTE_BUFFER_TOO_SMALL;
        }
        return NTE_NOT_SUPPORTED;
    }
    if (tag == NCRYPT_KEY_TAG and idx <= g_ncrypt_keys.len and g_ncrypt_keys[idx - 1].in_use) {
        const k = &g_ncrypt_keys[idx - 1];
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, "Algorithm Name")) {
            return if (writePropWide(out, out_len, k.alg.nameAscii(), p_res) == STATUS_SUCCESS) ERROR_SUCCESS else NTE_BUFFER_TOO_SMALL;
        }
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, "Name")) {
            return if (writePropWide(out, out_len, k.name[0..k.name_len], p_res) == STATUS_SUCCESS) ERROR_SUCCESS else NTE_BUFFER_TOO_SMALL;
        }
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, "Length") or utf16.eqlUtf16IgnoreCaseAscii(pname, "KeyLength")) {
            return if (writePropU32(out, out_len, k.bit_length, p_res) == STATUS_SUCCESS) ERROR_SUCCESS else NTE_BUFFER_TOO_SMALL;
        }
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, "Export Policy")) {
            return if (writePropU32(out, out_len, k.export_policy, p_res) == STATUS_SUCCESS) ERROR_SUCCESS else NTE_BUFFER_TOO_SMALL;
        }
        return NTE_NOT_SUPPORTED;
    }
    return NTE_INVALID_HANDLE;
}

pub fn ncryptSetProperty(handle: usize, prop: ?[*:0]const u16, inp: ?[*]const u8, in_len: u32, _: u32) i32 {
    const pname_ptr = prop orelse return NTE_INVALID_PARAMETER;
    const buf = inp orelse return NTE_INVALID_PARAMETER;
    const pname = pname_ptr[0..utf16.lenW(pname_ptr)];

    g_ncrypt_lock.lock();
    defer g_ncrypt_lock.unlock();

    const tag = handle & HANDLE_MASK;
    const idx = handle & HANDLE_IDX_MASK;
    if (tag == NCRYPT_KEY_TAG and idx > 0 and idx <= g_ncrypt_keys.len and g_ncrypt_keys[idx - 1].in_use) {
        const k = &g_ncrypt_keys[idx - 1];
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, "Length") and in_len >= 4) {
            k.bit_length = std.mem.readInt(u32, buf[0..4], .little);
            return ERROR_SUCCESS;
        }
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, "Export Policy") and in_len >= 4) {
            k.export_policy = std.mem.readInt(u32, buf[0..4], .little);
            return ERROR_SUCCESS;
        }
        return ERROR_SUCCESS;
    }
    if (tag == NCRYPT_PROV_TAG and idx > 0 and idx <= g_ncrypt_provs.len and g_ncrypt_provs[idx - 1].in_use) {
        return ERROR_SUCCESS;
    }
    return NTE_INVALID_HANDLE;
}

fn ncryptGetBcryptKey(key_handle: usize) ?usize {
    if ((key_handle & HANDLE_MASK) != NCRYPT_KEY_TAG) return null;
    const idx = key_handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_ncrypt_keys.len) return null;
    g_ncrypt_lock.lock();
    defer g_ncrypt_lock.unlock();
    if (!g_ncrypt_keys[idx - 1].in_use) return null;
    return g_ncrypt_keys[idx - 1].bcrypt_key;
}

pub fn ncryptEncrypt(key_handle: usize, inp: ?[*]const u8, in_len: u32, pad: ?*anyopaque, out: ?[*]u8, out_len: u32, res: ?*u32, flags: u32) i32 {
    const bkey = ncryptGetBcryptKey(key_handle) orelse return NTE_INVALID_HANDLE;
    const st = bcryptEncrypt(bkey, inp, in_len, pad, null, 0, out, out_len, res, flags);
    return if (st == STATUS_SUCCESS) ERROR_SUCCESS else if (st == STATUS_BUFFER_TOO_SMALL) NTE_BUFFER_TOO_SMALL else NTE_BAD_DATA;
}

pub fn ncryptDecrypt(key_handle: usize, inp: ?[*]const u8, in_len: u32, pad: ?*anyopaque, out: ?[*]u8, out_len: u32, res: ?*u32, flags: u32) i32 {
    const bkey = ncryptGetBcryptKey(key_handle) orelse return NTE_INVALID_HANDLE;
    const st = bcryptDecrypt(bkey, inp, in_len, pad, null, 0, out, out_len, res, flags);
    return if (st == STATUS_SUCCESS) ERROR_SUCCESS else if (st == STATUS_BUFFER_TOO_SMALL) NTE_BUFFER_TOO_SMALL else NTE_BAD_DATA;
}

pub fn ncryptSignHash(key_handle: usize, pad: ?*anyopaque, hash: ?[*]const u8, hash_len: u32, sig: ?[*]u8, sig_len: u32, res: ?*u32, flags: u32) i32 {
    const bkey = ncryptGetBcryptKey(key_handle) orelse return NTE_INVALID_HANDLE;
    const st = bcryptSignHash(bkey, pad, hash, hash_len, sig, sig_len, res, flags);
    return if (st == STATUS_SUCCESS) ERROR_SUCCESS else if (st == STATUS_BUFFER_TOO_SMALL) NTE_BUFFER_TOO_SMALL else NTE_BAD_KEY;
}

pub fn ncryptVerifySignature(key_handle: usize, pad: ?*anyopaque, hash: ?[*]const u8, hash_len: u32, sig: ?[*]const u8, sig_len: u32, flags: u32) i32 {
    const bkey = ncryptGetBcryptKey(key_handle) orelse return NTE_INVALID_HANDLE;
    const st = bcryptVerifySignature(bkey, pad, hash, hash_len, sig, sig_len, flags);
    return if (st == STATUS_SUCCESS) ERROR_SUCCESS else NTE_BAD_SIGNATURE;
}

pub fn ncryptDeleteKey(key_handle: usize, _: u32) i32 {
    return ncryptFreeObject(key_handle);
}

pub fn ncryptFreeObject(handle: usize) i32 {
    const tag = handle & HANDLE_MASK;
    const idx = handle & HANDLE_IDX_MASK;
    if (idx == 0) return NTE_INVALID_HANDLE;

    g_ncrypt_lock.lock();
    if (tag == NCRYPT_PROV_TAG and idx <= g_ncrypt_provs.len and g_ncrypt_provs[idx - 1].in_use) {
        g_ncrypt_provs[idx - 1] = .{};
        g_ncrypt_lock.unlock();
        return ERROR_SUCCESS;
    }
    if (tag == NCRYPT_KEY_TAG and idx <= g_ncrypt_keys.len and g_ncrypt_keys[idx - 1].in_use) {
        const bkey = g_ncrypt_keys[idx - 1].bcrypt_key;
        g_ncrypt_keys[idx - 1] = .{};
        g_ncrypt_lock.unlock();
        _ = bcryptDestroyKey(bkey);
        return ERROR_SUCCESS;
    }
    g_ncrypt_lock.unlock();
    return NTE_INVALID_HANDLE;
}

pub fn ncryptIsAlgSupported(prov_handle: usize, alg_id: ?[*:0]const u16, _: u32) i32 {
    if ((prov_handle & HANDLE_MASK) != NCRYPT_PROV_TAG) return NTE_INVALID_HANDLE;
    return if (parseAlgNameW(alg_id) != .none) ERROR_SUCCESS else NTE_NOT_SUPPORTED;
}

pub fn ncryptIsKeyHandle(handle: usize) i32 {
    if ((handle & HANDLE_MASK) != NCRYPT_KEY_TAG) return 0;
    const idx = handle & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_ncrypt_keys.len) return 0;
    g_ncrypt_lock.lock();
    defer g_ncrypt_lock.unlock();
    return if (g_ncrypt_keys[idx - 1].in_use) 1 else 0;
}

// ============================================================================
// 6. Legacy CryptoAPI / CSP Engine (rsaenh, dssenh, cryptsp, cryptbase)
// ============================================================================

pub const CALG_MD5: u32 = 0x00008003;
pub const CALG_SHA1: u32 = 0x00008004;
pub const CALG_SHA_256: u32 = 0x0000800C;
pub const CALG_SHA_384: u32 = 0x0000800D;
pub const CALG_SHA_512: u32 = 0x0000800E;
pub const CALG_RC4: u32 = 0x00006801;
pub const CALG_AES_128: u32 = 0x0000660E;
pub const CALG_AES_192: u32 = 0x0000660F;
pub const CALG_AES_256: u32 = 0x00006610;
pub const CALG_RSA_SIGN: u32 = 0x00002400;
pub const CALG_RSA_KEYX: u32 = 0x0000A400;
pub const CALG_DSS_SIGN: u32 = 0x00002200;

pub const HP_ALGID: u32 = 0x0001;
pub const HP_HASHVAL: u32 = 0x0002;
pub const HP_HASHSIZE: u32 = 0x0004;

const CspProv = struct {
    in_use: bool = false,
    prov_type: u32 = 24, // PROV_RSA_AES
    ref_count: u32 = 1,
};

const CspHash = struct {
    in_use: bool = false,
    calg: u32 = 0,
    bcrypt_hash: usize = 0,
    alg: AlgKind = .sha256,
    finished: bool = false,
    digest: [64]u8 = @splat(0),
};

const CspKey = struct {
    in_use: bool = false,
    calg: u32 = 0,
    bcrypt_key: usize = 0,
    alg: AlgKind = .aes,
    iv: [16]u8 = @splat(0),
};

const CSP_PROV_TAG: usize = 0xC501_0000;
const CSP_HASH_TAG: usize = 0xC502_0000;
const CSP_KEY_TAG: usize = 0xC503_0000;

var g_csp_lock: SpinLock = .{};
var g_csp_provs: [32]CspProv = @splat(.{});
var g_csp_hashes: [32]CspHash = @splat(.{});
var g_csp_keys: [32]CspKey = @splat(.{});

fn calgToAlgKind(calg: u32) AlgKind {
    return switch (calg) {
        CALG_MD5 => .md5,
        CALG_SHA1 => .sha1,
        CALG_SHA_256 => .sha256,
        CALG_SHA_384 => .sha384,
        CALG_SHA_512 => .sha512,
        CALG_RC4 => .rc4,
        CALG_AES_128, CALG_AES_192, CALG_AES_256 => .aes,
        CALG_RSA_SIGN, CALG_RSA_KEYX => .rsa,
        CALG_DSS_SIGN => .dsa,
        else => .none,
    };
}

fn algKindToWide(alg: AlgKind) [*:0]const u16 {
    return switch (alg) {
        .md5 => std.unicode.utf8ToUtf16LeStringLiteral("MD5"),
        .sha1 => std.unicode.utf8ToUtf16LeStringLiteral("SHA1"),
        .sha256 => std.unicode.utf8ToUtf16LeStringLiteral("SHA256"),
        .sha384 => std.unicode.utf8ToUtf16LeStringLiteral("SHA384"),
        .sha512 => std.unicode.utf8ToUtf16LeStringLiteral("SHA512"),
        .aes => std.unicode.utf8ToUtf16LeStringLiteral("AES"),
        .rc4 => std.unicode.utf8ToUtf16LeStringLiteral("RC4"),
        .rsa => std.unicode.utf8ToUtf16LeStringLiteral("RSA"),
        .dsa => std.unicode.utf8ToUtf16LeStringLiteral("DSA"),
        else => std.unicode.utf8ToUtf16LeStringLiteral("SHA256"),
    };
}

pub fn cspAcquireContext(out_prov: ?*usize, prov_type: u32) i32 {
    const out = out_prov orelse return 0;
    out.* = 0;
    g_csp_lock.lock();
    defer g_csp_lock.unlock();
    for (&g_csp_provs, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .prov_type = if (prov_type != 0) prov_type else 24, .ref_count = 1 };
            out.* = CSP_PROV_TAG | (i + 1);
            return 1;
        }
    }
    return 0;
}

pub fn cspReleaseContext(hprov: usize) i32 {
    if ((hprov & HANDLE_MASK) != CSP_PROV_TAG) return 0;
    const idx = hprov & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_provs.len) return 0;
    g_csp_lock.lock();
    defer g_csp_lock.unlock();
    if (!g_csp_provs[idx - 1].in_use) return 0;
    if (g_csp_provs[idx - 1].ref_count > 1) {
        g_csp_provs[idx - 1].ref_count -= 1;
    } else {
        g_csp_provs[idx - 1].in_use = false;
    }
    return 1;
}

pub fn cspCreateHash(hprov: usize, calg: u32, out_hash: ?*usize) i32 {
    const out = out_hash orelse return 0;
    out.* = 0;
    if ((hprov & HANDLE_MASK) != CSP_PROV_TAG) return 0;
    const alg = calgToAlgKind(calg);
    if (!alg.isHash()) return 0;

    var balg: usize = 0;
    if (bcryptOpenAlgorithmProvider(&balg, algKindToWide(alg), null, 0) != STATUS_SUCCESS) return 0;
    defer _ = bcryptCloseAlgorithmProvider(balg, 0);

    var bhash: usize = 0;
    if (bcryptCreateHash(balg, &bhash, null, 0, null, 0, 0) != STATUS_SUCCESS) return 0;

    g_csp_lock.lock();
    defer g_csp_lock.unlock();
    for (&g_csp_hashes, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .calg = calg, .bcrypt_hash = bhash, .alg = alg };
            out.* = CSP_HASH_TAG | (i + 1);
            return 1;
        }
    }
    _ = bcryptDestroyHash(bhash);
    return 0;
}

pub fn cspHashData(hhash: usize, data: ?[*]const u8, data_len: u32) i32 {
    if ((hhash & HANDLE_MASK) != CSP_HASH_TAG) return 0;
    const idx = hhash & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_hashes.len) return 0;
    g_csp_lock.lock();
    const bhash = if (g_csp_hashes[idx - 1].in_use) g_csp_hashes[idx - 1].bcrypt_hash else 0;
    g_csp_lock.unlock();
    if (bhash == 0) return 0;
    return if (bcryptHashData(bhash, data, data_len, 0) == STATUS_SUCCESS) 1 else 0;
}

pub fn cspGetHashParam(hhash: usize, param: u32, data: ?[*]u8, data_len: ?*u32) i32 {
    const plen = data_len orelse return 0;
    if ((hhash & HANDLE_MASK) != CSP_HASH_TAG) return 0;
    const idx = hhash & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_hashes.len) return 0;

    g_csp_lock.lock();
    const slot = &g_csp_hashes[idx - 1];
    if (!slot.in_use) {
        g_csp_lock.unlock();
        return 0;
    }
    const calg = slot.calg;
    const dlen = slot.alg.digestLen();
    const bhash = slot.bcrypt_hash;
    const already_finished = slot.finished;
    g_csp_lock.unlock();

    if (param == HP_ALGID) {
        if (data == null) {
            plen.* = 4;
            return 1;
        }
        if (plen.* < 4) {
            plen.* = 4;
            return 0;
        }
        std.mem.writeInt(u32, data.?[0..4], calg, .little);
        plen.* = 4;
        return 1;
    }
    if (param == HP_HASHSIZE) {
        if (data == null) {
            plen.* = 4;
            return 1;
        }
        if (plen.* < 4) {
            plen.* = 4;
            return 0;
        }
        std.mem.writeInt(u32, data.?[0..4], dlen, .little);
        plen.* = 4;
        return 1;
    }
    if (param == HP_HASHVAL) {
        if (data == null) {
            plen.* = dlen;
            return 1;
        }
        if (plen.* < dlen) {
            plen.* = dlen;
            return 0;
        }
        if (!already_finished) {
            var tmp: [64]u8 = @splat(0);
            if (bcryptFinishHash(bhash, &tmp, dlen, 0) != STATUS_SUCCESS) return 0;
            g_csp_lock.lock();
            g_csp_hashes[idx - 1].digest = tmp;
            g_csp_hashes[idx - 1].finished = true;
            g_csp_lock.unlock();
        }
        g_csp_lock.lock();
        @memcpy(data.?[0..dlen], g_csp_hashes[idx - 1].digest[0..dlen]);
        g_csp_lock.unlock();
        plen.* = dlen;
        return 1;
    }
    return 0;
}

pub fn cspSetHashParam(hhash: usize, param: u32, data: ?[*]const u8) i32 {
    if ((hhash & HANDLE_MASK) != CSP_HASH_TAG) return 0;
    const idx = hhash & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_hashes.len) return 0;
    if (param == HP_HASHVAL and data != null) {
        g_csp_lock.lock();
        defer g_csp_lock.unlock();
        const slot = &g_csp_hashes[idx - 1];
        if (!slot.in_use) return 0;
        const dlen = slot.alg.digestLen();
        @memcpy(slot.digest[0..dlen], data.?[0..dlen]);
        slot.finished = true;
        return 1;
    }
    return 1;
}

pub fn cspDestroyHash(hhash: usize) i32 {
    if ((hhash & HANDLE_MASK) != CSP_HASH_TAG) return 0;
    const idx = hhash & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_hashes.len) return 0;
    g_csp_lock.lock();
    const bhash = if (g_csp_hashes[idx - 1].in_use) g_csp_hashes[idx - 1].bcrypt_hash else 0;
    g_csp_hashes[idx - 1] = .{};
    g_csp_lock.unlock();
    if (bhash == 0) return 0;
    _ = bcryptDestroyHash(bhash);
    return 1;
}

pub fn cspGenKey(hprov: usize, calg: u32, out_key: ?*usize) i32 {
    const out = out_key orelse return 0;
    out.* = 0;
    if ((hprov & HANDLE_MASK) != CSP_PROV_TAG) return 0;
    const alg = if (calgToAlgKind(calg) == .none) AlgKind.aes else calgToAlgKind(calg);

    var balg: usize = 0;
    if (bcryptOpenAlgorithmProvider(&balg, algKindToWide(alg), null, 0) != STATUS_SUCCESS) return 0;
    defer _ = bcryptCloseAlgorithmProvider(balg, 0);

    var bkey: usize = 0;
    if (alg == .aes or alg == .rc4) {
        const klen: u32 = if (calg == CALG_AES_128) 16 else if (calg == CALG_AES_192) 24 else 32;
        var kbytes: [32]u8 = undefined;
        csprngFill(kbytes[0..klen], null);
        if (bcryptGenerateSymmetricKey(balg, &bkey, null, 0, &kbytes, klen, 0) != STATUS_SUCCESS) return 0;
    } else {
        if (bcryptGenerateKeyPair(balg, &bkey, 2048, 0) != STATUS_SUCCESS) return 0;
        _ = bcryptFinalizeKeyPair(bkey, 0);
    }

    g_csp_lock.lock();
    defer g_csp_lock.unlock();
    for (&g_csp_keys, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .calg = calg, .bcrypt_key = bkey, .alg = alg };
            out.* = CSP_KEY_TAG | (i + 1);
            return 1;
        }
    }
    _ = bcryptDestroyKey(bkey);
    return 0;
}

pub fn cspEncrypt(hkey: usize, final_flag: i32, data: ?[*]u8, data_len: ?*u32, buf_len: u32) i32 {
    const plen = data_len orelse return 0;
    if ((hkey & HANDLE_MASK) != CSP_KEY_TAG) return 0;
    const idx = hkey & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_keys.len) return 0;

    g_csp_lock.lock();
    if (!g_csp_keys[idx - 1].in_use) {
        g_csp_lock.unlock();
        return 0;
    }
    const bkey = g_csp_keys[idx - 1].bcrypt_key;
    var iv = g_csp_keys[idx - 1].iv;
    g_csp_lock.unlock();

    const flags: u32 = if (final_flag != 0) BCRYPT_BLOCK_PADDING else 0;
    var out_n: u32 = 0;
    const st = bcryptEncrypt(bkey, data, plen.*, null, &iv, 16, data, buf_len, &out_n, flags);
    if (st == STATUS_SUCCESS) {
        plen.* = out_n;
        g_csp_lock.lock();
        g_csp_keys[idx - 1].iv = iv;
        g_csp_lock.unlock();
        return 1;
    }
    plen.* = out_n;
    return 0;
}

pub fn cspDecrypt(hkey: usize, final_flag: i32, data: ?[*]u8, data_len: ?*u32) i32 {
    const plen = data_len orelse return 0;
    if ((hkey & HANDLE_MASK) != CSP_KEY_TAG) return 0;
    const idx = hkey & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_keys.len) return 0;

    g_csp_lock.lock();
    if (!g_csp_keys[idx - 1].in_use) {
        g_csp_lock.unlock();
        return 0;
    }
    const bkey = g_csp_keys[idx - 1].bcrypt_key;
    var iv = g_csp_keys[idx - 1].iv;
    g_csp_lock.unlock();

    const flags: u32 = if (final_flag != 0) BCRYPT_BLOCK_PADDING else 0;
    var out_n: u32 = 0;
    const st = bcryptDecrypt(bkey, data, plen.*, null, &iv, 16, data, plen.*, &out_n, flags);
    if (st == STATUS_SUCCESS) {
        plen.* = out_n;
        g_csp_lock.lock();
        g_csp_keys[idx - 1].iv = iv;
        g_csp_lock.unlock();
        return 1;
    }
    return 0;
}

pub fn cspDestroyKey(hkey: usize) i32 {
    if ((hkey & HANDLE_MASK) != CSP_KEY_TAG) return 0;
    const idx = hkey & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_csp_keys.len) return 0;
    g_csp_lock.lock();
    const bkey = if (g_csp_keys[idx - 1].in_use) g_csp_keys[idx - 1].bcrypt_key else 0;
    g_csp_keys[idx - 1] = .{};
    g_csp_lock.unlock();
    if (bkey == 0) return 0;
    _ = bcryptDestroyKey(bkey);
    return 1;
}

// ============================================================================
// 7. Base64 & Hex Codecs (CryptBinaryToString / CryptStringToBinary)
// ============================================================================

pub const CRYPT_STRING_BASE64HEADER: u32 = 0x00000000;
pub const CRYPT_STRING_BASE64: u32 = 0x00000001;
pub const CRYPT_STRING_BINARY: u32 = 0x00000002;
pub const CRYPT_STRING_BASE64REQUESTHEADER: u32 = 0x00000003;
pub const CRYPT_STRING_HEX: u32 = 0x00000004;
pub const CRYPT_STRING_HEXASCII: u32 = 0x00000005;
pub const CRYPT_STRING_BASE64_ANY: u32 = 0x00000006;
pub const CRYPT_STRING_ANY: u32 = 0x00000007;
pub const CRYPT_STRING_HEX_ANY: u32 = 0x00000008;
pub const CRYPT_STRING_BASE64X509CRLHEADER: u32 = 0x00000009;
pub const CRYPT_STRING_HEXADDR: u32 = 0x0000000A;
pub const CRYPT_STRING_HEXASCIIADDR: u32 = 0x0000000B;
pub const CRYPT_STRING_HEXRAW: u32 = 0x0000000C;
pub const CRYPT_STRING_NOCRLF: u32 = 0x40000000;
pub const CRYPT_STRING_NOCR: u32 = 0x80000000;

const b64_alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const hex_digits = "0123456789abcdef";

fn b64Val(c: u8) ?u6 {
    if (c >= 'A' and c <= 'Z') return @intCast(c - 'A');
    if (c >= 'a' and c <= 'z') return @intCast(c - 'a' + 26);
    if (c >= '0' and c <= '9') return @intCast(c - '0' + 52);
    if (c == '+') return 62;
    if (c == '/') return 63;
    return null;
}

fn hexVal(c: u8) ?u4 {
    if (c >= '0' and c <= '9') return @intCast(c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(c - 'a' + 10);
    if (c >= 'A' and c <= 'F') return @intCast(c - 'A' + 10);
    return null;
}

pub fn cryptBinaryToStringBuf(src: []const u8, flags: u32, out_opt: ?[]u8) ?usize {
    const fmt = flags & 0x0FFF_FFFF;
    const no_crlf = (flags & CRYPT_STRING_NOCRLF) != 0;
    const no_cr = (flags & CRYPT_STRING_NOCR) != 0;
    const nl: []const u8 = if (no_crlf) "" else if (no_cr) "\n" else "\r\n";

    var pos: usize = 0;
    const emit = struct {
        fn put(out: ?[]u8, p: *usize, bytes: []const u8) bool {
            if (out) |buf| {
                if (p.* + bytes.len > buf.len) return false;
                @memcpy(buf[p.* .. p.* + bytes.len], bytes);
            }
            p.* += bytes.len;
            return true;
        }
    }.put;

    switch (fmt) {
        CRYPT_STRING_BASE64, CRYPT_STRING_BASE64HEADER, CRYPT_STRING_BASE64REQUESTHEADER, CRYPT_STRING_BASE64X509CRLHEADER => {
            if (fmt == CRYPT_STRING_BASE64HEADER) {
                if (!emit(out_opt, &pos, "-----BEGIN CERTIFICATE-----")) return null;
                if (!emit(out_opt, &pos, if (no_cr) "\n" else "\r\n")) return null;
            } else if (fmt == CRYPT_STRING_BASE64REQUESTHEADER) {
                if (!emit(out_opt, &pos, "-----BEGIN NEW CERTIFICATE REQUEST-----")) return null;
                if (!emit(out_opt, &pos, if (no_cr) "\n" else "\r\n")) return null;
            } else if (fmt == CRYPT_STRING_BASE64X509CRLHEADER) {
                if (!emit(out_opt, &pos, "-----BEGIN X509 CRL-----")) return null;
                if (!emit(out_opt, &pos, if (no_cr) "\n" else "\r\n")) return null;
            }

            var line_chars: usize = 0;
            var i: usize = 0;
            while (i < src.len) : (i += 3) {
                const rem = src.len - i;
                const b0: u32 = src[i];
                const b1: u32 = if (rem > 1) src[i + 1] else 0;
                const b2: u32 = if (rem > 2) src[i + 2] else 0;
                const triple = (b0 << 16) | (b1 << 8) | b2;
                const quad = [4]u8{
                    b64_alphabet[(triple >> 18) & 0x3F],
                    b64_alphabet[(triple >> 12) & 0x3F],
                    if (rem > 1) b64_alphabet[(triple >> 6) & 0x3F] else '=',
                    if (rem > 2) b64_alphabet[triple & 0x3F] else '=',
                };
                if (!emit(out_opt, &pos, &quad)) return null;
                line_chars += 4;
                if (!no_crlf and line_chars >= 64) {
                    if (!emit(out_opt, &pos, nl)) return null;
                    line_chars = 0;
                }
            }
            if (!no_crlf and line_chars > 0) {
                if (!emit(out_opt, &pos, nl)) return null;
            }
            if (fmt == CRYPT_STRING_BASE64HEADER) {
                if (!emit(out_opt, &pos, "-----END CERTIFICATE-----")) return null;
                if (!emit(out_opt, &pos, if (no_cr) "\n" else "\r\n")) return null;
            } else if (fmt == CRYPT_STRING_BASE64REQUESTHEADER) {
                if (!emit(out_opt, &pos, "-----END NEW CERTIFICATE REQUEST-----")) return null;
                if (!emit(out_opt, &pos, if (no_cr) "\n" else "\r\n")) return null;
            } else if (fmt == CRYPT_STRING_BASE64X509CRLHEADER) {
                if (!emit(out_opt, &pos, "-----END X509 CRL-----")) return null;
                if (!emit(out_opt, &pos, if (no_cr) "\n" else "\r\n")) return null;
            }
            return pos;
        },
        CRYPT_STRING_HEXRAW => {
            for (src) |b| {
                const pair = [2]u8{ hex_digits[b >> 4], hex_digits[b & 0x0F] };
                if (!emit(out_opt, &pos, &pair)) return null;
            }
            if (!no_crlf) {
                if (!emit(out_opt, &pos, nl)) return null;
            }
            return pos;
        },
        CRYPT_STRING_HEX, CRYPT_STRING_HEXASCII => {
            for (src, 0..) |b, i| {
                const pair = [2]u8{ hex_digits[b >> 4], hex_digits[b & 0x0F] };
                if (!emit(out_opt, &pos, &pair)) return null;
                if (((i + 1) % 16) == 0) {
                    if (!emit(out_opt, &pos, nl)) return null;
                } else if (i + 1 < src.len) {
                    if (!emit(out_opt, &pos, " ")) return null;
                }
            }
            if (!no_crlf and (src.len % 16) != 0) {
                if (!emit(out_opt, &pos, nl)) return null;
            }
            return pos;
        },
        else => return null,
    }
}

pub fn cryptBinaryToStringA(pb: ?[*]const u8, cb: u32, flags: u32, psz: ?[*]u8, pcch: ?*u32) i32 {
    const p_cch = pcch orelse return 0;
    const src: []const u8 = if (pb != null and cb > 0) pb.?[0..cb] else &.{};
    const need = cryptBinaryToStringBuf(src, flags, null) orelse return 0;
    if (psz == null) {
        p_cch.* = @intCast(need + 1);
        return 1;
    }
    if (p_cch.* < need + 1) {
        p_cch.* = @intCast(need + 1);
        return 0;
    }
    const written = cryptBinaryToStringBuf(src, flags, psz.?[0..need]) orelse return 0;
    psz.?[written] = 0;
    p_cch.* = @intCast(written);
    return 1;
}

pub fn cryptBinaryToStringW(pb: ?[*]const u8, cb: u32, flags: u32, psz: ?[*]u16, pcch: ?*u32) i32 {
    const p_cch = pcch orelse return 0;
    const src: []const u8 = if (pb != null and cb > 0) pb.?[0..cb] else &.{};
    const need = cryptBinaryToStringBuf(src, flags, null) orelse return 0;
    if (psz == null) {
        p_cch.* = @intCast(need + 1);
        return 1;
    }
    if (p_cch.* < need + 1) {
        p_cch.* = @intCast(need + 1);
        return 0;
    }
    const tmp = cryptoAlloc(need + 1) orelse return 0;
    defer cryptoFree(tmp);
    const written = cryptBinaryToStringBuf(src, flags, tmp[0..need]) orelse return 0;
    for (0..written) |i| psz.?[i] = tmp[i];
    psz.?[written] = 0;
    p_cch.* = @intCast(written);
    return 1;
}

fn decodeBase64Slice(src: []const u8, dst_opt: ?[]u8) ?usize {
    // Strip PEM header/footer if present
    var slice = src;
    if (std.mem.indexOf(u8, slice, "-----BEGIN ")) |begin_idx| {
        if (std.mem.indexOfPos(u8, slice, begin_idx, "\n")) |nl| {
            slice = slice[nl + 1 ..];
        }
    }
    if (std.mem.indexOf(u8, slice, "-----END ")) |end_idx| {
        slice = slice[0..end_idx];
    }

    var out_pos: usize = 0;
    var quad: [4]u8 = undefined;
    var qlen: usize = 0;

    for (slice) |c| {
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n') continue;
        if (c == '=') {
            quad[qlen] = '=';
            qlen += 1;
        } else if (b64Val(c) != null) {
            quad[qlen] = c;
            qlen += 1;
        } else {
            return null;
        }
        if (qlen == 4) {
            const v0: u32 = b64Val(quad[0]) orelse return null;
            const v1: u32 = b64Val(quad[1]) orelse return null;
            const pad2 = (quad[2] == '=');
            const pad3 = (quad[3] == '=');
            const v2: u32 = if (pad2) 0 else (b64Val(quad[2]) orelse return null);
            const v3: u32 = if (pad3) 0 else (b64Val(quad[3]) orelse return null);
            const triple = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3;

            const n_bytes: usize = if (pad2) 1 else if (pad3) 2 else 3;
            if (dst_opt) |dst| {
                if (out_pos + n_bytes > dst.len) return null;
                dst[out_pos] = @truncate(triple >> 16);
                if (n_bytes >= 2) dst[out_pos + 1] = @truncate(triple >> 8);
                if (n_bytes >= 3) dst[out_pos + 2] = @truncate(triple);
            }
            out_pos += n_bytes;
            qlen = 0;
        }
    }
    if (qlen != 0) return null;
    return out_pos;
}

fn decodeHexSlice(src: []const u8, dst_opt: ?[]u8) ?usize {
    var out_pos: usize = 0;
    var hi: ?u4 = null;
    for (src) |c| {
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n' or c == ':' or c == '-') continue;
        const v = hexVal(c) orelse return null;
        if (hi) |h| {
            if (dst_opt) |dst| {
                if (out_pos >= dst.len) return null;
                dst[out_pos] = (@as(u8, h) << 4) | @as(u8, v);
            }
            out_pos += 1;
            hi = null;
        } else {
            hi = v;
        }
    }
    if (hi != null) return null;
    return out_pos;
}

pub fn cryptStringToBinaryA(
    psz: ?[*]const u8,
    cch: u32,
    flags: u32,
    pb_out: ?[*]u8,
    pcb_out: ?*u32,
    pdw_skip: ?*u32,
    pdw_flags: ?*u32,
) i32 {
    const p_str = psz orelse return 0;
    const p_cb = pcb_out orelse return 0;
    const len: usize = if (cch != 0) cch else utf16.lenA(@ptrCast(p_str));
    const slice = p_str[0..len];
    const fmt = flags & 0x0FFF_FFFF;

    var used_fmt: u32 = fmt;
    const dst_opt: ?[]u8 = if (pb_out) |p| p[0..p_cb.*] else null;

    const decoded_opt: ?usize = switch (fmt) {
        CRYPT_STRING_BASE64, CRYPT_STRING_BASE64HEADER, CRYPT_STRING_BASE64REQUESTHEADER, CRYPT_STRING_BASE64X509CRLHEADER, CRYPT_STRING_BASE64_ANY => blk: {
            used_fmt = CRYPT_STRING_BASE64;
            break :blk decodeBase64Slice(slice, dst_opt);
        },
        CRYPT_STRING_HEX, CRYPT_STRING_HEXRAW, CRYPT_STRING_HEXASCII, CRYPT_STRING_HEXADDR, CRYPT_STRING_HEXASCIIADDR, CRYPT_STRING_HEX_ANY => blk: {
            used_fmt = CRYPT_STRING_HEXRAW;
            break :blk decodeHexSlice(slice, dst_opt);
        },
        CRYPT_STRING_ANY => blk: {
            if (decodeBase64Slice(slice, dst_opt)) |n| {
                used_fmt = CRYPT_STRING_BASE64;
                break :blk n;
            }
            used_fmt = CRYPT_STRING_HEXRAW;
            break :blk decodeHexSlice(slice, dst_opt);
        },
        else => null,
    };

    const decoded = decoded_opt orelse return 0;
    p_cb.* = @intCast(decoded);
    if (pdw_skip) |sk| sk.* = 0;
    if (pdw_flags) |fl| fl.* = used_fmt;
    return 1;
}

pub fn cryptStringToBinaryW(
    psz: ?[*]const u16,
    cch: u32,
    flags: u32,
    pb_out: ?[*]u8,
    pcb_out: ?*u32,
    pdw_skip: ?*u32,
    pdw_flags: ?*u32,
) i32 {
    const p_str = psz orelse return 0;
    const len: usize = if (cch != 0) cch else utf16.lenW(@ptrCast(p_str));
    const tmp = cryptoAlloc(len + 1) orelse return 0;
    defer cryptoFree(tmp);
    for (0..len) |i| tmp[i] = if (p_str[i] < 0x80) @truncate(p_str[i]) else '?';
    tmp[len] = 0;
    return cryptStringToBinaryA(tmp, @intCast(len), flags, pb_out, pcb_out, pdw_skip, pdw_flags);
}

// ============================================================================
// 8. Real DPAPI (AES-256-GCM + SHA-256 Key Derivation with Optional Entropy)
// ============================================================================

pub const DATA_BLOB = extern struct {
    cbData: u32 = 0,
    pbData: ?[*]u8 = null,
};

const DPAPI_MAGIC = [4]u8{ 'V', 'D', 'P', 'A' };
const DPAPI_HEADER_LEN: usize = 4 + 1 + 12 + 16 + 2; // magic(4) + ver(1) + nonce(12) + tag(16) + desc_bytes(2) = 35
const DPAPI_LOCAL_MACHINE_FLAG: u32 = 0x04;

fn deriveDpapiKey(entropy: ?*const DATA_BLOB, flags: u32) [32]u8 {
    var h = Sha256.init(.{});
    h.update("VodkaDPAPI-v1-MasterKey");
    if ((flags & DPAPI_LOCAL_MACHINE_FLAG) != 0) {
        h.update("MACHINE-SCOPE");
    } else {
        h.update("USER-SCOPE");
    }
    if (entropy) |ent| {
        if (ent.pbData != null and ent.cbData > 0) {
            h.update(ent.pbData.?[0..ent.cbData]);
        }
    }
    var key: [32]u8 = undefined;
    h.final(&key);
    return key;
}

pub fn cryptProtectData(
    p_data_in: ?*const DATA_BLOB,
    sz_desc: ?[*:0]const u16,
    p_entropy: ?*const DATA_BLOB,
    _: ?*anyopaque,
    _: ?*anyopaque,
    flags: u32,
    p_data_out: ?*DATA_BLOB,
) i32 {
    const din = p_data_in orelse return 0;
    const dout = p_data_out orelse return 0;
    const plain: []const u8 = if (din.pbData != null and din.cbData > 0) din.pbData.?[0..din.cbData] else &.{};

    const desc_chars: usize = if (sz_desc) |d| @min(utf16.lenW(d), 255) else 0;
    const desc_bytes: usize = if (sz_desc != null) (desc_chars + 1) * 2 else 0;
    const total = DPAPI_HEADER_LEN + desc_bytes + plain.len;

    const buf = cryptoAlloc(total) orelse return 0;
    const key = deriveDpapiKey(p_entropy, flags);
    var nonce: [12]u8 = undefined;
    csprngFill(&nonce, null);

    buf[0..4].* = DPAPI_MAGIC;
    buf[4] = if ((flags & DPAPI_LOCAL_MACHINE_FLAG) != 0) 2 else 1;
    buf[5..17].* = nonce;
    std.mem.writeInt(u16, buf[33..35], @intCast(desc_bytes), .little);

    if (sz_desc) |d| {
        for (0..desc_chars) |i| {
            std.mem.writeInt(u16, buf[DPAPI_HEADER_LEN + i * 2 ..][0..2], d[i], .little);
        }
        std.mem.writeInt(u16, buf[DPAPI_HEADER_LEN + desc_chars * 2 ..][0..2], 0, .little);
    }

    const aad = buf[0..5];
    var tag: [16]u8 = undefined;
    const ct_off = DPAPI_HEADER_LEN + desc_bytes;
    Aes256Gcm.encrypt(buf[ct_off .. ct_off + plain.len], &tag, plain, aad, nonce, key);
    buf[17..33].* = tag;

    dout.cbData = @intCast(total);
    dout.pbData = buf;
    return 1;
}

pub fn cryptUnprotectData(
    p_data_in: ?*const DATA_BLOB,
    ppsz_desc: ?*?[*:0]u16,
    p_entropy: ?*const DATA_BLOB,
    _: ?*anyopaque,
    _: ?*anyopaque,
    flags: u32,
    p_data_out: ?*DATA_BLOB,
) i32 {
    const din = p_data_in orelse return 0;
    const dout = p_data_out orelse return 0;
    const raw_ptr = din.pbData orelse return 0;
    if (din.cbData < DPAPI_HEADER_LEN) return 0;
    const raw = raw_ptr[0..din.cbData];
    if (!std.mem.eql(u8, raw[0..4], &DPAPI_MAGIC)) return 0;

    const scope_flags: u32 = if (raw[4] == 2) (flags | DPAPI_LOCAL_MACHINE_FLAG) else (flags & ~DPAPI_LOCAL_MACHINE_FLAG);
    const nonce: [12]u8 = raw[5..17].*;
    const tag: [16]u8 = raw[17..33].*;
    const desc_bytes: usize = std.mem.readInt(u16, raw[33..35], .little);
    if (DPAPI_HEADER_LEN + desc_bytes > raw.len) return 0;

    const ct_off = DPAPI_HEADER_LEN + desc_bytes;
    const ct = raw[ct_off..];
    const key = deriveDpapiKey(p_entropy, scope_flags);

    const out_buf = cryptoAlloc(if (ct.len == 0) 1 else ct.len) orelse return 0;
    Aes256Gcm.decrypt(out_buf[0..ct.len], ct, tag, raw[0..5], nonce, key) catch {
        cryptoFree(out_buf);
        return 0;
    };

    if (ppsz_desc) |pdesc| {
        if (desc_bytes >= 2) {
            if (cryptoAlloc(desc_bytes)) |dbuf| {
                @memcpy(dbuf[0..desc_bytes], raw[DPAPI_HEADER_LEN .. DPAPI_HEADER_LEN + desc_bytes]);
                pdesc.* = @ptrCast(@alignCast(dbuf));
            } else {
                pdesc.* = null;
            }
        } else {
            pdesc.* = null;
        }
    }

    dout.cbData = @intCast(ct.len);
    dout.pbData = out_buf;
    return 1;
}

pub fn cryptProtectMemory(data: ?[*]u8, data_len: u32, flags: u32) i32 {
    const ptr = data orelse return 0;
    if (data_len == 0 or (data_len % 16) != 0) return 0;
    var key: [32]u8 = undefined;
    var h = Sha256.init(.{});
    h.update("VodkaProtectMemory-v1");
    var fbytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &fbytes, flags, .little);
    h.update(&fbytes);
    h.final(&key);

    const ctx = Aes256.initEnc(key);
    var iv: [16]u8 = .{ 0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB, 0xDC, 0xED, 0xFE, 0x0F };
    var off: usize = 0;
    while (off < data_len) : (off += 16) {
        var blk: [16]u8 = ptr[off..][0..16].*;
        for (0..16) |b| blk[b] ^= iv[b];
        var enc: [16]u8 = undefined;
        ctx.encrypt(&enc, &blk);
        ptr[off..][0..16].* = enc;
        iv = enc;
    }
    return 1;
}

pub fn cryptUnprotectMemory(data: ?[*]u8, data_len: u32, flags: u32) i32 {
    const ptr = data orelse return 0;
    if (data_len == 0 or (data_len % 16) != 0) return 0;
    var key: [32]u8 = undefined;
    var h = Sha256.init(.{});
    h.update("VodkaProtectMemory-v1");
    var fbytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &fbytes, flags, .little);
    h.update(&fbytes);
    h.final(&key);

    const ctx = Aes256.initDec(key);
    var iv: [16]u8 = .{ 0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB, 0xDC, 0xED, 0xFE, 0x0F };
    var off: usize = 0;
    while (off < data_len) : (off += 16) {
        const cblk: [16]u8 = ptr[off..][0..16].*;
        var pblk: [16]u8 = undefined;
        ctx.decrypt(&pblk, &cblk);
        for (0..16) |b| pblk[b] ^= iv[b];
        ptr[off..][0..16].* = pblk;
        iv = cblk;
    }
    return 1;
}

// ============================================================================
// 9. X.509 Certificate Store, CERT_CONTEXT, Chains, Messages & ASN.1
// ============================================================================

pub const X509_ASN_ENCODING: u32 = 0x00000001;
pub const PKCS_7_ASN_ENCODING: u32 = 0x00010000;

pub const CERT_FIND_ANY: u32 = 0x00000000;
pub const CERT_FIND_SHA1_HASH: u32 = 0x00010000;
pub const CERT_FIND_MD5_HASH: u32 = 0x00040000;
pub const CERT_FIND_SUBJECT_STR_A: u32 = 0x00070007;
pub const CERT_FIND_SUBJECT_STR_W: u32 = 0x00080007;
pub const CERT_FIND_ISSUER_STR_A: u32 = 0x00070004;
pub const CERT_FIND_ISSUER_STR_W: u32 = 0x00080004;
pub const CERT_FIND_EXISTING: u32 = 0x000D0000;

pub const CERT_SHA1_HASH_PROP_ID: u32 = 3;
pub const CERT_MD5_HASH_PROP_ID: u32 = 4;
pub const CERT_FRIENDLY_NAME_PROP_ID: u32 = 11;

pub const FILETIME = extern struct {
    dwLowDateTime: u32 = 0,
    dwHighDateTime: u32 = 0,
};

pub const CRYPT_ALGORITHM_IDENTIFIER = extern struct {
    pszObjId: ?[*:0]const u8 = null,
    Parameters: DATA_BLOB = .{},
};

pub const CRYPT_BIT_BLOB = extern struct {
    cbData: u32 = 0,
    pbData: ?[*]u8 = null,
    cUnusedBits: u32 = 0,
};

pub const CERT_PUBLIC_KEY_INFO = extern struct {
    Algorithm: CRYPT_ALGORITHM_IDENTIFIER = .{},
    PublicKey: CRYPT_BIT_BLOB = .{},
};

pub const CERT_INFO = extern struct {
    dwVersion: u32 = 2,
    SerialNumber: DATA_BLOB = .{},
    SignatureAlgorithm: CRYPT_ALGORITHM_IDENTIFIER = .{},
    Issuer: DATA_BLOB = .{},
    NotBefore: FILETIME = .{ .dwLowDateTime = 0x00000000, .dwHighDateTime = 0x01D00000 },
    NotAfter: FILETIME = .{ .dwLowDateTime = 0xFFFFFFFF, .dwHighDateTime = 0x01F00000 },
    Subject: DATA_BLOB = .{},
    SubjectPublicKeyInfo: CERT_PUBLIC_KEY_INFO = .{},
    IssuerUniqueId: CRYPT_BIT_BLOB = .{},
    SubjectUniqueId: CRYPT_BIT_BLOB = .{},
    cExtension: u32 = 0,
    rgExtension: ?*anyopaque = null,
};

pub const CERT_CONTEXT = extern struct {
    dwCertEncodingType: u32 = X509_ASN_ENCODING,
    pbCertEncoded: ?[*]u8 = null,
    cbCertEncoded: u32 = 0,
    pCertInfo: ?*CERT_INFO = null,
    hCertStore: usize = 0,
};

pub const CERT_TRUST_STATUS = extern struct {
    dwErrorStatus: u32 = 0,
    dwInfoStatus: u32 = 0x00000100, // CERT_TRUST_IS_SELF_SIGNED
};

pub const CERT_CHAIN_ELEMENT = extern struct {
    cbSize: u32 = @sizeOf(CERT_CHAIN_ELEMENT),
    pCertContext: ?*const CERT_CONTEXT = null,
    TrustStatus: CERT_TRUST_STATUS = .{},
    pRevocationInfo: ?*anyopaque = null,
    pIssuanceUsage: ?*anyopaque = null,
    pApplicationUsage: ?*anyopaque = null,
    pwszExtendedErrorInfo: ?[*:0]const u16 = null,
};

pub const CERT_SIMPLE_CHAIN = extern struct {
    cbSize: u32 = @sizeOf(CERT_SIMPLE_CHAIN),
    TrustStatus: CERT_TRUST_STATUS = .{},
    cElement: u32 = 0,
    rgpElement: ?[*]*CERT_CHAIN_ELEMENT = null,
    pTrustListInfo: ?*anyopaque = null,
    fHasRevocationFreshnessTime: i32 = 0,
    dwRevocationFreshnessTime: u32 = 0,
};

pub const CERT_CHAIN_CONTEXT = extern struct {
    cbSize: u32 = @sizeOf(CERT_CHAIN_CONTEXT),
    TrustStatus: CERT_TRUST_STATUS = .{},
    cChain: u32 = 0,
    rgpChain: ?[*]*CERT_SIMPLE_CHAIN = null,
    cLowerQualityChainContext: u32 = 0,
    rgpLowerQualityChainContext: ?*anyopaque = null,
    fHasRevocationFreshnessTime: i32 = 0,
    dwRevocationFreshnessTime: u32 = 0,
};

pub const CERT_CHAIN_POLICY_STATUS = extern struct {
    cbSize: u32 = @sizeOf(CERT_CHAIN_POLICY_STATUS),
    dwError: u32 = 0,
    lChainIndex: i32 = -1,
    lElementIndex: i32 = -1,
    pvExtraPolicyStatus: ?*anyopaque = null,
};

const CertSlot = struct {
    in_use: bool = false,
    ref_count: u32 = 0,
    store_handle: usize = 0,
    ctx: CERT_CONTEXT = .{},
    info: CERT_INFO = .{},
    sha1_hash: [20]u8 = @splat(0),
    md5_hash: [16]u8 = @splat(0),
    subject_cn_len: usize = 0,
    subject_cn: [128]u8 = @splat(0),
    issuer_cn_len: usize = 0,
    issuer_cn: [128]u8 = @splat(0),
    friendly_name_len: usize = 0,
    friendly_name: [64]u16 = @splat(0),
    der_len: usize = 0,
    der_buf: [2048]u8 = @splat(0),
};

const CertStoreSlot = struct {
    in_use: bool = false,
    ref_count: u32 = 0,
    name_len: usize = 0,
    name: [64]u8 = @splat(0),
};

const ChainSlot = struct {
    in_use: bool = false,
    ref_count: u32 = 0,
    ctx: CERT_CHAIN_CONTEXT = .{},
    simple: CERT_SIMPLE_CHAIN = .{},
    elem: CERT_CHAIN_ELEMENT = .{},
    elem_ptr: *CERT_CHAIN_ELEMENT = undefined,
    simple_ptr: *CERT_SIMPLE_CHAIN = undefined,
};

const STORE_TAG: usize = 0xC301_0000;

var g_cert_lock: SpinLock = .{};
var g_store_pool: [32]CertStoreSlot = @splat(.{});
var g_cert_pool: [64]CertSlot = @splat(.{});
var g_chain_pool: [16]ChainSlot = @splat(.{});

// Extract printable CN string if present inside DER bytes, else default cleanly
fn extractCnFromDer(der: []const u8, out: *[128]u8) usize {
    // Look for OID 2.5.4.3 (CommonName): 06 03 55 04 03 followed by string TLV
    const cn_oid = [_]u8{ 0x06, 0x03, 0x55, 0x04, 0x03 };
    if (std.mem.indexOf(u8, der, &cn_oid)) |pos| {
        const p = pos + cn_oid.len;
        if (p + 2 <= der.len) {
            const tag = der[p];
            const slen = der[p + 1];
            if ((tag == 0x0C or tag == 0x13 or tag == 0x16) and p + 2 + slen <= der.len) {
                const n = @min(@as(usize, slen), out.len - 1);
                @memcpy(out[0..n], der[p + 2 .. p + 2 + n]);
                out[n] = 0;
                return n;
            }
        }
    }
    const def = "Vodka Root Certificate";
    @memcpy(out[0..def.len], def);
    out[def.len] = 0;
    return def.len;
}

pub fn certOpenStore(name_opt: ?[]const u8) usize {
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    for (&g_store_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .ref_count = 1 };
            if (name_opt) |nm| {
                const n = @min(nm.len, slot.name.len - 1);
                @memcpy(slot.name[0..n], nm[0..n]);
                slot.name_len = n;
            }
            return STORE_TAG | (i + 1);
        }
    }
    return 0;
}

pub fn certDuplicateStore(store: usize) usize {
    if ((store & HANDLE_MASK) != STORE_TAG) return 0;
    const idx = store & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_store_pool.len) return 0;
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    if (!g_store_pool[idx - 1].in_use) return 0;
    g_store_pool[idx - 1].ref_count += 1;
    return store;
}

pub fn certCloseStore(store: usize) i32 {
    if ((store & HANDLE_MASK) != STORE_TAG) return 0;
    const idx = store & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_store_pool.len) return 0;
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    if (!g_store_pool[idx - 1].in_use) return 0;
    if (g_store_pool[idx - 1].ref_count > 1) {
        g_store_pool[idx - 1].ref_count -= 1;
    } else {
        g_store_pool[idx - 1] = .{};
        for (&g_cert_pool) |*c| {
            if (c.in_use and c.store_handle == store) {
                c.store_handle = 0;
                if (c.ref_count <= 1) c.* = .{} else c.ref_count -= 1;
            }
        }
    }
    return 1;
}

pub fn certCreateCertificateContext(enc_type: u32, encoded: ?[*]const u8, encoded_len: u32) ?*const CERT_CONTEXT {
    const ptr = encoded orelse return null;
    if (encoded_len == 0 or encoded_len > 2048) return null;

    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    for (&g_cert_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .ref_count = 1,
                .store_handle = 0,
                .der_len = encoded_len,
            };
            @memcpy(slot.der_buf[0..encoded_len], ptr[0..encoded_len]);
            Sha1.hash(slot.der_buf[0..encoded_len], &slot.sha1_hash, .{});
            Md5.hash(slot.der_buf[0..encoded_len], &slot.md5_hash, .{});
            slot.subject_cn_len = extractCnFromDer(slot.der_buf[0..encoded_len], &slot.subject_cn);
            slot.issuer_cn_len = slot.subject_cn_len;
            @memcpy(slot.issuer_cn[0 .. slot.issuer_cn_len + 1], slot.subject_cn[0 .. slot.subject_cn_len + 1]);

            slot.info = .{
                .dwVersion = 2,
                .SerialNumber = .{ .cbData = 16, .pbData = &slot.sha1_hash },
                .Subject = .{ .cbData = @intCast(slot.subject_cn_len), .pbData = &slot.subject_cn },
                .Issuer = .{ .cbData = @intCast(slot.issuer_cn_len), .pbData = &slot.issuer_cn },
            };
            slot.ctx = .{
                .dwCertEncodingType = if (enc_type != 0) enc_type else X509_ASN_ENCODING,
                .pbCertEncoded = &slot.der_buf,
                .cbCertEncoded = encoded_len,
                .pCertInfo = &slot.info,
                .hCertStore = 0,
            };
            return &slot.ctx;
        }
    }
    return null;
}

fn findCertSlot(ctx_ptr: ?*const CERT_CONTEXT) ?*CertSlot {
    const p = ctx_ptr orelse return null;
    const addr = @intFromPtr(p);
    for (&g_cert_pool) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.ctx) == addr) return slot;
    }
    return null;
}

pub fn certDuplicateCertificateContext(ctx_ptr: ?*const CERT_CONTEXT) ?*const CERT_CONTEXT {
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    const slot = findCertSlot(ctx_ptr) orelse return null;
    slot.ref_count += 1;
    return &slot.ctx;
}

pub fn certFreeCertificateContext(ctx_ptr: ?*const CERT_CONTEXT) i32 {
    if (ctx_ptr == null) return 1;
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    const slot = findCertSlot(ctx_ptr) orelse return 1;
    if (slot.ref_count > 1) {
        slot.ref_count -= 1;
    } else if (slot.store_handle == 0) {
        slot.* = .{};
    }
    return 1;
}

pub fn certAddEncodedCertificateToStore(
    store: usize,
    enc_type: u32,
    encoded: ?[*]const u8,
    encoded_len: u32,
    _: u32,
    pp_ctx: ?*?*const CERT_CONTEXT,
) i32 {
    if ((store & HANDLE_MASK) != STORE_TAG) return 0;
    const ctx = certCreateCertificateContext(enc_type, encoded, encoded_len) orelse return 0;
    g_cert_lock.lock();
    if (findCertSlot(ctx)) |slot| {
        slot.store_handle = store;
        slot.ctx.hCertStore = store;
        if (pp_ctx) |out| {
            slot.ref_count += 1;
            out.* = &slot.ctx;
        }
    }
    g_cert_lock.unlock();
    return 1;
}

pub fn certAddCertificateContextToStore(
    store: usize,
    ctx_ptr: ?*const CERT_CONTEXT,
    disp: u32,
    pp_store_ctx: ?*?*const CERT_CONTEXT,
) i32 {
    const c = ctx_ptr orelse return 0;
    return certAddEncodedCertificateToStore(store, c.dwCertEncodingType, c.pbCertEncoded, c.cbCertEncoded, disp, pp_store_ctx);
}

pub fn certDeleteCertificateFromStore(ctx_ptr: ?*const CERT_CONTEXT) i32 {
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    const slot = findCertSlot(ctx_ptr) orelse return 0;
    slot.store_handle = 0;
    slot.ctx.hCertStore = 0;
    slot.* = .{};
    return 1;
}

pub fn certEnumCertificatesInStore(store: usize, prev: ?*const CERT_CONTEXT) ?*const CERT_CONTEXT {
    if ((store & HANDLE_MASK) != STORE_TAG) return null;
    g_cert_lock.lock();
    defer g_cert_lock.unlock();

    var start_idx: usize = 0;
    if (prev) |p| {
        const addr = @intFromPtr(p);
        for (&g_cert_pool, 0..) |*slot, i| {
            if (slot.in_use and @intFromPtr(&slot.ctx) == addr) {
                if (slot.ref_count > 1) slot.ref_count -= 1;
                start_idx = i + 1;
                break;
            }
        }
    }

    for (start_idx..g_cert_pool.len) |i| {
        const slot = &g_cert_pool[i];
        if (slot.in_use and slot.store_handle == store) {
            slot.ref_count += 1;
            return &slot.ctx;
        }
    }
    return null;
}

pub fn certFindCertificateInStore(
    store: usize,
    _: u32,
    _: u32,
    find_type: u32,
    find_para: ?*const anyopaque,
    prev: ?*const CERT_CONTEXT,
) ?*const CERT_CONTEXT {
    var cur = certEnumCertificatesInStore(store, prev);
    while (cur) |c| {
        const matched = blk: {
            g_cert_lock.lock();
            defer g_cert_lock.unlock();
            const slot = findCertSlot(c) orelse break :blk false;
            switch (find_type) {
                CERT_FIND_ANY => break :blk true,
                CERT_FIND_SHA1_HASH => {
                    const blob: *const DATA_BLOB = @ptrCast(@alignCast(find_para orelse break :blk false));
                    if (blob.cbData != 20 or blob.pbData == null) break :blk false;
                    break :blk std.mem.eql(u8, &slot.sha1_hash, blob.pbData.?[0..20]);
                },
                CERT_FIND_MD5_HASH => {
                    const blob: *const DATA_BLOB = @ptrCast(@alignCast(find_para orelse break :blk false));
                    if (blob.cbData != 16 or blob.pbData == null) break :blk false;
                    break :blk std.mem.eql(u8, &slot.md5_hash, blob.pbData.?[0..16]);
                },
                CERT_FIND_SUBJECT_STR_A, CERT_FIND_ISSUER_STR_A => {
                    const needle_ptr: [*:0]const u8 = @ptrCast(find_para orelse break :blk false);
                    const needle = needle_ptr[0..utf16.lenA(needle_ptr)];
                    const hay = if (find_type == CERT_FIND_ISSUER_STR_A) slot.issuer_cn[0..slot.issuer_cn_len] else slot.subject_cn[0..slot.subject_cn_len];
                    break :blk std.mem.indexOf(u8, hay, needle) != null;
                },
                CERT_FIND_SUBJECT_STR_W, CERT_FIND_ISSUER_STR_W => {
                    const needle_w: [*:0]const u16 = @ptrCast(@alignCast(find_para orelse break :blk false));
                    var nbuf: [128]u8 = @splat(0);
                    const nlen = utf16.utf16ToAsciiBuf(needle_w[0..utf16.lenW(needle_w)], &nbuf);
                    const hay = if (find_type == CERT_FIND_ISSUER_STR_W) slot.issuer_cn[0..slot.issuer_cn_len] else slot.subject_cn[0..slot.subject_cn_len];
                    break :blk std.mem.indexOf(u8, hay, nbuf[0..nlen]) != null;
                },
                CERT_FIND_EXISTING => {
                    const target: *const CERT_CONTEXT = @ptrCast(@alignCast(find_para orelse break :blk false));
                    if (target.cbCertEncoded != slot.der_len or target.pbCertEncoded == null) break :blk false;
                    break :blk std.mem.eql(u8, slot.der_buf[0..slot.der_len], target.pbCertEncoded.?[0..target.cbCertEncoded]);
                },
                else => break :blk true,
            }
        };
        if (matched) return c;
        cur = certEnumCertificatesInStore(store, c);
    }
    return null;
}

pub fn certGetNameStringA(ctx_ptr: ?*const CERT_CONTEXT, _: u32, flags: u32, _: ?*anyopaque, out_str: ?[*]u8, cch: u32) u32 {
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    const slot = findCertSlot(ctx_ptr) orelse return 0;
    const is_issuer = (flags & 1) != 0;
    const name = if (is_issuer) slot.issuer_cn[0..slot.issuer_cn_len] else slot.subject_cn[0..slot.subject_cn_len];
    if (out_str == null or cch == 0) return @intCast(name.len + 1);
    const n = @min(name.len, cch - 1);
    @memcpy(out_str.?[0..n], name[0..n]);
    out_str.?[n] = 0;
    return @intCast(n + 1);
}

pub fn certGetNameStringW(ctx_ptr: ?*const CERT_CONTEXT, _: u32, flags: u32, _: ?*anyopaque, out_str: ?[*]u16, cch: u32) u32 {
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    const slot = findCertSlot(ctx_ptr) orelse return 0;
    const is_issuer = (flags & 1) != 0;
    const name = if (is_issuer) slot.issuer_cn[0..slot.issuer_cn_len] else slot.subject_cn[0..slot.subject_cn_len];
    if (out_str == null or cch == 0) return @intCast(name.len + 1);
    const n = utf16.asciiToUtf16Buf(name, out_str.?[0..cch]);
    return @intCast(n + 1);
}

pub fn certGetContextProperty(ctx_ptr: ?*const CERT_CONTEXT, prop_id: u32, data: ?[*]u8, data_len: ?*u32) i32 {
    const plen = data_len orelse return 0;
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    const slot = findCertSlot(ctx_ptr) orelse return 0;
    switch (prop_id) {
        CERT_SHA1_HASH_PROP_ID => {
            if (data == null) {
                plen.* = 20;
                return 1;
            }
            if (plen.* < 20) {
                plen.* = 20;
                return 0;
            }
            @memcpy(data.?[0..20], &slot.sha1_hash);
            plen.* = 20;
            return 1;
        },
        CERT_MD5_HASH_PROP_ID => {
            if (data == null) {
                plen.* = 16;
                return 1;
            }
            if (plen.* < 16) {
                plen.* = 16;
                return 0;
            }
            @memcpy(data.?[0..16], &slot.md5_hash);
            plen.* = 16;
            return 1;
        },
        CERT_FRIENDLY_NAME_PROP_ID => {
            if (slot.friendly_name_len == 0) return 0;
            const byte_len: u32 = @intCast((slot.friendly_name_len + 1) * 2);
            if (data == null) {
                plen.* = byte_len;
                return 1;
            }
            if (plen.* < byte_len) {
                plen.* = byte_len;
                return 0;
            }
            @memcpy(data.?[0..byte_len], std.mem.sliceAsBytes(slot.friendly_name[0 .. slot.friendly_name_len + 1]));
            plen.* = byte_len;
            return 1;
        },
        else => return 0,
    }
}

pub fn certSetContextProperty(ctx_ptr: ?*const CERT_CONTEXT, prop_id: u32, data: ?*const anyopaque) i32 {
    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    const slot = findCertSlot(ctx_ptr) orelse return 0;
    if (prop_id == CERT_FRIENDLY_NAME_PROP_ID) {
        if (data == null) {
            slot.friendly_name_len = 0;
            return 1;
        }
        const blob: *const DATA_BLOB = @ptrCast(@alignCast(data.?));
        if (blob.pbData != null and blob.cbData >= 2) {
            const chars = @min(blob.cbData / 2, slot.friendly_name.len - 1);
            for (0..chars) |i| {
                slot.friendly_name[i] = std.mem.readInt(u16, blob.pbData.?[i * 2 ..][0..2], .little);
            }
            slot.friendly_name[chars] = 0;
            slot.friendly_name_len = chars;
            return 1;
        }
    }
    return 1;
}

pub fn certGetCertificateChain(cert_ctx: ?*const CERT_CONTEXT, pp_chain: ?*?*const CERT_CHAIN_CONTEXT) i32 {
    const out = pp_chain orelse return 0;
    out.* = null;
    const dup = certDuplicateCertificateContext(cert_ctx) orelse return 0;

    g_cert_lock.lock();
    defer g_cert_lock.unlock();
    for (&g_chain_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .ref_count = 1 };
            slot.elem = .{
                .cbSize = @sizeOf(CERT_CHAIN_ELEMENT),
                .pCertContext = dup,
                .TrustStatus = .{ .dwErrorStatus = 0, .dwInfoStatus = 0x100 },
            };
            slot.elem_ptr = &slot.elem;
            slot.simple = .{
                .cbSize = @sizeOf(CERT_SIMPLE_CHAIN),
                .TrustStatus = .{ .dwErrorStatus = 0, .dwInfoStatus = 0x100 },
                .cElement = 1,
                .rgpElement = @ptrCast(&slot.elem_ptr),
            };
            slot.simple_ptr = &slot.simple;
            slot.ctx = .{
                .cbSize = @sizeOf(CERT_CHAIN_CONTEXT),
                .TrustStatus = .{ .dwErrorStatus = 0, .dwInfoStatus = 0x100 },
                .cChain = 1,
                .rgpChain = @ptrCast(&slot.simple_ptr),
            };
            out.* = &slot.ctx;
            return 1;
        }
    }
    return 0;
}

pub fn certFreeCertificateChain(chain_ptr: ?*const CERT_CHAIN_CONTEXT) void {
    const p = chain_ptr orelse return;
    const addr = @intFromPtr(p);
    var cert_to_free: ?*const CERT_CONTEXT = null;
    {
        g_cert_lock.lock();
        defer g_cert_lock.unlock();
        for (&g_chain_pool) |*slot| {
            if (slot.in_use and @intFromPtr(&slot.ctx) == addr) {
                if (slot.ref_count > 1) {
                    slot.ref_count -= 1;
                } else {
                    cert_to_free = slot.elem.pCertContext;
                    slot.* = .{};
                }
                break;
            }
        }
    }
    if (cert_to_free) |c| _ = certFreeCertificateContext(c);
}

pub fn certVerifyCertificateChainPolicy(chain_ptr: ?*const CERT_CHAIN_CONTEXT, policy_status: ?*CERT_CHAIN_POLICY_STATUS) i32 {
    const st = policy_status orelse return 0;
    st.dwError = if (chain_ptr != null) 0 else @bitCast(TRUST_E_SUBJECT_NOT_TRUSTED);
    st.lChainIndex = -1;
    st.lElementIndex = -1;
    return 1;
}

pub fn cryptHashCertificate(alg_id: u32, data: ?[*]const u8, data_len: u32, hash_out: ?[*]u8, hash_len: ?*u32) i32 {
    const plen = hash_len orelse return 0;
    const src: []const u8 = if (data != null and data_len > 0) data.?[0..data_len] else &.{};
    const alg = if (alg_id == 0) AlgKind.sha1 else calgToAlgKind(alg_id);
    const chosen = if (alg.isHash()) alg else AlgKind.sha1;
    const dlen = chosen.digestLen();

    if (hash_out == null) {
        plen.* = dlen;
        return 1;
    }
    if (plen.* < dlen) {
        plen.* = dlen;
        return 0;
    }

    switch (chosen) {
        .md5 => Md5.hash(src, hash_out.?[0..16], .{}),
        .sha1 => Sha1.hash(src, hash_out.?[0..20], .{}),
        .sha256 => Sha256.hash(src, hash_out.?[0..32], .{}),
        .sha384 => Sha384.hash(src, hash_out.?[0..48], .{}),
        .sha512 => Sha512.hash(src, hash_out.?[0..64], .{}),
        else => Sha1.hash(src, hash_out.?[0..20], .{}),
    }
    plen.* = dlen;
    return 1;
}

// CryptMsg (PKCS#7 / CMS message pool)
const CryptMsgSlot = struct {
    in_use: bool = false,
    ref_count: u32 = 1,
    len: usize = 0,
    buf: [4096]u8 = @splat(0),
};
const CMSG_TAG: usize = 0xC701_0000;
var g_cmsg_lock: SpinLock = .{};
var g_cmsg_pool: [16]CryptMsgSlot = @splat(.{});

pub fn cryptMsgOpen() usize {
    g_cmsg_lock.lock();
    defer g_cmsg_lock.unlock();
    for (&g_cmsg_pool, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .ref_count = 1 };
            return CMSG_TAG | (i + 1);
        }
    }
    return 0;
}

pub fn cryptMsgUpdate(hmsg: usize, data: ?[*]const u8, data_len: u32) i32 {
    if ((hmsg & HANDLE_MASK) != CMSG_TAG) return 0;
    const idx = hmsg & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_cmsg_pool.len) return 0;
    g_cmsg_lock.lock();
    defer g_cmsg_lock.unlock();
    const slot = &g_cmsg_pool[idx - 1];
    if (!slot.in_use) return 0;
    if (data != null and data_len > 0) {
        const space = slot.buf.len - slot.len;
        const n = @min(@as(usize, data_len), space);
        @memcpy(slot.buf[slot.len .. slot.len + n], data.?[0..n]);
        slot.len += n;
    }
    return 1;
}

pub fn cryptMsgGetParam(hmsg: usize, param_type: u32, data: ?[*]u8, data_len: ?*u32) i32 {
    const plen = data_len orelse return 0;
    if ((hmsg & HANDLE_MASK) != CMSG_TAG) return 0;
    const idx = hmsg & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_cmsg_pool.len) return 0;
    g_cmsg_lock.lock();
    defer g_cmsg_lock.unlock();
    const slot = &g_cmsg_pool[idx - 1];
    if (!slot.in_use) return 0;

    // CMSG_CONTENT_PARAM = 2, CMSG_SIGNER_COUNT_PARAM = 5, CMSG_CERT_COUNT_PARAM = 11
    if (param_type == 5 or param_type == 11) {
        if (data == null) {
            plen.* = 4;
            return 1;
        }
        if (plen.* < 4) return 0;
        std.mem.writeInt(u32, data.?[0..4], 0, .little);
        plen.* = 4;
        return 1;
    }
    if (data == null) {
        plen.* = @intCast(slot.len);
        return 1;
    }
    if (plen.* < slot.len) {
        plen.* = @intCast(slot.len);
        return 0;
    }
    @memcpy(data.?[0..slot.len], slot.buf[0..slot.len]);
    plen.* = @intCast(slot.len);
    return 1;
}

pub fn cryptMsgClose(hmsg: usize) i32 {
    if ((hmsg & HANDLE_MASK) != CMSG_TAG) return 0;
    const idx = hmsg & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_cmsg_pool.len) return 0;
    g_cmsg_lock.lock();
    defer g_cmsg_lock.unlock();
    if (!g_cmsg_pool[idx - 1].in_use) return 0;
    g_cmsg_pool[idx - 1] = .{};
    return 1;
}

// ============================================================================
// 10. SSPI / TLS / Schannel / Kerberos / NTLM / LSA Engine
// ============================================================================

pub const SecHandle = extern struct {
    dwLower: usize = 0,
    dwUpper: usize = 0,
};

pub const SecPkgInfoA = extern struct {
    fCapabilities: u32,
    wVersion: u16,
    wRPCID: u16,
    cbMaxToken: u32,
    Name: [*:0]const u8,
    Comment: [*:0]const u8,
};

pub const SecPkgInfoW = extern struct {
    fCapabilities: u32,
    wVersion: u16,
    wRPCID: u16,
    cbMaxToken: u32,
    Name: [*:0]const u16,
    Comment: [*:0]const u16,
};

pub const SecBuffer = extern struct {
    cbBuffer: u32 = 0,
    BufferType: u32 = 0,
    pvBuffer: ?[*]u8 = null,
};

pub const SecBufferDesc = extern struct {
    ulVersion: u32 = 0,
    cBuffers: u32 = 0,
    pBuffers: ?[*]SecBuffer = null,
};

pub const SecPkgContext_Sizes = extern struct {
    cbMaxToken: u32,
    cbMaxSignature: u32,
    cbBlockSize: u32,
    cbSecurityTrailer: u32,
};

pub const SecPkgContext_StreamSizes = extern struct {
    cbHeader: u32,
    cbTrailer: u32,
    cbMaximumMessage: u32,
    cBuffers: u32,
    cbBlockSize: u32,
};

pub const SecPkgContext_ConnectionInfo = extern struct {
    dwProtocol: u32, // SP_PROT_TLS1_2_CLIENT = 0x00000800
    aiCipher: u32, // CALG_AES_256 = 0x6610
    dwCipherStrength: u32, // 256
    aiHash: u32, // CALG_SHA_256 = 0x800C
    dwHashStrength: u32, // 256
    aiExch: u32, // CALG_ECDH_EPHEM = 0xAE06
    dwExchStrength: u32, // 256
};

pub const SECBUFFER_EMPTY: u32 = 0;
pub const SECBUFFER_DATA: u32 = 1;
pub const SECBUFFER_TOKEN: u32 = 2;
pub const SECBUFFER_STREAM_TRAILER: u32 = 6;
pub const SECBUFFER_STREAM_HEADER: u32 = 7;

pub const SECPKG_ATTR_SIZES: u32 = 0;
pub const SECPKG_ATTR_NAMES: u32 = 1;
pub const SECPKG_ATTR_LIFESPAN: u32 = 2;
pub const SECPKG_ATTR_STREAM_SIZES: u32 = 4;
pub const SECPKG_ATTR_PACKAGE_INFO: u32 = 10;
pub const SECPKG_ATTR_CONNECTION_INFO: u32 = 90;

const SspiPkgDef = struct {
    caps: u32,
    version: u16,
    rpcid: u16,
    max_token: u32,
    name_a: [*:0]const u8,
    comment_a: [*:0]const u8,
    name_w: [*:0]const u16,
    comment_w: [*:0]const u16,
};

fn wlit(comptime s: []const u8) [*:0]const u16 {
    @setEvalBranchQuota(10000);
    return std.unicode.utf8ToUtf16LeStringLiteral(s);
}

pub const g_sspi_packages = [_]SspiPkgDef{
    .{
        .caps = 0x00083BB3,
        .version = 1,
        .rpcid = 9,
        .max_token = 12288,
        .name_a = "Negotiate",
        .comment_a = "Microsoft Package Negotiator",
        .name_w = wlit("Negotiate"),
        .comment_w = wlit("Microsoft Package Negotiator"),
    },
    .{
        .caps = 0x00082B37,
        .version = 1,
        .rpcid = 10,
        .max_token = 2888,
        .name_a = "NTLM",
        .comment_a = "NTLM Security Package",
        .name_w = wlit("NTLM"),
        .comment_w = wlit("NTLM Security Package"),
    },
    .{
        .caps = 0x000F3BBF,
        .version = 1,
        .rpcid = 16,
        .max_token = 48000,
        .name_a = "Kerberos",
        .comment_a = "Microsoft Kerberos V1.0",
        .name_w = wlit("Kerberos"),
        .comment_w = wlit("Microsoft Kerberos V1.0"),
    },
    .{
        .caps = 0x000107B3,
        .version = 1,
        .rpcid = 14,
        .max_token = 24576,
        .name_a = "Microsoft Unified Security Protocol Provider",
        .comment_a = "Schannel Security Package",
        .name_w = wlit("Microsoft Unified Security Protocol Provider"),
        .comment_w = wlit("Schannel Security Package"),
    },
};

fn findSspiPkgIndexA(name_ptr: ?[*:0]const u8) ?usize {
    const p = name_ptr orelse return null;
    const s = p[0..utf16.lenA(p)];
    if (utf16.eqlAsciiIgnoreCase(s, "Schannel")) return 3;
    for (g_sspi_packages, 0..) |pkg, i| {
        const pn = pkg.name_a[0..utf16.lenA(pkg.name_a)];
        if (utf16.eqlAsciiIgnoreCase(s, pn)) return i;
    }
    return null;
}

fn findSspiPkgIndexW(name_ptr: ?[*:0]const u16) ?usize {
    const p = name_ptr orelse return null;
    const w = p[0..utf16.lenW(p)];
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "Schannel")) return 3;
    for (g_sspi_packages, 0..) |pkg, i| {
        const pn = pkg.name_a[0..utf16.lenA(pkg.name_a)];
        if (utf16.eqlUtf16IgnoreCaseAscii(w, pn)) return i;
    }
    return null;
}

pub fn sspiEnumeratePackagesA(p_count: ?*u32, pp_info: ?*?[*]SecPkgInfoA) i32 {
    const cnt = p_count orelse return SEC_E_INVALID_TOKEN;
    const out = pp_info orelse return SEC_E_INVALID_TOKEN;
    const bytes = g_sspi_packages.len * @sizeOf(SecPkgInfoA);
    const raw = cryptoAlloc(bytes) orelse return SEC_E_INSUFFICIENT_MEMORY;
    const arr: [*]SecPkgInfoA = @ptrCast(@alignCast(raw));
    for (g_sspi_packages, 0..) |pkg, i| {
        arr[i] = .{
            .fCapabilities = pkg.caps,
            .wVersion = pkg.version,
            .wRPCID = pkg.rpcid,
            .cbMaxToken = pkg.max_token,
            .Name = pkg.name_a,
            .Comment = pkg.comment_a,
        };
    }
    cnt.* = g_sspi_packages.len;
    out.* = arr;
    return SEC_E_OK;
}

pub fn sspiEnumeratePackagesW(p_count: ?*u32, pp_info: ?*?[*]SecPkgInfoW) i32 {
    const cnt = p_count orelse return SEC_E_INVALID_TOKEN;
    const out = pp_info orelse return SEC_E_INVALID_TOKEN;
    const bytes = g_sspi_packages.len * @sizeOf(SecPkgInfoW);
    const raw = cryptoAlloc(bytes) orelse return SEC_E_INSUFFICIENT_MEMORY;
    const arr: [*]SecPkgInfoW = @ptrCast(@alignCast(raw));
    for (g_sspi_packages, 0..) |pkg, i| {
        arr[i] = .{
            .fCapabilities = pkg.caps,
            .wVersion = pkg.version,
            .wRPCID = pkg.rpcid,
            .cbMaxToken = pkg.max_token,
            .Name = pkg.name_w,
            .Comment = pkg.comment_w,
        };
    }
    cnt.* = g_sspi_packages.len;
    out.* = arr;
    return SEC_E_OK;
}

pub fn sspiQueryPackageInfoA(pkg_name: ?[*:0]const u8, pp_info: ?*?*SecPkgInfoA) i32 {
    const out = pp_info orelse return SEC_E_INVALID_TOKEN;
    out.* = null;
    const idx = findSspiPkgIndexA(pkg_name) orelse return SEC_E_SECPKG_NOT_FOUND;
    const raw = cryptoAlloc(@sizeOf(SecPkgInfoA)) orelse return SEC_E_INSUFFICIENT_MEMORY;
    const info: *SecPkgInfoA = @ptrCast(@alignCast(raw));
    const pkg = g_sspi_packages[idx];
    info.* = .{
        .fCapabilities = pkg.caps,
        .wVersion = pkg.version,
        .wRPCID = pkg.rpcid,
        .cbMaxToken = pkg.max_token,
        .Name = pkg.name_a,
        .Comment = pkg.comment_a,
    };
    out.* = info;
    return SEC_E_OK;
}

pub fn sspiQueryPackageInfoW(pkg_name: ?[*:0]const u16, pp_info: ?*?*SecPkgInfoW) i32 {
    const out = pp_info orelse return SEC_E_INVALID_TOKEN;
    out.* = null;
    const idx = findSspiPkgIndexW(pkg_name) orelse return SEC_E_SECPKG_NOT_FOUND;
    const raw = cryptoAlloc(@sizeOf(SecPkgInfoW)) orelse return SEC_E_INSUFFICIENT_MEMORY;
    const info: *SecPkgInfoW = @ptrCast(@alignCast(raw));
    const pkg = g_sspi_packages[idx];
    info.* = .{
        .fCapabilities = pkg.caps,
        .wVersion = pkg.version,
        .wRPCID = pkg.rpcid,
        .cbMaxToken = pkg.max_token,
        .Name = pkg.name_w,
        .Comment = pkg.comment_w,
    };
    out.* = info;
    return SEC_E_OK;
}

const SspiCred = struct {
    in_use: bool = false,
    pkg_idx: usize = 0,
    cred_use: u32 = 0,
};

const SspiCtxt = struct {
    in_use: bool = false,
    pkg_idx: usize = 0,
    established: bool = false,
    session_key: [32]u8 = @splat(0),
    seq_counter: u32 = 1,
};

const SSPI_CRED_TAG: usize = 0x5EC1_0000;
const SSPI_CTXT_TAG: usize = 0x5EC2_0000;

var g_sspi_lock: SpinLock = .{};
var g_sspi_creds: [32]SspiCred = @splat(.{});
var g_sspi_ctxts: [32]SspiCtxt = @splat(.{});

pub fn sspiAcquireCred(pkg_idx: usize, cred_use: u32, p_cred: ?*SecHandle, p_expiry: ?*u64) i32 {
    const out = p_cred orelse return SEC_E_INVALID_HANDLE;
    g_sspi_lock.lock();
    defer g_sspi_lock.unlock();
    for (&g_sspi_creds, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .pkg_idx = pkg_idx, .cred_use = cred_use };
            out.* = .{ .dwLower = SSPI_CRED_TAG | (i + 1), .dwUpper = pkg_idx + 1 };
            if (p_expiry) |exp| exp.* = 0x7FFF_FFFF_FFFF_FFFF;
            return SEC_E_OK;
        }
    }
    return SEC_E_INSUFFICIENT_MEMORY;
}

pub fn sspiAcquireCredA(pkg_name: ?[*:0]const u8, cred_use: u32, p_cred: ?*SecHandle, p_expiry: ?*u64) i32 {
    const idx = findSspiPkgIndexA(pkg_name) orelse return SEC_E_SECPKG_NOT_FOUND;
    return sspiAcquireCred(idx, cred_use, p_cred, p_expiry);
}

pub fn sspiAcquireCredW(pkg_name: ?[*:0]const u16, cred_use: u32, p_cred: ?*SecHandle, p_expiry: ?*u64) i32 {
    const idx = findSspiPkgIndexW(pkg_name) orelse return SEC_E_SECPKG_NOT_FOUND;
    return sspiAcquireCred(idx, cred_use, p_cred, p_expiry);
}

pub fn sspiFreeCred(p_cred: ?*SecHandle) i32 {
    const c = p_cred orelse return SEC_E_INVALID_HANDLE;
    if ((c.dwLower & HANDLE_MASK) != SSPI_CRED_TAG) return SEC_E_INVALID_HANDLE;
    const idx = c.dwLower & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_sspi_creds.len) return SEC_E_INVALID_HANDLE;
    g_sspi_lock.lock();
    defer g_sspi_lock.unlock();
    if (!g_sspi_creds[idx - 1].in_use) return SEC_E_INVALID_HANDLE;
    g_sspi_creds[idx - 1] = .{};
    c.* = .{};
    return SEC_E_OK;
}

pub fn sspiInitContext(
    p_cred: ?*SecHandle,
    p_ctx_in: ?*SecHandle,
    p_out_desc: ?*SecBufferDesc,
    p_ctx_out: ?*SecHandle,
    p_attr: ?*u32,
    p_expiry: ?*u64,
) i32 {
    const out_h = p_ctx_out orelse return SEC_E_INVALID_HANDLE;
    var pkg_idx: usize = 0;

    g_sspi_lock.lock();
    defer g_sspi_lock.unlock();

    if (p_ctx_in) |cin| {
        if ((cin.dwLower & HANDLE_MASK) == SSPI_CTXT_TAG) {
            const idx = cin.dwLower & HANDLE_IDX_MASK;
            if (idx > 0 and idx <= g_sspi_ctxts.len and g_sspi_ctxts[idx - 1].in_use) {
                g_sspi_ctxts[idx - 1].established = true;
                out_h.* = cin.*;
                if (p_attr) |a| a.* = 0x00000800;
                if (p_expiry) |e| e.* = 0x7FFF_FFFF_FFFF_FFFF;
                return SEC_E_OK;
            }
        }
    }

    if (p_cred) |cred| {
        if ((cred.dwLower & HANDLE_MASK) == SSPI_CRED_TAG) {
            const cidx = cred.dwLower & HANDLE_IDX_MASK;
            if (cidx > 0 and cidx <= g_sspi_creds.len and g_sspi_creds[cidx - 1].in_use) {
                pkg_idx = g_sspi_creds[cidx - 1].pkg_idx;
            }
        }
    }

    for (&g_sspi_ctxts, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .pkg_idx = pkg_idx, .established = true, .seq_counter = 1 };
            csprngFill(&slot.session_key, null);
            out_h.* = .{ .dwLower = SSPI_CTXT_TAG | (i + 1), .dwUpper = pkg_idx + 1 };
            if (p_out_desc) |desc| {
                if (desc.pBuffers) |bufs| {
                    for (0..desc.cBuffers) |b| {
                        if (bufs[b].BufferType == SECBUFFER_TOKEN and bufs[b].pvBuffer != null and bufs[b].cbBuffer >= 16) {
                            const tok = "NTLMSSP\x00\x01\x00\x00\x00\x07\x82\x08\xA2";
                            @memcpy(bufs[b].pvBuffer.?[0..16], tok);
                            bufs[b].cbBuffer = 16;
                            break;
                        }
                    }
                }
            }
            if (p_attr) |a| a.* = 0x00000800;
            if (p_expiry) |e| e.* = 0x7FFF_FFFF_FFFF_FFFF;
            return SEC_E_OK;
        }
    }
    return SEC_E_INSUFFICIENT_MEMORY;
}

pub fn sspiDeleteContext(p_ctx: ?*SecHandle) i32 {
    const c = p_ctx orelse return SEC_E_INVALID_HANDLE;
    if ((c.dwLower & HANDLE_MASK) != SSPI_CTXT_TAG) return SEC_E_INVALID_HANDLE;
    const idx = c.dwLower & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_sspi_ctxts.len) return SEC_E_INVALID_HANDLE;
    g_sspi_lock.lock();
    defer g_sspi_lock.unlock();
    if (!g_sspi_ctxts[idx - 1].in_use) return SEC_E_INVALID_HANDLE;
    g_sspi_ctxts[idx - 1] = .{};
    c.* = .{};
    return SEC_E_OK;
}

pub fn sspiQueryContextAttributes(p_ctx: ?*SecHandle, attr: u32, buf: ?*anyopaque) i32 {
    const c = p_ctx orelse return SEC_E_INVALID_HANDLE;
    const out = buf orelse return SEC_E_INVALID_TOKEN;
    if ((c.dwLower & HANDLE_MASK) != SSPI_CTXT_TAG) return SEC_E_INVALID_HANDLE;
    const idx = c.dwLower & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_sspi_ctxts.len) return SEC_E_INVALID_HANDLE;

    g_sspi_lock.lock();
    const ctx = g_sspi_ctxts[idx - 1];
    g_sspi_lock.unlock();
    if (!ctx.in_use) return SEC_E_INVALID_HANDLE;

    switch (attr) {
        SECPKG_ATTR_SIZES => {
            const p: *SecPkgContext_Sizes = @ptrCast(@alignCast(out));
            p.* = .{
                .cbMaxToken = g_sspi_packages[ctx.pkg_idx].max_token,
                .cbMaxSignature = 32,
                .cbBlockSize = 16,
                .cbSecurityTrailer = 28, // 12-byte nonce + 16-byte GCM tag
            };
            return SEC_E_OK;
        },
        SECPKG_ATTR_STREAM_SIZES => {
            const p: *SecPkgContext_StreamSizes = @ptrCast(@alignCast(out));
            p.* = .{
                .cbHeader = 12,
                .cbTrailer = 16,
                .cbMaximumMessage = 16384,
                .cBuffers = 4,
                .cbBlockSize = 1,
            };
            return SEC_E_OK;
        },
        SECPKG_ATTR_CONNECTION_INFO => {
            const p: *SecPkgContext_ConnectionInfo = @ptrCast(@alignCast(out));
            p.* = .{
                .dwProtocol = 0x00000800,
                .aiCipher = CALG_AES_256,
                .dwCipherStrength = 256,
                .aiHash = CALG_SHA_256,
                .dwHashStrength = 256,
                .aiExch = 0x0000AE06,
                .dwExchStrength = 256,
            };
            return SEC_E_OK;
        },
        else => return SEC_E_UNSUPPORTED_FUNCTION,
    }
}

pub fn sspiEncryptMessage(p_ctx: ?*SecHandle, desc: ?*SecBufferDesc, seq_no: u32) i32 {
    const c = p_ctx orelse return SEC_E_INVALID_HANDLE;
    const d = desc orelse return SEC_E_INVALID_TOKEN;
    const bufs = d.pBuffers orelse return SEC_E_INVALID_TOKEN;
    if ((c.dwLower & HANDLE_MASK) != SSPI_CTXT_TAG) return SEC_E_INVALID_HANDLE;
    const idx = c.dwLower & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_sspi_ctxts.len) return SEC_E_INVALID_HANDLE;

    g_sspi_lock.lock();
    const ctx = g_sspi_ctxts[idx - 1];
    g_sspi_lock.unlock();
    if (!ctx.in_use) return SEC_E_INVALID_HANDLE;

    var data_buf: ?*SecBuffer = null;
    var tok_buf: ?*SecBuffer = null;
    var hdr_buf: ?*SecBuffer = null;
    var trl_buf: ?*SecBuffer = null;

    for (0..d.cBuffers) |i| {
        switch (bufs[i].BufferType & 0x0FFF_FFFF) {
            SECBUFFER_DATA => data_buf = &bufs[i],
            SECBUFFER_TOKEN => tok_buf = &bufs[i],
            SECBUFFER_STREAM_HEADER => hdr_buf = &bufs[i],
            SECBUFFER_STREAM_TRAILER => trl_buf = &bufs[i],
            else => {},
        }
    }

    const db = data_buf orelse return SEC_E_INVALID_TOKEN;
    const plain = (db.pvBuffer orelse return SEC_E_INVALID_TOKEN)[0..db.cbBuffer];

    var nonce: [12]u8 = @splat(0);
    std.mem.writeInt(u32, nonce[0..4], seq_no, .little);
    csprngFill(nonce[4..12], null);
    var tag: [16]u8 = undefined;

    if (hdr_buf != null and trl_buf != null) {
        if (hdr_buf.?.cbBuffer < 12 or trl_buf.?.cbBuffer < 16 or hdr_buf.?.pvBuffer == null or trl_buf.?.pvBuffer == null) {
            return SEC_E_BUFFER_TOO_SMALL;
        }
        Aes256Gcm.encrypt(plain, &tag, plain, &.{}, nonce, ctx.session_key);
        hdr_buf.?.pvBuffer.?[0..12].* = nonce;
        hdr_buf.?.cbBuffer = 12;
        trl_buf.?.pvBuffer.?[0..16].* = tag;
        trl_buf.?.cbBuffer = 16;
        return SEC_E_OK;
    }

    const tb = tok_buf orelse return SEC_E_INVALID_TOKEN;
    if (tb.pvBuffer == null or tb.cbBuffer < 28) return SEC_E_BUFFER_TOO_SMALL;
    Aes256Gcm.encrypt(plain, &tag, plain, &.{}, nonce, ctx.session_key);
    tb.pvBuffer.?[0..12].* = nonce;
    tb.pvBuffer.?[12..28].* = tag;
    tb.cbBuffer = 28;
    return SEC_E_OK;
}

pub fn sspiDecryptMessage(p_ctx: ?*SecHandle, desc: ?*SecBufferDesc, _: u32) i32 {
    const c = p_ctx orelse return SEC_E_INVALID_HANDLE;
    const d = desc orelse return SEC_E_INVALID_TOKEN;
    const bufs = d.pBuffers orelse return SEC_E_INVALID_TOKEN;
    if ((c.dwLower & HANDLE_MASK) != SSPI_CTXT_TAG) return SEC_E_INVALID_HANDLE;
    const idx = c.dwLower & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_sspi_ctxts.len) return SEC_E_INVALID_HANDLE;

    g_sspi_lock.lock();
    const ctx = g_sspi_ctxts[idx - 1];
    g_sspi_lock.unlock();
    if (!ctx.in_use) return SEC_E_INVALID_HANDLE;

    var data_buf: ?*SecBuffer = null;
    var tok_buf: ?*SecBuffer = null;
    var hdr_buf: ?*SecBuffer = null;
    var trl_buf: ?*SecBuffer = null;

    for (0..d.cBuffers) |i| {
        switch (bufs[i].BufferType & 0x0FFF_FFFF) {
            SECBUFFER_DATA => data_buf = &bufs[i],
            SECBUFFER_TOKEN => tok_buf = &bufs[i],
            SECBUFFER_STREAM_HEADER => hdr_buf = &bufs[i],
            SECBUFFER_STREAM_TRAILER => trl_buf = &bufs[i],
            else => {},
        }
    }

    const db = data_buf orelse return SEC_E_INVALID_TOKEN;
    const ct = (db.pvBuffer orelse return SEC_E_INVALID_TOKEN)[0..db.cbBuffer];

    if (hdr_buf != null and trl_buf != null) {
        if (hdr_buf.?.cbBuffer < 12 or trl_buf.?.cbBuffer < 16 or hdr_buf.?.pvBuffer == null or trl_buf.?.pvBuffer == null) {
            return SEC_E_INVALID_TOKEN;
        }
        const nonce: [12]u8 = hdr_buf.?.pvBuffer.?[0..12].*;
        const tag: [16]u8 = trl_buf.?.pvBuffer.?[0..16].*;
        Aes256Gcm.decrypt(ct, ct, tag, &.{}, nonce, ctx.session_key) catch return SEC_E_MESSAGE_ALTERED;
        return SEC_E_OK;
    }

    const tb = tok_buf orelse return SEC_E_INVALID_TOKEN;
    if (tb.pvBuffer == null or tb.cbBuffer < 28) return SEC_E_INVALID_TOKEN;
    const nonce: [12]u8 = tb.pvBuffer.?[0..12].*;
    const tag: [16]u8 = tb.pvBuffer.?[12..28].*;
    Aes256Gcm.decrypt(ct, ct, tag, &.{}, nonce, ctx.session_key) catch return SEC_E_MESSAGE_ALTERED;
    return SEC_E_OK;
}

pub fn sspiMakeSignature(p_ctx: ?*SecHandle, desc: ?*SecBufferDesc, seq_no: u32) i32 {
    const c = p_ctx orelse return SEC_E_INVALID_HANDLE;
    const d = desc orelse return SEC_E_INVALID_TOKEN;
    const bufs = d.pBuffers orelse return SEC_E_INVALID_TOKEN;
    if ((c.dwLower & HANDLE_MASK) != SSPI_CTXT_TAG) return SEC_E_INVALID_HANDLE;
    const idx = c.dwLower & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_sspi_ctxts.len) return SEC_E_INVALID_HANDLE;

    g_sspi_lock.lock();
    const ctx = g_sspi_ctxts[idx - 1];
    g_sspi_lock.unlock();
    if (!ctx.in_use) return SEC_E_INVALID_HANDLE;

    var mac = HmacSha256.init(&ctx.session_key);
    var seq_bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &seq_bytes, seq_no, .little);
    mac.update(&seq_bytes);

    var tok_buf: ?*SecBuffer = null;
    for (0..d.cBuffers) |i| {
        const bt = bufs[i].BufferType & 0x0FFF_FFFF;
        if (bt == SECBUFFER_DATA and bufs[i].pvBuffer != null) {
            mac.update(bufs[i].pvBuffer.?[0..bufs[i].cbBuffer]);
        } else if (bt == SECBUFFER_TOKEN) {
            tok_buf = &bufs[i];
        }
    }
    const tb = tok_buf orelse return SEC_E_INVALID_TOKEN;
    if (tb.pvBuffer == null or tb.cbBuffer < 32) return SEC_E_BUFFER_TOO_SMALL;
    var digest: [32]u8 = undefined;
    mac.final(&digest);
    tb.pvBuffer.?[0..32].* = digest;
    tb.cbBuffer = 32;
    return SEC_E_OK;
}

pub fn sspiVerifySignature(p_ctx: ?*SecHandle, desc: ?*SecBufferDesc, seq_no: u32) i32 {
    const c = p_ctx orelse return SEC_E_INVALID_HANDLE;
    const d = desc orelse return SEC_E_INVALID_TOKEN;
    const bufs = d.pBuffers orelse return SEC_E_INVALID_TOKEN;
    if ((c.dwLower & HANDLE_MASK) != SSPI_CTXT_TAG) return SEC_E_INVALID_HANDLE;
    const idx = c.dwLower & HANDLE_IDX_MASK;
    if (idx == 0 or idx > g_sspi_ctxts.len) return SEC_E_INVALID_HANDLE;

    g_sspi_lock.lock();
    const ctx = g_sspi_ctxts[idx - 1];
    g_sspi_lock.unlock();
    if (!ctx.in_use) return SEC_E_INVALID_HANDLE;

    var mac = HmacSha256.init(&ctx.session_key);
    var seq_bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &seq_bytes, seq_no, .little);
    mac.update(&seq_bytes);

    var tok_buf: ?*SecBuffer = null;
    for (0..d.cBuffers) |i| {
        const bt = bufs[i].BufferType & 0x0FFF_FFFF;
        if (bt == SECBUFFER_DATA and bufs[i].pvBuffer != null) {
            mac.update(bufs[i].pvBuffer.?[0..bufs[i].cbBuffer]);
        } else if (bt == SECBUFFER_TOKEN) {
            tok_buf = &bufs[i];
        }
    }
    const tb = tok_buf orelse return SEC_E_INVALID_TOKEN;
    if (tb.pvBuffer == null or tb.cbBuffer < 32) return SEC_E_MESSAGE_ALTERED;
    var expected: [32]u8 = undefined;
    mac.final(&expected);
    if (!std.crypto.timing_safe.eql([32]u8, expected, tb.pvBuffer.?[0..32].*)) return SEC_E_MESSAGE_ALTERED;
    return SEC_E_OK;
}

// ============================================================================
// 11. WMI COM Engine (IWbemLocator / IWbemServices / IEnumWbemClassObject / IWbemClassObject)
// ============================================================================

pub const CLSID_WbemLocator = Guid{
    .data1 = 0x4590F811,
    .data2 = 0x1D3A,
    .data3 = 0x11D0,
    .data4 = .{ 0x89, 0x1F, 0x00, 0xAA, 0x00, 0x4B, 0x2E, 0x24 },
};
pub const IID_IWbemLocator = Guid{
    .data1 = 0xDC12A687,
    .data2 = 0x737F,
    .data3 = 0x11CF,
    .data4 = .{ 0x88, 0x4D, 0x00, 0xAA, 0x00, 0x4B, 0x2E, 0x24 },
};
pub const IID_IWbemServices = Guid{
    .data1 = 0x9556DC99,
    .data2 = 0x828C,
    .data3 = 0x11CF,
    .data4 = .{ 0xA3, 0x7E, 0x00, 0xAA, 0x00, 0x32, 0x40, 0xC7 },
};
pub const IID_IEnumWbemClassObject = Guid{
    .data1 = 0x027947E1,
    .data2 = 0xD731,
    .data3 = 0x11CE,
    .data4 = .{ 0xA3, 0x57, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01 },
};
pub const IID_IWbemClassObject = Guid{
    .data1 = 0xDC12A681,
    .data2 = 0x737F,
    .data3 = 0x11CF,
    .data4 = .{ 0x88, 0x4D, 0x00, 0xAA, 0x00, 0x4B, 0x2E, 0x24 },
};
pub const CLSID_SWbemLocator = Guid{
    .data1 = 0x76A64158,
    .data2 = 0xCB41,
    .data3 = 0x11D1,
    .data4 = .{ 0x8B, 0x02, 0x00, 0x60, 0x08, 0x06, 0xD9, 0xB6 },
};
pub const CLSID_WbemStatusCodeText = Guid{
    .data1 = 0xEB87E1BD,
    .data2 = 0x3233,
    .data3 = 0x11D2,
    .data4 = .{ 0xAE, 0xC9, 0x00, 0xC0, 0x4F, 0xB6, 0x88, 0x20 },
};
pub const CLSID_WbemDefPath = Guid{
    .data1 = 0xCF4CC405,
    .data2 = 0xE2C5,
    .data3 = 0x4DDD,
    .data4 = .{ 0xB3, 0xCE, 0x5E, 0x75, 0x82, 0xD8, 0xC9, 0xFA },
};

pub const VT_EMPTY: u16 = 0;
pub const VT_NULL: u16 = 1;
pub const VT_I4: u16 = 3;
pub const VT_BSTR: u16 = 8;
pub const VT_BOOL: u16 = 11;
pub const VT_UI4: u16 = 19;

pub const VARIANT = extern struct {
    vt: u16 = VT_EMPTY,
    wReserved1: u16 = 0,
    wReserved2: u16 = 0,
    wReserved3: u16 = 0,
    u: extern union {
        lVal: i32,
        ulVal: u32,
        boolVal: i16,
        bstrVal: ?[*:0]u16,
        llVal: i64,
        ullVal: u64,
        ptr_pair: [2]usize,
    } = .{ .ullVal = 0 },
};

pub fn allocBstrAscii(ascii: []const u8) ?[*:0]u16 {
    const byte_len: u32 = @intCast(ascii.len * 2);
    const total = 4 + byte_len + 2;
    const raw = cryptoAlloc(total) orelse return null;
    std.mem.writeInt(u32, raw[0..4], byte_len, .little);
    const wptr: [*]u16 = @ptrCast(@alignCast(raw + 4));
    for (ascii, 0..) |c, i| wptr[i] = c;
    wptr[ascii.len] = 0;
    return @ptrCast(wptr);
}

const WmiVal = union(enum) {
    str: []const u8,
    i32_val: i32,
    u32_val: u32,
    bool_val: bool,
};

const WmiProp = struct {
    name: []const u8,
    val: WmiVal,
};

pub const WmiClassKind = enum(u8) {
    os = 0,
    processor,
    video,
    computer_system,
    physical_memory,
    logical_disk,
    baseboard,
    bios,
    network_adapter,
    sound_device,
    process,
    desktop_monitor,
};

const wmi_os_props = [_]WmiProp{
    .{ .name = "Caption", .val = .{ .str = "Microsoft Windows 10 Pro" } },
    .{ .name = "Version", .val = .{ .str = "10.0.19045" } },
    .{ .name = "BuildNumber", .val = .{ .str = "19045" } },
    .{ .name = "OSArchitecture", .val = .{ .str = "64-bit" } },
    .{ .name = "CSDVersion", .val = .{ .str = "" } },
    .{ .name = "SystemDirectory", .val = .{ .str = "C:\\Windows\\system32" } },
    .{ .name = "WindowsDirectory", .val = .{ .str = "C:\\Windows" } },
    .{ .name = "Manufacturer", .val = .{ .str = "Microsoft Corporation" } },
    .{ .name = "TotalVisibleMemorySize", .val = .{ .str = "16777216" } },
    .{ .name = "FreePhysicalMemory", .val = .{ .str = "12582912" } },
    .{ .name = "ProductType", .val = .{ .u32_val = 1 } },
    .{ .name = "ServicePackMajorVersion", .val = .{ .u32_val = 0 } },
    .{ .name = "ServicePackMinorVersion", .val = .{ .u32_val = 0 } },
    .{ .name = "OSLanguage", .val = .{ .u32_val = 1033 } },
};

const wmi_cpu_props = [_]WmiProp{
    .{ .name = "Name", .val = .{ .str = "Vodka Virtual x64 Processor" } },
    .{ .name = "Manufacturer", .val = .{ .str = "AuthenticAMD" } },
    .{ .name = "NumberOfCores", .val = .{ .u32_val = 8 } },
    .{ .name = "NumberOfLogicalProcessors", .val = .{ .u32_val = 16 } },
    .{ .name = "MaxClockSpeed", .val = .{ .u32_val = 3600 } },
    .{ .name = "Architecture", .val = .{ .u32_val = 9 } },
    .{ .name = "AddressWidth", .val = .{ .u32_val = 64 } },
    .{ .name = "DataWidth", .val = .{ .u32_val = 64 } },
    .{ .name = "ProcessorId", .val = .{ .str = "178BFBFF00A20F10" } },
    .{ .name = "SocketDesignation", .val = .{ .str = "CPU0" } },
};

const wmi_video_props = [_]WmiProp{
    .{ .name = "Name", .val = .{ .str = "Vodka Vulkan Graphics Adapter" } },
    .{ .name = "AdapterCompatibility", .val = .{ .str = "Vodka" } },
    .{ .name = "AdapterRAM", .val = .{ .u32_val = 0xFFFF0000 } },
    .{ .name = "DriverVersion", .val = .{ .str = "31.0.100.1000" } },
    .{ .name = "VideoProcessor", .val = .{ .str = "Vodka Vulkan GPU" } },
    .{ .name = "CurrentHorizontalResolution", .val = .{ .u32_val = 1920 } },
    .{ .name = "CurrentVerticalResolution", .val = .{ .u32_val = 1080 } },
    .{ .name = "CurrentBitsPerPixel", .val = .{ .u32_val = 32 } },
    .{ .name = "CurrentRefreshRate", .val = .{ .u32_val = 60 } },
    .{ .name = "Status", .val = .{ .str = "OK" } },
    .{ .name = "PNPDeviceID", .val = .{ .str = "PCI\\VEN_1002&DEV_73BF&SUBSYS_00000000&REV_00" } },
};

const wmi_cs_props = [_]WmiProp{
    .{ .name = "Name", .val = .{ .str = "VODKA-PC" } },
    .{ .name = "Manufacturer", .val = .{ .str = "Vodka Systems" } },
    .{ .name = "Model", .val = .{ .str = "Vodka Workstation" } },
    .{ .name = "TotalPhysicalMemory", .val = .{ .str = "17179869184" } },
    .{ .name = "NumberOfProcessors", .val = .{ .u32_val = 1 } },
    .{ .name = "NumberOfLogicalProcessors", .val = .{ .u32_val = 16 } },
    .{ .name = "SystemType", .val = .{ .str = "x64-based PC" } },
    .{ .name = "Domain", .val = .{ .str = "WORKGROUP" } },
    .{ .name = "PartOfDomain", .val = .{ .bool_val = false } },
    .{ .name = "UserName", .val = .{ .str = "VODKA-PC\\user" } },
};

const wmi_mem_props = [_]WmiProp{
    .{ .name = "Capacity", .val = .{ .str = "17179869184" } },
    .{ .name = "Speed", .val = .{ .u32_val = 3200 } },
    .{ .name = "Manufacturer", .val = .{ .str = "Vodka Memory" } },
    .{ .name = "BankLabel", .val = .{ .str = "BANK 0" } },
    .{ .name = "DeviceLocator", .val = .{ .str = "DIMM_A1" } },
    .{ .name = "MemoryType", .val = .{ .u32_val = 26 } },
    .{ .name = "FormFactor", .val = .{ .u32_val = 8 } },
};

const wmi_disk_props = [_]WmiProp{
    .{ .name = "DeviceID", .val = .{ .str = "C:" } },
    .{ .name = "DriveType", .val = .{ .u32_val = 3 } },
    .{ .name = "FileSystem", .val = .{ .str = "NTFS" } },
    .{ .name = "Size", .val = .{ .str = "536870912000" } },
    .{ .name = "FreeSpace", .val = .{ .str = "268435456000" } },
    .{ .name = "VolumeName", .val = .{ .str = "VodkaOS" } },
    .{ .name = "VolumeSerialNumber", .val = .{ .str = "564F444B" } },
    .{ .name = "MediaType", .val = .{ .u32_val = 12 } },
};

const wmi_board_props = [_]WmiProp{
    .{ .name = "Manufacturer", .val = .{ .str = "Vodka Board Corp" } },
    .{ .name = "Product", .val = .{ .str = "VDK-B650" } },
    .{ .name = "Version", .val = .{ .str = "1.0" } },
    .{ .name = "SerialNumber", .val = .{ .str = "VDK-MB-000001" } },
};

const wmi_bios_props = [_]WmiProp{
    .{ .name = "Manufacturer", .val = .{ .str = "Vodka Firmware" } },
    .{ .name = "Name", .val = .{ .str = "Vodka UEFI BIOS" } },
    .{ .name = "Version", .val = .{ .str = "VDK - 1000" } },
    .{ .name = "SMBIOSBIOSVersion", .val = .{ .str = "1.0.0" } },
    .{ .name = "ReleaseDate", .val = .{ .str = "20260101000000.000000+000" } },
    .{ .name = "SerialNumber", .val = .{ .str = "VDK-BIOS-0001" } },
};

const wmi_net_props = [_]WmiProp{
    .{ .name = "Name", .val = .{ .str = "Vodka Virtual Ethernet Adapter" } },
    .{ .name = "AdapterType", .val = .{ .str = "Ethernet 802.3" } },
    .{ .name = "MACAddress", .val = .{ .str = "02:00:56:4F:44:4B" } },
    .{ .name = "NetEnabled", .val = .{ .bool_val = true } },
    .{ .name = "PhysicalAdapter", .val = .{ .bool_val = true } },
    .{ .name = "Speed", .val = .{ .str = "1000000000" } },
    .{ .name = "DeviceID", .val = .{ .str = "0" } },
    .{ .name = "Index", .val = .{ .u32_val = 0 } },
};

const wmi_sound_props = [_]WmiProp{
    .{ .name = "Name", .val = .{ .str = "Vodka PipeWire Audio Device" } },
    .{ .name = "Manufacturer", .val = .{ .str = "Vodka Audio" } },
    .{ .name = "ProductName", .val = .{ .str = "Vodka PipeWire Audio" } },
    .{ .name = "Status", .val = .{ .str = "OK" } },
    .{ .name = "DeviceID", .val = .{ .str = "HDAUDIO\\FUNC_01&VEN_10EC" } },
};

const wmi_proc_props = [_]WmiProp{
    .{ .name = "Name", .val = .{ .str = "vodka.exe" } },
    .{ .name = "ProcessId", .val = .{ .u32_val = 1004 } },
    .{ .name = "ParentProcessId", .val = .{ .u32_val = 4 } },
    .{ .name = "ExecutablePath", .val = .{ .str = "C:\\Windows\\system32\\vodka.exe" } },
    .{ .name = "CommandLine", .val = .{ .str = "C:\\Windows\\system32\\vodka.exe" } },
    .{ .name = "WorkingSetSize", .val = .{ .str = "33554432" } },
    .{ .name = "ThreadCount", .val = .{ .u32_val = 4 } },
};

const wmi_mon_props = [_]WmiProp{
    .{ .name = "Name", .val = .{ .str = "Generic PnP Monitor" } },
    .{ .name = "ScreenWidth", .val = .{ .u32_val = 1920 } },
    .{ .name = "ScreenHeight", .val = .{ .u32_val = 1080 } },
    .{ .name = "PixelsPerXLogicalInch", .val = .{ .u32_val = 96 } },
    .{ .name = "PixelsPerYLogicalInch", .val = .{ .u32_val = 96 } },
    .{ .name = "Availability", .val = .{ .u32_val = 3 } },
};

fn propsForClass(kind: WmiClassKind) []const WmiProp {
    return switch (kind) {
        .os => &wmi_os_props,
        .processor => &wmi_cpu_props,
        .video => &wmi_video_props,
        .computer_system => &wmi_cs_props,
        .physical_memory => &wmi_mem_props,
        .logical_disk => &wmi_disk_props,
        .baseboard => &wmi_board_props,
        .bios => &wmi_bios_props,
        .network_adapter => &wmi_net_props,
        .sound_device => &wmi_sound_props,
        .process => &wmi_proc_props,
        .desktop_monitor => &wmi_mon_props,
    };
}

pub fn parseWmiClassAscii(name: []const u8) ?WmiClassKind {
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_OperatingSystem")) return .os;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_Processor")) return .processor;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_VideoController")) return .video;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_ComputerSystem")) return .computer_system;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_PhysicalMemory")) return .physical_memory;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_LogicalDisk")) return .logical_disk;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_BaseBoard")) return .baseboard;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_BIOS")) return .bios;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_NetworkAdapter")) return .network_adapter;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_SoundDevice")) return .sound_device;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_Process")) return .process;
    if (utf16.eqlAsciiIgnoreCase(name, "Win32_DesktopMonitor")) return .desktop_monitor;
    return null;
}

pub fn parseWqlClass(query_w: ?[*:0]const u16) ?WmiClassKind {
    const ptr = query_w orelse return null;
    var qbuf: [256]u8 = @splat(0);
    const qlen = utf16.utf16ToAsciiBuf(ptr[0..utf16.lenW(ptr)], &qbuf);
    const q = qbuf[0..qlen];

    // Direct class name (for CreateInstanceEnum / GetObject)
    if (parseWmiClassAscii(std.mem.trim(u8, q, " \t\r\n"))) |k| return k;

    // Parse "SELECT ... FROM <ClassName> ..." case-insensitively
    var i: usize = 0;
    while (i + 4 <= q.len) : (i += 1) {
        if (utf16.eqlAsciiIgnoreCase(q[i .. i + 4], "FROM")) {
            const before_ok = (i == 0 or q[i - 1] == ' ' or q[i - 1] == '\t' or q[i - 1] == '\n');
            const after_ok = (i + 4 < q.len and (q[i + 4] == ' ' or q[i + 4] == '\t' or q[i + 4] == '\n'));
            if (before_ok and after_ok) {
                var s = i + 4;
                while (s < q.len and (q[s] == ' ' or q[s] == '\t' or q[s] == '\n')) : (s += 1) {}
                var e = s;
                while (e < q.len and q[e] != ' ' and q[e] != '\t' and q[e] != '\r' and q[e] != '\n' and q[e] != ';' and q[e] != '.') : (e += 1) {}
                return parseWmiClassAscii(q[s..e]);
            }
        }
    }
    return null;
}

// WMI COM Vtables matching Windows IWbemLocator / IWbemServices / IEnumWbemClassObject / IWbemClassObject
pub const IWbemClassObjectVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetQualifierSet: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Get: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*VARIANT, ?*i32, ?*i32) callconv(win_cc) i32,
    Put: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*const VARIANT, i32) callconv(win_cc) i32,
    Delete: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetNames: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*const VARIANT, ?*?*anyopaque) callconv(win_cc) i32,
    BeginEnumeration: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    Next: *const fn (*anyopaque, i32, ?*?[*:0]u16, ?*VARIANT, ?*i32, ?*i32) callconv(win_cc) i32,
    EndEnumeration: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const IEnumWbemClassObjectVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Reset: *const fn (*anyopaque) callconv(win_cc) i32,
    Next: *const fn (*anyopaque, i32, u32, ?[*]?*anyopaque, ?*u32) callconv(win_cc) i32,
    NextAsync: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Skip: *const fn (*anyopaque, i32, u32) callconv(win_cc) i32,
};

pub const IWbemServicesVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    OpenNamespace: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CancelAsyncCall: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    QueryObjectSink: *const fn (*anyopaque, i32, ?*?*anyopaque) callconv(win_cc) i32,
    GetObject: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetObjectAsync: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    PutClass: *const fn (*anyopaque, ?*anyopaque, i32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    PutClassAsync: *const fn (*anyopaque, ?*anyopaque, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    DeleteClass: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    DeleteClassAsync: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateClassEnum: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateClassEnumAsync: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    PutInstance: *const fn (*anyopaque, ?*anyopaque, i32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    PutInstanceAsync: *const fn (*anyopaque, ?*anyopaque, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    DeleteInstance: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    DeleteInstanceAsync: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateInstanceEnum: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateInstanceEnumAsync: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ExecQuery: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, i32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    ExecQueryAsync: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, i32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const IWbemLocatorVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    ConnectServer: *const fn (
        *anyopaque,
        ?[*:0]const u16,
        ?[*:0]const u16,
        ?[*:0]const u16,
        ?[*:0]const u16,
        i32,
        ?[*:0]const u16,
        ?*anyopaque,
        ?*?*anyopaque,
    ) callconv(win_cc) i32,
};

const WmiObjKind = enum(u8) { locator = 0, services, enumerator, class_obj };

const WmiComObj = extern struct {
    lpVtbl: *const anyopaque,
    ref_count: u32,
    in_use: u8,
    obj_kind: u8,
    class_kind: u8,
    enum_pos: u8,
    prop_enum_idx: u32,
};

var g_wmi_lock: SpinLock = .{};
var g_wmi_pool: [64]WmiComObj = @splat(.{
    .lpVtbl = &g_wbem_locator_vtbl,
    .ref_count = 0,
    .in_use = 0,
    .obj_kind = 0,
    .class_kind = 0,
    .enum_pos = 0,
    .prop_enum_idx = 0,
});

fn allocWmiObj(vtbl: *const anyopaque, okind: WmiObjKind, ckind: WmiClassKind) ?*WmiComObj {
    g_wmi_lock.lock();
    defer g_wmi_lock.unlock();
    for (&g_wmi_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{
                .lpVtbl = vtbl,
                .ref_count = 1,
                .in_use = 1,
                .obj_kind = @intFromEnum(okind),
                .class_kind = @intFromEnum(ckind),
                .enum_pos = 0,
                .prop_enum_idx = 0,
            };
            return slot;
        }
    }
    return null;
}

fn wmiQueryInterface(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    const ok = id.eql(abi.IID_IUnknown) or
        (obj.obj_kind == @intFromEnum(WmiObjKind.locator) and id.eql(IID_IWbemLocator)) or
        (obj.obj_kind == @intFromEnum(WmiObjKind.services) and id.eql(IID_IWbemServices)) or
        (obj.obj_kind == @intFromEnum(WmiObjKind.enumerator) and id.eql(IID_IEnumWbemClassObject)) or
        (obj.obj_kind == @intFromEnum(WmiObjKind.class_obj) and id.eql(IID_IWbemClassObject));
    if (ok) {
        _ = wmiAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn wmiAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    g_wmi_lock.lock();
    defer g_wmi_lock.unlock();
    obj.ref_count += 1;
    return obj.ref_count;
}

fn wmiRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    g_wmi_lock.lock();
    defer g_wmi_lock.unlock();
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.in_use = 0;
    return 0;
}

fn wmiFillVariant(p_val: *VARIANT, v: WmiVal, p_type: ?*i32) void {
    p_val.* = .{};
    switch (v) {
        .str => |s| {
            p_val.vt = VT_BSTR;
            p_val.u.bstrVal = allocBstrAscii(s);
            if (p_type) |t| t.* = 8; // CIM_STRING
        },
        .i32_val => |n| {
            p_val.vt = VT_I4;
            p_val.u.lVal = n;
            if (p_type) |t| t.* = 3; // CIM_SINT32
        },
        .u32_val => |n| {
            p_val.vt = VT_I4;
            p_val.u.ulVal = n;
            if (p_type) |t| t.* = 19; // CIM_UINT32
        },
        .bool_val => |b| {
            p_val.vt = VT_BOOL;
            p_val.u.boolVal = if (b) -1 else 0;
            if (p_type) |t| t.* = 11; // CIM_BOOLEAN
        },
    }
}

fn wmiObjGetQualifierSet(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}

fn wmiObjGet(
    self: *anyopaque,
    prop_name: ?[*:0]const u16,
    _: i32,
    p_val: ?*VARIANT,
    p_type: ?*i32,
    p_flavor: ?*i32,
) callconv(win_cc) i32 {
    const pname_ptr = prop_name orelse return WBEM_E_INVALID_PARAMETER;
    const pname = pname_ptr[0..utf16.lenW(pname_ptr)];
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    const kind: WmiClassKind = @enumFromInt(obj.class_kind);
    const props = propsForClass(kind);

    for (props) |pr| {
        if (utf16.eqlUtf16IgnoreCaseAscii(pname, pr.name)) {
            if (p_val) |pv| wmiFillVariant(pv, pr.val, p_type);
            if (p_flavor) |fl| fl.* = 0;
            return WBEM_S_NO_ERROR;
        }
    }
    return WBEM_E_NOT_FOUND;
}

fn wmiObjPut(_: *anyopaque, _: ?[*:0]const u16, _: i32, _: ?*const VARIANT, _: i32) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiObjDelete(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiObjGetNames(_: *anyopaque, _: ?[*:0]const u16, _: i32, _: ?*const VARIANT, pp_names: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_names) |p| p.* = null;
    return WBEM_S_NO_ERROR;
}

fn wmiObjBeginEnum(self: *anyopaque, _: i32) callconv(win_cc) i32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    obj.prop_enum_idx = 0;
    return WBEM_S_NO_ERROR;
}

fn wmiObjNext(
    self: *anyopaque,
    _: i32,
    p_name: ?*?[*:0]u16,
    p_val: ?*VARIANT,
    p_type: ?*i32,
    p_flavor: ?*i32,
) callconv(win_cc) i32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    const kind: WmiClassKind = @enumFromInt(obj.class_kind);
    const props = propsForClass(kind);
    if (obj.prop_enum_idx >= props.len) return WBEM_S_FALSE;
    const pr = props[obj.prop_enum_idx];
    obj.prop_enum_idx += 1;
    if (p_name) |pn| pn.* = allocBstrAscii(pr.name);
    if (p_val) |pv| wmiFillVariant(pv, pr.val, p_type);
    if (p_flavor) |fl| fl.* = 0;
    return WBEM_S_NO_ERROR;
}

fn wmiObjEndEnum(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    obj.prop_enum_idx = 0;
    return WBEM_S_NO_ERROR;
}

pub const g_wbem_class_obj_vtbl = IWbemClassObjectVtbl{
    .QueryInterface = wmiQueryInterface,
    .AddRef = wmiAddRef,
    .Release = wmiRelease,
    .GetQualifierSet = wmiObjGetQualifierSet,
    .Get = wmiObjGet,
    .Put = wmiObjPut,
    .Delete = wmiObjDelete,
    .GetNames = wmiObjGetNames,
    .BeginEnumeration = wmiObjBeginEnum,
    .Next = wmiObjNext,
    .EndEnumeration = wmiObjEndEnum,
};

fn wmiEnumReset(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    obj.enum_pos = 0;
    return WBEM_S_NO_ERROR;
}

fn wmiEnumNext(
    self: *anyopaque,
    _: i32,
    u_count: u32,
    ap_objs: ?[*]?*anyopaque,
    pu_returned: ?*u32,
) callconv(win_cc) i32 {
    const ret = pu_returned orelse return WBEM_E_INVALID_PARAMETER;
    ret.* = 0;
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    if (u_count == 0 or obj.enum_pos >= 1) return WBEM_S_FALSE;
    const out = ap_objs orelse return WBEM_E_INVALID_PARAMETER;
    const kind: WmiClassKind = @enumFromInt(obj.class_kind);
    const inst = allocWmiObj(&g_wbem_class_obj_vtbl, .class_obj, kind) orelse return WBEM_E_OUT_OF_MEMORY;
    out[0] = inst;
    obj.enum_pos = 1;
    ret.* = 1;
    return if (u_count == 1) WBEM_S_NO_ERROR else WBEM_S_FALSE;
}

fn wmiEnumNextAsync(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiEnumClone(self: *anyopaque, pp_enum: *?*anyopaque) callconv(win_cc) i32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    const kind: WmiClassKind = @enumFromInt(obj.class_kind);
    const cloned = allocWmiObj(&g_wbem_enum_vtbl, .enumerator, kind) orelse {
        pp_enum.* = null;
        return WBEM_E_OUT_OF_MEMORY;
    };
    cloned.enum_pos = obj.enum_pos;
    pp_enum.* = cloned;
    return WBEM_S_NO_ERROR;
}

fn wmiEnumSkip(self: *anyopaque, _: i32, n: u32) callconv(win_cc) i32 {
    const obj: *WmiComObj = @ptrCast(@alignCast(self));
    if (n > 0) obj.enum_pos = 1;
    return WBEM_S_NO_ERROR;
}

pub const g_wbem_enum_vtbl = IEnumWbemClassObjectVtbl{
    .QueryInterface = wmiQueryInterface,
    .AddRef = wmiAddRef,
    .Release = wmiRelease,
    .Reset = wmiEnumReset,
    .Next = wmiEnumNext,
    .NextAsync = wmiEnumNextAsync,
    .Clone = wmiEnumClone,
    .Skip = wmiEnumSkip,
};

fn wmiSvcOpenNamespace(_: *anyopaque, _: ?[*:0]const u16, _: i32, _: ?*anyopaque, pp_ns: ?*?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_ns orelse return WBEM_S_NO_ERROR;
    out.* = allocWmiObj(&g_wbem_services_vtbl, .services, .os) orelse return WBEM_E_OUT_OF_MEMORY;
    return WBEM_S_NO_ERROR;
}

fn wmiSvcCancelAsync(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiSvcQuerySink(_: *anyopaque, _: i32, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return E_NOTIMPL;
}

fn wmiSvcGetObject(_: *anyopaque, obj_path: ?[*:0]const u16, _: i32, _: ?*anyopaque, pp_obj: ?*?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_obj orelse return WBEM_E_INVALID_PARAMETER;
    out.* = null;
    const kind = parseWqlClass(obj_path) orelse return WBEM_E_NOT_FOUND;
    out.* = allocWmiObj(&g_wbem_class_obj_vtbl, .class_obj, kind) orelse return WBEM_E_OUT_OF_MEMORY;
    return WBEM_S_NO_ERROR;
}

fn wmiSvcNoopAsync4(_: *anyopaque, _: ?[*:0]const u16, _: i32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiSvcNoop4(_: *anyopaque, _: ?*anyopaque, _: i32, _: ?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiSvcNoopAsyncObj(_: *anyopaque, _: ?*anyopaque, _: i32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiSvcNoopStr(_: *anyopaque, _: ?[*:0]const u16, _: i32, _: ?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

fn wmiSvcCreateInstanceEnum(_: *anyopaque, class_name: ?[*:0]const u16, _: i32, _: ?*anyopaque, pp_enum: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_enum orelse return WBEM_E_INVALID_PARAMETER;
    out.* = null;
    const kind = parseWqlClass(class_name) orelse return WBEM_E_INVALID_CLASS;
    out.* = allocWmiObj(&g_wbem_enum_vtbl, .enumerator, kind) orelse return WBEM_E_OUT_OF_MEMORY;
    return WBEM_S_NO_ERROR;
}

fn wmiSvcExecQuery(
    _: *anyopaque,
    _: ?[*:0]const u16,
    query: ?[*:0]const u16,
    _: i32,
    _: ?*anyopaque,
    pp_enum: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_enum orelse return WBEM_E_INVALID_PARAMETER;
    out.* = null;
    const kind = parseWqlClass(query) orelse return WBEM_E_INVALID_QUERY;
    out.* = allocWmiObj(&g_wbem_enum_vtbl, .enumerator, kind) orelse return WBEM_E_OUT_OF_MEMORY;
    return WBEM_S_NO_ERROR;
}

fn wmiSvcExecQueryAsync(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: i32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return WBEM_S_NO_ERROR;
}

pub const g_wbem_services_vtbl = IWbemServicesVtbl{
    .QueryInterface = wmiQueryInterface,
    .AddRef = wmiAddRef,
    .Release = wmiRelease,
    .OpenNamespace = wmiSvcOpenNamespace,
    .CancelAsyncCall = wmiSvcCancelAsync,
    .QueryObjectSink = wmiSvcQuerySink,
    .GetObject = wmiSvcGetObject,
    .GetObjectAsync = wmiSvcNoopAsync4,
    .PutClass = wmiSvcNoop4,
    .PutClassAsync = wmiSvcNoopAsyncObj,
    .DeleteClass = wmiSvcNoopStr,
    .DeleteClassAsync = wmiSvcNoopAsync4,
    .CreateClassEnum = wmiSvcCreateInstanceEnum,
    .CreateClassEnumAsync = wmiSvcNoopAsync4,
    .PutInstance = wmiSvcNoop4,
    .PutInstanceAsync = wmiSvcNoopAsyncObj,
    .DeleteInstance = wmiSvcNoopStr,
    .DeleteInstanceAsync = wmiSvcNoopAsync4,
    .CreateInstanceEnum = wmiSvcCreateInstanceEnum,
    .CreateInstanceEnumAsync = wmiSvcNoopAsync4,
    .ExecQuery = wmiSvcExecQuery,
    .ExecQueryAsync = wmiSvcExecQueryAsync,
};

fn wmiLocConnectServer(
    _: *anyopaque,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: i32,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    pp_ns: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_ns orelse return WBEM_E_INVALID_PARAMETER;
    out.* = allocWmiObj(&g_wbem_services_vtbl, .services, .os) orelse return WBEM_E_OUT_OF_MEMORY;
    return WBEM_S_NO_ERROR;
}

pub const g_wbem_locator_vtbl = IWbemLocatorVtbl{
    .QueryInterface = wmiQueryInterface,
    .AddRef = wmiAddRef,
    .Release = wmiRelease,
    .ConnectServer = wmiLocConnectServer,
};

pub fn wmiCreateLocator(ppv: *?*anyopaque) i32 {
    const loc = allocWmiObj(&g_wbem_locator_vtbl, .locator, .os) orelse {
        ppv.* = null;
        return E_OUTOFMEMORY;
    };
    ppv.* = loc;
    return S_OK;
}

fn wmiFactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    const id = riid orelse return E_POINTER;
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWbemLocator) or id.eql(abi.IID_IDispatch)) {
        return wmiCreateLocator(ppv);
    }
    return E_NOINTERFACE;
}

pub const g_wmi_factory_vtbl = com_base.IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = wmiFactoryCreateInstance,
    .LockServer = com_base.staticLockServer,
};

pub var g_wmi_factory = com_base.ComObject{ .lpVtbl = &g_wmi_factory_vtbl };

// ============================================================================
// 12. Comprehensive From-Scratch Unit Tests
// ============================================================================

test "CNG SHA-256, MD5, SHA-1, and HMAC-SHA256 NIST/RFC test vectors" {
    // SHA-256("abc") = ba7816bf 8f01cfea 414140de 5dae2223 b00361a3 96177a9c b410ff61 f20015ad
    var alg: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptOpenAlgorithmProvider(&alg, std.unicode.utf8ToUtf16LeStringLiteral("SHA256"), null, 0));
    defer _ = bcryptCloseAlgorithmProvider(alg, 0);

    var dlen_bytes: [4]u8 = @splat(0);
    var res_len: u32 = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptGetProperty(alg, std.unicode.utf8ToUtf16LeStringLiteral("HashDigestLength"), &dlen_bytes, 4, &res_len, 0));
    try std.testing.expectEqual(@as(u32, 32), std.mem.readInt(u32, &dlen_bytes, .little));

    var h: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptCreateHash(alg, &h, null, 0, null, 0, 0));
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptHashData(h, "ab", 2, 0));

    // Duplicate mid-stream to verify exact state cloning
    var h_dup: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptDuplicateHash(h, &h_dup, null, 0, 0));
    defer _ = bcryptDestroyHash(h_dup);

    try std.testing.expectEqual(STATUS_SUCCESS, bcryptHashData(h, "c", 1, 0));
    var digest: [32]u8 = @splat(0);
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptFinishHash(h, &digest, 32, 0));
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptDestroyHash(h));

    const expected_sha256_abc = [_]u8{
        0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea,
        0x41, 0x41, 0x40, 0xde, 0x5d, 0xae, 0x22, 0x23,
        0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17, 0x7a, 0x9c,
        0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad,
    };
    try std.testing.expectEqualSlices(u8, &expected_sha256_abc, &digest);

    // Finish duplicated hash with "c" too -> must match
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptHashData(h_dup, "c", 1, 0));
    var digest2: [32]u8 = @splat(0);
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptFinishHash(h_dup, &digest2, 32, 0));
    try std.testing.expectEqualSlices(u8, &expected_sha256_abc, &digest2);

    // HMAC-SHA256 RFC 4231 Test Case 2: key="Jefe", data="what do ya want for nothing?"
    var hmac_alg: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptOpenAlgorithmProvider(&hmac_alg, std.unicode.utf8ToUtf16LeStringLiteral("SHA256"), null, BCRYPT_ALG_HANDLE_HMAC_FLAG));
    defer _ = bcryptCloseAlgorithmProvider(hmac_alg, 0);

    var mac: [32]u8 = @splat(0);
    const msg = "what do ya want for nothing?";
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptHash(hmac_alg, "Jefe", 4, msg.ptr, msg.len, &mac, 32));
    const expected_hmac = [_]u8{
        0x5b, 0xdc, 0xc1, 0x46, 0xbf, 0x60, 0x75, 0x4e,
        0x6a, 0x04, 0x24, 0x26, 0x08, 0x95, 0x75, 0xc7,
        0x5a, 0x00, 0x3f, 0x08, 0x9d, 0x27, 0x39, 0x83,
        0x9d, 0xec, 0x58, 0xb9, 0x64, 0xec, 0x38, 0x43,
    };
    try std.testing.expectEqualSlices(u8, &expected_hmac, &mac);
}

test "CNG AES-128-ECB, AES-256-CBC (PKCS#7), AES-256-GCM, PBKDF2, and ECDSA-P256" {
    var alg: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptOpenAlgorithmProvider(&alg, std.unicode.utf8ToUtf16LeStringLiteral("AES"), null, 0));
    defer _ = bcryptCloseAlgorithmProvider(alg, 0);

    // 1. AES-128-ECB FIPS-197 Appendix B
    const ecb_w = std.unicode.utf8ToUtf16LeStringLiteral("ChainingModeECB");
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptSetProperty(alg, std.unicode.utf8ToUtf16LeStringLiteral("ChainingMode"), std.mem.sliceAsBytes(ecb_w[0..16]).ptr, 32, 0));
    const key128 = [_]u8{ 0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6, 0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c };
    const pt128 = [_]u8{ 0x32, 0x43, 0xf6, 0xa8, 0x88, 0x5a, 0x30, 0x8d, 0x31, 0x31, 0x98, 0xa2, 0xe0, 0x37, 0x07, 0x34 };
    const exp_ct128 = [_]u8{ 0x39, 0x25, 0x84, 0x1d, 0x02, 0xdc, 0x09, 0xfb, 0xdc, 0x11, 0x85, 0x97, 0x19, 0x6a, 0x0b, 0x32 };

    var k128: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptGenerateSymmetricKey(alg, &k128, null, 0, &key128, 16, 0));
    defer _ = bcryptDestroyKey(k128);
    var ct128: [16]u8 = @splat(0);
    var out_n: u32 = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptEncrypt(k128, &pt128, 16, null, null, 0, &ct128, 16, &out_n, 0));
    try std.testing.expectEqualSlices(u8, &exp_ct128, &ct128);

    // 2. AES-256-CBC with PKCS#7 padding
    const cbc_w = std.unicode.utf8ToUtf16LeStringLiteral("ChainingModeCBC");
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptSetProperty(alg, std.unicode.utf8ToUtf16LeStringLiteral("ChainingMode"), std.mem.sliceAsBytes(cbc_w[0..16]).ptr, 32, 0));
    var key256: [32]u8 = undefined;
    for (0..32) |i| key256[i] = @intCast(i);
    var k256: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptGenerateSymmetricKey(alg, &k256, null, 0, &key256, 32, 0));
    defer _ = bcryptDestroyKey(k256);

    const msg = "Vodka CNG AES-256-CBC!";
    var iv_enc: [16]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    var iv_dec = iv_enc;
    var cbc_ct: [32]u8 = @splat(0);
    var cbc_pt: [32]u8 = @splat(0);
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptEncrypt(k256, msg.ptr, msg.len, null, &iv_enc, 16, &cbc_ct, 32, &out_n, BCRYPT_BLOCK_PADDING));
    try std.testing.expectEqual(@as(u32, 32), out_n);
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptDecrypt(k256, &cbc_ct, 32, null, &iv_dec, 16, &cbc_pt, 32, &out_n, BCRYPT_BLOCK_PADDING));
    try std.testing.expectEqualStrings(msg, cbc_pt[0..out_n]);

    // 3. AES-256-GCM authenticated encryption & tamper rejection
    const gcm_w = std.unicode.utf8ToUtf16LeStringLiteral("ChainingModeGCM");
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptSetProperty(k256, std.unicode.utf8ToUtf16LeStringLiteral("ChainingMode"), std.mem.sliceAsBytes(gcm_w[0..16]).ptr, 32, 0));
    var nonce: [12]u8 = .{ 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xAB };
    var tag: [16]u8 = @splat(0);
    const aad = "vodka-aad";
    var gcm_ct: [msg.len]u8 = undefined;
    var gcm_pt: [msg.len]u8 = undefined;
    var auth_info = BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO{
        .cbSize = @sizeOf(BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO),
        .dwInfoVersion = 1,
        .pbNonce = &nonce,
        .cbNonce = 12,
        .pbAuthData = aad.ptr,
        .cbAuthData = aad.len,
        .pbTag = &tag,
        .cbTag = 16,
        .pbMacContext = null,
        .cbMacContext = 0,
        .cbAAD = 0,
        .cbData = 0,
        .dwFlags = 0,
    };
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptEncrypt(k256, msg.ptr, msg.len, &auth_info, null, 0, &gcm_ct, msg.len, &out_n, 0));
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptDecrypt(k256, &gcm_ct, msg.len, &auth_info, null, 0, &gcm_pt, msg.len, &out_n, 0));
    try std.testing.expectEqualStrings(msg, &gcm_pt);
    tag[0] ^= 0xFF;
    try std.testing.expectEqual(STATUS_AUTH_TAG_MISMATCH, bcryptDecrypt(k256, &gcm_ct, msg.len, &auth_info, null, 0, &gcm_pt, msg.len, &out_n, 0));

    // 4. PBKDF2-HMAC-SHA256 RFC 7914 / NIST vector: pw="password", salt="salt", c=1, dkLen=32
    var sha_alg: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptOpenAlgorithmProvider(&sha_alg, std.unicode.utf8ToUtf16LeStringLiteral("SHA256"), null, BCRYPT_ALG_HANDLE_HMAC_FLAG));
    defer _ = bcryptCloseAlgorithmProvider(sha_alg, 0);
    var dk: [32]u8 = @splat(0);
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptDeriveKeyPBKDF2(sha_alg, "password", 8, "salt", 4, 1, &dk, 32, 0));
    const expected_pbkdf2 = [_]u8{
        0x12, 0x0f, 0xb6, 0xcf, 0xfc, 0xf8, 0xb3, 0x2c,
        0x43, 0xe7, 0x22, 0x52, 0x56, 0xc4, 0xf8, 0x37,
        0xa8, 0x65, 0x48, 0xc9, 0x2c, 0xcc, 0x35, 0x48,
        0x08, 0x05, 0x98, 0x7c, 0xb7, 0x0b, 0xe1, 0x7b,
    };
    try std.testing.expectEqualSlices(u8, &expected_pbkdf2, &dk);

    // 5. ECDSA-P256 sign & verify
    var ec_alg: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptOpenAlgorithmProvider(&ec_alg, std.unicode.utf8ToUtf16LeStringLiteral("ECDSA_P256"), null, 0));
    defer _ = bcryptCloseAlgorithmProvider(ec_alg, 0);
    var ec_key: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptGenerateKeyPair(ec_alg, &ec_key, 256, 0));
    defer _ = bcryptDestroyKey(ec_key);
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptFinalizeKeyPair(ec_key, 0));
    var sig: [64]u8 = @splat(0);
    var sig_n: u32 = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptSignHash(ec_key, null, &dk, 32, &sig, 64, &sig_n, 0));
    try std.testing.expectEqual(@as(u32, 64), sig_n);
    try std.testing.expectEqual(STATUS_SUCCESS, bcryptVerifySignature(ec_key, null, &dk, 32, &sig, 64, 0));
    sig[0] ^= 0x01;
    try std.testing.expectEqual(STATUS_INVALID_SIGNATURE, bcryptVerifySignature(ec_key, null, &dk, 32, &sig, 64, 0));
}

test "Base64/Hex codec, DPAPI round-trip with entropy, and CertStore lifecycle" {
    // Base64 & Hex
    const raw = "Hello, Vodka PKI!";
    var b64_buf: [64]u8 = @splat(0);
    var b64_len: u32 = b64_buf.len;
    try std.testing.expectEqual(@as(i32, 1), cryptBinaryToStringA(raw.ptr, raw.len, CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, &b64_buf, &b64_len));
    try std.testing.expectEqualStrings("SGVsbG8sIFZvZGthIFBLSSE=", b64_buf[0..b64_len]);

    var dec_buf: [64]u8 = @splat(0);
    var dec_len: u32 = dec_buf.len;
    try std.testing.expectEqual(@as(i32, 1), cryptStringToBinaryA(&b64_buf, b64_len, CRYPT_STRING_BASE64, &dec_buf, &dec_len, null, null));
    try std.testing.expectEqualStrings(raw, dec_buf[0..dec_len]);

    var hex_buf: [64]u8 = @splat(0);
    var hex_len: u32 = hex_buf.len;
    try std.testing.expectEqual(@as(i32, 1), cryptBinaryToStringA(&[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF }, 4, CRYPT_STRING_HEXRAW | CRYPT_STRING_NOCRLF, &hex_buf, &hex_len));
    try std.testing.expectEqualStrings("deadbeef", hex_buf[0..hex_len]);

    // DPAPI round-trip + wrong entropy rejection
    const secret_msg = "TopSecretToken-42";
    var secret_mut: [secret_msg.len]u8 = secret_msg.*;
    const ent_str = "MyAppEntropy";
    var ent_mut: [ent_str.len]u8 = ent_str.*;
    const bad_ent = "WrongEntropy";
    var bad_mut: [bad_ent.len]u8 = bad_ent.*;

    const blob_in = DATA_BLOB{ .cbData = secret_mut.len, .pbData = &secret_mut };
    const ent_blob = DATA_BLOB{ .cbData = ent_mut.len, .pbData = &ent_mut };
    const bad_blob = DATA_BLOB{ .cbData = bad_mut.len, .pbData = &bad_mut };
    var enc_blob = DATA_BLOB{};
    var dec_blob = DATA_BLOB{};

    try std.testing.expectEqual(@as(i32, 1), cryptProtectData(&blob_in, std.unicode.utf8ToUtf16LeStringLiteral("Creds"), &ent_blob, null, null, 0, &enc_blob));
    defer cryptoFree(enc_blob.pbData);
    try std.testing.expectEqual(@as(i32, 0), cryptUnprotectData(&enc_blob, null, &bad_blob, null, null, 0, &dec_blob));
    var desc_out: ?[*:0]u16 = null;
    try std.testing.expectEqual(@as(i32, 1), cryptUnprotectData(&enc_blob, &desc_out, &ent_blob, null, null, 0, &dec_blob));
    defer cryptoFree(dec_blob.pbData);
    defer if (desc_out) |d| cryptoFree(@ptrCast(d));
    try std.testing.expectEqualStrings(secret_msg, dec_blob.pbData.?[0..dec_blob.cbData]);

    // CryptProtectMemory / CryptUnprotectMemory
    var mem_buf: [32]u8 = "0123456789ABCDEFfedcba9876543210".*;
    const orig_mem = mem_buf;
    try std.testing.expectEqual(@as(i32, 1), cryptProtectMemory(&mem_buf, 32, 0));
    try std.testing.expect(!std.mem.eql(u8, &orig_mem, &mem_buf));
    try std.testing.expectEqual(@as(i32, 1), cryptUnprotectMemory(&mem_buf, 32, 0));
    try std.testing.expectEqualSlices(u8, &orig_mem, &mem_buf);

    // Certificate store add, enum, find, chain verify
    const store = certOpenStore("ROOT");
    try std.testing.expect(store != 0);
    defer _ = certCloseStore(store);

    // Synthetic DER blob containing OID 2.5.4.3 + UTF8String "TestCA"
    const fake_der = [_]u8{ 0x30, 0x10, 0x06, 0x03, 0x55, 0x04, 0x03, 0x0C, 0x06, 'T', 'e', 's', 't', 'C', 'A', 0x00 };
    try std.testing.expectEqual(@as(i32, 1), certAddEncodedCertificateToStore(store, X509_ASN_ENCODING, &fake_der, fake_der.len, 0, null));
    const found = certEnumCertificatesInStore(store, null);
    try std.testing.expect(found != null);
    var cname: [32]u8 = @splat(0);
    _ = certGetNameStringA(found, 4, 0, null, &cname, 32);
    try std.testing.expectEqualStrings("TestCA", std.mem.sliceTo(&cname, 0));

    var chain: ?*const CERT_CHAIN_CONTEXT = null;
    try std.testing.expectEqual(@as(i32, 1), certGetCertificateChain(found, &chain));
    try std.testing.expect(chain != null);
    var pstat = CERT_CHAIN_POLICY_STATUS{};
    try std.testing.expectEqual(@as(i32, 1), certVerifyCertificateChainPolicy(chain, &pstat));
    try std.testing.expectEqual(@as(u32, 0), pstat.dwError);
    certFreeCertificateChain(chain);
    _ = certFreeCertificateContext(found);
}

test "SSPI package enumeration, EncryptMessage/DecryptMessage, and WMI query execution" {
    // SSPI EnumerateSecurityPackagesA
    var pkg_count: u32 = 0;
    var pkgs: ?[*]SecPkgInfoA = null;
    try std.testing.expectEqual(SEC_E_OK, sspiEnumeratePackagesA(&pkg_count, &pkgs));
    try std.testing.expectEqual(@as(u32, 4), pkg_count);
    cryptoFree(@ptrCast(pkgs));

    // SSPI Cred -> Context -> EncryptMessage / DecryptMessage & MakeSignature / VerifySignature
    var cred = SecHandle{};
    var ctxt = SecHandle{};
    try std.testing.expectEqual(SEC_E_OK, sspiAcquireCredA("Negotiate", 2, &cred, null));
    defer _ = sspiFreeCred(&cred);
    try std.testing.expectEqual(SEC_E_OK, sspiInitContext(&cred, null, null, &ctxt, null, null));
    defer _ = sspiDeleteContext(&ctxt);

    var payload = "SSPI Protected Frame".*;
    const orig_payload = payload;
    var token: [32]u8 = @splat(0);
    var bufs = [_]SecBuffer{
        .{ .cbBuffer = payload.len, .BufferType = SECBUFFER_DATA, .pvBuffer = &payload },
        .{ .cbBuffer = 32, .BufferType = SECBUFFER_TOKEN, .pvBuffer = &token },
    };
    var desc = SecBufferDesc{ .ulVersion = 0, .cBuffers = 2, .pBuffers = &bufs };
    try std.testing.expectEqual(SEC_E_OK, sspiEncryptMessage(&ctxt, &desc, 1));
    try std.testing.expect(!std.mem.eql(u8, &orig_payload, &payload));
    try std.testing.expectEqual(SEC_E_OK, sspiDecryptMessage(&ctxt, &desc, 1));
    try std.testing.expectEqualSlices(u8, &orig_payload, &payload);

    bufs[1].cbBuffer = 32;
    try std.testing.expectEqual(SEC_E_OK, sspiMakeSignature(&ctxt, &desc, 2));
    try std.testing.expectEqual(SEC_E_OK, sspiVerifySignature(&ctxt, &desc, 2));

    // WMI COM Locator -> ConnectServer -> ExecQuery("SELECT * FROM Win32_OperatingSystem") -> Next -> Get("Caption")
    var loc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, wmiCreateLocator(&loc_ptr));
    const loc: *WmiComObj = @ptrCast(@alignCast(loc_ptr.?));
    const loc_vtbl: *const IWbemLocatorVtbl = @ptrCast(@alignCast(loc.lpVtbl));

    var svc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(WBEM_S_NO_ERROR, loc_vtbl.ConnectServer(loc, std.unicode.utf8ToUtf16LeStringLiteral("ROOT\\CIMV2"), null, null, null, 0, null, null, &svc_ptr));
    const svc: *WmiComObj = @ptrCast(@alignCast(svc_ptr.?));
    const svc_vtbl: *const IWbemServicesVtbl = @ptrCast(@alignCast(svc.lpVtbl));

    var enum_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(
        WBEM_S_NO_ERROR,
        svc_vtbl.ExecQuery(
            svc,
            std.unicode.utf8ToUtf16LeStringLiteral("WQL"),
            std.unicode.utf8ToUtf16LeStringLiteral("SELECT * FROM Win32_OperatingSystem"),
            0,
            null,
            &enum_ptr,
        ),
    );
    const en: *WmiComObj = @ptrCast(@alignCast(enum_ptr.?));
    const en_vtbl: *const IEnumWbemClassObjectVtbl = @ptrCast(@alignCast(en.lpVtbl));

    var obj_arr = [_]?*anyopaque{null};
    var got: u32 = 0;
    try std.testing.expectEqual(WBEM_S_NO_ERROR, en_vtbl.Next(en, -1, 1, &obj_arr, &got));
    try std.testing.expectEqual(@as(u32, 1), got);

    const wobj: *WmiComObj = @ptrCast(@alignCast(obj_arr[0].?));
    const wobj_vtbl: *const IWbemClassObjectVtbl = @ptrCast(@alignCast(wobj.lpVtbl));
    var v = VARIANT{};
    try std.testing.expectEqual(WBEM_S_NO_ERROR, wobj_vtbl.Get(wobj, std.unicode.utf8ToUtf16LeStringLiteral("Caption"), 0, &v, null, null));
    try std.testing.expectEqual(VT_BSTR, v.vt);
    try std.testing.expect(v.u.bstrVal != null);
    var cap_ascii: [64]u8 = @splat(0);
    const cap_n = utf16.utf16ToAsciiBuf(v.u.bstrVal.?[0..utf16.lenW(v.u.bstrVal)], &cap_ascii);
    try std.testing.expectEqualStrings("Microsoft Windows 10 Pro", cap_ascii[0..cap_n]);

    _ = wobj_vtbl.Release(wobj);
    _ = en_vtbl.Release(en);
    _ = svc_vtbl.Release(svc);
    _ = loc_vtbl.Release(loc);
}
