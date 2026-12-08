// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE svrapi.dll (Legacy ANSI NetShare / NetServer API).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const NERR_Success: u32 = 0;
pub const ERROR_INVALID_LEVEL: u32 = 124;
pub const ERROR_MORE_DATA: u32 = 234;
pub const NERR_BufTooSmall: u32 = 2123;
pub const NERR_DuplicateShare: u32 = 2118;
pub const NERR_NetNameNotFound: u32 = 2310;

pub const LM20_NNLEN = 12;
pub const CNLEN = 15;
pub const SHPWLEN = 8;

pub const share_info_1 = extern struct {
    shi1_netname: [LM20_NNLEN + 1]u8,
    shi1_pad1: u8,
    shi1_type: u16,
    shi1_remark: ?[*:0]u8,
};

pub const share_info_50 = extern struct {
    shi50_netname: [LM20_NNLEN + 1]u8,
    shi50_type: u8,
    shi50_flags: u16,
    shi50_remark: ?[*:0]u8,
    shi50_path: ?[*:0]u8,
    shi50_rw_password: [SHPWLEN + 1]u8,
    shi50_ro_password: [SHPWLEN + 1]u8,
};

pub const server_info_1 = extern struct {
    sv1_name: [CNLEN + 1]u8,
    sv1_version_major: u8,
    sv1_version_minor: u8,
    sv1_type: u32,
    sv1_comment: ?[*:0]u8,
};

const MAX_SHARES = 16;

const LegacyShare = struct {
    active: bool = false,
    name: [LM20_NNLEN + 1]u8 = @splat(0),
    name_len: usize = 0,
    remark: [64]u8 = @splat(0),
    path: [128]u8 = @splat(0),
    stype: u8 = 0,
    flags: u16 = 0,
};

var g_init: bool = false;
var g_shares: [MAX_SHARES]LegacyShare = @splat(.{});
var g_server_comment = [_]u8{ 'V', 'o', 'd', 'k', 'a', ' ', 'L', 'A', 'N', 0 };

fn ensureInit() void {
    if (g_init) return;
    g_init = true;

    g_shares[0].active = true;
    g_shares[0].name_len = copyAscii("IPC$", &g_shares[0].name);
    _ = copyAscii("Remote IPC", &g_shares[0].remark);
    g_shares[0].stype = 3;

    g_shares[1].active = true;
    g_shares[1].name_len = copyAscii("C$", &g_shares[1].name);
    _ = copyAscii("System Drive", &g_shares[1].remark);
    _ = copyAscii("C:\\", &g_shares[1].path);
    g_shares[1].stype = 0;
}

