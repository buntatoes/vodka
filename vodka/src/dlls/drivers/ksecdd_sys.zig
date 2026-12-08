// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows Kernel Security Support Provider driver (ksecdd.sys).
// Provides SystemPrng, SSPI credential/context lifecycle, HMAC-SHA256 message
// signing & verification, ChaCha20+MAC message sealing, well-known SID lookup,
// kernel BCrypt helpers, and LSA logon process registration.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// SSPI / Security ABI Structures
// ---------------------------------------------------------------------------
pub const SecHandle = extern struct {
    dw_lower: usize = 0,
    dw_upper: usize = 0,
};

pub const SecBuffer = extern struct {
    cb_buffer: u32 = 0,
    buffer_type: u32 = 0, // 1=DATA, 2=TOKEN, 7=STREAM_HEADER, 6=STREAM_TRAILER
    pv_buffer: ?[*]u8 = null,
};

pub const SecBufferDesc = extern struct {
    ul_version: u32 = 0,
    c_buffers: u32 = 0,
    p_buffers: ?[*]SecBuffer = null,
};

pub const SecPkgContext_Sizes = extern struct {
    cb_max_token: u32 = 1024,
    cb_max_signature: u32 = 32,
    cb_block_size: u32 = 16,
    cb_security_trailer: u32 = 32,
};

const MAX_CREDS: usize = 16;
const MAX_CTXS: usize = 16;
const MAX_HASHES: usize = 32;
const MAX_LSA: usize = 8;

const CredSlot = struct {
    in_use: bool = false,
    use_flags: u32 = 0,
    pkg_name_len: usize = 0,
    pkg_name: [32]u16 = @splat(0),
};

const SecCtxSlot = struct {
    in_use: bool = false,
    established: bool = false,
    session_key: [32]u8 = @splat(0),
    seq_no: u32 = 0,
};

const HashSlot = struct {
    in_use: bool = false,
    is_sha512: bool = false,
    sha256: std.crypto.hash.sha2.Sha256 = std.crypto.hash.sha2.Sha256.init(.{}),
    sha512: std.crypto.hash.sha2.Sha512 = std.crypto.hash.sha2.Sha512.init(.{}),
};

var g_lock: drv.SpinLock = .{};
var g_creds: [MAX_CREDS]CredSlot = @splat(.{});
var g_ctxs: [MAX_CTXS]SecCtxSlot = @splat(.{});
var g_hashes: [MAX_HASHES]HashSlot = @splat(.{});
var g_lsa_active: [MAX_LSA]bool = @splat(false);

var g_prng_key: [32]u8 = .{
    0x4B, 0x53, 0x45, 0x43, 0x44, 0x44, 0x5F, 0x56,
    0x4F, 0x44, 0x4B, 0x41, 0x32, 0x30, 0x32, 0x36,
    0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
    0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x01,
};
var g_prng_nonce: [12]u8 = .{ 0xFE, 0xDC, 0xBA, 0x98, 0x76, 0x54, 0x32, 0x10, 0x01, 0x02, 0x03, 0x04 };
var g_prng_ctr: u32 = 1;

fn fillPrngLocked(dst: []u8) void {
    var zeros: [64]u8 = @splat(0);
    var off: usize = 0;
    while (off < dst.len) {
        const n: usize = @min(dst.len - off, zeros.len);
        std.crypto.stream.chacha.ChaCha20IETF.xor(dst[off .. off + n], zeros[0..n], g_prng_ctr, g_prng_key, g_prng_nonce);
        g_prng_ctr +%= 1;
        off += n;
    }
}

fn findCtx(h: ?*const SecHandle) ?*SecCtxSlot {
    const ph = h orelse return null;
    if (ph.dw_lower < 0x53430001) return null;
    const idx = ph.dw_lower - 0x53430001;
    if (idx >= MAX_CTXS or !g_ctxs[idx].in_use) return null;
    return &g_ctxs[idx];
}

