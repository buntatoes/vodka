// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE srvcli.dll (Server Service Client API).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const NERR_Success: u32 = 0;
pub const ERROR_INVALID_LEVEL: u32 = 124;
pub const NERR_DuplicateShare: u32 = 2118;
pub const NERR_NetNameNotFound: u32 = 2310;

pub const STYPE_DISKTREE: u32 = 0;
pub const STYPE_IPC: u32 = 3;
pub const STYPE_SPECIAL: u32 = 0x80000000;
pub const PLATFORM_ID_NT: u32 = 500;
pub const SV_TYPE_WORKSTATION: u32 = 0x00000001;
pub const SV_TYPE_NT: u32 = 0x00001000;

pub const SHARE_INFO_0 = extern struct {
    shi0_netname: ?[*:0]u16,
};

pub const SHARE_INFO_1 = extern struct {
    shi1_netname: ?[*:0]u16,
    shi1_type: u32,
    shi1_remark: ?[*:0]u16,
};

pub const SHARE_INFO_2 = extern struct {
    shi2_netname: ?[*:0]u16,
    shi2_type: u32,
    shi2_remark: ?[*:0]u16,
    shi2_permissions: u32,
    shi2_max_uses: u32,
    shi2_current_uses: u32,
    shi2_path: ?[*:0]u16,
    shi2_passwd: ?[*:0]u16,
};

pub const SERVER_INFO_100 = extern struct {
    sv100_platform_id: u32,
    sv100_name: ?[*:0]u16,
};

pub const SERVER_INFO_101 = extern struct {
    sv101_platform_id: u32,
    sv101_name: ?[*:0]u16,
    sv101_version_major: u32,
    sv101_version_minor: u32,
    sv101_type: u32,
    sv101_comment: ?[*:0]u16,
};

const MAX_SHARES = 32;
const NAME_CAP = 64;
const PATH_CAP = 128;

const ShareEntry = struct {
    active: bool = false,
    name: [NAME_CAP]u16 = @splat(0),
    name_len: usize = 0,
    remark: [NAME_CAP]u16 = @splat(0),
    path: [PATH_CAP]u16 = @splat(0),
    share_type: u32 = STYPE_DISKTREE,
    permissions: u32 = 0,
    max_uses: u32 = 0xFFFF_FFFF,
    current_uses: u32 = 0,
};

