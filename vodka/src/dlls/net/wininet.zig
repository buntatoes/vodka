// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wininet.dll (Windows Internet Extensions API).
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

pub export fn InternetOpenA(agent: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: ?[*:0]const u8, flags: u32) callconv(win_cc) usize {
    const s = if (agent) |a| a[0..net.lenA(a)] else "";
    return net.httpOpenSession(s, flags);
}

pub export fn InternetOpenW(agent: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16, flags: u32) callconv(win_cc) usize {
    var abuf: [128]u8 = @splat(0);
    const n = if (agent) |a| net.utf16ToAsciiBuf(a[0..net.lenW(a)], &abuf) else 0;
    return net.httpOpenSession(abuf[0..n], flags);
}

pub export fn InternetConnectA(sess: usize, server: ?[*:0]const u8, port: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, flags: u32, ctx: usize) callconv(win_cc) usize {
    const s = if (server) |p| p[0..net.lenA(p)] else "";
    const h = net.httpConnect(sess, s, port, flags);
    if (h != 0 and ctx != 0) _ = net.httpSetOption(h, 45, &ctx, @sizeOf(usize));
    return h;
}

pub export fn InternetConnectW(sess: usize, server: ?[*:0]const u16, port: u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, flags: u32, ctx: usize) callconv(win_cc) usize {
    var abuf: [128]u8 = @splat(0);
    const n = if (server) |p| net.utf16ToAsciiBuf(p[0..net.lenW(p)], &abuf) else 0;
    const h = net.httpConnect(sess, abuf[0..n], port, flags);
    if (h != 0 and ctx != 0) _ = net.httpSetOption(h, 45, &ctx, @sizeOf(usize));
    return h;
}

pub export fn HttpOpenRequestA(conn: usize, verb: ?[*:0]const u8, obj: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*]?[*:0]const u8, flags: u32, ctx: usize) callconv(win_cc) usize {
    const vs = if (verb) |v| v[0..net.lenA(v)] else "";
    const os = if (obj) |o| o[0..net.lenA(o)] else "";
    const h = net.httpOpenRequest(conn, vs, os, flags);
    if (h != 0 and ctx != 0) _ = net.httpSetOption(h, 45, &ctx, @sizeOf(usize));
    return h;
}

pub export fn HttpOpenRequestW(conn: usize, verb: ?[*:0]const u16, obj: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*]?[*:0]const u16, flags: u32, ctx: usize) callconv(win_cc) usize {
    var vbuf: [16]u8 = @splat(0);
    var obuf: [256]u8 = @splat(0);
    const vn = if (verb) |v| net.utf16ToAsciiBuf(v[0..net.lenW(v)], &vbuf) else 0;
    const on = if (obj) |o| net.utf16ToAsciiBuf(o[0..net.lenW(o)], &obuf) else 0;
    const h = net.httpOpenRequest(conn, vbuf[0..vn], obuf[0..on], flags);
    if (h != 0 and ctx != 0) _ = net.httpSetOption(h, 45, &ctx, @sizeOf(usize));
    return h;
}

pub export fn HttpAddRequestHeadersA(req: usize, hdrs: ?[*:0]const u8, hlen: u32, _: u32) callconv(win_cc) i32 {
    const h = hdrs orelse return 0;
    const n = if (hlen == 0xFFFFFFFF) net.lenA(h) else @as(usize, hlen);
    return net.httpAddHeaders(req, h[0..n]);
}

pub export fn HttpAddRequestHeadersW(req: usize, hdrs: ?[*:0]const u16, hlen: u32, _: u32) callconv(win_cc) i32 {
    const h = hdrs orelse return 0;
    const wn = if (hlen == 0xFFFFFFFF) net.lenW(h) else @as(usize, hlen);
    var abuf: [512]u8 = @splat(0);
    const an = net.utf16ToAsciiBuf(h[0..@min(wn, abuf.len - 1)], &abuf);
    return net.httpAddHeaders(req, abuf[0..an]);
}