// Well-known binary SIDs (little-endian subauthorities)
const SID_EVERYONE = [_]u8{ 1, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0 }; // S-1-1-0
const SID_LOCAL_SYSTEM = [_]u8{ 1, 1, 0, 0, 0, 0, 0, 5, 18, 0, 0, 0 }; // S-1-5-18
const SID_ADMINS = [_]u8{ 1, 2, 0, 0, 0, 0, 0, 5, 32, 0, 0, 0, 0x20, 0x02, 0, 0 }; // S-1-5-32-544

// ---------------------------------------------------------------------------
// Exported KSecDD API (28 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn SystemPrng(random_data: ?[*]u8, random_data_length: usize) callconv(win_cc) u8 {
    const dst = random_data orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    fillPrngLocked(dst[0..random_data_length]);
    return 1;
}

pub export fn AcquireCredentialsHandleW(
    _: ?*const drv.UNICODE_STRING,
    psz_package: ?*const drv.UNICODE_STRING,
    f_credential_use: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    ph_credential: ?*SecHandle,
    pts_expiry: ?*i64,
) callconv(win_cc) i32 {
    const out = ph_credential orelse return drv.SEC_E_INVALID_HANDLE;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_creds, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .use_flags = f_credential_use };
            if (psz_package) |pkg| {
                const u = pkg.units();
                const n: usize = @min(u.len, slot.pkg_name.len);
                for (0..n) |i| slot.pkg_name[i] = u[i];
                slot.pkg_name_len = n;
            }
            out.* = .{ .dw_lower = 0x534B0001 + idx, .dw_upper = 0x4B534543 };
            if (pts_expiry) |exp| exp.* = 0x7FFF_FFFF_FFFF_FFFF;
            return drv.SEC_E_OK;
        }
    }
    return drv.SEC_E_INSUFFICIENT_MEMORY;
}

pub export fn FreeCredentialsHandle(ph_credential: ?*SecHandle) callconv(win_cc) i32 {
    const h = ph_credential orelse return drv.SEC_E_INVALID_HANDLE;
    if (h.dw_lower < 0x534B0001) return drv.SEC_E_INVALID_HANDLE;
    const idx = h.dw_lower - 0x534B0001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx >= MAX_CREDS or !g_creds[idx].in_use) return drv.SEC_E_INVALID_HANDLE;
    g_creds[idx].in_use = false;
    h.* = .{};
    return drv.SEC_E_OK;
}

pub export fn InitializeSecurityContextW(
    _: ?*SecHandle,
    ph_context: ?*SecHandle,
    _: ?*const drv.UNICODE_STRING,
    f_context_req: u32,
    _: u32,
    _: u32,
    _: ?*SecBufferDesc,
    _: u32,
    ph_new_context: ?*SecHandle,
    p_output: ?*SecBufferDesc,
    pf_context_attr: ?*u32,
    pts_expiry: ?*i64,
) callconv(win_cc) i32 {
    const out_h = ph_new_context orelse ph_context orelse return drv.SEC_E_INVALID_HANDLE;
    g_lock.lock();
    defer g_lock.unlock();

    var slot: ?*SecCtxSlot = findCtx(ph_context);
    var handle_val: usize = if (ph_context) |c| c.dw_lower else 0;
    if (slot == null) {
        for (&g_ctxs, 0..) |*s, idx| {
            if (!s.in_use) {
                s.* = .{ .in_use = true, .established = true, .seq_no = 1 };
                fillPrngLocked(&s.session_key);
                slot = s;
                handle_val = 0x53430001 + idx;
                break;
            }
        }
    }
    const ctx = slot orelse return drv.SEC_E_INSUFFICIENT_MEMORY;
    ctx.established = true;
    out_h.* = .{ .dw_lower = handle_val, .dw_upper = 0x53535049 };
    if (pf_context_attr) |attr| attr.* = f_context_req;
    if (pts_expiry) |exp| exp.* = 0x7FFF_FFFF_FFFF_FFFF;

    if (p_output) |desc| {
        if (desc.p_buffers) |bufs| {
            for (0..desc.c_buffers) |i| {
                if (bufs[i].buffer_type == 2 and bufs[i].pv_buffer != null and bufs[i].cb_buffer >= 8) {
                    const tok = "VDKTOK01";
                    @memcpy(bufs[i].pv_buffer.?[0..8], tok);
                    bufs[i].cb_buffer = 8;
                }
            }
        }
    }
    return drv.SEC_E_OK;
}

