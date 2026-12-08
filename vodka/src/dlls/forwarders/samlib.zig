// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE samlib.dll — Security Account Manager (SAM) Client API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const UnicodeString = extern struct {
    length: u16,
    maximum_length: u16,
    buffer: ?[*]const u16,
};

pub const Sid = extern struct {
    revision: u8,
    sub_authority_count: u8,
    identifier_authority: [6]u8,
    sub_authority: [4]u32,
};

pub const SamRidEnumeration = extern struct {
    relative_id: u32,
    name: UnicodeString,
};

pub const UserAccountNameInfo = extern struct {
    user_name: UnicodeString,
};

fn comptimeUtf16(comptime s: []const u8) []const u16 {
    comptime {
        var out: [s.len]u16 = undefined;
        for (s, 0..) |c, i| out[i] = c;
        const final = out;
        return &final;
    }
}

const g_builtin_sid = Sid{
    .revision = 1,
    .sub_authority_count = 1,
    .identifier_authority = .{ 0, 0, 0, 0, 0, 5 },
    .sub_authority = .{ 32, 0, 0, 0 },
};

const g_local_sid = Sid{
    .revision = 1,
    .sub_authority_count = 4,
    .identifier_authority = .{ 0, 0, 0, 0, 0, 5 },
    .sub_authority = .{ 21, 0x10203040, 0x50607080, 0x90A0B0C0 },
};

const g_domain_builtin_w = comptimeUtf16("Builtin");
const g_domain_local_w = comptimeUtf16("VodkaHost");
const g_user_admin_w = comptimeUtf16("Administrator");
const g_user_guest_w = comptimeUtf16("Guest");
const g_user_default_w = comptimeUtf16("DefaultUser");

const g_domains_enum = [_]SamRidEnumeration{
    .{
        .relative_id = 0,
        .name = .{ .length = @intCast(g_domain_builtin_w.len * 2), .maximum_length = @intCast(g_domain_builtin_w.len * 2), .buffer = g_domain_builtin_w.ptr },
    },
    .{
        .relative_id = 1,
        .name = .{ .length = @intCast(g_domain_local_w.len * 2), .maximum_length = @intCast(g_domain_local_w.len * 2), .buffer = g_domain_local_w.ptr },
    },
};

var g_user_info_admin = UserAccountNameInfo{
    .user_name = .{ .length = @intCast(g_user_admin_w.len * 2), .maximum_length = @intCast(g_user_admin_w.len * 2), .buffer = g_user_admin_w.ptr },
};
var g_user_info_guest = UserAccountNameInfo{
    .user_name = .{ .length = @intCast(g_user_guest_w.len * 2), .maximum_length = @intCast(g_user_guest_w.len * 2), .buffer = g_user_guest_w.ptr },
};
var g_user_info_default = UserAccountNameInfo{
    .user_name = .{ .length = @intCast(g_user_default_w.len * 2), .maximum_length = @intCast(g_user_default_w.len * 2), .buffer = g_user_default_w.ptr },
};

const HandleKind = enum { none, server, domain, user };

const HandleSlot = struct {
    kind: HandleKind = .none,
    domain_id: u32 = 0,
    user_rid: u32 = 0,
};

const MAX_HANDLES: usize = 32;
const HANDLE_MAGIC: usize = 0x5A4D_0000;

var g_handles: [MAX_HANDLES]HandleSlot = @splat(.{});

fn allocHandle(slot: HandleSlot) ?usize {
    for (&g_handles, 0..) |*h, idx| {
        if (h.kind == .none) {
            h.* = slot;
            return HANDLE_MAGIC | idx;
        }
    }
    return null;
}

fn getHandle(h: usize, expected: HandleKind) ?*HandleSlot {
    if ((h & 0xFFFF_0000) != HANDLE_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_HANDLES or g_handles[idx].kind != expected) return null;
    return &g_handles[idx];
}

pub export fn SamConnect(
    _: ?*const UnicodeString,
    server_handle: ?*usize,
    _: u32,
    _: ?*const anyopaque,
) callconv(abi.win_cc) i32 {
    const out = server_handle orelse return abi.STATUS_INVALID_PARAMETER;
    const h = allocHandle(.{ .kind = .server }) orelse return abi.STATUS_NO_MEMORY;
    out.* = h;
    return abi.STATUS_SUCCESS;
}

pub export fn SamCloseHandle(sam_handle: usize) callconv(abi.win_cc) i32 {
    if ((sam_handle & 0xFFFF_0000) != HANDLE_MAGIC) return abi.STATUS_INVALID_PARAMETER;
    const idx = sam_handle & 0xFFFF;
    if (idx >= MAX_HANDLES or g_handles[idx].kind == .none) return abi.STATUS_INVALID_PARAMETER;
    g_handles[idx].kind = .none;
    return abi.STATUS_SUCCESS;
}

pub export fn SamEnumerateDomainsInSamServer(
    server_handle: usize,
    enumeration_context: ?*u32,
    buffer: ?*?*const SamRidEnumeration,
    _: u32,
    count_returned: ?*u32,
) callconv(abi.win_cc) i32 {
    _ = getHandle(server_handle, .server) orelse return abi.STATUS_INVALID_PARAMETER;
    const ctx = enumeration_context orelse return abi.STATUS_INVALID_PARAMETER;
    const out_buf = buffer orelse return abi.STATUS_INVALID_PARAMETER;
    const out_cnt = count_returned orelse return abi.STATUS_INVALID_PARAMETER;

    if (ctx.* >= g_domains_enum.len) {
        out_buf.* = null;
        out_cnt.* = 0;
        return abi.STATUS_SUCCESS;
    }
    out_buf.* = &g_domains_enum[ctx.*];
    out_cnt.* = @intCast(g_domains_enum.len - ctx.*);
    ctx.* = @intCast(g_domains_enum.len);
    return abi.STATUS_SUCCESS;
}

