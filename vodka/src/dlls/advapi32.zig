// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE advapi32.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// From-scratch BSD-3-Clause Security, Registry, SCM, ETW, EventLog, Credential Manager,
// LSA, and CryptoAPI exports backed by core/sec_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const sec = @import("core/sec_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const BOOL = sec.BOOL;
pub const BOOLEAN = sec.BOOLEAN;
pub const DWORD = sec.DWORD;
pub const LONG = sec.LONG;
pub const ULONG = sec.ULONG;
pub const NTSTATUS = sec.NTSTATUS;
pub const WCHAR = sec.WCHAR;
pub const HKEY = sec.HKEY;
pub const HANDLE = sec.HANDLE;
pub const SC_HANDLE = sec.SC_HANDLE;
pub const SERVICE_STATUS_HANDLE = sec.SERVICE_STATUS_HANDLE;
pub const SC_LOCK = sec.SC_LOCK;
pub const HCRYPTPROV = sec.HCRYPTPROV;
pub const HCRYPTHASH = sec.HCRYPTHASH;
pub const HCRYPTKEY = sec.HCRYPTKEY;
pub const LSA_HANDLE = sec.LSA_HANDLE;
pub const REGHANDLE = sec.REGHANDLE;
pub const TRACEHANDLE = sec.TRACEHANDLE;
pub const ALG_ID = sec.ALG_ID;

pub const ERROR_SUCCESS = sec.ERROR_SUCCESS;
pub const ERROR_FILE_NOT_FOUND = sec.ERROR_FILE_NOT_FOUND;
pub const ERROR_INVALID_HANDLE = sec.ERROR_INVALID_HANDLE;
pub const ERROR_MORE_DATA = sec.ERROR_MORE_DATA;

pub const HKEY_CLASSES_ROOT = sec.HKEY_CLASSES_ROOT;
pub const HKEY_CURRENT_USER = sec.HKEY_CURRENT_USER;
pub const HKEY_LOCAL_MACHINE = sec.HKEY_LOCAL_MACHINE;
pub const HKEY_USERS = sec.HKEY_USERS;
pub const HKEY_CURRENT_CONFIG = sec.HKEY_CURRENT_CONFIG;

pub const REG_SZ = sec.REG_SZ;
pub const REG_EXPAND_SZ = sec.REG_EXPAND_SZ;
pub const REG_BINARY = sec.REG_BINARY;
pub const REG_DWORD = sec.REG_DWORD;

fn sliceA(ptr: ?[*:0]const u8) []const u8 {
    const p = ptr orelse return "";
    return p[0..utf16.lenA(p)];
}

fn wideToAscii(ptr: ?[*:0]const u16, buf: []u8) []const u8 {
    const p = ptr orelse return "";
    const n = utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], buf);
    return buf[0..n];
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Registry APIs
// ============================================================================

pub export fn RegCreateKeyA(hkey: HKEY, subkey: ?[*:0]const u8, out_key: ?*HKEY) callconv(win_cc) LONG {
    return sec.regCreateKeyExAscii(hkey, sliceA(subkey), "", 0xF003F, out_key, null);
}

pub export fn RegCreateKeyW(hkey: HKEY, subkey: ?[*:0]const u16, out_key: ?*HKEY) callconv(win_cc) LONG {
    var sbuf: [256]u8 = @splat(0);
    return sec.regCreateKeyExAscii(hkey, wideToAscii(subkey, &sbuf), "", 0xF003F, out_key, null);
}

pub export fn RegCreateKeyExA(
    hkey: HKEY,
    subkey: ?[*:0]const u8,
    _: DWORD,
    class_name: ?[*:0]const u8,
    _: DWORD,
    sam: DWORD,
    _: ?*anyopaque,
    out_key: ?*HKEY,
    out_disp: ?*DWORD,
) callconv(win_cc) LONG {
    return sec.regCreateKeyExAscii(hkey, sliceA(subkey), sliceA(class_name), sam, out_key, out_disp);
}

pub export fn RegCreateKeyExW(
    hkey: HKEY,
    subkey: ?[*:0]const u16,
    _: DWORD,
    class_name: ?[*:0]const u16,
    _: DWORD,
    sam: DWORD,
    _: ?*anyopaque,
    out_key: ?*HKEY,
    out_disp: ?*DWORD,
) callconv(win_cc) LONG {
    var sbuf: [256]u8 = @splat(0);
    var cbuf: [64]u8 = @splat(0);
    return sec.regCreateKeyExAscii(hkey, wideToAscii(subkey, &sbuf), wideToAscii(class_name, &cbuf), sam, out_key, out_disp);
}

pub export fn RegOpenKeyA(hkey: HKEY, subkey: ?[*:0]const u8, out_key: ?*HKEY) callconv(win_cc) LONG {
    return sec.regOpenKeyExAscii(hkey, sliceA(subkey), 0x20019, out_key);
}

pub export fn RegOpenKeyW(hkey: HKEY, subkey: ?[*:0]const u16, out_key: ?*HKEY) callconv(win_cc) LONG {
    var sbuf: [256]u8 = @splat(0);
    return sec.regOpenKeyExAscii(hkey, wideToAscii(subkey, &sbuf), 0x20019, out_key);
}

pub export fn RegOpenKeyExA(hkey: HKEY, subkey: ?[*:0]const u8, _: DWORD, sam: DWORD, out_key: ?*HKEY) callconv(win_cc) LONG {
    return sec.regOpenKeyExAscii(hkey, sliceA(subkey), sam, out_key);
}

pub export fn RegOpenKeyExW(hkey: HKEY, subkey: ?[*:0]const u16, _: DWORD, sam: DWORD, out_key: ?*HKEY) callconv(win_cc) LONG {
    var sbuf: [256]u8 = @splat(0);
    return sec.regOpenKeyExAscii(hkey, wideToAscii(subkey, &sbuf), sam, out_key);
}

pub export fn RegSetValueExA(
    hkey: HKEY,
    name: ?[*:0]const u8,
    _: DWORD,
    val_type: DWORD,
    data: ?[*]const u8,
    cb_data: DWORD,
) callconv(win_cc) LONG {
    return sec.regSetValueExAscii(hkey, sliceA(name), val_type, data, cb_data, false);
}

pub export fn RegSetValueExW(
    hkey: HKEY,
    name: ?[*:0]const u16,
    _: DWORD,
    val_type: DWORD,
    data: ?[*]const u8,
    cb_data: DWORD,
) callconv(win_cc) LONG {
    var nbuf: [128]u8 = @splat(0);
    return sec.regSetValueExAscii(hkey, wideToAscii(name, &nbuf), val_type, data, cb_data, true);
}

pub export fn RegQueryValueExA(
    hkey: HKEY,
    name: ?[*:0]const u8,
    _: ?*DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
) callconv(win_cc) LONG {
    return sec.regQueryValueExAscii(hkey, sliceA(name), out_type, out_data, cb_data, false);
}

pub export fn RegQueryValueExW(
    hkey: HKEY,
    name: ?[*:0]const u16,
    _: ?*DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
) callconv(win_cc) LONG {
    var nbuf: [128]u8 = @splat(0);
    return sec.regQueryValueExAscii(hkey, wideToAscii(name, &nbuf), out_type, out_data, cb_data, true);
}

pub export fn RegGetValueA(
    hkey: HKEY,
    subkey: ?[*:0]const u8,
    val_name: ?[*:0]const u8,
    flags: DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
) callconv(win_cc) LONG {
    return sec.regGetValueAscii(hkey, sliceA(subkey), sliceA(val_name), flags, out_type, out_data, cb_data, false);
}