pub export fn HttpSendRequestA(req: usize, hdrs: ?[*:0]const u8, hlen: u32, opt: ?[*]const u8, opt_len: u32) callconv(win_cc) i32 {
    const hs = if (hdrs) |h| h[0..(if (hlen == 0xFFFFFFFF) net.lenA(h) else @as(usize, hlen))] else &[_]u8{};
    const body = if (opt) |o| o[0..opt_len] else &[_]u8{};
    return net.httpSendRequest(req, hs, body);
}

pub export fn HttpSendRequestW(req: usize, hdrs: ?[*:0]const u16, hlen: u32, opt: ?[*]const u8, opt_len: u32) callconv(win_cc) i32 {
    var abuf: [512]u8 = @splat(0);
    var an: usize = 0;
    if (hdrs) |h| {
        const wn = if (hlen == 0xFFFFFFFF) net.lenW(h) else @as(usize, hlen);
        an = net.utf16ToAsciiBuf(h[0..@min(wn, abuf.len - 1)], &abuf);
    }
    const body = if (opt) |o| o[0..opt_len] else &[_]u8{};
    return net.httpSendRequest(req, abuf[0..an], body);
}

pub export fn HttpSendRequestExA(req: usize, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: usize) callconv(win_cc) i32 {
    return net.httpSendRequest(req, "", "");
}

pub export fn HttpSendRequestExW(req: usize, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: usize) callconv(win_cc) i32 {
    return net.httpSendRequest(req, "", "");
}

pub export fn HttpEndRequestA(req: usize, _: ?*anyopaque, _: u32, _: usize) callconv(win_cc) i32 {
    return net.httpReceiveResponse(req);
}

pub export fn HttpEndRequestW(req: usize, _: ?*anyopaque, _: u32, _: usize) callconv(win_cc) i32 {
    return net.httpReceiveResponse(req);
}

pub export fn HttpQueryInfoA(req: usize, level: u32, buf: ?[*]u8, len_ptr: ?*u32, _: ?*u32) callconv(win_cc) i32 {
    return net.httpQueryHeaderInfo(req, level, buf, len_ptr, false);
}

pub export fn HttpQueryInfoW(req: usize, level: u32, buf: ?[*]u8, len_ptr: ?*u32, _: ?*u32) callconv(win_cc) i32 {
    return net.httpQueryHeaderInfo(req, level, buf, len_ptr, true);
}

pub export fn InternetReadFile(h: usize, buf: ?[*]u8, to_read: u32, read_out: ?*u32) callconv(win_cc) i32 {
    return net.httpReadData(h, buf, to_read, read_out);
}

pub export fn InternetWriteFile(h: usize, buf: ?[*]const u8, to_write: u32, written_out: ?*u32) callconv(win_cc) i32 {
    return net.httpWriteData(h, buf, to_write, written_out);
}

pub export fn InternetQueryDataAvailable(h: usize, avail_out: ?*u32, _: u32, _: usize) callconv(win_cc) i32 {
    return net.httpQueryDataAvailable(h, avail_out);
}

pub export fn InternetOpenUrlA(sess: usize, url: ?[*:0]const u8, hdrs: ?[*:0]const u8, hlen: u32, flags: u32, _: usize) callconv(win_cc) usize {
    const u = url orelse return 0;
    const us = u[0..net.lenA(u)];
    const sp = net.parseUrlSpans(us) orelse return 0;
    const host = us[sp.host_start .. sp.host_start + sp.host_len];
    const path = if (sp.path_len > 0) us[sp.path_start .. sp.path_start + sp.path_len] else "/";
    const conn = net.httpConnect(sess, host, sp.port, flags);
    if (conn == 0) return 0;
    const req = net.httpOpenRequest(conn, "GET", path, flags);
    _ = net.httpCloseHandle(conn);
    if (req == 0) return 0;
    const hs = if (hdrs) |h| h[0..(if (hlen == 0xFFFFFFFF) net.lenA(h) else @as(usize, hlen))] else "";
    _ = net.httpSendRequest(req, hs, "");
    return req;
}

