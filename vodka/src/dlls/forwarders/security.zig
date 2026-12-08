// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE security.dll — SSPI Security Support Provider Interface.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const SEC_E_OK: i32 = 0;
pub const SEC_I_CONTINUE_NEEDED: i32 = 0x00090312;
pub const SEC_E_INSUFFICIENT_MEMORY: i32 = @bitCast(@as(u32, 0x80090300));
pub const SEC_E_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0x80090301));
pub const SEC_E_UNSUPPORTED_FUNCTION: i32 = @bitCast(@as(u32, 0x80090302));
pub const SEC_E_SECPKG_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80090305));
pub const SEC_E_INVALID_TOKEN: i32 = @bitCast(@as(u32, 0x80090308));

pub const SECPKG_CRED_INBOUND: u32 = 1;
pub const SECPKG_CRED_OUTBOUND: u32 = 2;
pub const SECPKG_CRED_BOTH: u32 = 3;

pub const SecHandle = extern struct {
    dwLower: usize,
    dwUpper: usize,
};

pub const TimeStamp = extern struct {
    low_part: u32,
    high_part: i32,
};

pub const SecBuffer = extern struct {
    cbBuffer: u32,
    BufferType: u32,
    pvBuffer: ?[*]u8,
};

pub const SecBufferDesc = extern struct {
    ulVersion: u32,
    cBuffers: u32,
    pBuffers: ?[*]SecBuffer,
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

fn comptimeUtf16Z(comptime s: []const u8) [*:0]const u16 {
    comptime {
        var out: [s.len + 1]u16 = undefined;
        for (s, 0..) |c, i| out[i] = c;
        out[s.len] = 0;
        const final = out;
        return @ptrCast(&final);
    }
}

const g_pkgs_a = [_]SecPkgInfoA{
    .{
        .fCapabilities = 0x0008_2B37,
        .wVersion = 1,
        .wRPCID = 10,
        .cbMaxToken = 2888,
        .Name = "NTLM",
        .Comment = "NTLM Security Package",
    },
    .{
        .fCapabilities = 0x0008_3BB3,
        .wVersion = 1,
        .wRPCID = 9,
        .cbMaxToken = 12288,
        .Name = "Negotiate",
        .Comment = "Microsoft Package Negotiator",
    },
    .{
        .fCapabilities = 0x0001_07B3,
        .wVersion = 1,
        .wRPCID = 14,
        .cbMaxToken = 24576,
        .Name = "Schannel",
        .Comment = "Schannel Security Package",
    },
};

const g_pkgs_w = [_]SecPkgInfoW{
    .{
        .fCapabilities = 0x0008_2B37,
        .wVersion = 1,
        .wRPCID = 10,
        .cbMaxToken = 2888,
        .Name = comptimeUtf16Z("NTLM"),
        .Comment = comptimeUtf16Z("NTLM Security Package"),
    },
    .{
        .fCapabilities = 0x0008_3BB3,
        .wVersion = 1,
        .wRPCID = 9,
        .cbMaxToken = 12288,
        .Name = comptimeUtf16Z("Negotiate"),
        .Comment = comptimeUtf16Z("Microsoft Package Negotiator"),
    },
    .{
        .fCapabilities = 0x0001_07B3,
        .wVersion = 1,
        .wRPCID = 14,
        .cbMaxToken = 24576,
        .Name = comptimeUtf16Z("Schannel"),
        .Comment = comptimeUtf16Z("Schannel Security Package"),
    },
};

const MAX_CREDS: usize = 32;
const MAX_CTXS: usize = 32;
const CRED_MAGIC: usize = 0x5343_0000;
const CTX_MAGIC: usize = 0x5358_0000;

const CredSlot = struct {
    active: bool = false,
    pkg_index: u8 = 0,
    cred_use: u32 = 0,
};

const CtxSlot = struct {
    active: bool = false,
    pkg_index: u8 = 0,
    step: u32 = 0,
    session_key: u32 = 0xA55A_1337,
};

var g_creds: [MAX_CREDS]CredSlot = @splat(.{});
var g_ctxs: [MAX_CTXS]CtxSlot = @splat(.{});

pub const SecurityFunctionTableA = extern struct {
    dwVersion: u32,
    EnumerateSecurityPackagesA: *const anyopaque,
    QueryCredentialsAttributesA: ?*const anyopaque,
    AcquireCredentialsHandleA: *const anyopaque,
    FreeCredentialsHandle: *const anyopaque,
    Reserved2: ?*const anyopaque,
    InitializeSecurityContextA: *const anyopaque,
    AcceptSecurityContext: *const anyopaque,
    CompleteAuthToken: ?*const anyopaque,
    DeleteSecurityContext: *const anyopaque,
    ApplyControlToken: ?*const anyopaque,
    QueryContextAttributesA: ?*const anyopaque,
    ImpersonateSecurityContext: ?*const anyopaque,
    RevertSecurityContext: ?*const anyopaque,
    MakeSignature: ?*const anyopaque,
    VerifySignature: ?*const anyopaque,
    FreeContextBuffer: *const anyopaque,
    QuerySecurityPackageInfoA: *const anyopaque,
    Reserved3: ?*const anyopaque,
    Reserved4: ?*const anyopaque,
    ExportSecurityContext: ?*const anyopaque,
    ImportSecurityContextA: ?*const anyopaque,
    AddCredentialsA: ?*const anyopaque,
    Reserved8: ?*const anyopaque,
    QuerySecurityContextToken: ?*const anyopaque,
    EncryptMessage: *const anyopaque,
    DecryptMessage: *const anyopaque,
};

pub const SecurityFunctionTableW = extern struct {
    dwVersion: u32,
    EnumerateSecurityPackagesW: *const anyopaque,
    QueryCredentialsAttributesW: ?*const anyopaque,
    AcquireCredentialsHandleW: *const anyopaque,
    FreeCredentialsHandle: *const anyopaque,
    Reserved2: ?*const anyopaque,
    InitializeSecurityContextW: *const anyopaque,
    AcceptSecurityContext: *const anyopaque,
    CompleteAuthToken: ?*const anyopaque,
    DeleteSecurityContext: *const anyopaque,
    ApplyControlToken: ?*const anyopaque,
    QueryContextAttributesW: ?*const anyopaque,
    ImpersonateSecurityContext: ?*const anyopaque,
    RevertSecurityContext: ?*const anyopaque,
    MakeSignature: ?*const anyopaque,
    VerifySignature: ?*const anyopaque,
    FreeContextBuffer: *const anyopaque,
    QuerySecurityPackageInfoW: *const anyopaque,
    Reserved3: ?*const anyopaque,
    Reserved4: ?*const anyopaque,
    ExportSecurityContext: ?*const anyopaque,
    ImportSecurityContextW: ?*const anyopaque,
    AddCredentialsW: ?*const anyopaque,
    Reserved8: ?*const anyopaque,
    QuerySecurityContextToken: ?*const anyopaque,
    EncryptMessage: *const anyopaque,
    DecryptMessage: *const anyopaque,
};

fn findPkgIndexA(name: ?[*:0]const u8) ?u8 {
    const p = name orelse return null;
    const slice = p[0..utf16.lenA(p)];
    for (g_pkgs_a, 0..) |pkg, idx| {
        const pn = pkg.Name[0..utf16.lenA(pkg.Name)];
        if (utf16.eqlAsciiIgnoreCase(slice, pn)) return @intCast(idx);
    }
    return null;
}

fn findPkgIndexW(name: ?[*:0]const u16) ?u8 {
    const p = name orelse return null;
    const slice = p[0..utf16.lenW(p)];
    for (g_pkgs_a, 0..) |pkg, idx| {
        const pn = pkg.Name[0..utf16.lenA(pkg.Name)];
        if (utf16.eqlUtf16IgnoreCaseAscii(slice, pn)) return @intCast(idx);
    }
    return null;
}

fn getCredSlot(h: ?*const SecHandle) ?*CredSlot {
    const handle = h orelse return null;
    if (handle.dwUpper != CRED_MAGIC or handle.dwLower >= MAX_CREDS) return null;
    const slot = &g_creds[handle.dwLower];
    return if (slot.active) slot else null;
}

fn getCtxSlot(h: ?*const SecHandle) ?*CtxSlot {
    const handle = h orelse return null;
    if (handle.dwUpper != CTX_MAGIC or handle.dwLower >= MAX_CTXS) return null;
    const slot = &g_ctxs[handle.dwLower];
    return if (slot.active) slot else null;
}

pub export fn EnumerateSecurityPackagesA(
    pc_packages: ?*u32,
    pp_package_info: ?*?*const SecPkgInfoA,
) callconv(abi.win_cc) i32 {
    const cnt = pc_packages orelse return SEC_E_INVALID_TOKEN;
    const out = pp_package_info orelse return SEC_E_INVALID_TOKEN;
    cnt.* = g_pkgs_a.len;
    out.* = &g_pkgs_a[0];
    return SEC_E_OK;
}

pub export fn EnumerateSecurityPackagesW(
    pc_packages: ?*u32,
    pp_package_info: ?*?*const SecPkgInfoW,
) callconv(abi.win_cc) i32 {
    const cnt = pc_packages orelse return SEC_E_INVALID_TOKEN;
    const out = pp_package_info orelse return SEC_E_INVALID_TOKEN;
    cnt.* = g_pkgs_w.len;
    out.* = &g_pkgs_w[0];
    return SEC_E_OK;
}

pub export fn QuerySecurityPackageInfoA(
    psz_package_name: ?[*:0]const u8,
    pp_package_info: ?*?*const SecPkgInfoA,
) callconv(abi.win_cc) i32 {
    const out = pp_package_info orelse return SEC_E_INVALID_TOKEN;
    const idx = findPkgIndexA(psz_package_name) orelse {
        out.* = null;
        return SEC_E_SECPKG_NOT_FOUND;
    };
    out.* = &g_pkgs_a[idx];
    return SEC_E_OK;
}

pub export fn QuerySecurityPackageInfoW(
    psz_package_name: ?[*:0]const u16,
    pp_package_info: ?*?*const SecPkgInfoW,
) callconv(abi.win_cc) i32 {
    const out = pp_package_info orelse return SEC_E_INVALID_TOKEN;
    const idx = findPkgIndexW(psz_package_name) orelse {
        out.* = null;
        return SEC_E_SECPKG_NOT_FOUND;
    };
    out.* = &g_pkgs_w[idx];
    return SEC_E_OK;
}

fn acquireCredCommon(pkg_idx: u8, f_cred_use: u32, ph_cred: ?*SecHandle, pts_expiry: ?*TimeStamp) i32 {
    const out_h = ph_cred orelse return SEC_E_INVALID_HANDLE;
    if (f_cred_use == 0 or f_cred_use > SECPKG_CRED_BOTH) return SEC_E_UNSUPPORTED_FUNCTION;
    for (&g_creds, 0..) |*slot, i| {
        if (!slot.active) {
            slot.* = .{ .active = true, .pkg_index = pkg_idx, .cred_use = f_cred_use };
            out_h.* = .{ .dwLower = i, .dwUpper = CRED_MAGIC };
            if (pts_expiry) |ts| ts.* = .{ .low_part = 0xFFFF_FFFF, .high_part = 0x7FFF_FFFF };
            return SEC_E_OK;
        }
    }
    return SEC_E_INSUFFICIENT_MEMORY;
}

pub export fn AcquireCredentialsHandleA(
    _: ?[*:0]const u8,
    psz_package: ?[*:0]const u8,
    f_credential_use: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    ph_credential: ?*SecHandle,
    pts_expiry: ?*TimeStamp,
) callconv(abi.win_cc) i32 {
    const idx = findPkgIndexA(psz_package) orelse return SEC_E_SECPKG_NOT_FOUND;
    return acquireCredCommon(idx, f_credential_use, ph_credential, pts_expiry);
}

pub export fn AcquireCredentialsHandleW(
    _: ?[*:0]const u16,
    psz_package: ?[*:0]const u16,
    f_credential_use: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    ph_credential: ?*SecHandle,
    pts_expiry: ?*TimeStamp,
) callconv(abi.win_cc) i32 {
    const idx = findPkgIndexW(psz_package) orelse return SEC_E_SECPKG_NOT_FOUND;
    return acquireCredCommon(idx, f_credential_use, ph_credential, pts_expiry);
}

pub export fn FreeCredentialsHandle(ph_credential: ?*SecHandle) callconv(abi.win_cc) i32 {
    const slot = getCredSlot(ph_credential) orelse return SEC_E_INVALID_HANDLE;
    slot.active = false;
    return SEC_E_OK;
}

fn initContextCommon(
    ph_cred: ?*const SecHandle,
    ph_ctx: ?*const SecHandle,
    f_ctx_req: u32,
    ph_new_ctx: ?*SecHandle,
    pf_ctx_attr: ?*u32,
    pts_expiry: ?*TimeStamp,
) i32 {
    if (ph_ctx) |existing| {
        const slot = getCtxSlot(existing) orelse return SEC_E_INVALID_HANDLE;
        slot.step += 1;
        if (ph_new_ctx) |nc| nc.* = existing.*;
        if (pf_ctx_attr) |attr| attr.* = f_ctx_req;
        if (pts_expiry) |ts| ts.* = .{ .low_part = 0xFFFF_FFFF, .high_part = 0x7FFF_FFFF };
        return SEC_E_OK;
    }

    const cred = getCredSlot(ph_cred) orelse return SEC_E_INVALID_HANDLE;
    const out_ctx = ph_new_ctx orelse return SEC_E_INVALID_HANDLE;
    for (&g_ctxs, 0..) |*slot, i| {
        if (!slot.active) {
            slot.* = .{
                .active = true,
                .pkg_index = cred.pkg_index,
                .step = 1,
                .session_key = 0xA55A_0001 ^ (@as(u32, @intCast(i)) *% 0x0101_0101),
            };
            out_ctx.* = .{ .dwLower = i, .dwUpper = CTX_MAGIC };
            if (pf_ctx_attr) |attr| attr.* = f_ctx_req;
            if (pts_expiry) |ts| ts.* = .{ .low_part = 0xFFFF_FFFF, .high_part = 0x7FFF_FFFF };
            return SEC_I_CONTINUE_NEEDED;
        }
    }
    return SEC_E_INSUFFICIENT_MEMORY;
}

pub export fn InitializeSecurityContextA(
    ph_credential: ?*const SecHandle,
    ph_context: ?*const SecHandle,
    _: ?[*:0]const u8,
    f_context_req: u32,
    _: u32,
    _: u32,
    _: ?*SecBufferDesc,
    _: u32,
    ph_new_context: ?*SecHandle,
    _: ?*SecBufferDesc,
    pf_context_attr: ?*u32,
    pts_expiry: ?*TimeStamp,
) callconv(abi.win_cc) i32 {
    return initContextCommon(ph_credential, ph_context, f_context_req, ph_new_context, pf_context_attr, pts_expiry);
}

pub export fn InitializeSecurityContextW(
    ph_credential: ?*const SecHandle,
    ph_context: ?*const SecHandle,
    _: ?[*:0]const u16,
    f_context_req: u32,
    _: u32,
    _: u32,
    _: ?*SecBufferDesc,
    _: u32,
    ph_new_context: ?*SecHandle,
    _: ?*SecBufferDesc,
    pf_context_attr: ?*u32,
    pts_expiry: ?*TimeStamp,
) callconv(abi.win_cc) i32 {
    return initContextCommon(ph_credential, ph_context, f_context_req, ph_new_context, pf_context_attr, pts_expiry);
}

pub export fn AcceptSecurityContext(
    ph_credential: ?*const SecHandle,
    ph_context: ?*const SecHandle,
    _: ?*SecBufferDesc,
    f_context_req: u32,
    _: u32,
    ph_new_context: ?*SecHandle,
    _: ?*SecBufferDesc,
    pf_context_attr: ?*u32,
    pts_time_stamp: ?*TimeStamp,
) callconv(abi.win_cc) i32 {
    return initContextCommon(ph_credential, ph_context, f_context_req, ph_new_context, pf_context_attr, pts_time_stamp);
}

pub export fn DeleteSecurityContext(ph_context: ?*SecHandle) callconv(abi.win_cc) i32 {
    const slot = getCtxSlot(ph_context) orelse return SEC_E_INVALID_HANDLE;
    slot.active = false;
    return SEC_E_OK;
}

fn xorSealBuffers(slot: *const CtxSlot, msg: *SecBufferDesc, seq_no: u32) void {
    const bufs = msg.pBuffers orelse return;
    var state: u32 = slot.session_key ^ seq_no ^ 0x9E37_79B9;
    for (0..msg.cBuffers) |i| {
        const b = &bufs[i];
        // BufferType 1 = SECBUFFER_DATA
        if (b.BufferType != 1) continue;
        const ptr = b.pvBuffer orelse continue;
        for (0..b.cbBuffer) |j| {
            state = state *% 1664525 +% 1013904223;
            ptr[j] ^= @truncate(state >> 24);
        }
    }
}

pub export fn EncryptMessage(
    ph_context: ?*const SecHandle,
    _: u32,
    p_message: ?*SecBufferDesc,
    message_seq_no: u32,
) callconv(abi.win_cc) i32 {
    const slot = getCtxSlot(ph_context) orelse return SEC_E_INVALID_HANDLE;
    const msg = p_message orelse return SEC_E_INVALID_TOKEN;
    xorSealBuffers(slot, msg, message_seq_no);
    return SEC_E_OK;
}

pub export fn DecryptMessage(
    ph_context: ?*const SecHandle,
    p_message: ?*SecBufferDesc,
    message_seq_no: u32,
    pf_qop: ?*u32,
) callconv(abi.win_cc) i32 {
    const slot = getCtxSlot(ph_context) orelse return SEC_E_INVALID_HANDLE;
    const msg = p_message orelse return SEC_E_INVALID_TOKEN;
    xorSealBuffers(slot, msg, message_seq_no);
    if (pf_qop) |q| q.* = 0;
    return SEC_E_OK;
}

fn userNameForFormat(fmt: i32) []const u8 {
    return switch (fmt) {
        2 => "VODKA\\DefaultUser", // NameSamCompatible
        3 => "Default User", // NameDisplay
        8 => "DefaultUser@vodka.local", // NameUserPrincipal
        else => "DefaultUser",
    };
}

pub export fn GetUserNameExA(
    name_format: i32,
    lp_name_buffer: ?[*]u8,
    n_size: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    const size_ptr = n_size orelse return abi.dllFalse();
    const name = userNameForFormat(name_format);
    const req: u32 = @intCast(name.len + 1);
    if (lp_name_buffer == null or size_ptr.* < req) {
        size_ptr.* = req;
        return abi.dllFalse();
    }
    const dst = lp_name_buffer.?;
    @memcpy(dst[0..name.len], name);
    dst[name.len] = 0;
    size_ptr.* = @intCast(name.len);
    return abi.dllTrue();
}

pub export fn GetUserNameExW(
    name_format: i32,
    lp_name_buffer: ?[*]u16,
    n_size: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    const size_ptr = n_size orelse return abi.dllFalse();
    const name = userNameForFormat(name_format);
    const req: u32 = @intCast(name.len + 1);
    if (lp_name_buffer == null or size_ptr.* < req) {
        size_ptr.* = req;
        return abi.dllFalse();
    }
    const dst = lp_name_buffer.?;
    for (name, 0..) |c, i| dst[i] = c;
    dst[name.len] = 0;
    size_ptr.* = @intCast(name.len);
    return abi.dllTrue();
}

pub export fn FreeContextBuffer(pv_context_buffer: ?*anyopaque) callconv(abi.win_cc) i32 {
    if (pv_context_buffer == null) return SEC_E_INVALID_TOKEN;
    return SEC_E_OK;
}

var g_ftable_a = SecurityFunctionTableA{
    .dwVersion = 1,
    .EnumerateSecurityPackagesA = @ptrCast(&EnumerateSecurityPackagesA),
    .QueryCredentialsAttributesA = null,
    .AcquireCredentialsHandleA = @ptrCast(&AcquireCredentialsHandleA),
    .FreeCredentialsHandle = @ptrCast(&FreeCredentialsHandle),
    .Reserved2 = null,
    .InitializeSecurityContextA = @ptrCast(&InitializeSecurityContextA),
    .AcceptSecurityContext = @ptrCast(&AcceptSecurityContext),
    .CompleteAuthToken = null,
    .DeleteSecurityContext = @ptrCast(&DeleteSecurityContext),
    .ApplyControlToken = null,
    .QueryContextAttributesA = null,
    .ImpersonateSecurityContext = null,
    .RevertSecurityContext = null,
    .MakeSignature = null,
    .VerifySignature = null,
    .FreeContextBuffer = @ptrCast(&FreeContextBuffer),
    .QuerySecurityPackageInfoA = @ptrCast(&QuerySecurityPackageInfoA),
    .Reserved3 = null,
    .Reserved4 = null,
    .ExportSecurityContext = null,
    .ImportSecurityContextA = null,
    .AddCredentialsA = null,
    .Reserved8 = null,
    .QuerySecurityContextToken = null,
    .EncryptMessage = @ptrCast(&EncryptMessage),
    .DecryptMessage = @ptrCast(&DecryptMessage),
};

var g_ftable_w = SecurityFunctionTableW{
    .dwVersion = 1,
    .EnumerateSecurityPackagesW = @ptrCast(&EnumerateSecurityPackagesW),
    .QueryCredentialsAttributesW = null,
    .AcquireCredentialsHandleW = @ptrCast(&AcquireCredentialsHandleW),
    .FreeCredentialsHandle = @ptrCast(&FreeCredentialsHandle),
    .Reserved2 = null,
    .InitializeSecurityContextW = @ptrCast(&InitializeSecurityContextW),
    .AcceptSecurityContext = @ptrCast(&AcceptSecurityContext),
    .CompleteAuthToken = null,
    .DeleteSecurityContext = @ptrCast(&DeleteSecurityContext),
    .ApplyControlToken = null,
    .QueryContextAttributesW = null,
    .ImpersonateSecurityContext = null,
    .RevertSecurityContext = null,
    .MakeSignature = null,
    .VerifySignature = null,
    .FreeContextBuffer = @ptrCast(&FreeContextBuffer),
    .QuerySecurityPackageInfoW = @ptrCast(&QuerySecurityPackageInfoW),
    .Reserved3 = null,
    .Reserved4 = null,
    .ExportSecurityContext = null,
    .ImportSecurityContextW = null,
    .AddCredentialsW = null,
    .Reserved8 = null,
    .QuerySecurityContextToken = null,
    .EncryptMessage = @ptrCast(&EncryptMessage),
    .DecryptMessage = @ptrCast(&DecryptMessage),
};

pub export fn InitSecurityInterfaceA() callconv(abi.win_cc) *SecurityFunctionTableA {
    return &g_ftable_a;
}

pub export fn InitSecurityInterfaceW() callconv(abi.win_cc) *SecurityFunctionTableW {
    return &g_ftable_w;
}

test "security SSPI package enumeration, credentials, context, and seal/unseal" {
    const tbl = InitSecurityInterfaceA();
    try std.testing.expectEqual(@as(u32, 1), tbl.dwVersion);

    var count: u32 = 0;
    var pkgs: ?*const SecPkgInfoA = null;
    try std.testing.expectEqual(SEC_E_OK, EnumerateSecurityPackagesA(&count, &pkgs));
    try std.testing.expectEqual(@as(u32, 3), count);

    var ntlm: ?*const SecPkgInfoA = null;
    try std.testing.expectEqual(SEC_E_OK, QuerySecurityPackageInfoA("ntlm", &ntlm));
    try std.testing.expect(ntlm != null);

    var cred = SecHandle{ .dwLower = 0, .dwUpper = 0 };
    var expiry = TimeStamp{ .low_part = 0, .high_part = 0 };
    try std.testing.expectEqual(SEC_E_OK, AcquireCredentialsHandleA(null, "Negotiate", SECPKG_CRED_OUTBOUND, null, null, null, null, &cred, &expiry));

    var ctx = SecHandle{ .dwLower = 0, .dwUpper = 0 };
    var attrs: u32 = 0;
    try std.testing.expectEqual(SEC_I_CONTINUE_NEEDED, InitializeSecurityContextA(&cred, null, "host", 0x10, 0, 0, null, 0, &ctx, null, &attrs, &expiry));
    try std.testing.expectEqual(SEC_E_OK, InitializeSecurityContextA(&cred, &ctx, "host", 0x10, 0, 0, null, 0, &ctx, null, &attrs, &expiry));

    var data = "Secret SSPI payload".*;
    var sec_buf = [_]SecBuffer{.{ .cbBuffer = data.len, .BufferType = 1, .pvBuffer = &data }};
    var desc = SecBufferDesc{ .ulVersion = 0, .cBuffers = 1, .pBuffers = &sec_buf };
    try std.testing.expectEqual(SEC_E_OK, EncryptMessage(&ctx, 0, &desc, 42));
    try std.testing.expect(!std.mem.eql(u8, &data, "Secret SSPI payload"));

    var qop: u32 = 99;
    try std.testing.expectEqual(SEC_E_OK, DecryptMessage(&ctx, &desc, 42, &qop));
    try std.testing.expectEqualStrings("Secret SSPI payload", &data);

    try std.testing.expectEqual(SEC_E_OK, DeleteSecurityContext(&ctx));
    try std.testing.expectEqual(SEC_E_OK, FreeCredentialsHandle(&cred));

    var ubuf: [64]u8 = @splat(0);
    var ulen: u32 = ubuf.len;
    try std.testing.expectEqual(abi.dllTrue(), GetUserNameExA(2, &ubuf, &ulen));
    try std.testing.expectEqualStrings("VODKA\\DefaultUser", ubuf[0..ulen]);
}