pub export fn RegGetValueW(
    hkey: HKEY,
    subkey: ?[*:0]const u16,
    val_name: ?[*:0]const u16,
    flags: DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
) callconv(win_cc) LONG {
    var sbuf: [256]u8 = @splat(0);
    var vbuf: [128]u8 = @splat(0);
    return sec.regGetValueAscii(hkey, wideToAscii(subkey, &sbuf), wideToAscii(val_name, &vbuf), flags, out_type, out_data, cb_data, true);
}

pub export fn RegEnumKeyA(hkey: HKEY, index: DWORD, out_name: ?[*]u8, cch_name: DWORD) callconv(win_cc) LONG {
    var len = cch_name;
    return sec.regEnumKeyExAscii(hkey, index, out_name, null, &len, false);
}

pub export fn RegEnumKeyW(hkey: HKEY, index: DWORD, out_name: ?[*]u16, cch_name: DWORD) callconv(win_cc) LONG {
    var len = cch_name;
    return sec.regEnumKeyExAscii(hkey, index, null, out_name, &len, true);
}

pub export fn RegEnumKeyExA(
    hkey: HKEY,
    index: DWORD,
    out_name: ?[*]u8,
    cch_name: ?*DWORD,
    _: ?*DWORD,
    _: ?[*]u8,
    _: ?*DWORD,
    _: ?*sec.FILETIME,
) callconv(win_cc) LONG {
    return sec.regEnumKeyExAscii(hkey, index, out_name, null, cch_name, false);
}

pub export fn RegEnumKeyExW(
    hkey: HKEY,
    index: DWORD,
    out_name: ?[*]u16,
    cch_name: ?*DWORD,
    _: ?*DWORD,
    _: ?[*]u16,
    _: ?*DWORD,
    _: ?*sec.FILETIME,
) callconv(win_cc) LONG {
    return sec.regEnumKeyExAscii(hkey, index, null, out_name, cch_name, true);
}

pub export fn RegEnumValueA(
    hkey: HKEY,
    index: DWORD,
    out_name: ?[*]u8,
    cch_name: ?*DWORD,
    _: ?*DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
) callconv(win_cc) LONG {
    return sec.regEnumValueAscii(hkey, index, out_name, null, cch_name, out_type, out_data, cb_data, false);
}

pub export fn RegEnumValueW(
    hkey: HKEY,
    index: DWORD,
    out_name: ?[*]u16,
    cch_name: ?*DWORD,
    _: ?*DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
) callconv(win_cc) LONG {
    return sec.regEnumValueAscii(hkey, index, null, out_name, cch_name, out_type, out_data, cb_data, true);
}

pub export fn RegQueryInfoKeyA(
    hkey: HKEY,
    _: ?[*]u8,
    _: ?*DWORD,
    _: ?*DWORD,
    out_subkeys: ?*DWORD,
    out_max_sub: ?*DWORD,
    out_max_cls: ?*DWORD,
    out_values: ?*DWORD,
    out_max_vname: ?*DWORD,
    out_max_vlen: ?*DWORD,
    _: ?*DWORD,
    _: ?*sec.FILETIME,
) callconv(win_cc) LONG {
    return sec.regQueryInfoKey(hkey, out_subkeys, out_max_sub, out_max_cls, out_values, out_max_vname, out_max_vlen, false);
}

pub export fn RegQueryInfoKeyW(
    hkey: HKEY,
    _: ?[*]u16,
    _: ?*DWORD,
    _: ?*DWORD,
    out_subkeys: ?*DWORD,
    out_max_sub: ?*DWORD,
    out_max_cls: ?*DWORD,
    out_values: ?*DWORD,
    out_max_vname: ?*DWORD,
    out_max_vlen: ?*DWORD,
    _: ?*DWORD,
    _: ?*sec.FILETIME,
) callconv(win_cc) LONG {
    return sec.regQueryInfoKey(hkey, out_subkeys, out_max_sub, out_max_cls, out_values, out_max_vname, out_max_vlen, true);
}

pub export fn RegDeleteKeyA(hkey: HKEY, subkey: ?[*:0]const u8) callconv(win_cc) LONG {
    return sec.regDeleteKeyAscii(hkey, sliceA(subkey));
}

pub export fn RegDeleteKeyW(hkey: HKEY, subkey: ?[*:0]const u16) callconv(win_cc) LONG {
    var sbuf: [256]u8 = @splat(0);
    return sec.regDeleteKeyAscii(hkey, wideToAscii(subkey, &sbuf));
}

pub export fn RegDeleteKeyExA(hkey: HKEY, subkey: ?[*:0]const u8, _: DWORD, _: DWORD) callconv(win_cc) LONG {
    return sec.regDeleteKeyAscii(hkey, sliceA(subkey));
}

pub export fn RegDeleteKeyExW(hkey: HKEY, subkey: ?[*:0]const u16, _: DWORD, _: DWORD) callconv(win_cc) LONG {
    var sbuf: [256]u8 = @splat(0);
    return sec.regDeleteKeyAscii(hkey, wideToAscii(subkey, &sbuf));
}

pub export fn RegDeleteValueA(hkey: HKEY, name: ?[*:0]const u8) callconv(win_cc) LONG {
    return sec.regDeleteValueAscii(hkey, sliceA(name));
}

pub export fn RegDeleteValueW(hkey: HKEY, name: ?[*:0]const u16) callconv(win_cc) LONG {
    var nbuf: [128]u8 = @splat(0);
    return sec.regDeleteValueAscii(hkey, wideToAscii(name, &nbuf));
}

pub export fn RegFlushKey(hkey: HKEY) callconv(win_cc) LONG {
    return sec.regFlushKey(hkey);
}

pub export fn RegCloseKey(hkey: HKEY) callconv(win_cc) LONG {
    return sec.regCloseKey(hkey);
}

pub export fn RegLoadKeyA(hkey: HKEY, subkey: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) LONG {
    if (hkey == 0 or subkey == null) return sec.ERROR_INVALID_PARAMETER;
    return ERROR_SUCCESS;
}

pub export fn RegLoadKeyW(hkey: HKEY, subkey: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) LONG {
    if (hkey == 0 or subkey == null) return sec.ERROR_INVALID_PARAMETER;
    return ERROR_SUCCESS;
}

pub export fn RegSaveKeyA(hkey: HKEY, file: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) LONG {
    if (hkey == 0 or file == null) return sec.ERROR_INVALID_PARAMETER;
    return ERROR_SUCCESS;
}

pub export fn RegSaveKeyW(hkey: HKEY, file: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) LONG {
    if (hkey == 0 or file == null) return sec.ERROR_INVALID_PARAMETER;
    return ERROR_SUCCESS;
}

pub export fn RegNotifyChangeKeyValue(hkey: HKEY, _: BOOL, _: DWORD, _: HANDLE, _: BOOL) callconv(win_cc) LONG {
    return sec.regFlushKey(hkey);
}

// ============================================================================
// Security / SID / ACL / SECURITY_DESCRIPTOR APIs
// ============================================================================

pub export fn IsValidSid(psid: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (sec.isValidSid(psid)) 1 else 0;
}

pub export fn GetLengthSid(psid: ?*const anyopaque) callconv(win_cc) DWORD {
    return sec.getLengthSid(psid);
}