pub export fn SamLookupDomainInSamServer(
    server_handle: usize,
    name: ?*const UnicodeString,
    domain_id: ?*?*const Sid,
) callconv(abi.win_cc) i32 {
    _ = getHandle(server_handle, .server) orelse return abi.STATUS_INVALID_PARAMETER;
    const req = name orelse return abi.STATUS_INVALID_PARAMETER;
    const out = domain_id orelse return abi.STATUS_INVALID_PARAMETER;
    const buf = req.buffer orelse return abi.STATUS_INVALID_PARAMETER;
    const slice = buf[0 .. req.length / 2];

    if (utf16.eqlUtf16IgnoreCaseAscii(slice, "Builtin")) {
        out.* = &g_builtin_sid;
        return abi.STATUS_SUCCESS;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(slice, "VodkaHost")) {
        out.* = &g_local_sid;
        return abi.STATUS_SUCCESS;
    }
    out.* = null;
    return abi.STATUS_OBJECT_NAME_NOT_FOUND;
}

pub export fn SamOpenDomain(
    server_handle: usize,
    _: u32,
    domain_id: ?*const Sid,
    domain_handle: ?*usize,
) callconv(abi.win_cc) i32 {
    _ = getHandle(server_handle, .server) orelse return abi.STATUS_INVALID_PARAMETER;
    const sid = domain_id orelse return abi.STATUS_INVALID_PARAMETER;
    const out = domain_handle orelse return abi.STATUS_INVALID_PARAMETER;

    const dom_idx: u32 = if (sid.sub_authority_count == 1 and sid.sub_authority[0] == 32) 0 else if (sid.sub_authority_count >= 1 and sid.sub_authority[0] == 21) 1 else return abi.STATUS_OBJECT_NAME_NOT_FOUND;
    const h = allocHandle(.{ .kind = .domain, .domain_id = dom_idx }) orelse return abi.STATUS_NO_MEMORY;
    out.* = h;
    return abi.STATUS_SUCCESS;
}

pub export fn SamOpenUser(
    domain_handle: usize,
    _: u32,
    user_id: u32,
    user_handle: ?*usize,
) callconv(abi.win_cc) i32 {
    const dom = getHandle(domain_handle, .domain) orelse return abi.STATUS_INVALID_PARAMETER;
    const out = user_handle orelse return abi.STATUS_INVALID_PARAMETER;
    if (user_id != 500 and user_id != 501 and user_id != 1000) return abi.STATUS_OBJECT_NAME_NOT_FOUND;
    const h = allocHandle(.{ .kind = .user, .domain_id = dom.domain_id, .user_rid = user_id }) orelse return abi.STATUS_NO_MEMORY;
    out.* = h;
    return abi.STATUS_SUCCESS;
}

pub export fn SamQueryInformationUser(
    user_handle: usize,
    _: u32,
    buffer: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const usr = getHandle(user_handle, .user) orelse return abi.STATUS_INVALID_PARAMETER;
    const out = buffer orelse return abi.STATUS_INVALID_PARAMETER;
    out.* = switch (usr.user_rid) {
        500 => @ptrCast(&g_user_info_admin),
        501 => @ptrCast(&g_user_info_guest),
        else => @ptrCast(&g_user_info_default),
    };
    return abi.STATUS_SUCCESS;
}

pub export fn SamFreeMemory(_: ?*anyopaque) callconv(abi.win_cc) i32 {
    return abi.STATUS_SUCCESS;
}

test "samlib stateful server, domain lookup/enum, open user, and query info" {
    var srv: usize = 0;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamConnect(null, &srv, 0, null));

    var enum_ctx: u32 = 0;
    var dom_list: ?*const SamRidEnumeration = null;
    var dom_cnt: u32 = 0;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamEnumerateDomainsInSamServer(srv, &enum_ctx, &dom_list, 0xFFFF, &dom_cnt));
    try std.testing.expectEqual(@as(u32, 2), dom_cnt);

    var dname_w: [32]u16 = @splat(0);
    const dlen = utf16.asciiToUtf16Buf("VodkaHost", &dname_w);
    const dstr = UnicodeString{ .length = @intCast(dlen * 2), .maximum_length = @intCast(dlen * 2), .buffer = &dname_w };
    var sid_ptr: ?*const Sid = null;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamLookupDomainInSamServer(srv, &dstr, &sid_ptr));
    try std.testing.expect(sid_ptr != null);

    var dom_h: usize = 0;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamOpenDomain(srv, 0, sid_ptr, &dom_h));

    var usr_h: usize = 0;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamOpenUser(dom_h, 0, 500, &usr_h));

    var info_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamQueryInformationUser(usr_h, 1, &info_ptr));
    const info: *const UserAccountNameInfo = @ptrCast(@alignCast(info_ptr.?));
    const uname = info.user_name.buffer.?[0 .. info.user_name.length / 2];
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(uname, "Administrator"));

    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamFreeMemory(info_ptr));
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamCloseHandle(usr_h));
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamCloseHandle(dom_h));
    try std.testing.expectEqual(abi.STATUS_SUCCESS, SamCloseHandle(srv));
}
