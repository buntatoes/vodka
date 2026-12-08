// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch winhttp.dll (Windows HTTP Services API).
// Backed by net/net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net/net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const WinHttpProxyInfo = extern struct {
    dwAccessType: u32,
    lpszProxy: ?[*:0]u16,
    lpszProxyBypass: ?[*:0]u16,
};

pub const WinHttpCurrentUserIeProxyConfig = extern struct {
    fAutoDetect: i32,
    lpszAutoConfigUrl: ?[*:0]u16,
    lpszProxy: ?[*:0]u16,
    lpszProxyBypass: ?[*:0]u16,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DllGetClassObject(rclsid: ?*const net.Guid, riid: ?*const net.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return net.standardDllGetClassObject(rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn WinHttpCheckPlatform() callconv(win_cc) i32 {
    return 1;
}

pub export fn WinHttpOpen(agent: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16, flags: u32) callconv(win_cc) usize {
    var abuf: [128]u8 = @splat(0);
    const alen = if (agent) |a| net.utf16ToAsciiBuf(a[0..net.lenW(a)], &abuf) else 0;
    return net.httpOpenSession(abuf[0..alen], flags);
}

pub export fn WinHttpConnect(session: usize, server: ?[*:0]const u16, port: u16, flags: u32) callconv(win_cc) usize {
    var hbuf: [128]u8 = @splat(0);
    const hlen = if (server) |s| net.utf16ToAsciiBuf(s[0..net.lenW(s)], &hbuf) else 0;
    return net.httpConnect(session, hbuf[0..hlen], port, flags);
}

pub export fn WinHttpOpenRequest(
    conn: usize,
    verb: ?[*:0]const u16,
    obj_name: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*]?[*:0]const u16,
    flags: u32,
) callconv(win_cc) usize {
    var vbuf: [16]u8 = @splat(0);
    var pbuf: [256]u8 = @splat(0);
    const vlen = if (verb) |v| net.utf16ToAsciiBuf(v[0..net.lenW(v)], &vbuf) else 0;
    const plen = if (obj_name) |p| net.utf16ToAsciiBuf(p[0..net.lenW(p)], &pbuf) else 0;
    return net.httpOpenRequest(conn, vbuf[0..vlen], pbuf[0..plen], flags);
}

pub export fn WinHttpAddRequestHeaders(req: usize, headers: ?[*:0]const u16, hdr_len: u32, _: u32) callconv(win_cc) i32 {
    const h = headers orelse return 0;
    const wlen = if (hdr_len == 0xFFFFFFFF) net.lenW(h) else @as(usize, hdr_len);
    var abuf: [512]u8 = @splat(0);
    const alen = net.utf16ToAsciiBuf(h[0..@min(wlen, abuf.len - 1)], &abuf);
    return net.httpAddHeaders(req, abuf[0..alen]);
}

pub export fn WinHttpSendRequest(
    req: usize,
    headers: ?[*:0]const u16,
    hdr_len: u32,
    optional: ?[*]const u8,
    optional_len: u32,
    _: u32,
    context: usize,
) callconv(win_cc) i32 {
    if (context != 0) _ = net.httpSetOption(req, 45, &context, @sizeOf(usize));
    var abuf: [512]u8 = @splat(0);
    var alen: usize = 0;
    if (headers) |h| {
        const wlen = if (hdr_len == 0xFFFFFFFF) net.lenW(h) else @as(usize, hdr_len);
        alen = net.utf16ToAsciiBuf(h[0..@min(wlen, abuf.len - 1)], &abuf);
    }
    const body = if (optional) |o| o[0..optional_len] else &[_]u8{};
    return net.httpSendRequest(req, abuf[0..alen], body);
}

pub export fn WinHttpReceiveResponse(req: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.httpReceiveResponse(req);
}

pub export fn WinHttpQueryHeaders(
    req: usize,
    info_level: u32,
    _: ?[*:0]const u16,
    buf: ?[*]u8,
    buf_len: ?*u32,
    _: ?*u32,
) callconv(win_cc) i32 {
    return net.httpQueryHeaderInfo(req, info_level, buf, buf_len, true);
}

pub export fn WinHttpQueryDataAvailable(req: usize, avail_out: ?*u32) callconv(win_cc) i32 {
    return net.httpQueryDataAvailable(req, avail_out);
}

pub export fn WinHttpReadData(req: usize, buf: ?[*]u8, to_read: u32, read_out: ?*u32) callconv(win_cc) i32 {
    return net.httpReadData(req, buf, to_read, read_out);
}

pub export fn WinHttpWriteData(req: usize, buf: ?[*]const u8, to_write: u32, written_out: ?*u32) callconv(win_cc) i32 {
    return net.httpWriteData(req, buf, to_write, written_out);
}

pub export fn WinHttpCloseHandle(h: usize) callconv(win_cc) i32 {
    return net.httpCloseHandle(h);
}

pub export fn WinHttpSetOption(h: usize, opt: u32, buf: ?*const anyopaque, len: u32) callconv(win_cc) i32 {
    return net.httpSetOption(h, opt, buf, len);
}

pub export fn WinHttpQueryOption(h: usize, opt: u32, buf: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    return net.httpQueryOption(h, opt, buf, len_ptr);
}

pub export fn WinHttpSetTimeouts(h: usize, resolve: i32, connect: i32, send_t: i32, recv_t: i32) callconv(win_cc) i32 {
    return net.httpSetTimeouts(h, resolve, connect, send_t, recv_t);
}

pub export fn WinHttpSetStatusCallback(h: usize, cb: usize, _: u32, _: usize) callconv(win_cc) usize {
    return net.httpSetStatusCallback(h, cb);
}

pub export fn WinHttpCrackUrl(url: ?[*:0]const u16, url_len: u32, _: u32, comps: ?*net.UrlComponentsW) callconv(win_cc) i32 {
    return net.crackUrlW(url, url_len, comps);
}

pub export fn WinHttpCreateUrl(comps: ?*const net.UrlComponentsW, _: u32, out_buf: ?[*]u16, out_len: ?*u32) callconv(win_cc) i32 {
    return net.createUrlW(comps, out_buf, out_len);
}

pub export fn WinHttpGetIEProxyConfigForCurrentUser(cfg: ?*WinHttpCurrentUserIeProxyConfig) callconv(win_cc) i32 {
    const c = cfg orelse return 0;
    c.* = std.mem.zeroes(WinHttpCurrentUserIeProxyConfig);
    return 1;
}

pub export fn WinHttpGetDefaultProxyConfiguration(info: ?*WinHttpProxyInfo) callconv(win_cc) i32 {
    const p = info orelse return 0;
    p.* = .{ .dwAccessType = 1, .lpszProxy = null, .lpszProxyBypass = null }; // WINHTTP_ACCESS_TYPE_NO_PROXY
    return 1;
}

pub export fn WinHttpSetDefaultProxyConfiguration(info: ?*const WinHttpProxyInfo) callconv(win_cc) i32 {
    return if (info != null) 1 else 0;
}

pub export fn WinHttpGetProxyForUrl(_: usize, _: ?[*:0]const u16, _: ?*const anyopaque, info: ?*WinHttpProxyInfo) callconv(win_cc) i32 {
    const p = info orelse return 0;
    p.* = .{ .dwAccessType = 1, .lpszProxy = null, .lpszProxyBypass = null };
    return 1;
}

pub export fn WinHttpDetectAutoProxyConfigUrl(_: u32, url_out: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (url_out) |p| p.* = null;
    return 0;
}

pub export fn WinHttpQueryAuthSchemes(_: usize, supported: ?*u32, first: ?*u32, target: ?*u32) callconv(win_cc) i32 {
    if (supported) |p| p.* = 1; // BASIC
    if (first) |p| p.* = 1;
    if (target) |p| p.* = 0;
    return 1;
}

pub export fn WinHttpSetCredentials(_: usize, _: u32, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn WinHttpWebSocketCompleteUpgrade(req: usize, ctx: usize) callconv(win_cc) usize {
    return net.httpWebSocketUpgrade(req, ctx);
}

pub export fn WinHttpWebSocketSend(ws: usize, _: u32, buf: ?[*]const u8, len: u32) callconv(win_cc) u32 {
    return net.httpWebSocketSend(ws, buf, len);
}

pub export fn WinHttpWebSocketReceive(ws: usize, buf: ?[*]u8, len: u32, read_out: ?*u32, buf_type: ?*u32) callconv(win_cc) u32 {
    return net.httpWebSocketReceive(ws, buf, len, read_out, buf_type);
}

pub export fn WinHttpWebSocketClose(ws: usize, status: u16, _: ?*const anyopaque, _: u32) callconv(win_cc) u32 {
    return net.httpWebSocketClose(ws, status);
}

pub export fn WinHttpWebSocketShutdown(ws: usize, status: u16, _: ?*const anyopaque, _: u32) callconv(win_cc) u32 {
    return net.httpWebSocketClose(ws, status);
}

pub export fn WinHttpWebSocketQueryCloseStatus(_: usize, status: ?*u16, _: ?*anyopaque, _: u32, len_out: ?*u32) callconv(win_cc) u32 {
    if (status) |s| s.* = 1000;
    if (len_out) |l| l.* = 0;
    return net.ERROR_SUCCESS;
}

test "Vodka PE winhttp session handle lifecycle" {
    try std.testing.expectEqual(@as(i32, 1), WinHttpCheckPlatform());
    const s = WinHttpOpen(null, 0, null, null, 0);
    try std.testing.expect(s != 0);
    const c = WinHttpConnect(s, null, 443, 0);
    try std.testing.expect(c != 0);
    try std.testing.expectEqual(@as(i32, 1), WinHttpCloseHandle(c));
    try std.testing.expectEqual(@as(i32, 1), WinHttpCloseHandle(s));
}