pub export fn CopySid(dst_len: DWORD, dst: ?[*]u8, src: ?[*]const u8) callconv(win_cc) BOOL {
    return if (sec.copySid(dst_len, dst, src)) 1 else 0;
}

pub export fn InitializeSid(sid: ?*anyopaque, auth: ?*const sec.SID_IDENTIFIER_AUTHORITY, sub_count: u8) callconv(win_cc) BOOL {
    return if (sec.initializeSid(sid, auth, sub_count)) 1 else 0;
}

pub export fn AllocateAndInitializeSid(
    auth: ?*const sec.SID_IDENTIFIER_AUTHORITY,
    sub_count: u8,
    sa0: DWORD,
    sa1: DWORD,
    sa2: DWORD,
    sa3: DWORD,
    sa4: DWORD,
    sa5: DWORD,
    sa6: DWORD,
    sa7: DWORD,
    out_sid: ?*?*anyopaque,
) callconv(win_cc) BOOL {
    return if (sec.allocateAndInitializeSid(auth, sub_count, sa0, sa1, sa2, sa3, sa4, sa5, sa6, sa7, out_sid)) 1 else 0;
}

pub export fn FreeSid(psid: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return sec.freeSid(psid);
}

pub export fn EqualSid(sid1: ?*const anyopaque, sid2: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (sec.equalSid(sid1, sid2)) 1 else 0;
}

pub export fn EqualPrefixSid(sid1: ?*const anyopaque, sid2: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (sec.equalPrefixSid(sid1, sid2)) 1 else 0;
}

pub export fn GetSidLengthRequired(sub_count: u8) callconv(win_cc) DWORD {
    return sec.getSidLengthRequired(sub_count);
}

pub export fn GetSidSubAuthorityCount(psid: ?*anyopaque) callconv(win_cc) ?*u8 {
    return sec.getSidSubAuthorityCount(psid);
}

pub export fn GetSidSubAuthority(psid: ?*anyopaque, idx: DWORD) callconv(win_cc) ?*DWORD {
    return sec.getSidSubAuthority(psid, idx);
}

pub export fn GetSidIdentifierAuthority(psid: ?*anyopaque) callconv(win_cc) ?*sec.SID_IDENTIFIER_AUTHORITY {
    return sec.getSidIdentifierAuthority(psid);
}

pub export fn CreateWellKnownSid(
    sid_type: DWORD,
    domain_sid: ?*const anyopaque,
    out_sid: ?[*]u8,
    cb_sid: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.createWellKnownSid(sid_type, domain_sid, out_sid, cb_sid)) 1 else 0;
}

pub export fn ConvertSidToStringSidA(psid: ?*const anyopaque, out_str: ?*?[*:0]u8) callconv(win_cc) BOOL {
    return if (sec.convertSidToStringSidA(psid, out_str)) 1 else 0;
}

pub export fn ConvertSidToStringSidW(psid: ?*const anyopaque, out_str: ?*?[*:0]u16) callconv(win_cc) BOOL {
    return if (sec.convertSidToStringSidW(psid, out_str)) 1 else 0;
}

pub export fn ConvertStringSidToSidA(str: ?[*:0]const u8, out_sid: ?*?*anyopaque) callconv(win_cc) BOOL {
    return if (sec.convertStringSidToSidA(str, out_sid)) 1 else 0;
}

pub export fn ConvertStringSidToSidW(str: ?[*:0]const u16, out_sid: ?*?*anyopaque) callconv(win_cc) BOOL {
    return if (sec.convertStringSidToSidW(str, out_sid)) 1 else 0;
}

pub export fn InitializeAcl(acl_buf: ?[*]u8, acl_length: DWORD, acl_revision: DWORD) callconv(win_cc) BOOL {
    return if (sec.initializeAcl(acl_buf, acl_length, acl_revision)) 1 else 0;
}

pub export fn IsValidAcl(acl_ptr: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (sec.isValidAcl(acl_ptr)) 1 else 0;
}

pub export fn AddAccessAllowedAce(acl_ptr: ?*anyopaque, ace_rev: DWORD, mask: DWORD, psid: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (sec.addAccessAllowedAce(acl_ptr, ace_rev, mask, psid)) 1 else 0;
}

pub export fn AddAccessDeniedAce(acl_ptr: ?*anyopaque, ace_rev: DWORD, mask: DWORD, psid: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (sec.addAccessDeniedAce(acl_ptr, ace_rev, mask, psid)) 1 else 0;
}

pub export fn GetAce(acl_ptr: ?*const anyopaque, ace_idx: DWORD, out_ace: ?*?*anyopaque) callconv(win_cc) BOOL {
    return if (sec.getAce(acl_ptr, ace_idx, out_ace)) 1 else 0;
}

pub export fn GetAclInformation(acl_ptr: ?*const anyopaque, out_info: ?*anyopaque, info_len: DWORD, info_class: DWORD) callconv(win_cc) BOOL {
    return if (sec.getAclInformation(acl_ptr, out_info, info_len, info_class)) 1 else 0;
}

pub export fn InitializeSecurityDescriptor(sd: ?*anyopaque, rev: DWORD) callconv(win_cc) BOOL {
    return if (sec.initializeSecurityDescriptor(sd, rev)) 1 else 0;
}

pub export fn IsValidSecurityDescriptor(sd: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (sec.isValidSecurityDescriptor(sd)) 1 else 0;
}

pub export fn SetSecurityDescriptorOwner(sd: ?*anyopaque, owner: ?*anyopaque, defaulted: BOOL) callconv(win_cc) BOOL {
    return if (sec.setSecurityDescriptorOwner(sd, owner, defaulted != 0)) 1 else 0;
}

pub export fn GetSecurityDescriptorOwner(sd: ?*const anyopaque, out_owner: ?*?*anyopaque, out_def: ?*BOOL) callconv(win_cc) BOOL {
    return if (sec.getSecurityDescriptorOwner(sd, out_owner, out_def)) 1 else 0;
}

pub export fn SetSecurityDescriptorGroup(sd: ?*anyopaque, group: ?*anyopaque, defaulted: BOOL) callconv(win_cc) BOOL {
    return if (sec.setSecurityDescriptorGroup(sd, group, defaulted != 0)) 1 else 0;
}

pub export fn GetSecurityDescriptorGroup(sd: ?*const anyopaque, out_group: ?*?*anyopaque, out_def: ?*BOOL) callconv(win_cc) BOOL {
    return if (sec.getSecurityDescriptorGroup(sd, out_group, out_def)) 1 else 0;
}

pub export fn SetSecurityDescriptorDacl(sd: ?*anyopaque, present: BOOL, dacl: ?*sec.ACL, defaulted: BOOL) callconv(win_cc) BOOL {
    return if (sec.setSecurityDescriptorDacl(sd, present != 0, dacl, defaulted != 0)) 1 else 0;
}

pub export fn GetSecurityDescriptorDacl(sd: ?*const anyopaque, out_present: ?*BOOL, out_dacl: ?*?*sec.ACL, out_def: ?*BOOL) callconv(win_cc) BOOL {
    return if (sec.getSecurityDescriptorDacl(sd, out_present, out_dacl, out_def)) 1 else 0;
}

pub export fn SetSecurityDescriptorSacl(sd: ?*anyopaque, present: BOOL, sacl: ?*sec.ACL, defaulted: BOOL) callconv(win_cc) BOOL {
    return if (sec.setSecurityDescriptorSacl(sd, present != 0, sacl, defaulted != 0)) 1 else 0;
}

