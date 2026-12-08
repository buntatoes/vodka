// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE feclient.dll — Encrypting File System (EFS) Client API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const FILE_ENCRYPTABLE: u32 = 0;
pub const FILE_IS_ENCRYPTED: u32 = 1;
pub const FILE_SYSTEM_ATTR: u32 = 2;
pub const FILE_ROOT_DIR: u32 = 3;

pub const EncryptionCertificateHash = extern struct {
    cb_total_length: u32,
    p_user_sid: ?*const anyopaque,
    p_hash: ?*const anyopaque,
    lp_display_info: ?[*:0]const u16,
};

pub const EncryptionCertificateHashList = extern struct {
    n_cert_hash: u32,
    p_users: ?[*]const *const EncryptionCertificateHash,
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

const g_default_protector = EncryptionCertificateHash{
    .cb_total_length = @sizeOf(EncryptionCertificateHash),
    .p_user_sid = null,
    .p_hash = null,
    .lp_display_info = comptimeUtf16Z("DefaultUser (EFS)"),
};

const g_protector_ptrs = [_]*const EncryptionCertificateHash{&g_default_protector};
var g_protector_list = EncryptionCertificateHashList{
    .n_cert_hash = 1,
    .p_users = &g_protector_ptrs,
};

const MAX_EFS_FILES: usize = 32;

const EfsEntry = struct {
    active: bool = false,
    path_w: [260]u16 = @splat(0),
    path_len: usize = 0,
};

var g_encrypted: [MAX_EFS_FILES]EfsEntry = @splat(.{});

fn findEntry(path: []const u16) ?*EfsEntry {
    for (&g_encrypted) |*e| {
        if (e.active and e.path_len == path.len) {
            var same = true;
            for (0..path.len) |i| {
                const ca: u16 = if (e.path_w[i] >= 'A' and e.path_w[i] <= 'Z') e.path_w[i] + 32 else e.path_w[i];
                const cb: u16 = if (path[i] >= 'A' and path[i] <= 'Z') path[i] + 32 else path[i];
                if (ca != cb) {
                    same = false;
                    break;
                }
            }
            if (same) return e;
        }
    }
    return null;
}

fn isRootPath(path: []const u16) bool {
    return path.len == 3 and path[1] == ':' and (path[2] == '\\' or path[2] == '/');
}

pub export fn EfsClientEncryptFile(file_name: ?[*:0]const u16) callconv(abi.win_cc) u32 {
    const fname = file_name orelse return abi.ERROR_INVALID_PARAMETER;
    const flen = utf16.lenW(fname);
    if (flen == 0) return abi.ERROR_INVALID_PARAMETER;
    const slice = fname[0..flen];
    if (isRootPath(slice)) return abi.ERROR_ACCESS_DENIED;
    if (findEntry(slice) != null) return abi.ERROR_SUCCESS;

    const copy_n = @min(flen, 259);
    for (&g_encrypted) |*e| {
        if (!e.active) {
            e.* = .{ .active = true, .path_len = copy_n };
            @memcpy(e.path_w[0..copy_n], slice[0..copy_n]);
            e.path_w[copy_n] = 0;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn EfsClientDecryptFile(file_name: ?[*:0]const u16, _: u32) callconv(abi.win_cc) u32 {
    const fname = file_name orelse return abi.ERROR_INVALID_PARAMETER;
    const flen = utf16.lenW(fname);
    if (flen == 0) return abi.ERROR_INVALID_PARAMETER;
    if (findEntry(fname[0..flen])) |e| {
        e.active = false;
    }
    return abi.ERROR_SUCCESS;
}

pub export fn EfsClientQueryProtectors(
    file_name: ?[*:0]const u16,
    p_users: ?*?*EncryptionCertificateHashList,
) callconv(abi.win_cc) u32 {
    const fname = file_name orelse return abi.ERROR_INVALID_PARAMETER;
    const out = p_users orelse return abi.ERROR_INVALID_PARAMETER;
    const flen = utf16.lenW(fname);
    if (flen == 0) return abi.ERROR_INVALID_PARAMETER;
    if (findEntry(fname[0..flen]) == null) {
        out.* = null;
        return abi.ERROR_FILE_NOT_FOUND;
    }
    out.* = &g_protector_list;
    return abi.ERROR_SUCCESS;
}

pub export fn EfsClientFileEncryptionStatus(
    file_name: ?[*:0]const u16,
    lp_status: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    const fname = file_name orelse return abi.dllFalse();
    const out = lp_status orelse return abi.dllFalse();
    const flen = utf16.lenW(fname);
    if (flen == 0) return abi.dllFalse();
    const slice = fname[0..flen];

    if (isRootPath(slice)) {
        out.* = FILE_ROOT_DIR;
        return abi.dllTrue();
    }
    out.* = if (findEntry(slice) != null) FILE_IS_ENCRYPTED else FILE_ENCRYPTABLE;
    return abi.dllTrue();
}

test "feclient encrypt, status transitions, query protectors, and decrypt" {
    var path: [64]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("C:\\Users\\Default\\secret.dat", &path);

    var status: u32 = 99;
    try std.testing.expectEqual(abi.dllTrue(), EfsClientFileEncryptionStatus(@ptrCast(&path), &status));
    try std.testing.expectEqual(FILE_ENCRYPTABLE, status);

    try std.testing.expectEqual(abi.ERROR_SUCCESS, EfsClientEncryptFile(@ptrCast(&path)));
    try std.testing.expectEqual(abi.dllTrue(), EfsClientFileEncryptionStatus(@ptrCast(&path), &status));
    try std.testing.expectEqual(FILE_IS_ENCRYPTED, status);

    var prot: ?*EncryptionCertificateHashList = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, EfsClientQueryProtectors(@ptrCast(&path), &prot));
    try std.testing.expectEqual(@as(u32, 1), prot.?.n_cert_hash);

    try std.testing.expectEqual(abi.ERROR_SUCCESS, EfsClientDecryptFile(@ptrCast(&path), 0));
    try std.testing.expectEqual(abi.dllTrue(), EfsClientFileEncryptionStatus(@ptrCast(&path), &status));
    try std.testing.expectEqual(FILE_ENCRYPTABLE, status);
}