pub export fn InternetOpenUrlW(sess: usize, url: ?[*:0]const u16, hdrs: ?[*:0]const u16, hlen: u32, flags: u32, ctx: usize) callconv(win_cc) usize {
    const u = url orelse return 0;
    var ubuf: [1024]u8 = @splat(0);
    _ = net.utf16ToAsciiBuf(u[0..net.lenW(u)], &ubuf);
    var hbuf: [512]u8 = @splat(0);
    var hptr: ?[*:0]const u8 = null;
    if (hdrs) |h| {
        const wn = if (hlen == 0xFFFFFFFF) net.lenW(h) else @as(usize, hlen);
        _ = net.utf16ToAsciiBuf(h[0..@min(wn, hbuf.len - 1)], &hbuf);
        hptr = @ptrCast(&hbuf);
    }
    return InternetOpenUrlA(sess, @ptrCast(&ubuf), hptr, 0xFFFFFFFF, flags, ctx);
}

pub export fn InternetCloseHandle(h: usize) callconv(win_cc) i32 {
    return net.httpCloseHandle(h);
}

pub export fn InternetGetConnectedState(flags: ?*u32, _: u32) callconv(win_cc) i32 {
    if (flags) |f| f.* = 0x02; // INTERNET_CONNECTION_LAN
    return 1;
}

pub export fn InternetGetConnectedStateExA(flags: ?*u32, name: ?[*]u8, name_len: u32, _: u32) callconv(win_cc) i32 {
    if (flags) |f| f.* = 0x02;
    if (name != null and name_len > 0) _ = net.copyAsciiToBuf("Ethernet", name.?[0..name_len]);
    return 1;
}

pub export fn InternetGetConnectedStateExW(flags: ?*u32, name: ?[*]u16, name_len: u32, _: u32) callconv(win_cc) i32 {
    if (flags) |f| f.* = 0x02;
    if (name != null and name_len > 0) _ = net.asciiToUtf16Buf("Ethernet", name.?[0..name_len]);
    return 1;
}

pub export fn InternetSetOptionA(h: usize, opt: u32, buf: ?*const anyopaque, len: u32) callconv(win_cc) i32 {
    return net.httpSetOption(h, opt, buf, len);
}

pub export fn InternetSetOptionW(h: usize, opt: u32, buf: ?*const anyopaque, len: u32) callconv(win_cc) i32 {
    return net.httpSetOption(h, opt, buf, len);
}

pub export fn InternetQueryOptionA(h: usize, opt: u32, buf: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    return net.httpQueryOption(h, opt, buf, len_ptr);
}

pub export fn InternetQueryOptionW(h: usize, opt: u32, buf: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    return net.httpQueryOption(h, opt, buf, len_ptr);
}

pub export fn InternetSetStatusCallbackA(h: usize, cb: usize) callconv(win_cc) usize {
    return net.httpSetStatusCallback(h, cb);
}

pub export fn InternetSetStatusCallbackW(h: usize, cb: usize) callconv(win_cc) usize {
    return net.httpSetStatusCallback(h, cb);
}

pub export fn InternetCrackUrlA(url: ?[*:0]const u8, len: u32, _: u32, comps: ?*net.UrlComponentsA) callconv(win_cc) i32 {
    return net.crackUrlA(url, len, comps);
}

pub export fn InternetCrackUrlW(url: ?[*:0]const u16, len: u32, _: u32, comps: ?*net.UrlComponentsW) callconv(win_cc) i32 {
    return net.crackUrlW(url, len, comps);
}

pub export fn InternetCreateUrlA(comps: ?*const net.UrlComponentsA, _: u32, out: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    return net.createUrlA(comps, out, len_ptr);
}

pub export fn InternetCreateUrlW(comps: ?*const net.UrlComponentsW, _: u32, out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) i32 {
    return net.createUrlW(comps, out, len_ptr);
}

pub export fn InternetCanonicalizeUrlA(url: ?[*:0]const u8, out: ?[*]u8, len_ptr: ?*u32, _: u32) callconv(win_cc) i32 {
    const u = url orelse return 0;
    const lp = len_ptr orelse return 0;
    const s = u[0..net.lenA(u)];
    if (out == null or lp.* <= s.len) {
        lp.* = @intCast(s.len + 1);
        return 0;
    }
    _ = net.copyAsciiToBuf(s, out.?[0..lp.*]);
    lp.* = @intCast(s.len);
    return 1;
}