fn copyAscii(src: []const u8, dst: []u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

fn copyCStr(src: ?[*:0]const u8, dst: []u8) usize {
    const p = src orelse {
        if (dst.len > 0) dst[0] = 0;
        return 0;
    };
    const len = utf16.lenA(p);
    return copyAscii(p[0..len], dst);
}

fn findByName(netname: [*:0]const u8) ?usize {
    const len = utf16.lenA(netname);
    const slice = netname[0..len];
    for (&g_shares, 0..) |*s, i| {
        if (s.active and utf16.eqlAsciiIgnoreCase(s.name[0..s.name_len], slice)) return i;
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn NetShareAdd(
    psz_server: ?[*:0]const u8,
    s_level: i16,
    pb_buffer: ?*const anyopaque,
    cb_buffer: u16,
) callconv(abi.win_cc) u32 {
    _ = psz_server;
    ensureInit();
    if (s_level != 50) return ERROR_INVALID_LEVEL;
    const raw = pb_buffer orelse return abi.ERROR_INVALID_PARAMETER;
    if (cb_buffer < @sizeOf(share_info_50)) return NERR_BufTooSmall;
    const info: *const share_info_50 = @ptrCast(@alignCast(raw));
    const name_ptr: [*:0]const u8 = @ptrCast(&info.shi50_netname);
    const nlen = utf16.lenA(name_ptr);
    if (nlen == 0 or nlen > LM20_NNLEN) return abi.ERROR_INVALID_PARAMETER;
    if (findByName(name_ptr) != null) return NERR_DuplicateShare;

    for (&g_shares) |*slot| {
        if (!slot.active) {
            slot.* = .{};
            slot.active = true;
            slot.name_len = copyAscii(name_ptr[0..nlen], &slot.name);
            _ = copyCStr(info.shi50_remark, &slot.remark);
            _ = copyCStr(info.shi50_path, &slot.path);
            slot.stype = info.shi50_type;
            slot.flags = info.shi50_flags;
            return NERR_Success;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn NetShareDel(
    psz_server: ?[*:0]const u8,
    psz_netname: ?[*:0]const u8,
    us_reserved: u16,
) callconv(abi.win_cc) u32 {
    _ = psz_server;
    ensureInit();
    if (us_reserved != 0) return abi.ERROR_INVALID_PARAMETER;
    const name = psz_netname orelse return abi.ERROR_INVALID_PARAMETER;
    const idx = findByName(name) orelse return NERR_NetNameNotFound;
    g_shares[idx] = .{};
    return NERR_Success;
}

pub export fn NetShareEnum(
    psz_server: ?[*:0]const u8,
    s_level: i16,
    pb_buffer: ?*anyopaque,
    cb_buffer: u16,
    pc_entries_read: ?*u16,
    pc_total_avail: ?*u16,
) callconv(abi.win_cc) u32 {
    _ = psz_server;
    ensureInit();
    const er = pc_entries_read orelse return abi.ERROR_INVALID_PARAMETER;
    const ta = pc_total_avail orelse return abi.ERROR_INVALID_PARAMETER;
    if (s_level != 1 and s_level != 50) return ERROR_INVALID_LEVEL;

    var total: u16 = 0;
    for (&g_shares) |*s| {
        if (s.active) total += 1;
    }
    ta.* = total;

    const elem_size: usize = if (s_level == 1) @sizeOf(share_info_1) else @sizeOf(share_info_50);
    const capacity: usize = if (pb_buffer == null) 0 else @as(usize, cb_buffer) / elem_size;
    var written: u16 = 0;

    if (pb_buffer) |raw| {
        for (&g_shares) |*s| {
            if (!s.active) continue;
            if (written >= capacity) break;
            if (s_level == 1) {
                const arr: [*]share_info_1 = @ptrCast(@alignCast(raw));
                arr[written] = .{
                    .shi1_netname = s.name,
                    .shi1_pad1 = 0,
                    .shi1_type = s.stype,
                    .shi1_remark = @ptrCast(&s.remark),
                };
            } else {
                const arr: [*]share_info_50 = @ptrCast(@alignCast(raw));
                arr[written] = .{
                    .shi50_netname = s.name,
                    .shi50_type = s.stype,
                    .shi50_flags = s.flags,
                    .shi50_remark = @ptrCast(&s.remark),
                    .shi50_path = @ptrCast(&s.path),
                    .shi50_rw_password = @splat(0),
                    .shi50_ro_password = @splat(0),
                };
            }
            written += 1;
        }
    }

    er.* = written;
    return if (written < total) ERROR_MORE_DATA else NERR_Success;
}

pub export fn NetShareGetInfo(
    psz_server: ?[*:0]const u8,
    psz_netname: ?[*:0]const u8,
    s_level: i16,
    pb_buffer: ?*anyopaque,
    cb_buffer: u16,
    pcb_total_avail: ?*u16,
) callconv(abi.win_cc) u32 {
    _ = psz_server;
    ensureInit();
    if (s_level != 1 and s_level != 50) return ERROR_INVALID_LEVEL;
    const name = psz_netname orelse return abi.ERROR_INVALID_PARAMETER;
    const idx = findByName(name) orelse return NERR_NetNameNotFound;
    const s = &g_shares[idx];

    const req_size: u16 = if (s_level == 1) @as(u16, @sizeOf(share_info_1)) else @as(u16, @sizeOf(share_info_50));
    if (pcb_total_avail) |p| p.* = req_size;
    const raw = pb_buffer orelse return NERR_BufTooSmall;
    if (cb_buffer < req_size) return NERR_BufTooSmall;

    if (s_level == 1) {
        const dst: *share_info_1 = @ptrCast(@alignCast(raw));
        dst.* = .{
            .shi1_netname = s.name,
            .shi1_pad1 = 0,
            .shi1_type = s.stype,
            .shi1_remark = @ptrCast(&s.remark),
        };
    } else {
        const dst: *share_info_50 = @ptrCast(@alignCast(raw));
        dst.* = .{
            .shi50_netname = s.name,
            .shi50_type = s.stype,
            .shi50_flags = s.flags,
            .shi50_remark = @ptrCast(&s.remark),
            .shi50_path = @ptrCast(&s.path),
            .shi50_rw_password = @splat(0),
            .shi50_ro_password = @splat(0),
        };
    }
    return NERR_Success;
}

pub export fn NetServerGetInfo(
    psz_server: ?[*:0]const u8,
    s_level: i16,
    pb_buffer: ?*anyopaque,
    cb_buffer: u16,
    pcb_total_avail: ?*u16,
) callconv(abi.win_cc) u32 {
    _ = psz_server;
    if (s_level != 1) return ERROR_INVALID_LEVEL;
    const req: u16 = @sizeOf(server_info_1);
    if (pcb_total_avail) |p| p.* = req;
    const raw = pb_buffer orelse return NERR_BufTooSmall;
    if (cb_buffer < req) return NERR_BufTooSmall;

    const dst: *server_info_1 = @ptrCast(@alignCast(raw));
    dst.* = std.mem.zeroes(server_info_1);
    _ = copyAscii("VODKA", &dst.sv1_name);
    dst.sv1_version_major = 4;
    dst.sv1_version_minor = 10;
    dst.sv1_type = 0x00000001;
    dst.sv1_comment = @ptrCast(&g_server_comment);
    return NERR_Success;
}

test "svrapi legacy share add/get/enum/del and server info" {
    var share = std.mem.zeroes(share_info_50);
    _ = copyAscii("MEDIA", &share.shi50_netname);
    var path_buf = [_]u8{ 'E', ':', '\\', 'M', 0 };
    share.shi50_path = @ptrCast(&path_buf);

    try std.testing.expectEqual(NERR_Success, NetShareAdd(null, 50, &share, @sizeOf(share_info_50)));
    try std.testing.expectEqual(NERR_DuplicateShare, NetShareAdd(null, 50, &share, @sizeOf(share_info_50)));

    var out_info: share_info_1 = undefined;
    var avail: u16 = 0;
    try std.testing.expectEqual(NERR_Success, NetShareGetInfo(null, "MEDIA", 1, &out_info, @sizeOf(share_info_1), &avail));
    try std.testing.expectEqualStrings("MEDIA", out_info.shi1_netname[0..5]);

    var read: u16 = 0;
    var total: u16 = 0;
    var enum_buf: [8]share_info_1 = undefined;
    try std.testing.expectEqual(NERR_Success, NetShareEnum(null, 1, &enum_buf, @sizeOf(@TypeOf(enum_buf)), &read, &total));
    try std.testing.expect(read >= 3 and read == total);

    try std.testing.expectEqual(NERR_Success, NetShareDel(null, "MEDIA", 0));

    var srv: server_info_1 = undefined;
    try std.testing.expectEqual(NERR_Success, NetServerGetInfo(null, 1, &srv, @sizeOf(server_info_1), &avail));
    try std.testing.expectEqual(@as(u8, 4), srv.sv1_version_major);
}
