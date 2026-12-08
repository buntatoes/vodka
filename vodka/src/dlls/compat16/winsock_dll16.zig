// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winsock.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Windows Sockets 1.1: WSAStartup16/WSACleanup16, byte order
// conversion, inet_addr16/inet_ntoa16, hostname, and socket table.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const WSADATA16 = extern struct {
    wVersion: u16,
    wHighVersion: u16,
    szDescription: [257]u8,
    szSystemStatus: [129]u8,
    iMaxSockets: u16,
    iMaxUdpDg: u16,
    lpVendorInfo: u32,
};

pub const INVALID_SOCKET16: u16 = 0xFFFF;
pub const SOCKET_ERROR16: i16 = -1;
pub const WSAEINVAL: i16 = 10022;
pub const WSAENOTSOCK: i16 = 10038;
pub const WSAECONNREFUSED: i16 = 10061;

var g_wsa_init = std.atomic.Value(u32).init(0);
var g_wsa_err = std.atomic.Value(u32).init(0);
var g_sockets: [32]bool = @splat(false);
var g_ntoa_buf: [32]u8 = @splat(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn WSAStartup16(req_ver: u16, data: ?*WSADATA16) callconv(win_cc) i16 {
    const out = data orelse return WSAEINVAL;
    _ = g_wsa_init.fetchAdd(1, .monotonic);
    out.* = std.mem.zeroes(WSADATA16);
    out.wVersion = if (req_ver == 0) 0x0101 else req_ver;
    out.wHighVersion = 0x0101;
    _ = core.copyCString(&out.szDescription, "Vodka WinSock 1.1 (16-bit)");
    _ = core.copyCString(&out.szSystemStatus, "Running");
    out.iMaxSockets = 32;
    out.iMaxUdpDg = 65467;
    g_wsa_err.store(0, .monotonic);
    return 0;
}

pub export fn WSACleanup16() callconv(win_cc) i16 {
    const cur = g_wsa_init.load(.monotonic);
    if (cur > 0) _ = g_wsa_init.fetchSub(1, .monotonic);
    return 0;
}

pub export fn WSAGetLastError16() callconv(win_cc) i16 {
    return @intCast(@as(i32, @bitCast(g_wsa_err.load(.monotonic))));
}

pub export fn WSASetLastError16(err: i16) callconv(win_cc) void {
    g_wsa_err.store(@bitCast(@as(i32, err)), .monotonic);
}

pub export fn WSAIsBlocking16() callconv(win_cc) u16 {
    return 0;
}

pub export fn WSACancelBlockingCall16() callconv(win_cc) i16 {
    return 0;
}

pub export fn htons16(v: u16) callconv(win_cc) u16 {
    return @byteSwap(v);
}

pub export fn ntohs16(v: u16) callconv(win_cc) u16 {
    return @byteSwap(v);
}

pub export fn htonl16(v: u32) callconv(win_cc) u32 {
    return @byteSwap(v);
}

pub export fn ntohl16(v: u32) callconv(win_cc) u32 {
    return @byteSwap(v);
}

pub export fn inet_addr16(cp: ?[*:0]const u8) callconv(win_cc) u32 {
    const s = core.cStrSlice(cp);
    var parts: [4]u8 = undefined;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, s, '.');
    while (it.next()) |tok| {
        if (count >= 4 or tok.len == 0) return 0xFFFFFFFF;
        parts[count] = std.fmt.parseInt(u8, tok, 10) catch return 0xFFFFFFFF;
        count += 1;
    }
    if (count != 4) return 0xFFFFFFFF;
    return @as(u32, parts[0]) | (@as(u32, parts[1]) << 8) | (@as(u32, parts[2]) << 16) | (@as(u32, parts[3]) << 24);
}

pub export fn inet_ntoa16(in_addr: u32) callconv(win_cc) u32 {
    const b0: u8 = @truncate(in_addr & 0xFF);
    const b1: u8 = @truncate((in_addr >> 8) & 0xFF);
    const b2: u8 = @truncate((in_addr >> 16) & 0xFF);
    const b3: u8 = @truncate((in_addr >> 24) & 0xFF);
    const formatted = std.fmt.bufPrint(&g_ntoa_buf, "{d}.{d}.{d}.{d}", .{ b0, b1, b2, b3 }) catch return 0;
    g_ntoa_buf[formatted.len] = 0;
    return core.mapLS(&g_ntoa_buf[0]);
}

pub export fn gethostname16(buf: ?[*]u8, len: i16) callconv(win_cc) i16 {
    const dst = buf orelse return SOCKET_ERROR16;
    if (len <= 0) return SOCKET_ERROR16;
    _ = core.copyCString(dst[0..@intCast(len)], "vodka-host");
    return 0;
}

pub export fn socket16(_: i16, _: i16, _: i16) callconv(win_cc) u16 {
    for (&g_sockets, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            return @intCast(i + 1);
        }
    }
    return INVALID_SOCKET16;
}