pub export fn InternetCanonicalizeUrlW(url: ?[*:0]const u16, out: ?[*]u16, len_ptr: ?*u32, _: u32) callconv(win_cc) i32 {
    const u = url orelse return 0;
    const lp = len_ptr orelse return 0;
    const n = net.lenW(u);
    if (out == null or lp.* <= n) {
        lp.* = @intCast(n + 1);
        return 0;
    }
    @memcpy(out.?[0..n], u[0..n]);
    out.?[n] = 0;
    lp.* = @intCast(n);
    return 1;
}

pub export fn InternetCombineUrlA(base: ?[*:0]const u8, rel: ?[*:0]const u8, out: ?[*]u8, len_ptr: ?*u32, flags: u32) callconv(win_cc) i32 {
    const r = rel orelse return InternetCanonicalizeUrlA(base, out, len_ptr, flags);
    const rs = r[0..net.lenA(r)];
    if (std.mem.indexOf(u8, rs, "://") != null) return InternetCanonicalizeUrlA(r, out, len_ptr, flags);
    const b = base orelse return InternetCanonicalizeUrlA(r, out, len_ptr, flags);
    const bs = b[0..net.lenA(b)];
    const lp = len_ptr orelse return 0;
    var tmp: [1024]u8 = @splat(0);
    var pos: usize = 0;
    const cut = if (std.mem.lastIndexOfScalar(u8, bs, '/')) |sl| sl + 1 else bs.len;
    const copy_b = @min(cut, tmp.len - 1);
    @memcpy(tmp[0..copy_b], bs[0..copy_b]);
    pos = copy_b;
    const copy_r = @min(rs.len, tmp.len - 1 - pos);
    @memcpy(tmp[pos .. pos + copy_r], rs[0..copy_r]);
    pos += copy_r;
    if (out == null or lp.* <= pos) {
        lp.* = @intCast(pos + 1);
        return 0;
    }
    @memcpy(out.?[0..pos], tmp[0..pos]);
    out.?[pos] = 0;
    lp.* = @intCast(pos);
    return 1;
}

pub export fn InternetCombineUrlW(base: ?[*:0]const u16, rel: ?[*:0]const u16, out: ?[*]u16, len_ptr: ?*u32, flags: u32) callconv(win_cc) i32 {
    var ba: [512]u8 = @splat(0);
    var ra: [512]u8 = @splat(0);
    var oa: [1024]u8 = @splat(0);
    const bp: ?[*:0]const u8 = if (base) |b| blk: {
        _ = net.utf16ToAsciiBuf(b[0..net.lenW(b)], &ba);
        break :blk @ptrCast(&ba);
    } else null;
    const rp: ?[*:0]const u8 = if (rel) |r| blk: {
        _ = net.utf16ToAsciiBuf(r[0..net.lenW(r)], &ra);
        break :blk @ptrCast(&ra);
    } else null;
    var olen: u32 = oa.len;
    if (InternetCombineUrlA(bp, rp, &oa, &olen, flags) == 0) return 0;
    const lp = len_ptr orelse return 0;
    if (out == null or lp.* <= olen) {
        lp.* = olen + 1;
        return 0;
    }
    _ = net.asciiToUtf16Buf(oa[0..olen], out.?[0..lp.*]);
    lp.* = olen;
    return 1;
}

pub export fn InternetSetCookieA(url: ?[*:0]const u8, name: ?[*:0]const u8, data: ?[*:0]const u8) callconv(win_cc) i32 {
    const u = url orelse return 0;
    const d = data orelse return 0;
    const ns = if (name) |n| n[0..net.lenA(n)] else "";
    return net.internetSetCookie(u[0..net.lenA(u)], ns, d[0..net.lenA(d)]);
}

pub export fn InternetSetCookieW(url: ?[*:0]const u16, name: ?[*:0]const u16, data: ?[*:0]const u16) callconv(win_cc) i32 {
    const u = url orelse return 0;
    const d = data orelse return 0;
    var ua: [256]u8 = @splat(0);
    var na: [64]u8 = @splat(0);
    var da: [256]u8 = @splat(0);
    const ul = net.utf16ToAsciiBuf(u[0..net.lenW(u)], &ua);
    const nl = if (name) |n| net.utf16ToAsciiBuf(n[0..net.lenW(n)], &na) else 0;
    const dl = net.utf16ToAsciiBuf(d[0..net.lenW(d)], &da);
    return net.internetSetCookie(ua[0..ul], na[0..nl], da[0..dl]);
}

