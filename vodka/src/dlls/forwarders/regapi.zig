// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE regapi.dll — Terminal Services Registry Configuration API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const UserConfig = extern struct {
    f_inherit_auto_logon: u32,
    f_inherit_reset_broken: u32,
    f_inherit_reconnect_same: u32,
    f_inherit_initial_program: u32,
    f_allow_logon_terminal_server: u32,
    max_connection_time: u32,
    max_disconnection_time: u32,
    max_idle_time: u32,
};

pub const WinStationName = extern struct {
    name: [33]u16,
};

pub const WinStationConfig = extern struct {
    comment: [61]u16,
    enable_winstation: u32,
    max_instance_count: u32,
};

const SERVER_MAGIC: usize = 0x5247_0000;
const MAX_SERVERS: usize = 8;
const MAX_USER_CONFIGS: usize = 8;

const ServerSlot = struct {
    active: bool = false,
    name: [64]u16 = @splat(0),
};

const UserConfigEntry = struct {
    active: bool = false,
    user_w: [64]u16 = @splat(0),
    user_len: usize = 0,
    cfg: UserConfig = std.mem.zeroes(UserConfig),
};

var g_servers: [MAX_SERVERS]ServerSlot = @splat(.{});
var g_user_cfgs: [MAX_USER_CONFIGS]UserConfigEntry = @splat(.{});

const g_winstations = [_][]const u8{ "Console", "RDP-Tcp" };

fn isValidServer(h: usize) bool {
    if (h == 0) return true; // Local server handle (SERVERNAME_CURRENT)
    if ((h & 0xFFFF_0000) != SERVER_MAGIC) return false;
    const idx = h & 0xFFFF;
    return idx < MAX_SERVERS and g_servers[idx].active;
}

pub export fn RegOpenServer(server_name: ?[*:0]const u16) callconv(abi.win_cc) usize {
    for (&g_servers, 0..) |*s, idx| {
        if (!s.active) {
            s.* = .{ .active = true };
            if (server_name) |w| {
                const n = @min(utf16.lenW(w), s.name.len - 1);
                @memcpy(s.name[0..n], w[0..n]);
                s.name[n] = 0;
            }
            return SERVER_MAGIC | idx;
        }
    }
    return 0;
}

pub export fn RegCloseServer(h_server: usize) callconv(abi.win_cc) abi.DllBool {
    if ((h_server & 0xFFFF_0000) != SERVER_MAGIC) return abi.dllFalse();
    const idx = h_server & 0xFFFF;
    if (idx >= MAX_SERVERS or !g_servers[idx].active) return abi.dllFalse();
    g_servers[idx].active = false;
    return abi.dllTrue();
}