pub export fn GetSecurityDescriptorSacl(sd: ?*const anyopaque, out_present: ?*BOOL, out_sacl: ?*?*sec.ACL, out_def: ?*BOOL) callconv(win_cc) BOOL {
    return if (sec.getSecurityDescriptorSacl(sd, out_present, out_sacl, out_def)) 1 else 0;
}

pub export fn GetSecurityDescriptorLength(sd: ?*const anyopaque) callconv(win_cc) DWORD {
    return sec.getSecurityDescriptorLength(sd);
}

pub export fn MakeSelfRelativeSD(abs_sd: ?*const anyopaque, rel_buf: ?[*]u8, buf_len: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.makeSelfRelativeSD(abs_sd, rel_buf, buf_len)) 1 else 0;
}

pub export fn SetFileSecurityA(path: ?[*:0]const u8, _: DWORD, sd: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (path != null and sec.isValidSecurityDescriptor(sd)) 1 else 0;
}

pub export fn SetFileSecurityW(path: ?[*:0]const u16, _: DWORD, sd: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (path != null and sec.isValidSecurityDescriptor(sd)) 1 else 0;
}

pub export fn GetFileSecurityA(path: ?[*:0]const u8, _: DWORD, sd_buf: ?[*]u8, buf_len: DWORD, needed: ?*DWORD) callconv(win_cc) BOOL {
    if (path == null) return 0;
    var abs_sd: sec.SECURITY_DESCRIPTOR = undefined;
    _ = sec.initializeSecurityDescriptor(&abs_sd, sec.SECURITY_DESCRIPTOR_REVISION);
    var len = buf_len;
    const ok = sec.makeSelfRelativeSD(&abs_sd, sd_buf, &len);
    if (needed) |n| n.* = len;
    return if (ok) 1 else 0;
}

pub export fn GetFileSecurityW(path: ?[*:0]const u16, _: DWORD, sd_buf: ?[*]u8, buf_len: DWORD, needed: ?*DWORD) callconv(win_cc) BOOL {
    if (path == null) return 0;
    var abs_sd: sec.SECURITY_DESCRIPTOR = undefined;
    _ = sec.initializeSecurityDescriptor(&abs_sd, sec.SECURITY_DESCRIPTOR_REVISION);
    var len = buf_len;
    const ok = sec.makeSelfRelativeSD(&abs_sd, sd_buf, &len);
    if (needed) |n| n.* = len;
    return if (ok) 1 else 0;
}

pub export fn GetNamedSecurityInfoA(
    obj_name: ?[*:0]const u8,
    _: DWORD,
    _: DWORD,
    out_owner: ?*?*anyopaque,
    out_group: ?*?*anyopaque,
    out_dacl: ?*?*sec.ACL,
    out_sacl: ?*?*sec.ACL,
    out_sd: ?*?*anyopaque,
) callconv(win_cc) DWORD {
    if (obj_name == null) return @intCast(sec.ERROR_INVALID_PARAMETER);
    if (out_owner) |p| p.* = null;
    if (out_group) |p| p.* = null;
    if (out_dacl) |p| p.* = null;
    if (out_sacl) |p| p.* = null;
    if (out_sd) |p| {
        const sddl = [_:0]u16{ 'O', ':', 'B', 'A', 'G', ':', 'B', 'U', 'D', ':', 0 };
        var sz: DWORD = 0;
        _ = sec.convertStringSDToSDW(&sddl, 1, p, &sz);
    }
    return @intCast(ERROR_SUCCESS);
}

pub export fn GetNamedSecurityInfoW(
    obj_name: ?[*:0]const u16,
    _: DWORD,
    _: DWORD,
    out_owner: ?*?*anyopaque,
    out_group: ?*?*anyopaque,
    out_dacl: ?*?*sec.ACL,
    out_sacl: ?*?*sec.ACL,
    out_sd: ?*?*anyopaque,
) callconv(win_cc) DWORD {
    if (obj_name == null) return @intCast(sec.ERROR_INVALID_PARAMETER);
    if (out_owner) |p| p.* = null;
    if (out_group) |p| p.* = null;
    if (out_dacl) |p| p.* = null;
    if (out_sacl) |p| p.* = null;
    if (out_sd) |p| {
        const sddl = [_:0]u16{ 'O', ':', 'B', 'A', 'G', ':', 'B', 'U', 'D', ':', 0 };
        var sz: DWORD = 0;
        _ = sec.convertStringSDToSDW(&sddl, 1, p, &sz);
    }
    return @intCast(ERROR_SUCCESS);
}

pub export fn SetNamedSecurityInfoA(
    obj_name: ?[*:0]const u8,
    _: DWORD,
    _: DWORD,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*sec.ACL,
    _: ?*sec.ACL,
) callconv(win_cc) DWORD {
    return if (obj_name != null) @intCast(ERROR_SUCCESS) else @intCast(sec.ERROR_INVALID_PARAMETER);
}

pub export fn SetNamedSecurityInfoW(
    obj_name: ?[*:0]const u16,
    _: DWORD,
    _: DWORD,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*sec.ACL,
    _: ?*sec.ACL,
) callconv(win_cc) DWORD {
    return if (obj_name != null) @intCast(ERROR_SUCCESS) else @intCast(sec.ERROR_INVALID_PARAMETER);
}

// ============================================================================
// Tokens, Privileges & Accounts APIs
// ============================================================================

pub export fn AllocateLocallyUniqueId(out_luid: ?*sec.LUID) callconv(win_cc) BOOL {
    return if (sec.allocateLocallyUniqueId(out_luid)) 1 else 0;
}

pub export fn LookupPrivilegeValueA(sys: ?[*:0]const u8, name: ?[*:0]const u8, out_luid: ?*sec.LUID) callconv(win_cc) BOOL {
    return if (sec.lookupPrivilegeValueA(sys, name, out_luid)) 1 else 0;
}

pub export fn LookupPrivilegeValueW(sys: ?[*:0]const u16, name: ?[*:0]const u16, out_luid: ?*sec.LUID) callconv(win_cc) BOOL {
    return if (sec.lookupPrivilegeValueW(sys, name, out_luid)) 1 else 0;
}

pub export fn LookupPrivilegeNameA(sys: ?[*:0]const u8, luid: ?*const sec.LUID, name: ?[*]u8, cch: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.lookupPrivilegeNameA(sys, luid, name, cch)) 1 else 0;
}

pub export fn LookupPrivilegeNameW(sys: ?[*:0]const u16, luid: ?*const sec.LUID, name: ?[*]u16, cch: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.lookupPrivilegeNameW(sys, luid, name, cch)) 1 else 0;
}

pub export fn OpenProcessToken(proc: HANDLE, access: DWORD, out_tok: ?*HANDLE) callconv(win_cc) BOOL {
    return if (sec.openProcessToken(proc, access, out_tok)) 1 else 0;
}

pub export fn OpenThreadToken(thread: HANDLE, access: DWORD, open_as_self: BOOL, out_tok: ?*HANDLE) callconv(win_cc) BOOL {
    return if (sec.openThreadToken(thread, access, open_as_self, out_tok)) 1 else 0;
}

pub export fn DuplicateToken(existing: HANDLE, imp_level: DWORD, out_tok: ?*HANDLE) callconv(win_cc) BOOL {
    return if (sec.duplicateTokenEx(existing, 0, null, imp_level, 2, out_tok)) 1 else 0;
}