pub export fn InternetSetCookieExA(url: ?[*:0]const u8, name: ?[*:0]const u8, data: ?[*:0]const u8, _: u32, _: usize) callconv(win_cc) u32 {
    return if (InternetSetCookieA(url, name, data) != 0) 1 else 0;
}

pub export fn InternetSetCookieExW(url: ?[*:0]const u16, name: ?[*:0]const u16, data: ?[*:0]const u16, _: u32, _: usize) callconv(win_cc) u32 {
    return if (InternetSetCookieW(url, name, data) != 0) 1 else 0;
}

pub export fn InternetGetCookieA(url: ?[*:0]const u8, name: ?[*:0]const u8, data: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    const u = url orelse return 0;
    const lp = len_ptr orelse return 0;
    const ns = if (name) |n| n[0..net.lenA(n)] else "";
    var tmp: [512]u8 = @splat(0);
    const found = net.internetGetCookie(u[0..net.lenA(u)], ns, &tmp) orelse return 0;
    if (data == null or lp.* <= found) {
        lp.* = @intCast(found + 1);
        return 0;
    }
    @memcpy(data.?[0..found], tmp[0..found]);
    data.?[found] = 0;
    lp.* = @intCast(found + 1);
    return 1;
}

pub export fn InternetGetCookieW(url: ?[*:0]const u16, name: ?[*:0]const u16, data: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) i32 {
    const u = url orelse return 0;
    const lp = len_ptr orelse return 0;
    var ua: [256]u8 = @splat(0);
    var na: [64]u8 = @splat(0);
    const ul = net.utf16ToAsciiBuf(u[0..net.lenW(u)], &ua);
    const nl = if (name) |n| net.utf16ToAsciiBuf(n[0..net.lenW(n)], &na) else 0;
    var tmp: [512]u8 = @splat(0);
    const found = net.internetGetCookie(ua[0..ul], na[0..nl], &tmp) orelse return 0;
    if (data == null or lp.* <= found) {
        lp.* = @intCast(found + 1);
        return 0;
    }
    _ = net.asciiToUtf16Buf(tmp[0..found], data.?[0..lp.*]);
    lp.* = @intCast(found + 1);
    return 1;
}

pub export fn InternetGetCookieExA(url: ?[*:0]const u8, name: ?[*:0]const u8, data: ?[*]u8, len_ptr: ?*u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return InternetGetCookieA(url, name, data, len_ptr);
}

pub export fn InternetGetCookieExW(url: ?[*:0]const u16, name: ?[*:0]const u16, data: ?[*]u16, len_ptr: ?*u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return InternetGetCookieW(url, name, data, len_ptr);
}

pub export fn InternetAttemptConnect(_: u32) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn InternetCheckConnectionA(_: ?[*:0]const u8, _: u32, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn InternetCheckConnectionW(_: ?[*:0]const u16, _: u32, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn InternetGetLastResponseInfoA(err_out: ?*u32, buf: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    if (err_out) |e| e.* = 0;
    if (buf != null and len_ptr != null and len_ptr.?.* > 0) {
        buf.?[0] = 0;
        len_ptr.?.* = 0;
    }
    return 1;
}

pub export fn InternetGetLastResponseInfoW(err_out: ?*u32, buf: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) i32 {
    if (err_out) |e| e.* = 0;
    if (buf != null and len_ptr != null and len_ptr.?.* > 0) {
        buf.?[0] = 0;
        len_ptr.?.* = 0;
    }
    return 1;
}

pub export fn DeleteUrlCacheEntryA(_: ?[*:0]const u8) callconv(win_cc) i32 {
    return 1;
}

pub export fn DeleteUrlCacheEntryW(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return 1;
}

pub export fn FindCloseUrlCache(_: usize) callconv(win_cc) i32 {
    return 1;
}