pub export fn RegUserConfigSet(
    _: ?[*:0]const u16,
    p_user_name: ?[*:0]const u16,
    p_user_config: ?*const UserConfig,
    user_config_len: u32,
) callconv(abi.win_cc) u32 {
    const uname = p_user_name orelse return abi.ERROR_INVALID_PARAMETER;
    const cfg = p_user_config orelse return abi.ERROR_INVALID_PARAMETER;
    if (user_config_len < @sizeOf(UserConfig)) return abi.ERROR_INVALID_PARAMETER;
    const ulen = utf16.lenW(uname);
    if (ulen == 0) return abi.ERROR_INVALID_PARAMETER;
    const copy_n = @min(ulen, 63);

    for (&g_user_cfgs) |*e| {
        if (e.active and e.user_len == copy_n and std.mem.eql(u16, e.user_w[0..copy_n], uname[0..copy_n])) {
            e.cfg = cfg.*;
            return abi.ERROR_SUCCESS;
        }
    }
    for (&g_user_cfgs) |*e| {
        if (!e.active) {
            e.* = .{ .active = true, .user_len = copy_n, .cfg = cfg.* };
            @memcpy(e.user_w[0..copy_n], uname[0..copy_n]);
            e.user_w[copy_n] = 0;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn RegUserConfigQuery(
    _: ?[*:0]const u16,
    p_user_name: ?[*:0]const u16,
    p_user_config: ?*UserConfig,
    user_config_len: u32,
    p_return_len: ?*u32,
) callconv(abi.win_cc) u32 {
    const uname = p_user_name orelse return abi.ERROR_INVALID_PARAMETER;
    const out = p_user_config orelse return abi.ERROR_INVALID_PARAMETER;
    if (p_return_len) |rl| rl.* = @sizeOf(UserConfig);
    if (user_config_len < @sizeOf(UserConfig)) return abi.ERROR_INSUFFICIENT_BUFFER;
    const ulen = utf16.lenW(uname);
    if (ulen == 0) return abi.ERROR_INVALID_PARAMETER;
    const copy_n = @min(ulen, 63);

    for (&g_user_cfgs) |*e| {
        if (e.active and e.user_len == copy_n and std.mem.eql(u16, e.user_w[0..copy_n], uname[0..copy_n])) {
            out.* = e.cfg;
            return abi.ERROR_SUCCESS;
        }
    }
    out.* = .{
        .f_inherit_auto_logon = 1,
        .f_inherit_reset_broken = 1,
        .f_inherit_reconnect_same = 1,
        .f_inherit_initial_program = 1,
        .f_allow_logon_terminal_server = 1,
        .max_connection_time = 0,
        .max_disconnection_time = 0,
        .max_idle_time = 0,
    };
    return abi.ERROR_SUCCESS;
}

pub export fn RegWinStationQuery(
    h_server: usize,
    ws_name: ?[*:0]const u16,
    p_config: ?*WinStationConfig,
    config_len: u32,
    p_return_len: ?*u32,
) callconv(abi.win_cc) u32 {
    if (!isValidServer(h_server)) return abi.ERROR_INVALID_HANDLE;
    const name_ptr = ws_name orelse return abi.ERROR_INVALID_PARAMETER;
    const out = p_config orelse return abi.ERROR_INVALID_PARAMETER;
    if (p_return_len) |rl| rl.* = @sizeOf(WinStationConfig);
    if (config_len < @sizeOf(WinStationConfig)) return abi.ERROR_INSUFFICIENT_BUFFER;

    const slice = name_ptr[0..utf16.lenW(name_ptr)];
    for (g_winstations) |ws| {
        if (utf16.eqlUtf16IgnoreCaseAscii(slice, ws)) {
            out.* = std.mem.zeroes(WinStationConfig);
            _ = utf16.asciiToUtf16Buf("Vodka Terminal WinStation", &out.comment);
            out.enable_winstation = 1;
            out.max_instance_count = 64;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_FILE_NOT_FOUND;
}

pub export fn RegWinStationEnumerate(
    h_server: usize,
    p_index: ?*u32,
    p_entries: ?*u32,
    p_names: ?[*]WinStationName,
    p_byte_count: ?*u32,
) callconv(abi.win_cc) u32 {
    if (!isValidServer(h_server)) return abi.ERROR_INVALID_HANDLE;
    const idx_ptr = p_index orelse return abi.ERROR_INVALID_PARAMETER;
    const ent_ptr = p_entries orelse return abi.ERROR_INVALID_PARAMETER;
    const bc_ptr = p_byte_count orelse return abi.ERROR_INVALID_PARAMETER;

    if (idx_ptr.* >= g_winstations.len) {
        ent_ptr.* = 0;
        return abi.ERROR_NO_MORE_ITEMS;
    }

    const rem = g_winstations.len - idx_ptr.*;
    const needed: u32 = @intCast(rem * @sizeOf(WinStationName));
    if (p_names == null or bc_ptr.* < needed) {
        bc_ptr.* = needed;
        return abi.ERROR_INSUFFICIENT_BUFFER;
    }

    const dst = p_names.?;
    for (0..rem) |i| {
        dst[i].name = @splat(0);
        _ = utf16.asciiToUtf16Buf(g_winstations[idx_ptr.* + i], &dst[i].name);
    }
    idx_ptr.* = @intCast(g_winstations.len);
    ent_ptr.* = @intCast(rem);
    bc_ptr.* = needed;
    return abi.ERROR_SUCCESS;
}

test "regapi server handle, user config set/query, and WinStation query/enumerate" {
    const srv = RegOpenServer(null);
    try std.testing.expect(srv != 0);

    var uname: [32]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("Alice", &uname);
    const set_cfg = UserConfig{
        .f_inherit_auto_logon = 0,
        .f_inherit_reset_broken = 1,
        .f_inherit_reconnect_same = 1,
        .f_inherit_initial_program = 0,
        .f_allow_logon_terminal_server = 1,
        .max_connection_time = 3600,
        .max_disconnection_time = 600,
        .max_idle_time = 900,
    };
    try std.testing.expectEqual(abi.ERROR_SUCCESS, RegUserConfigSet(null, @ptrCast(&uname), &set_cfg, @sizeOf(UserConfig)));

    var got_cfg = std.mem.zeroes(UserConfig);
    var rlen: u32 = 0;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, RegUserConfigQuery(null, @ptrCast(&uname), &got_cfg, @sizeOf(UserConfig), &rlen));
    try std.testing.expectEqual(@as(u32, 3600), got_cfg.max_connection_time);

    var ws_idx: u32 = 0;
    var ws_cnt: u32 = 0;
    var ws_names: [4]WinStationName = undefined;
    var ws_bytes: u32 = @sizeOf(@TypeOf(ws_names));
    try std.testing.expectEqual(abi.ERROR_SUCCESS, RegWinStationEnumerate(srv, &ws_idx, &ws_cnt, &ws_names, &ws_bytes));
    try std.testing.expectEqual(@as(u32, 2), ws_cnt);

    var ws_cfg = std.mem.zeroes(WinStationConfig);
    try std.testing.expectEqual(abi.ERROR_SUCCESS, RegWinStationQuery(srv, @ptrCast(&ws_names[0].name), &ws_cfg, @sizeOf(WinStationConfig), &rlen));
    try std.testing.expectEqual(@as(u32, 1), ws_cfg.enable_winstation);

    try std.testing.expectEqual(abi.dllTrue(), RegCloseServer(srv));
}