pub export fn DuplicateTokenEx(
    existing: HANDLE,
    access: DWORD,
    attrs: ?*anyopaque,
    imp_level: DWORD,
    tok_type: DWORD,
    out_tok: ?*HANDLE,
) callconv(win_cc) BOOL {
    return if (sec.duplicateTokenEx(existing, access, attrs, imp_level, tok_type, out_tok)) 1 else 0;
}

pub export fn GetTokenInformation(
    tok: HANDLE,
    info_class: DWORD,
    out_buf: ?[*]u8,
    buf_len: DWORD,
    ret_len: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.getTokenInformation(tok, info_class, out_buf, buf_len, ret_len)) 1 else 0;
}

pub export fn AdjustTokenPrivileges(
    tok: HANDLE,
    disable_all: BOOL,
    new_state: ?*const sec.TOKEN_PRIVILEGES,
    buf_len: DWORD,
    prev_state: ?*sec.TOKEN_PRIVILEGES,
    ret_len: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.adjustTokenPrivileges(tok, disable_all, new_state, buf_len, prev_state, ret_len)) 1 else 0;
}

pub export fn CheckTokenMembership(tok: HANDLE, sid: ?*const anyopaque, out_member: ?*BOOL) callconv(win_cc) BOOL {
    return if (sec.checkTokenMembership(tok, sid, out_member)) 1 else 0;
}

pub export fn ImpersonateLoggedOnUser(tok: HANDLE) callconv(win_cc) BOOL {
    return if (sec.impersonateLoggedOnUser(tok)) 1 else 0;
}

pub export fn RevertToSelf() callconv(win_cc) BOOL {
    return if (sec.revertToSelf()) 1 else 0;
}

pub export fn LookupAccountNameA(
    sys: ?[*:0]const u8,
    acct: ?[*:0]const u8,
    sid: ?[*]u8,
    cb_sid: ?*DWORD,
    dom: ?[*]u8,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountNameA(sys, acct, sid, cb_sid, dom, cch_dom, use)) 1 else 0;
}

pub export fn LookupAccountNameW(
    sys: ?[*:0]const u16,
    acct: ?[*:0]const u16,
    sid: ?[*]u8,
    cb_sid: ?*DWORD,
    dom: ?[*]u16,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountNameW(sys, acct, sid, cb_sid, dom, cch_dom, use)) 1 else 0;
}

pub export fn LookupAccountSidA(
    sys: ?[*:0]const u8,
    sid: ?*const anyopaque,
    name: ?[*]u8,
    cch_name: ?*DWORD,
    dom: ?[*]u8,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountSidA(sys, sid, name, cch_name, dom, cch_dom, use)) 1 else 0;
}

pub export fn LookupAccountSidW(
    sys: ?[*:0]const u16,
    sid: ?*const anyopaque,
    name: ?[*]u16,
    cch_name: ?*DWORD,
    dom: ?[*]u16,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountSidW(sys, sid, name, cch_name, dom, cch_dom, use)) 1 else 0;
}

pub export fn GetUserNameA(buf: ?[*]u8, cch: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.getUserNameA(buf, cch)) 1 else 0;
}

pub export fn GetUserNameW(buf: ?[*]u16, cch: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.getUserNameW(buf, cch)) 1 else 0;
}

// ============================================================================
// Service Control Manager (SCM) APIs
// ============================================================================

pub export fn OpenSCManagerA(_: ?[*:0]const u8, _: ?[*:0]const u8, access: DWORD) callconv(win_cc) SC_HANDLE {
    return sec.openSCManager(access);
}

pub export fn OpenSCManagerW(_: ?[*:0]const u16, _: ?[*:0]const u16, access: DWORD) callconv(win_cc) SC_HANDLE {
    return sec.openSCManager(access);
}

pub export fn CreateServiceA(
    h_scm: SC_HANDLE,
    name: ?[*:0]const u8,
    display: ?[*:0]const u8,
    access: DWORD,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*DWORD,
    _: ?[*:0]const u8,
    start_name: ?[*:0]const u8,
    _: ?[*:0]const u8,
) callconv(win_cc) SC_HANDLE {
    return sec.createServiceAscii(h_scm, sliceA(name), sliceA(display), access, svc_type, start_type, err_ctrl, sliceA(bin_path), sliceA(start_name));
}

pub export fn CreateServiceW(
    h_scm: SC_HANDLE,
    name: ?[*:0]const u16,
    display: ?[*:0]const u16,
    access: DWORD,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*DWORD,
    _: ?[*:0]const u16,
    start_name: ?[*:0]const u16,
    _: ?[*:0]const u16,
) callconv(win_cc) SC_HANDLE {
    var nb: [96]u8 = @splat(0);
    var db: [128]u8 = @splat(0);
    var bb: [160]u8 = @splat(0);
    var sb: [64]u8 = @splat(0);
    return sec.createServiceAscii(h_scm, wideToAscii(name, &nb), wideToAscii(display, &db), access, svc_type, start_type, err_ctrl, wideToAscii(bin_path, &bb), wideToAscii(start_name, &sb));
}

pub export fn OpenServiceA(h_scm: SC_HANDLE, name: ?[*:0]const u8, access: DWORD) callconv(win_cc) SC_HANDLE {
    return sec.openServiceAscii(h_scm, sliceA(name), access);
}

pub export fn OpenServiceW(h_scm: SC_HANDLE, name: ?[*:0]const u16, access: DWORD) callconv(win_cc) SC_HANDLE {
    var nb: [96]u8 = @splat(0);
    return sec.openServiceAscii(h_scm, wideToAscii(name, &nb), access);
}

pub export fn StartServiceA(h_svc: SC_HANDLE, _: DWORD, _: ?*const ?[*:0]const u8) callconv(win_cc) BOOL {
    return if (sec.startService(h_svc)) 1 else 0;
}

pub export fn StartServiceW(h_svc: SC_HANDLE, _: DWORD, _: ?*const ?[*:0]const u16) callconv(win_cc) BOOL {
    return if (sec.startService(h_svc)) 1 else 0;
}

pub export fn ControlService(h_svc: SC_HANDLE, control: DWORD, out_status: ?*sec.SERVICE_STATUS) callconv(win_cc) BOOL {
    return if (sec.controlService(h_svc, control, out_status)) 1 else 0;
}

pub export fn QueryServiceStatus(h_svc: SC_HANDLE, out_status: ?*sec.SERVICE_STATUS) callconv(win_cc) BOOL {
    return if (sec.queryServiceStatus(h_svc, out_status)) 1 else 0;
}

pub export fn QueryServiceStatusEx(
    h_svc: SC_HANDLE,
    info_level: DWORD,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.queryServiceStatusEx(h_svc, info_level, out_buf, buf_size, bytes_needed)) 1 else 0;
}

pub export fn QueryServiceConfigA(h_svc: SC_HANDLE, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.queryServiceConfigA(h_svc, out_buf, buf_size, bytes_needed)) 1 else 0;
}

pub export fn QueryServiceConfigW(h_svc: SC_HANDLE, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.queryServiceConfigW(h_svc, out_buf, buf_size, bytes_needed)) 1 else 0;
}

pub export fn ChangeServiceConfigA(
    h_svc: SC_HANDLE,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*DWORD,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    display: ?[*:0]const u8,
) callconv(win_cc) BOOL {
    const bp: ?[]const u8 = if (bin_path != null) sliceA(bin_path) else null;
    const dn: ?[]const u8 = if (display != null) sliceA(display) else null;
    return if (sec.changeServiceConfigAscii(h_svc, svc_type, start_type, err_ctrl, bp, dn)) 1 else 0;
}