pub export fn AcceptSecurityContext(
    ph_credential: ?*SecHandle,
    ph_context: ?*SecHandle,
    p_input: ?*SecBufferDesc,
    f_context_req: u32,
    target_data_rep: u32,
    ph_new_context: ?*SecHandle,
    p_output: ?*SecBufferDesc,
    pf_context_attr: ?*u32,
    pts_expiry: ?*i64,
) callconv(win_cc) i32 {
    return InitializeSecurityContextW(
        ph_credential,
        ph_context,
        null,
        f_context_req,
        0,
        target_data_rep,
        p_input,
        0,
        ph_new_context,
        p_output,
        pf_context_attr,
        pts_expiry,
    );
}

pub export fn CompleteAuthToken(ph_context: ?*SecHandle, _: ?*SecBufferDesc) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    _ = findCtx(ph_context) orelse return drv.SEC_E_INVALID_HANDLE;
    return drv.SEC_E_OK;
}

pub export fn DeleteSecurityContext(ph_context: ?*SecHandle) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const ctx = findCtx(ph_context) orelse return drv.SEC_E_INVALID_HANDLE;
    std.crypto.secureZero(u8, &ctx.session_key);
    ctx.* = .{};
    if (ph_context) |h| h.* = .{};
    return drv.SEC_E_OK;
}

pub export fn QueryContextAttributesW(
    ph_context: ?*SecHandle,
    ul_attribute: u32,
    p_buffer: ?*anyopaque,
) callconv(win_cc) i32 {
    const dst = p_buffer orelse return drv.SEC_E_BUFFER_TOO_SMALL;
    g_lock.lock();
    defer g_lock.unlock();
    _ = findCtx(ph_context) orelse return drv.SEC_E_INVALID_HANDLE;
    // SECPKG_ATTR_SIZES == 0
    if (ul_attribute == 0) {
        const sizes: *SecPkgContext_Sizes = @ptrCast(@alignCast(dst));
        sizes.* = .{};
        return drv.SEC_E_OK;
    }
    return drv.SEC_E_UNSUPPORTED_FUNCTION;
}

pub export fn MakeSignature(
    ph_context: ?*SecHandle,
    _: u32,
    p_message: ?*SecBufferDesc,
    message_seq_no: u32,
) callconv(win_cc) i32 {
    const desc = p_message orelse return drv.SEC_E_INVALID_TOKEN;
    const bufs = desc.p_buffers orelse return drv.SEC_E_INVALID_TOKEN;
    g_lock.lock();
    defer g_lock.unlock();
    const ctx = findCtx(ph_context) orelse return drv.SEC_E_INVALID_HANDLE;

    var mac = std.crypto.auth.hmac.sha2.HmacSha256.init(&ctx.session_key);
    var seq_le: [4]u8 = undefined;
    std.mem.writeInt(u32, &seq_le, message_seq_no, .little);
    mac.update(&seq_le);

    var tok_buf: ?*SecBuffer = null;
    for (0..desc.c_buffers) |i| {
        if (bufs[i].buffer_type == 1) {
            if (bufs[i].pv_buffer) |p| mac.update(p[0..bufs[i].cb_buffer]);
        } else if (bufs[i].buffer_type == 2) {
            tok_buf = &bufs[i];
        }
    }
    const tb = tok_buf orelse return drv.SEC_E_INVALID_TOKEN;
    if (tb.pv_buffer == null or tb.cb_buffer < 32) return drv.SEC_E_BUFFER_TOO_SMALL;
    var tag: [32]u8 = undefined;
    mac.final(&tag);
    @memcpy(tb.pv_buffer.?[0..32], &tag);
    tb.cb_buffer = 32;
    return drv.SEC_E_OK;
}

