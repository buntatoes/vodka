// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch netapi32.dll (Network Management & NetBIOS API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const Ncb = extern struct {
    ncb_command: u8,
    ncb_retcode: u8,
    ncb_lsn: u8,
    ncb_num: u8,
    ncb_buffer: ?[*]u8,
    ncb_length: u16,
    ncb_callname: [16]u8,
    ncb_name: [16]u8,
    ncb_rto: u8,
    ncb_sto: u8,
    ncb_post: ?*const anyopaque,
    ncb_lana_num: u8,
    ncb_cmd_cplt: u8,
    ncb_reserve: [10]u8,
    ncb_event: usize,
};

pub const DsRolePrimaryDomainInfoBasic = extern struct {
    MachineRole: u32,
    Flags: u32,
    DomainNameFlat: ?[*:0]u16,
    DomainNameDns: ?[*:0]u16,
    DomainForestName: ?[*:0]u16,
    DomainGuid: net.Guid,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn NetApiBufferAllocate(byte_count: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferAllocate(byte_count, buf_out);
}

pub export fn NetapipBufferAllocate(byte_count: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferAllocate(byte_count, buf_out);
}

pub export fn NetApiBufferReallocate(old_buf: ?*anyopaque, new_size: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferReallocate(old_buf, new_size, buf_out);
}

pub export fn NetApiBufferFree(buf: ?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferFree(buf);
}

pub export fn NetApiBufferSize(buf: ?*anyopaque, size_out: ?*u32) callconv(win_cc) u32 {
    return net.netApiBufferSize(buf, size_out);
}

pub export fn NetUserGetInfo(_: ?[*:0]const u16, username: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netUserGetInfo(username, level, buf_out);
}

pub export fn NetUserEnum(_: ?[*:0]const u16, level: u32, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    const rc = net.netUserGetInfo(null, level, buf_out);
    if (rc == net.ERROR_SUCCESS) {
        if (entries_read) |p| p.* = 1;
        if (total_entries) |p| p.* = 1;
    }
    return rc;
}

pub export fn NetUserGetGroups(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32) callconv(win_cc) u32 {
    if (buf_out) |p| p.* = null;
    if (entries_read) |p| p.* = 0;
    if (total_entries) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NetUserGetLocalGroups(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32) callconv(win_cc) u32 {
    if (buf_out) |p| p.* = null;
    if (entries_read) |p| p.* = 0;
    if (total_entries) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NetUserModalsGet(_: ?[*:0]const u16, _: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferAllocate(64, buf_out);
}

pub export fn NetWkstaGetInfo(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netWkstaGetInfo(level, buf_out);
}

pub export fn NetWkstaUserGetInfo(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netWkstaUserGetInfo(level, buf_out);
}

pub export fn NetWkstaUserEnum(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    const rc = net.netWkstaUserGetInfo(level, buf_out);
    if (rc == net.ERROR_SUCCESS) {
        if (entries_read) |p| p.* = 1;
        if (total_entries) |p| p.* = 1;
    }
    return rc;
}

pub export fn NetWkstaTransportEnum(_: ?[*:0]const u16, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    if (buf_out) |p| p.* = null;
    if (entries_read) |p| p.* = 0;
    if (total_entries) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NetServerGetInfo(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netServerGetInfo(level, buf_out);
}

pub export fn NetServerEnum(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: u32, _: ?[*:0]const u16, _: ?*u32) callconv(win_cc) u32 {
    const rc = net.netServerGetInfo(level, buf_out);
    if (rc == net.ERROR_SUCCESS) {
        if (entries_read) |p| p.* = 1;
        if (total_entries) |p| p.* = 1;
    }
    return rc;
}

pub export fn NetShareEnum(_: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    return net.netShareEnum(level, buf_out, entries_read, total_entries);
}

pub export fn NetShareGetInfo(_: ?[*:0]const u16, _: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netShareEnum(level, buf_out, null, null);
}

pub export fn NetGetJoinInformation(_: ?[*:0]const u16, name_out: ?*?[*:0]u16, status_out: ?*u32) callconv(win_cc) u32 {
    return net.netGetJoinInformation(name_out, status_out);
}

pub export fn NetLocalGroupEnum(_: ?[*:0]const u16, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*usize) callconv(win_cc) u32 {
    if (buf_out) |p| p.* = null;
    if (entries_read) |p| p.* = 0;
    if (total_entries) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NetGroupEnum(_: ?[*:0]const u16, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*usize) callconv(win_cc) u32 {
    if (buf_out) |p| p.* = null;
    if (entries_read) |p| p.* = 0;
    if (total_entries) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NetUseEnum(_: ?[*:0]const u16, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    if (buf_out) |p| p.* = null;
    if (entries_read) |p| p.* = 0;
    if (total_entries) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn NetSessionEnum(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, buf_out: ?*?*anyopaque, _: u32, entries_read: ?*u32, total_entries: ?*u32, _: ?*u32) callconv(win_cc) u32 {
    if (buf_out) |p| p.* = null;
    if (entries_read) |p| p.* = 0;
    if (total_entries) |p| p.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn DsRoleGetPrimaryDomainInformation(_: ?[*:0]const u16, info_level: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    const out = buf_out orelse return net.ERROR_INVALID_PARAMETER;
    if (info_level != 1) return net.ERROR_INVALID_PARAMETER;
    var raw: ?*anyopaque = null;
    const rc = net.netApiBufferAllocate(128, &raw);
    if (rc != net.ERROR_SUCCESS) return rc;
    const base: [*]u8 = @ptrCast(raw.?);
    const info: *DsRolePrimaryDomainInfoBasic = @ptrCast(@alignCast(base));
    info.* = std.mem.zeroes(DsRolePrimaryDomainInfoBasic);
    info.MachineRole = 0; // DsRole_RoleStandaloneWorkstation
    const flat: [*]u16 = @ptrCast(@alignCast(base + 64));
    _ = net.asciiToUtf16Buf("WORKGROUP", flat[0..16]);
    info.DomainNameFlat = @ptrCast(flat);
    out.* = raw;
    return net.ERROR_SUCCESS;
}

pub export fn DsRoleFreeMemory(buf: ?*anyopaque) callconv(win_cc) void {
    _ = net.netApiBufferFree(buf);
}

pub export fn DsGetDcNameA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*const net.Guid, _: ?[*:0]const u8, _: u32, info: ?*?*anyopaque) callconv(win_cc) u32 {
    if (info) |p| p.* = null;
    return 1355; // ERROR_NO_SUCH_DOMAIN
}

pub export fn DsGetDcNameW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*const net.Guid, _: ?[*:0]const u16, _: u32, info: ?*?*anyopaque) callconv(win_cc) u32 {
    if (info) |p| p.* = null;
    return 1355; // ERROR_NO_SUCH_DOMAIN
}

pub export fn Netbios(pncb: ?*Ncb) callconv(win_cc) u8 {
    const ncb = pncb orelse return 0x22;
    const cmd = ncb.ncb_command & 0x7F;
    switch (cmd) {
        0x32 => { // NCBRESET
            ncb.ncb_retcode = 0;
            ncb.ncb_cmd_cplt = 0;
            return 0;
        },
        0x37 => { // NCBENUM
            if (ncb.ncb_buffer) |b| {
                if (ncb.ncb_length >= 2) {
                    b[0] = 1; // 1 LANA
                    b[1] = 0; // LANA 0
                }
            }
            ncb.ncb_retcode = 0;
            ncb.ncb_cmd_cplt = 0;
            return 0;
        },
        0x33 => { // NCBASTAT
            if (ncb.ncb_buffer) |b| {
                if (ncb.ncb_length >= 6) {
                    b[0..6].* = .{ 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x01 };
                }
            }
            ncb.ncb_retcode = 0;
            ncb.ncb_cmd_cplt = 0;
            return 0;
        },
        else => {
            ncb.ncb_retcode = 0;
            ncb.ncb_cmd_cplt = 0;
            return 0;
        },
    }
}

pub export fn NetpNetBiosStatusToApiStatus(status: u8) callconv(win_cc) u32 {
    return if (status == 0) net.ERROR_SUCCESS else net.ERROR_NOT_SUPPORTED;
}

pub export fn DavGetHTTPFromUNCPath(unc: ?[*:0]const u16, http_out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) u32 {
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    if (unc == null) return net.ERROR_INVALID_PARAMETER;
    if (http_out != null and lp.* > 0) http_out.?[0] = 0;
    lp.* = 0;
    return net.ERROR_NOT_SUPPORTED;
}

pub export fn DavGetUNCFromHTTPPath(http: ?[*:0]const u16, unc_out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) u32 {
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    if (http == null) return net.ERROR_INVALID_PARAMETER;
    if (unc_out != null and lp.* > 0) unc_out.?[0] = 0;
    lp.* = 0;
    return net.ERROR_NOT_SUPPORTED;
}