pub export fn ChangeServiceConfigW(
    h_svc: SC_HANDLE,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*DWORD,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    display: ?[*:0]const u16,
) callconv(win_cc) BOOL {
    var bb: [160]u8 = @splat(0);
    var db: [128]u8 = @splat(0);
    const bp: ?[]const u8 = if (bin_path != null) wideToAscii(bin_path, &bb) else null;
    const dn: ?[]const u8 = if (display != null) wideToAscii(display, &db) else null;
    return if (sec.changeServiceConfigAscii(h_svc, svc_type, start_type, err_ctrl, bp, dn)) 1 else 0;
}

pub export fn EnumServicesStatusExA(
    h_scm: SC_HANDLE,
    _: DWORD,
    svc_type: DWORD,
    svc_state: DWORD,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
    services_returned: ?*DWORD,
    _: ?*DWORD,
    _: ?[*:0]const u8,
) callconv(win_cc) BOOL {
    return if (sec.enumServicesStatusEx(h_scm, svc_type, svc_state, out_buf, buf_size, bytes_needed, services_returned, false)) 1 else 0;
}

pub export fn EnumServicesStatusExW(
    h_scm: SC_HANDLE,
    _: DWORD,
    svc_type: DWORD,
    svc_state: DWORD,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
    services_returned: ?*DWORD,
    _: ?*DWORD,
    _: ?[*:0]const u16,
) callconv(win_cc) BOOL {
    return if (sec.enumServicesStatusEx(h_scm, svc_type, svc_state, out_buf, buf_size, bytes_needed, services_returned, true)) 1 else 0;
}

pub export fn DeleteService(h_svc: SC_HANDLE) callconv(win_cc) BOOL {
    return if (sec.deleteService(h_svc)) 1 else 0;
}

pub export fn CloseServiceHandle(h: SC_HANDLE) callconv(win_cc) BOOL {
    return if (sec.closeServiceHandle(h)) 1 else 0;
}

pub export fn StartServiceCtrlDispatcherA(table: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (table != null) 1 else 0;
}

pub export fn StartServiceCtrlDispatcherW(table: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (table != null) 1 else 0;
}

pub export fn RegisterServiceCtrlHandlerA(name: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    return sec.registerServiceCtrlHandlerAscii(sliceA(name));
}

pub export fn RegisterServiceCtrlHandlerW(name: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    var nb: [96]u8 = @splat(0);
    return sec.registerServiceCtrlHandlerAscii(wideToAscii(name, &nb));
}

pub export fn RegisterServiceCtrlHandlerExA(name: ?[*:0]const u8, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    return sec.registerServiceCtrlHandlerAscii(sliceA(name));
}

pub export fn RegisterServiceCtrlHandlerExW(name: ?[*:0]const u16, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    var nb: [96]u8 = @splat(0);
    return sec.registerServiceCtrlHandlerAscii(wideToAscii(name, &nb));
}

pub export fn SetServiceStatus(h_status: SERVICE_STATUS_HANDLE, status: ?*const sec.SERVICE_STATUS) callconv(win_cc) BOOL {
    return if (sec.setServiceStatus(h_status, status)) 1 else 0;
}

pub export fn LockServiceDatabase(h_scm: SC_HANDLE) callconv(win_cc) SC_LOCK {
    return sec.lockServiceDatabase(h_scm);
}

pub export fn UnlockServiceDatabase(lock_handle: SC_LOCK) callconv(win_cc) BOOL {
    return if (sec.unlockServiceDatabase(lock_handle)) 1 else 0;
}

// ============================================================================
// ETW & EventLog APIs
// ============================================================================

pub export fn EventRegister(provider_id: ?*const sec.Guid, _: ?*const anyopaque, _: ?*anyopaque, out_reg: ?*REGHANDLE) callconv(win_cc) ULONG {
    return sec.eventRegister(provider_id, out_reg);
}

pub export fn EventUnregister(reg: REGHANDLE) callconv(win_cc) ULONG {
    return sec.eventUnregister(reg);
}

pub export fn EventEnabled(reg: REGHANDLE, desc: ?*const sec.EVENT_DESCRIPTOR) callconv(win_cc) BOOLEAN {
    return sec.eventEnabled(reg, desc);
}

pub export fn EventProviderEnabled(reg: REGHANDLE, level: u8, keyword: u64) callconv(win_cc) BOOLEAN {
    return sec.eventProviderEnabled(reg, level, keyword);
}

pub export fn EventWrite(reg: REGHANDLE, _: ?*const sec.EVENT_DESCRIPTOR, _: ULONG, _: ?*const anyopaque) callconv(win_cc) ULONG {
    return sec.eventWrite(reg);
}

pub export fn EventWriteString(reg: REGHANDLE, _: u8, _: u64, _: ?[*:0]const u16) callconv(win_cc) ULONG {
    return sec.eventWrite(reg);
}

pub export fn EventWriteTransfer(
    reg: REGHANDLE,
    _: ?*const sec.EVENT_DESCRIPTOR,
    _: ?*const sec.Guid,
    _: ?*const sec.Guid,
    _: ULONG,
    _: ?*const anyopaque,
) callconv(win_cc) ULONG {
    return sec.eventWrite(reg);
}

pub export fn EventActivityIdControl(ctrl_code: ULONG, activity_id: ?*sec.Guid) callconv(win_cc) ULONG {
    return sec.eventActivityIdControl(ctrl_code, activity_id);
}

pub export fn RegisterEventSourceA(_: ?[*:0]const u8, src_name: ?[*:0]const u8) callconv(win_cc) HANDLE {
    return sec.registerEventSourceAscii(sliceA(src_name));
}

pub export fn RegisterEventSourceW(_: ?[*:0]const u16, src_name: ?[*:0]const u16) callconv(win_cc) HANDLE {
    var sb: [96]u8 = @splat(0);
    return sec.registerEventSourceAscii(wideToAscii(src_name, &sb));
}

pub export fn DeregisterEventSource(h: HANDLE) callconv(win_cc) BOOL {
    return if (sec.deregisterEventSource(h)) 1 else 0;
}

pub export fn ReportEventA(
    h: HANDLE,
    _: u16,
    _: u16,
    _: DWORD,
    _: ?*const anyopaque,
    _: u16,
    _: DWORD,
    _: ?*const ?[*:0]const u8,
    _: ?*const anyopaque,
) callconv(win_cc) BOOL {
    return if (sec.reportEvent(h)) 1 else 0;
}

pub export fn ReportEventW(
    h: HANDLE,
    _: u16,
    _: u16,
    _: DWORD,
    _: ?*const anyopaque,
    _: u16,
    _: DWORD,
    _: ?*const ?[*:0]const u16,
    _: ?*const anyopaque,
) callconv(win_cc) BOOL {
    return if (sec.reportEvent(h)) 1 else 0;
}

pub export fn RegisterTraceGuidsA(
    _: ?*const anyopaque,
    _: ?*anyopaque,
    ctrl_guid: ?*const sec.Guid,
    _: ULONG,
    _: ?*const anyopaque,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    out_handle: ?*TRACEHANDLE,
) callconv(win_cc) ULONG {
    return sec.eventRegister(ctrl_guid, out_handle);
}