pub export fn VerifySignature(
    ph_context: ?*SecHandle,
    p_message: ?*SecBufferDesc,
    message_seq_no: u32,
    pf_qop: ?*u32,
) callconv(win_cc) i32 {
    const desc = p_message orelse return drv.SEC_E_INVALID_TOKEN;
    const bufs = desc.p_buffers orelse return drv.SEC_E_INVALID_TOKEN;
    g_lock.lock();
    defer g_lock.unlock();
    const ctx = findCtx(ph_context) orelse return drv.SEC_E_INVALID_HANDLE;

    var mac = std.crypto.auth.hmac.sha2.HmacSha256.init(&ctx.session_key);
    var seq_le: [4]u8 = undefined;
    std.mem.writeInt(u32, &seq_le, message_seq_no, .little);
    mac.update(&seq_le);

    var tok_buf: ?*SecBuffer = null;
    for (0..desc.c_buffers) |i| {
        if (bufs[i].buffer_type == 1) {
            if (bufs[i].pv_buffer) |p| mac.update(p[0..bufs[i].cb_buffer]);
        } else if (bufs[i].buffer_type == 2) {
            tok_buf = &bufs[i];
        }
    }
    const tb = tok_buf orelse return drv.SEC_E_INVALID_TOKEN;
    if (tb.pv_buffer == null or tb.cb_buffer < 32) return drv.SEC_E_INVALID_TOKEN;
    var expected: [32]u8 = undefined;
    mac.final(&expected);
    if (!std.crypto.timing_safe.eql([32]u8, expected, tb.pv_buffer.?[0..32].*)) {
        return drv.SEC_E_MESSAGE_ALTERED;
    }
    if (pf_qop) |q| q.* = 0;
    return drv.SEC_E_OK;
}

pub export fn EncryptMessage(
    ph_context: ?*SecHandle,
    f_qop: u32,
    p_message: ?*SecBufferDesc,
    message_seq_no: u32,
) callconv(win_cc) i32 {
    const desc = p_message orelse return drv.SEC_E_INVALID_TOKEN;
    const bufs = desc.p_buffers orelse return drv.SEC_E_INVALID_TOKEN;
    g_lock.lock();
    const ctx = findCtx(ph_context) orelse {
        g_lock.unlock();
        return drv.SEC_E_INVALID_HANDLE;
    };
    const skey = ctx.session_key;
    g_lock.unlock();

    var nonce: [12]u8 = @splat(0);
    std.mem.writeInt(u32, nonce[0..4], message_seq_no, .little);
    for (0..desc.c_buffers) |i| {
        if (bufs[i].buffer_type == 1) {
            if (bufs[i].pv_buffer) |p| {
                const slice = p[0..bufs[i].cb_buffer];
                std.crypto.stream.chacha.ChaCha20IETF.xor(slice, slice, 1, skey, nonce);
            }
        }
    }
    return MakeSignature(ph_context, f_qop, p_message, message_seq_no);
}

pub export fn DecryptMessage(
    ph_context: ?*SecHandle,
    p_message: ?*SecBufferDesc,
    message_seq_no: u32,
    pf_qop: ?*u32,
) callconv(win_cc) i32 {
    const ver = VerifySignature(ph_context, p_message, message_seq_no, pf_qop);
    if (ver != drv.SEC_E_OK) return ver;
    const desc = p_message orelse return drv.SEC_E_INVALID_TOKEN;
    const bufs = desc.p_buffers orelse return drv.SEC_E_INVALID_TOKEN;

    g_lock.lock();
    const ctx = findCtx(ph_context) orelse {
        g_lock.unlock();
        return drv.SEC_E_INVALID_HANDLE;
    };
    const skey = ctx.session_key;
    g_lock.unlock();

    var nonce: [12]u8 = @splat(0);
    std.mem.writeInt(u32, nonce[0..4], message_seq_no, .little);
    for (0..desc.c_buffers) |i| {
        if (bufs[i].buffer_type == 1) {
            if (bufs[i].pv_buffer) |p| {
                const slice = p[0..bufs[i].cb_buffer];
                std.crypto.stream.chacha.ChaCha20IETF.xor(slice, slice, 1, skey, nonce);
            }
        }
    }
    return drv.SEC_E_OK;
}