pub export fn closesocket16(s: u16) callconv(win_cc) i16 {
    if (s == 0 or s > g_sockets.len or !g_sockets[s - 1]) {
        WSASetLastError16(WSAENOTSOCK);
        return SOCKET_ERROR16;
    }
    g_sockets[s - 1] = false;
    return 0;
}

pub export fn bind16(s: u16, _: ?*const anyopaque, _: i16) callconv(win_cc) i16 {
    if (s == 0 or s > g_sockets.len or !g_sockets[s - 1]) return SOCKET_ERROR16;
    return 0;
}

pub export fn listen16(s: u16, _: i16) callconv(win_cc) i16 {
    if (s == 0 or s > g_sockets.len or !g_sockets[s - 1]) return SOCKET_ERROR16;
    return 0;
}

pub export fn connect16(_: u16, _: ?*const anyopaque, _: i16) callconv(win_cc) i16 {
    WSASetLastError16(WSAECONNREFUSED);
    return SOCKET_ERROR16;
}

pub export fn accept16(_: u16, _: ?*anyopaque, _: ?*i16) callconv(win_cc) u16 {
    return INVALID_SOCKET16;
}

pub export fn send16(_: u16, _: ?[*]const u8, _: i16, _: i16) callconv(win_cc) i16 {
    return SOCKET_ERROR16;
}

pub export fn recv16(_: u16, _: ?[*]u8, _: i16, _: i16) callconv(win_cc) i16 {
    return SOCKET_ERROR16;
}

pub export fn sendto16(_: u16, _: ?[*]const u8, _: i16, _: i16, _: ?*const anyopaque, _: i16) callconv(win_cc) i16 {
    return SOCKET_ERROR16;
}

pub export fn recvfrom16(_: u16, _: ?[*]u8, _: i16, _: i16, _: ?*anyopaque, _: ?*i16) callconv(win_cc) i16 {
    return SOCKET_ERROR16;
}

pub export fn select16(_: i16, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i16 {
    return 0;
}

pub export fn shutdown16(s: u16, _: i16) callconv(win_cc) i16 {
    if (s == 0 or s > g_sockets.len or !g_sockets[s - 1]) return SOCKET_ERROR16;
    return 0;
}

pub export fn setsockopt16(s: u16, _: i16, _: i16, _: ?*const anyopaque, _: i16) callconv(win_cc) i16 {
    if (s == 0 or s > g_sockets.len or !g_sockets[s - 1]) return SOCKET_ERROR16;
    return 0;
}

pub export fn getsockopt16(s: u16, _: i16, _: i16, _: ?*anyopaque, _: ?*i16) callconv(win_cc) i16 {
    if (s == 0 or s > g_sockets.len or !g_sockets[s - 1]) return SOCKET_ERROR16;
    return 0;
}

pub export fn ioctlsocket16(s: u16, _: i32, _: ?*u32) callconv(win_cc) i16 {
    if (s == 0 or s > g_sockets.len or !g_sockets[s - 1]) return SOCKET_ERROR16;
    return 0;
}

pub export fn getpeername16(_: u16, _: ?*anyopaque, _: ?*i16) callconv(win_cc) i16 {
    return SOCKET_ERROR16;
}

pub export fn getsockname16(_: u16, _: ?*anyopaque, _: ?*i16) callconv(win_cc) i16 {
    return SOCKET_ERROR16;
}

pub export fn gethostbyname16(_: ?[*:0]const u8) callconv(win_cc) u32 {
    return 0;
}

pub export fn gethostbyaddr16(_: ?*const anyopaque, _: i16, _: i16) callconv(win_cc) u32 {
    return 0;
}

test "winsock_dll16 WSAStartup, endianness, inet_addr/ntoa, and socket lifecycle" {
    var wd: WSADATA16 = undefined;
    try std.testing.expectEqual(@as(i16, 0), WSAStartup16(0x0101, &wd));
    try std.testing.expectEqual(@as(u16, 0x0101), wd.wVersion);
    try std.testing.expectEqual(@as(u16, 0x3412), htons16(0x1234));
    try std.testing.expectEqual(@as(u32, 0x78563412), htonl16(0x12345678));

    const ip = inet_addr16("127.0.0.1");
    try std.testing.expectEqual(@as(u32, 0x0100007F), ip);
    const seg = inet_ntoa16(ip);
    const flat = core.mapSL(seg) orelse return error.TestUnexpectedResult;
    const s: [*:0]const u8 = @ptrCast(flat);
    try std.testing.expectEqualStrings("127.0.0.1", std.mem.span(s));
    core.unMapLS(seg);

    const sock = socket16(2, 1, 6);
    try std.testing.expect(sock != INVALID_SOCKET16);
    try std.testing.expectEqual(@as(i16, 0), closesocket16(sock));
    try std.testing.expectEqual(@as(i16, 0), WSACleanup16());
}