pub export fn RegisterTraceGuidsW(
    _: ?*const anyopaque,
    _: ?*anyopaque,
    ctrl_guid: ?*const sec.Guid,
    _: ULONG,
    _: ?*const anyopaque,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    out_handle: ?*TRACEHANDLE,
) callconv(win_cc) ULONG {
    return sec.eventRegister(ctrl_guid, out_handle);
}

pub export fn UnregisterTraceGuids(reg: TRACEHANDLE) callconv(win_cc) ULONG {
    return sec.eventUnregister(reg);
}

pub export fn GetTraceLoggerHandle(buf: ?*const anyopaque) callconv(win_cc) TRACEHANDLE {
    return if (buf != null) @intFromPtr(buf.?) else 0;
}

pub export fn GetTraceEnableLevel(_: TRACEHANDLE) callconv(win_cc) u8 {
    return 4;
}

pub export fn GetTraceEnableFlags(_: TRACEHANDLE) callconv(win_cc) ULONG {
    return 0xFFFFFFFF;
}

pub export fn TraceMessage(_: TRACEHANDLE, _: ULONG, _: ?*const sec.Guid, _: u16) callconv(.c) ULONG {
    return @intCast(ERROR_SUCCESS);
}

// ============================================================================
// CryptoAPI & RtlGenRandom APIs
// ============================================================================

pub export fn CryptAcquireContextA(
    out_prov: ?*HCRYPTPROV,
    container: ?[*:0]const u8,
    _: ?[*:0]const u8,
    prov_type: DWORD,
    _: DWORD,
) callconv(win_cc) BOOL {
    return if (sec.cryptAcquireContextAscii(out_prov, sliceA(container), prov_type)) 1 else 0;
}

pub export fn CryptAcquireContextW(
    out_prov: ?*HCRYPTPROV,
    container: ?[*:0]const u16,
    _: ?[*:0]const u16,
    prov_type: DWORD,
    _: DWORD,
) callconv(win_cc) BOOL {
    var cb: [96]u8 = @splat(0);
    return if (sec.cryptAcquireContextAscii(out_prov, wideToAscii(container, &cb), prov_type)) 1 else 0;
}

pub export fn CryptReleaseContext(hprov: HCRYPTPROV, _: DWORD) callconv(win_cc) BOOL {
    return if (sec.cryptReleaseContext(hprov)) 1 else 0;
}

pub export fn CryptGetProvParam(hprov: HCRYPTPROV, param: DWORD, out_data: ?[*]u8, data_len: ?*DWORD, _: DWORD) callconv(win_cc) BOOL {
    return if (sec.cryptGetProvParam(hprov, param, out_data, data_len)) 1 else 0;
}

pub export fn CryptGenRandom(hprov: HCRYPTPROV, len: DWORD, buf: ?[*]u8) callconv(win_cc) BOOL {
    return if (sec.cryptGenRandom(hprov, len, buf)) 1 else 0;
}

pub export fn CryptCreateHash(hprov: HCRYPTPROV, alg_id: ALG_ID, _: HCRYPTKEY, _: DWORD, out_hash: ?*HCRYPTHASH) callconv(win_cc) BOOL {
    return if (sec.cryptCreateHash(hprov, alg_id, out_hash)) 1 else 0;
}

pub export fn CryptHashData(hhash: HCRYPTHASH, data: ?[*]const u8, data_len: DWORD, _: DWORD) callconv(win_cc) BOOL {
    return if (sec.cryptHashData(hhash, data, data_len)) 1 else 0;
}

pub export fn CryptGetHashParam(hhash: HCRYPTHASH, param: DWORD, out_data: ?[*]u8, data_len: ?*DWORD, _: DWORD) callconv(win_cc) BOOL {
    return if (sec.cryptGetHashParam(hhash, param, out_data, data_len)) 1 else 0;
}

pub export fn CryptDuplicateHash(hhash: HCRYPTHASH, _: ?*DWORD, _: DWORD, out_hash: ?*HCRYPTHASH) callconv(win_cc) BOOL {
    return if (sec.cryptDuplicateHash(hhash, out_hash)) 1 else 0;
}

pub export fn CryptDestroyHash(hhash: HCRYPTHASH) callconv(win_cc) BOOL {
    return if (sec.cryptDestroyHash(hhash)) 1 else 0;
}

pub export fn CryptGenKey(hprov: HCRYPTPROV, alg_id: ALG_ID, _: DWORD, out_key: ?*HCRYPTKEY) callconv(win_cc) BOOL {
    return if (sec.cryptGenKey(hprov, alg_id, out_key)) 1 else 0;
}

pub export fn CryptDestroyKey(hkey: HCRYPTKEY) callconv(win_cc) BOOL {
    return if (sec.cryptDestroyKey(hkey)) 1 else 0;
}

pub export fn SystemFunction036(buf: ?[*]u8, len: ULONG) callconv(win_cc) BOOLEAN {
    const b = buf orelse return 0;
    if (len > 0) sec.fillCryptoRandom(b[0..len]);
    return 1;
}

pub export fn MD5Init(ctx: ?*sec.MD5_CTX) callconv(win_cc) void {
    sec.md5Init(ctx);
}

pub export fn MD5Update(ctx: ?*sec.MD5_CTX, input: ?[*]const u8, len: u32) callconv(win_cc) void {
    sec.md5Update(ctx, input, len);
}

pub export fn MD5Final(ctx: ?*sec.MD5_CTX) callconv(win_cc) void {
    sec.md5Final(ctx);
}

pub export fn A_SHAInit(ctx: ?*sec.A_SHA_CTX) callconv(win_cc) void {
    sec.shaInit(ctx);
}

pub export fn A_SHAUpdate(ctx: ?*sec.A_SHA_CTX, input: ?[*]const u8, len: u32) callconv(win_cc) void {
    sec.shaUpdate(ctx, input, len);
}

pub export fn A_SHAFinal(ctx: ?*sec.A_SHA_CTX, out_digest: ?[*]u8) callconv(win_cc) void {
    sec.shaFinal(ctx, out_digest);
}

// ============================================================================
// Credential Manager & LSA APIs
// ============================================================================

pub export fn CredWriteA(cred: ?*const sec.CREDENTIALA, _: DWORD) callconv(win_cc) BOOL {
    const c = cred orelse return 0;
    const blob: []const u8 = if (c.credential_blob) |p| p[0..c.credential_blob_size] else &.{};
    return if (sec.credWriteAscii(c.flags, c.cred_type, sliceA(c.target_name), sliceA(c.user_name), sliceA(c.comment), blob, c.persist)) 1 else 0;
}

pub export fn CredWriteW(cred: ?*const sec.CREDENTIALW, _: DWORD) callconv(win_cc) BOOL {
    const c = cred orelse return 0;
    var tb: [128]u8 = @splat(0);
    var ub: [96]u8 = @splat(0);
    var cb: [96]u8 = @splat(0);
    const blob: []const u8 = if (c.credential_blob) |p| p[0..c.credential_blob_size] else &.{};
    return if (sec.credWriteAscii(c.flags, c.cred_type, wideToAscii(c.target_name, &tb), wideToAscii(c.user_name, &ub), wideToAscii(c.comment, &cb), blob, c.persist)) 1 else 0;
}

pub export fn CredReadA(target: ?[*:0]const u8, cred_type: DWORD, _: DWORD, out_cred: ?*?*anyopaque) callconv(win_cc) BOOL {
    return if (sec.credReadAscii(sliceA(target), cred_type, false, out_cred)) 1 else 0;
}