pub export fn SecLookupWellKnownSid(
    sid_type: u32,
    sid_out: ?[*]u8,
    sid_buffer_size: u32,
    sid_size: ?*u32,
) callconv(win_cc) i32 {
    // 1=WinWorldSid (Everyone), 22=WinLocalSystemSid, 26=WinBuiltinAdministratorsSid
    const src: []const u8 = switch (sid_type) {
        1 => &SID_EVERYONE,
        22 => &SID_LOCAL_SYSTEM,
        26 => &SID_ADMINS,
        else => return drv.STATUS_NOT_FOUND,
    };
    if (sid_size) |sz| sz.* = @intCast(src.len);
    const dst = sid_out orelse return drv.STATUS_BUFFER_TOO_SMALL;
    if (sid_buffer_size < src.len) return drv.STATUS_BUFFER_TOO_SMALL;
    @memcpy(dst[0..src.len], src);
    return drv.STATUS_SUCCESS;
}

pub export fn SecLookupAccountSid(
    sid: ?[*]const u8,
    name_size: ?*u32,
    name_buffer: ?*drv.UNICODE_STRING,
    domain_size: ?*u32,
    domain_buffer: ?*drv.UNICODE_STRING,
    name_use: ?*u32,
) callconv(win_cc) i32 {
    const sp = sid orelse return drv.STATUS_INVALID_PARAMETER;
    var acct: []const u8 = "User";
    var dom: []const u8 = "NT AUTHORITY";
    if (std.mem.eql(u8, sp[0..SID_LOCAL_SYSTEM.len], &SID_LOCAL_SYSTEM)) {
        acct = "SYSTEM";
    } else if (std.mem.eql(u8, sp[0..SID_EVERYONE.len], &SID_EVERYONE)) {
        acct = "Everyone";
        dom = "";
    }
    if (name_size) |ns| ns.* = @intCast((acct.len + 1) * 2);
    if (domain_size) |ds| ds.* = @intCast((dom.len + 1) * 2);
    if (name_use) |nu| nu.* = 5; // SidTypeWellKnownGroup
    if (name_buffer) |nb| {
        if (nb.buffer) |b| {
            const cap = nb.maximum_length / 2;
            const n = utf16.asciiToUtf16Buf(acct, b[0..cap]);
            nb.length = @intCast(n * 2);
        }
    }
    if (domain_buffer) |db| {
        if (db.buffer) |b| {
            const cap = db.maximum_length / 2;
            const n = utf16.asciiToUtf16Buf(dom, b[0..cap]);
            db.length = @intCast(n * 2);
        }
    }
    return drv.STATUS_SUCCESS;
}

pub export fn SecLookupAccountName(
    name: ?*const drv.UNICODE_STRING,
    sid_size: ?*u32,
    sid_out: ?[*]u8,
    name_use: ?*u32,
    _: ?*u32,
    _: ?*drv.UNICODE_STRING,
) callconv(win_cc) i32 {
    const nm = name orelse return drv.STATUS_INVALID_PARAMETER;
    var sid_type: u32 = 1;
    if (nm.eqlAsciiIgnoreCase("SYSTEM") or nm.eqlAsciiIgnoreCase("NT AUTHORITY\\SYSTEM")) {
        sid_type = 22;
    } else if (nm.eqlAsciiIgnoreCase("Administrators")) {
        sid_type = 26;
    }
    if (name_use) |nu| nu.* = 5;
    const cap: u32 = if (sid_size) |sz| sz.* else 0;
    return SecLookupWellKnownSid(sid_type, sid_out, cap, sid_size);
}

// Kernel BCrypt subset re-exposed by ksecdd.sys
pub export fn BCryptOpenAlgorithmProvider(
    ph_algorithm: ?*?*anyopaque,
    psz_alg_id: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
) callconv(win_cc) i32 {
    const out = ph_algorithm orelse return drv.STATUS_INVALID_PARAMETER;
    const p = psz_alg_id orelse return drv.STATUS_INVALID_PARAMETER;
    const s = p[0..utf16.lenW(p)];
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "SHA256")) {
        out.* = @ptrFromInt(0x4B420001);
        return drv.STATUS_SUCCESS;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "SHA512")) {
        out.* = @ptrFromInt(0x4B420002);
        return drv.STATUS_SUCCESS;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(s, "RNG")) {
        out.* = @ptrFromInt(0x4B420003);
        return drv.STATUS_SUCCESS;
    }
    return drv.STATUS_NOT_FOUND;
}