var g_initialized: bool = false;
var g_shares: [MAX_SHARES]ShareEntry = @splat(.{});
var g_enum_0: [MAX_SHARES]SHARE_INFO_0 = undefined;
var g_enum_1: [MAX_SHARES]SHARE_INFO_1 = undefined;
var g_enum_2: [MAX_SHARES]SHARE_INFO_2 = undefined;
var g_server_name_w: [16]u16 = .{ 'V', 'O', 'D', 'K', 'A', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
var g_server_comment_w: [32]u16 = .{ 'V', 'o', 'd', 'k', 'a', ' ', 'S', 'e', 'r', 'v', 'e', 'r', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
var g_server_100: SERVER_INFO_100 = .{ .sv100_platform_id = PLATFORM_ID_NT, .sv100_name = @ptrCast(&g_server_name_w) };
var g_server_101: SERVER_INFO_101 = .{
    .sv101_platform_id = PLATFORM_ID_NT,
    .sv101_name = @ptrCast(&g_server_name_w),
    .sv101_version_major = 10,
    .sv101_version_minor = 0,
    .sv101_type = SV_TYPE_WORKSTATION | SV_TYPE_NT,
    .sv101_comment = @ptrCast(&g_server_comment_w),
};

fn ensureDefaults() void {
    if (g_initialized) return;
    g_initialized = true;

    g_shares[0].active = true;
    g_shares[0].name_len = utf16.asciiToUtf16Buf("IPC$", &g_shares[0].name);
    _ = utf16.asciiToUtf16Buf("Remote IPC", &g_shares[0].remark);
    g_shares[0].share_type = STYPE_IPC | STYPE_SPECIAL;

    g_shares[1].active = true;
    g_shares[1].name_len = utf16.asciiToUtf16Buf("C$", &g_shares[1].name);
    _ = utf16.asciiToUtf16Buf("Default share", &g_shares[1].remark);
    _ = utf16.asciiToUtf16Buf("C:\\", &g_shares[1].path);
    g_shares[1].share_type = STYPE_DISKTREE | STYPE_SPECIAL;
}

fn copyUtf16Z(src: ?[*:0]const u16, dst: []u16) usize {
    if (dst.len == 0) return 0;
    const p = src orelse {
        dst[0] = 0;
        return 0;
    };
    const slen = utf16.lenW(p);
    const n = @min(slen, dst.len - 1);
    @memcpy(dst[0..n], p[0..n]);
    dst[n] = 0;
    return n;
}

fn eqlWIgnoreCase(a: []const u16, b: []const u16) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

fn findShare(name: [*:0]const u16) ?usize {
    const nlen = utf16.lenW(name);
    const slice = name[0..nlen];
    for (&g_shares, 0..) |*s, i| {
        if (s.active and eqlWIgnoreCase(s.name[0..s.name_len], slice)) return i;
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn NetShareAdd(
    servername: ?[*:0]const u16,
    level: u32,
    buf: ?*const anyopaque,
    parm_err: ?*u32,
) callconv(abi.win_cc) u32 {
    _ = servername;
    ensureDefaults();
    if (parm_err) |p| p.* = 0;
    if (level != 2 and level != 502) return ERROR_INVALID_LEVEL;
    const raw = buf orelse return abi.ERROR_INVALID_PARAMETER;
    const info: *const SHARE_INFO_2 = @ptrCast(@alignCast(raw));
    const netname = info.shi2_netname orelse return abi.ERROR_INVALID_PARAMETER;
    if (utf16.lenW(netname) == 0) return abi.ERROR_INVALID_PARAMETER;
    if (findShare(netname) != null) return NERR_DuplicateShare;

    for (&g_shares) |*slot| {
        if (!slot.active) {
            slot.* = .{};
            slot.active = true;
            slot.name_len = copyUtf16Z(netname, &slot.name);
            _ = copyUtf16Z(info.shi2_remark, &slot.remark);
            _ = copyUtf16Z(info.shi2_path, &slot.path);
            slot.share_type = info.shi2_type;
            slot.permissions = info.shi2_permissions;
            slot.max_uses = info.shi2_max_uses;
            slot.current_uses = 0;
            return NERR_Success;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn NetShareDel(
    servername: ?[*:0]const u16,
    netname: ?[*:0]const u16,
    reserved: u32,
) callconv(abi.win_cc) u32 {
    _ = servername;
    ensureDefaults();
    if (reserved != 0) return abi.ERROR_INVALID_PARAMETER;
    const name = netname orelse return abi.ERROR_INVALID_PARAMETER;
    const idx = findShare(name) orelse return NERR_NetNameNotFound;
    g_shares[idx] = .{};
    return NERR_Success;
}

pub export fn NetShareEnum(
    servername: ?[*:0]const u16,
    level: u32,
    bufptr: ?*?*anyopaque,
    prefmaxlen: u32,
    entriesread: ?*u32,
    totalentries: ?*u32,
    resume_handle: ?*u32,
) callconv(abi.win_cc) u32 {
    _ = servername;
    _ = prefmaxlen;
    ensureDefaults();
    const out = bufptr orelse return abi.ERROR_INVALID_PARAMETER;
    const er = entriesread orelse return abi.ERROR_INVALID_PARAMETER;
    const te = totalentries orelse return abi.ERROR_INVALID_PARAMETER;
    if (resume_handle) |rh| rh.* = 0;

    var count: usize = 0;
    for (&g_shares) |*s| {
        if (!s.active) continue;
        switch (level) {
            0 => g_enum_0[count] = .{ .shi0_netname = @ptrCast(&s.name) },
            1 => g_enum_1[count] = .{
                .shi1_netname = @ptrCast(&s.name),
                .shi1_type = s.share_type,
                .shi1_remark = @ptrCast(&s.remark),
            },
            2 => g_enum_2[count] = .{
                .shi2_netname = @ptrCast(&s.name),
                .shi2_type = s.share_type,
                .shi2_remark = @ptrCast(&s.remark),
                .shi2_permissions = s.permissions,
                .shi2_max_uses = s.max_uses,
                .shi2_current_uses = s.current_uses,
                .shi2_path = @ptrCast(&s.path),
                .shi2_passwd = null,
            },
            else => {
                out.* = null;
                er.* = 0;
                te.* = 0;
                return ERROR_INVALID_LEVEL;
            },
        }
        count += 1;
    }

    er.* = @intCast(count);
    te.* = @intCast(count);
    out.* = switch (level) {
        0 => @ptrCast(&g_enum_0),
        1 => @ptrCast(&g_enum_1),
        2 => @ptrCast(&g_enum_2),
        else => null,
    };
    return NERR_Success;
}

pub export fn NetShareGetInfo(
    servername: ?[*:0]const u16,
    netname: ?[*:0]const u16,
    level: u32,
    bufptr: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    _ = servername;
    ensureDefaults();
    const out = bufptr orelse return abi.ERROR_INVALID_PARAMETER;
    out.* = null;
    const name = netname orelse return abi.ERROR_INVALID_PARAMETER;
    const idx = findShare(name) orelse return NERR_NetNameNotFound;
    const s = &g_shares[idx];
    switch (level) {
        0 => {
            g_enum_0[0] = .{ .shi0_netname = @ptrCast(&s.name) };
            out.* = @ptrCast(&g_enum_0[0]);
        },
        1 => {
            g_enum_1[0] = .{
                .shi1_netname = @ptrCast(&s.name),
                .shi1_type = s.share_type,
                .shi1_remark = @ptrCast(&s.remark),
            };
            out.* = @ptrCast(&g_enum_1[0]);
        },
        2 => {
            g_enum_2[0] = .{
                .shi2_netname = @ptrCast(&s.name),
                .shi2_type = s.share_type,
                .shi2_remark = @ptrCast(&s.remark),
                .shi2_permissions = s.permissions,
                .shi2_max_uses = s.max_uses,
                .shi2_current_uses = s.current_uses,
                .shi2_path = @ptrCast(&s.path),
                .shi2_passwd = null,
            };
            out.* = @ptrCast(&g_enum_2[0]);
        },
        else => return ERROR_INVALID_LEVEL,
    }
    return NERR_Success;
}

pub export fn NetServerGetInfo(
    servername: ?[*:0]const u16,
    level: u32,
    bufptr: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    _ = servername;
    const out = bufptr orelse return abi.ERROR_INVALID_PARAMETER;
    switch (level) {
        100 => {
            out.* = @ptrCast(&g_server_100);
            return NERR_Success;
        },
        101 => {
            out.* = @ptrCast(&g_server_101);
            return NERR_Success;
        },
        else => {
            out.* = null;
            return ERROR_INVALID_LEVEL;
        },
    }
}

pub export fn NetSessionEnum(
    servername: ?[*:0]const u16,
    unc_client_name: ?[*:0]const u16,
    username: ?[*:0]const u16,
    level: u32,
    bufptr: ?*?*anyopaque,
    prefmaxlen: u32,
    entriesread: ?*u32,
    totalentries: ?*u32,
    resume_handle: ?*u32,
) callconv(abi.win_cc) u32 {
    _ = servername;
    _ = unc_client_name;
    _ = username;
    _ = prefmaxlen;
    const out = bufptr orelse return abi.ERROR_INVALID_PARAMETER;
    const er = entriesread orelse return abi.ERROR_INVALID_PARAMETER;
    const te = totalentries orelse return abi.ERROR_INVALID_PARAMETER;
    if (level != 0 and level != 1 and level != 2 and level != 10 and level != 502) return ERROR_INVALID_LEVEL;
    out.* = null;
    er.* = 0;
    te.* = 0;
    if (resume_handle) |rh| rh.* = 0;
    return NERR_Success;
}

pub export fn NetFileEnum(
    servername: ?[*:0]const u16,
    basepath: ?[*:0]const u16,
    username: ?[*:0]const u16,
    level: u32,
    bufptr: ?*?*anyopaque,
    prefmaxlen: u32,
    entriesread: ?*u32,
    totalentries: ?*u32,
    resume_handle: ?*usize,
) callconv(abi.win_cc) u32 {
    _ = servername;
    _ = basepath;
    _ = username;
    _ = prefmaxlen;
    const out = bufptr orelse return abi.ERROR_INVALID_PARAMETER;
    const er = entriesread orelse return abi.ERROR_INVALID_PARAMETER;
    const te = totalentries orelse return abi.ERROR_INVALID_PARAMETER;
    if (level != 2 and level != 3) return ERROR_INVALID_LEVEL;
    out.* = null;
    er.* = 0;
    te.* = 0;
    if (resume_handle) |rh| rh.* = 0;
    return NERR_Success;
}

pub export fn NetConnectionEnum(
    servername: ?[*:0]const u16,
    qualifier: ?[*:0]const u16,
    level: u32,
    bufptr: ?*?*anyopaque,
    prefmaxlen: u32,
    entriesread: ?*u32,
    totalentries: ?*u32,
    resume_handle: ?*u32,
) callconv(abi.win_cc) u32 {
    _ = servername;
    _ = prefmaxlen;
    if (utf16.lenW(qualifier) == 0) return abi.ERROR_INVALID_PARAMETER;
    const out = bufptr orelse return abi.ERROR_INVALID_PARAMETER;
    const er = entriesread orelse return abi.ERROR_INVALID_PARAMETER;
    const te = totalentries orelse return abi.ERROR_INVALID_PARAMETER;
    if (level != 0 and level != 1) return ERROR_INVALID_LEVEL;
    out.* = null;
    er.* = 0;
    te.* = 0;
    if (resume_handle) |rh| rh.* = 0;
    return NERR_Success;
}

test "srvcli share lifecycle and server info" {
    var name_w: [16]u16 = undefined;
    var path_w: [32]u16 = undefined;
    var remark_w: [32]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("Games", &name_w);
    _ = utf16.asciiToUtf16Buf("D:\\Games", &path_w);
    _ = utf16.asciiToUtf16Buf("Game Library", &remark_w);

    const add_info = SHARE_INFO_2{
        .shi2_netname = @ptrCast(&name_w),
        .shi2_type = STYPE_DISKTREE,
        .shi2_remark = @ptrCast(&remark_w),
        .shi2_permissions = 0,
        .shi2_max_uses = 10,
        .shi2_current_uses = 0,
        .shi2_path = @ptrCast(&path_w),
        .shi2_passwd = null,
    };
    try std.testing.expectEqual(NERR_Success, NetShareAdd(null, 2, &add_info, null));
    try std.testing.expectEqual(NERR_DuplicateShare, NetShareAdd(null, 2, &add_info, null));

    var info_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(NERR_Success, NetShareGetInfo(null, @ptrCast(&name_w), 2, &info_ptr));
    const got: *const SHARE_INFO_2 = @ptrCast(@alignCast(info_ptr.?));
    try std.testing.expectEqual(@as(u32, 10), got.shi2_max_uses);

    var list_ptr: ?*anyopaque = null;
    var read: u32 = 0;
    var total: u32 = 0;
    try std.testing.expectEqual(NERR_Success, NetShareEnum(null, 1, &list_ptr, 0xFFFF_FFFF, &read, &total, null));
    try std.testing.expect(read >= 3);

    try std.testing.expectEqual(NERR_Success, NetShareDel(null, @ptrCast(&name_w), 0));
    try std.testing.expectEqual(NERR_NetNameNotFound, NetShareDel(null, @ptrCast(&name_w), 0));

    var srv_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(NERR_Success, NetServerGetInfo(null, 101, &srv_ptr));
    const srv: *const SERVER_INFO_101 = @ptrCast(@alignCast(srv_ptr.?));
    try std.testing.expectEqual(PLATFORM_ID_NT, srv.sv101_platform_id);
    try std.testing.expectEqual(@as(u32, 10), srv.sv101_version_major);

    var sess_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(NERR_Success, NetSessionEnum(null, null, null, 0, &sess_ptr, 0xFFFF, &read, &total, null));
    try std.testing.expectEqual(@as(u32, 0), read);
    try std.testing.expectEqual(NERR_Success, NetFileEnum(null, null, null, 3, &sess_ptr, 0xFFFF, &read, &total, null));
    try std.testing.expectEqual(NERR_Success, NetConnectionEnum(null, @ptrCast(&name_w), 0, &sess_ptr, 0xFFFF, &read, &total, null));
}