pub export fn CredReadW(target: ?[*:0]const u16, cred_type: DWORD, _: DWORD, out_cred: ?*?*anyopaque) callconv(win_cc) BOOL {
    var tb: [128]u8 = @splat(0);
    return if (sec.credReadAscii(wideToAscii(target, &tb), cred_type, true, out_cred)) 1 else 0;
}

pub export fn CredDeleteA(target: ?[*:0]const u8, cred_type: DWORD, _: DWORD) callconv(win_cc) BOOL {
    return if (sec.credDeleteAscii(sliceA(target), cred_type)) 1 else 0;
}

pub export fn CredDeleteW(target: ?[*:0]const u16, cred_type: DWORD, _: DWORD) callconv(win_cc) BOOL {
    var tb: [128]u8 = @splat(0);
    return if (sec.credDeleteAscii(wideToAscii(target, &tb), cred_type)) 1 else 0;
}

pub export fn CredFree(buf: ?*anyopaque) callconv(win_cc) void {
    sec.credFree(buf);
}

pub export fn LsaOpenPolicy(_: ?*const sec.LSA_UNICODE_STRING, _: ?*const anyopaque, _: DWORD, out_handle: ?*LSA_HANDLE) callconv(win_cc) NTSTATUS {
    return sec.lsaOpenPolicy(out_handle);
}

pub export fn LsaClose(h: LSA_HANDLE) callconv(win_cc) NTSTATUS {
    return sec.lsaClose(h);
}

pub export fn LsaFreeMemory(_: ?*anyopaque) callconv(win_cc) NTSTATUS {
    return sec.STATUS_SUCCESS;
}

pub export fn LsaNtStatusToWinError(status: NTSTATUS) callconv(win_cc) ULONG {
    return sec.lsaNtStatusToWinError(status);
}

pub export fn LsaLookupNames(
    h: LSA_HANDLE,
    count: ULONG,
    names: ?[*]const sec.LSA_UNICODE_STRING,
    out_domains: ?*?*sec.LSA_REFERENCED_DOMAIN_LIST,
    out_sids: ?*?*sec.LSA_TRANSLATED_SID,
) callconv(win_cc) NTSTATUS {
    return sec.lsaLookupNames(h, count, names, out_domains, out_sids);
}

pub export fn LsaLookupSids(
    h: LSA_HANDLE,
    count: ULONG,
    sids: ?[*]const ?*const anyopaque,
    out_domains: ?*?*sec.LSA_REFERENCED_DOMAIN_LIST,
    out_names: ?*?*sec.LSA_TRANSLATED_NAME,
) callconv(win_cc) NTSTATUS {
    return sec.lsaLookupSids(h, count, sids, out_domains, out_names);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "Vodka PE advapi32 SID validation and sizing" {
    const sid = [_]u8{ 1, 2, 0, 0, 0, 0, 0, 5, 21, 0, 0, 0, 100, 0, 0, 0 };
    try std.testing.expectEqual(@as(BOOL, 1), IsValidSid(&sid));
    try std.testing.expectEqual(@as(DWORD, 16), GetLengthSid(&sid));
    var copy: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(BOOL, 1), CopySid(16, &copy, &sid));
    try std.testing.expectEqualSlices(u8, &sid, &copy);
}

test "Vodka PE advapi32 Registry CRUD, enumeration, and seeded Windows 10 keys" {
    var cv: HKEY = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, RegOpenKeyExA(HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", 0, 0x20019, &cv));
    defer _ = RegCloseKey(cv);

    var build_buf: [32]u8 = @splat(0);
    var build_len: DWORD = build_buf.len;
    var rtype: DWORD = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, RegQueryValueExA(cv, "CurrentBuild", null, &rtype, &build_buf, &build_len));
    try std.testing.expectEqualStrings("19045", build_buf[0 .. build_len - 1]);

    var major: [4]u8 = @splat(0);
    var major_len: DWORD = 4;
    try std.testing.expectEqual(ERROR_SUCCESS, RegGetValueA(HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", "CurrentMajorVersionNumber", sec.RRF_RT_REG_DWORD, null, &major, &major_len));
    try std.testing.expectEqual(@as(u32, 10), std.mem.readInt(u32, &major, .little));

    var k: HKEY = 0;
    var disp: DWORD = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, RegCreateKeyExA(HKEY_CURRENT_USER, "Software\\VodkaTest\\RegDeep", 0, null, 0, 0xF003F, null, &k, &disp));
    defer _ = RegCloseKey(k);
    try std.testing.expectEqual(ERROR_SUCCESS, RegSetValueExA(k, "Alpha", 0, REG_SZ, "ValueA".ptr, 7));
    var sub_cnt: DWORD = 0;
    var val_cnt: DWORD = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, RegQueryInfoKeyA(k, null, null, null, &sub_cnt, null, null, &val_cnt, null, null, null, null));
    try std.testing.expectEqual(@as(DWORD, 1), val_cnt);
    try std.testing.expectEqual(ERROR_SUCCESS, RegDeleteValueA(k, "Alpha"));
    try std.testing.expectEqual(ERROR_SUCCESS, RegDeleteKeyA(HKEY_CURRENT_USER, "Software\\VodkaTest\\RegDeep"));
}

test "Vodka PE advapi32 CryptoAPI real SHA-256, RtlGenRandom, SCM & ETW" {
    var prov: HCRYPTPROV = 0;
    try std.testing.expectEqual(@as(BOOL, 1), CryptAcquireContextA(&prov, null, null, 24, 0));
    defer _ = CryptReleaseContext(prov, 0);

    var h: HCRYPTHASH = 0;
    try std.testing.expectEqual(@as(BOOL, 1), CryptCreateHash(prov, sec.CALG_SHA_256, 0, 0, &h));
    defer _ = CryptDestroyHash(h);
    try std.testing.expectEqual(@as(BOOL, 1), CryptHashData(h, "abc".ptr, 3, 0));
    var out: [32]u8 = @splat(0);
    var olen: DWORD = 32;
    try std.testing.expectEqual(@as(BOOL, 1), CryptGetHashParam(h, sec.HP_HASHVAL, &out, &olen, 0));
    try std.testing.expectEqual(@as(u8, 0xba), out[0]);
    try std.testing.expectEqual(@as(u8, 0xad), out[31]);

    var rnd: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(BOOLEAN, 1), SystemFunction036(&rnd, 16));

    // ETW register + activity ID + write
    var reg: REGHANDLE = 0;
    try std.testing.expectEqual(@as(ULONG, 0), EventRegister(&abi.IID_IUnknown, null, null, &reg));
    try std.testing.expectEqual(@as(BOOLEAN, 1), EventProviderEnabled(reg, 4, 1));
    var act: sec.Guid = std.mem.zeroes(sec.Guid);
    try std.testing.expectEqual(@as(ULONG, 0), EventActivityIdControl(sec.EVENT_ACTIVITY_CTRL_CREATE_ID, &act));
    try std.testing.expectEqual(@as(ULONG, 0), EventWrite(reg, null, 0, null));
    try std.testing.expectEqual(@as(ULONG, 0), EventUnregister(reg));

    // UserName & LookupPrivilegeValue
    var uname: [32]u8 = @splat(0);
    var ulen: DWORD = uname.len;
    try std.testing.expectEqual(@as(BOOL, 1), GetUserNameA(&uname, &ulen));
    try std.testing.expectEqualStrings("vodka", uname[0 .. ulen - 1]);
}