pub export fn BCryptCloseAlgorithmProvider(_: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptCreateHash(
    h_algorithm: ?*anyopaque,
    ph_hash: ?*?*anyopaque,
    _: ?[*]u8,
    _: u32,
    _: ?[*]const u8,
    _: u32,
    _: u32,
) callconv(win_cc) i32 {
    const out = ph_hash orelse return drv.STATUS_INVALID_PARAMETER;
    const alg_id = @intFromPtr(h_algorithm orelse return drv.STATUS_INVALID_HANDLE);
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_hashes, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .is_sha512 = (alg_id == 0x4B420002) };
            out.* = @ptrFromInt(0x4B480001 + idx);
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_NO_MEMORY;
}

pub export fn BCryptHashData(h_hash: ?*anyopaque, pb_input: ?[*]const u8, cb_input: u32, _: u32) callconv(win_cc) i32 {
    if (cb_input == 0) return drv.STATUS_SUCCESS;
    const inp = pb_input orelse return drv.STATUS_INVALID_PARAMETER;
    const raw = @intFromPtr(h_hash orelse return drv.STATUS_INVALID_HANDLE);
    if (raw < 0x4B480001) return drv.STATUS_INVALID_HANDLE;
    const idx = raw - 0x4B480001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx >= MAX_HASHES or !g_hashes[idx].in_use) return drv.STATUS_INVALID_HANDLE;
    if (g_hashes[idx].is_sha512) {
        g_hashes[idx].sha512.update(inp[0..cb_input]);
    } else {
        g_hashes[idx].sha256.update(inp[0..cb_input]);
    }
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptFinishHash(h_hash: ?*anyopaque, pb_output: ?[*]u8, cb_output: u32, _: u32) callconv(win_cc) i32 {
    const out = pb_output orelse return drv.STATUS_INVALID_PARAMETER;
    const raw = @intFromPtr(h_hash orelse return drv.STATUS_INVALID_HANDLE);
    if (raw < 0x4B480001) return drv.STATUS_INVALID_HANDLE;
    const idx = raw - 0x4B480001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx >= MAX_HASHES or !g_hashes[idx].in_use) return drv.STATUS_INVALID_HANDLE;
    if (g_hashes[idx].is_sha512) {
        if (cb_output < 64) return drv.STATUS_BUFFER_TOO_SMALL;
        g_hashes[idx].sha512.final(out[0..64]);
    } else {
        if (cb_output < 32) return drv.STATUS_BUFFER_TOO_SMALL;
        g_hashes[idx].sha256.final(out[0..32]);
    }
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptDestroyHash(h_hash: ?*anyopaque) callconv(win_cc) i32 {
    const raw = @intFromPtr(h_hash orelse return drv.STATUS_INVALID_HANDLE);
    if (raw < 0x4B480001) return drv.STATUS_INVALID_HANDLE;
    const idx = raw - 0x4B480001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx >= MAX_HASHES or !g_hashes[idx].in_use) return drv.STATUS_INVALID_HANDLE;
    g_hashes[idx].in_use = false;
    return drv.STATUS_SUCCESS;
}

pub export fn BCryptGenRandom(_: ?*anyopaque, pb_buffer: ?[*]u8, cb_buffer: u32, _: u32) callconv(win_cc) i32 {
    return if (SystemPrng(pb_buffer, cb_buffer) != 0) drv.STATUS_SUCCESS else drv.STATUS_INVALID_PARAMETER;
}

