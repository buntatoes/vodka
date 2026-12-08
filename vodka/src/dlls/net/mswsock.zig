// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch mswsock.dll (Microsoft Winsock Extension APIs).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn AcceptEx(
    ls: net.SOCKET,
    as: net.SOCKET,
    ob: ?[*]u8,
    rl: u32,
    ll: u32,
    reml: u32,
    br: ?*u32,
    ov: ?*net.WsaOverlapped,
) callconv(win_cc) i32 {
    return net.extAcceptEx(ls, as, ob, rl, ll, reml, br, ov);
}

pub export fn GetAcceptExSockaddrs(
    ob: ?[*]u8,
    rl: u32,
    ll: u32,
    reml: u32,
    lsa: ?*?*net.SockAddr,
    lsal: ?*i32,
    rsa: ?*?*net.SockAddr,
    rsal: ?*i32,
) callconv(win_cc) void {
    net.extGetAcceptExSockaddrs(ob, rl, ll, reml, lsa, lsal, rsa, rsal);
}

pub export fn TransmitFile(
    s: net.SOCKET,
    fh: usize,
    nb: u32,
    nps: u32,
    ov: ?*net.WsaOverlapped,
    tb: ?*anyopaque,
    fl: u32,
) callconv(win_cc) i32 {
    return net.extTransmitFile(s, fh, nb, nps, ov, tb, fl);
}

pub export fn WSARecvEx(s: net.SOCKET, buf: ?[*]u8, len: i32, flags: ?*i32) callconv(win_cc) i32 {
    const fl = if (flags) |f| f.* else 0;
    return net.wsaRecv(s, buf, len, fl);
}

pub export fn EnumProtocolsA(_: ?*const i32, _: ?*anyopaque, buf_len: ?*u32) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}

pub export fn EnumProtocolsW(_: ?*const i32, _: ?*anyopaque, buf_len: ?*u32) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}