pub export fn LsaRegisterLogonProcess(
    _: ?*const drv.ANSI_STRING,
    lsa_handle: ?*?*anyopaque,
    security_mode: ?*u32,
) callconv(win_cc) i32 {
    const out = lsa_handle orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_lsa_active, 0..) |*slot, idx| {
        if (!slot.*) {
            slot.* = true;
            out.* = @ptrFromInt(0x4C530001 + idx);
            if (security_mode) |sm| sm.* = 0;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn LsaCallAuthenticationPackage(
    lsa_handle: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    _: u32,
    protocol_return_buffer: ?*?*anyopaque,
    return_buffer_length: ?*u32,
    protocol_status: ?*i32,
) callconv(win_cc) i32 {
    const raw = @intFromPtr(lsa_handle orelse return drv.STATUS_INVALID_HANDLE);
    if (raw < 0x4C530001 or raw - 0x4C530001 >= MAX_LSA) return drv.STATUS_INVALID_HANDLE;
    if (protocol_return_buffer) |rb| rb.* = null;
    if (return_buffer_length) |rl| rl.* = 0;
    if (protocol_status) |ps| ps.* = drv.STATUS_SUCCESS;
    return drv.STATUS_SUCCESS;
}

pub export fn LsaDeregisterLogonProcess(lsa_handle: ?*anyopaque) callconv(win_cc) i32 {
    const raw = @intFromPtr(lsa_handle orelse return drv.STATUS_INVALID_HANDLE);
    if (raw < 0x4C530001) return drv.STATUS_INVALID_HANDLE;
    const idx = raw - 0x4C530001;
    g_lock.lock();
    defer g_lock.unlock();
    if (idx >= MAX_LSA or !g_lsa_active[idx]) return drv.STATUS_INVALID_HANDLE;
    g_lsa_active[idx] = false;
    return drv.STATUS_SUCCESS;
}

pub export fn MapSecurityError(sec_status: i32) callconv(win_cc) u32 {
    return switch (sec_status) {
        drv.SEC_E_OK => abi.ERROR_SUCCESS,
        drv.SEC_E_INSUFFICIENT_MEMORY => abi.ERROR_NOT_ENOUGH_MEMORY,
        drv.SEC_E_INVALID_HANDLE => abi.ERROR_INVALID_HANDLE,
        drv.SEC_E_UNSUPPORTED_FUNCTION => abi.ERROR_NOT_SUPPORTED,
        drv.SEC_E_BUFFER_TOO_SMALL => abi.ERROR_INSUFFICIENT_BUFFER,
        drv.SEC_E_NO_CREDENTIALS => abi.ERROR_ACCESS_DENIED,
        else => abi.ERROR_INVALID_PARAMETER,
    };
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "ksecdd SSPI encrypt/decrypt, well-known SID lookup, and SystemPrng" {
    var rnd: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 1), SystemPrng(&rnd, 16));

    var cred: SecHandle = .{};
    try std.testing.expectEqual(drv.SEC_E_OK, AcquireCredentialsHandleW(null, null, 3, null, null, null, null, &cred, null));
    defer _ = FreeCredentialsHandle(&cred);

    var ctx: SecHandle = .{};
    try std.testing.expectEqual(drv.SEC_E_OK, InitializeSecurityContextW(&cred, null, null, 0, 0, 0, null, 0, &ctx, null, null, null));
    defer _ = DeleteSecurityContext(&ctx);

    var msg = "By order of Shelby Ltd".*;
    var sig: [32]u8 = @splat(0);
    var bufs = [_]SecBuffer{
        .{ .cb_buffer = msg.len, .buffer_type = 1, .pv_buffer = &msg },
        .{ .cb_buffer = 32, .buffer_type = 2, .pv_buffer = &sig },
    };
    var desc = SecBufferDesc{ .ul_version = 0, .c_buffers = 2, .p_buffers = &bufs };

    try std.testing.expectEqual(drv.SEC_E_OK, EncryptMessage(&ctx, 0, &desc, 7));
    try std.testing.expect(!std.mem.eql(u8, &msg, "By order of Shelby Ltd"));
    var qop: u32 = 99;
    try std.testing.expectEqual(drv.SEC_E_OK, DecryptMessage(&ctx, &desc, 7, &qop));
    try std.testing.expectEqualStrings("By order of Shelby Ltd", &msg);

    // Well-known SID lookup for LocalSystem (22)
    var sid_buf: [32]u8 = @splat(0);
    var sid_len: u32 = 32;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, SecLookupWellKnownSid(22, &sid_buf, 32, &sid_len));
    try std.testing.expectEqual(@as(u32, 12), sid_len);
    try std.testing.expectEqual(abi.ERROR_ACCESS_DENIED, MapSecurityError(drv.SEC_E_NO_CREDENTIALS));
}
