// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch dnsapi.dll (Windows DNS Client API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const DnsQueryRequest = extern struct {
    Version: u32,
    QueryName: ?[*:0]const u16,
    QueryType: u16,
    QueryOptions: u64,
    pDnsServerList: ?*anyopaque,
    InterfaceIndex: u32,
    pQueryCompletionCallback: ?*const anyopaque,
    pQueryContext: ?*anyopaque,
};

pub const DnsQueryResult = extern struct {
    Version: u32,
    QueryStatus: i32,
    QueryOptions: u64,
    pQueryRecords: ?*net.DnsRecordW,
    Reserved: ?*anyopaque,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn DnsQuery_A(name: ?[*:0]const u8, wtype: u16, _: u32, _: ?*anyopaque, out: ?*?*net.DnsRecordA, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return net.dnsQueryA(name, wtype, out);
}

pub export fn DnsQuery_UTF8(name: ?[*:0]const u8, wtype: u16, _: u32, _: ?*anyopaque, out: ?*?*net.DnsRecordA, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return net.dnsQueryA(name, wtype, out);
}

pub export fn DnsQuery_W(name: ?[*:0]const u16, wtype: u16, _: u32, _: ?*anyopaque, out: ?*?*net.DnsRecordW, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return net.dnsQueryW(name, wtype, out);
}

pub export fn DnsQueryEx(req: ?*const DnsQueryRequest, res: ?*DnsQueryResult, _: ?*anyopaque) callconv(win_cc) i32 {
    const q = req orelse return @intCast(net.ERROR_INVALID_PARAMETER);
    const r = res orelse return @intCast(net.ERROR_INVALID_PARAMETER);
    var rec: ?*net.DnsRecordW = null;
    const rc = net.dnsQueryW(q.QueryName, q.QueryType, &rec);
    r.QueryStatus = rc;
    r.pQueryRecords = rec;
    return rc;
}

pub export fn DnsRecordListFree(list: ?*anyopaque, _: u32) callconv(win_cc) void {
    net.dnsFreeRecordList(list);
}

pub export fn DnsFree(data: ?*anyopaque, _: u32) callconv(win_cc) void {
    net.dnsFreeRecordList(data);
}

pub export fn DnsValidateName_A(name: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    const p = name orelse return net.ERROR_INVALID_NAME;
    return net.dnsValidateNameAscii(p[0..net.lenA(p)]);
}

pub export fn DnsValidateName_UTF8(name: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    const p = name orelse return net.ERROR_INVALID_NAME;
    return net.dnsValidateNameAscii(p[0..net.lenA(p)]);
}

pub export fn DnsValidateName_W(name: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    const p = name orelse return net.ERROR_INVALID_NAME;
    var abuf: [260]u8 = @splat(0);
    const alen = net.utf16ToAsciiBuf(p[0..net.lenW(p)], &abuf);
    return net.dnsValidateNameAscii(abuf[0..alen]);
}

pub export fn DnsNameCompare_A(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(win_cc) i32 {
    const pa = a orelse return 0;
    const pb = b orelse return 0;
    return net.dnsNameCompareAscii(pa[0..net.lenA(pa)], pb[0..net.lenA(pb)]);
}

pub export fn DnsNameCompare_W(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win_cc) i32 {
    const pa = a orelse return 0;
    const pb = b orelse return 0;
    var ba: [260]u8 = @splat(0);
    var bb: [260]u8 = @splat(0);
    const la = net.utf16ToAsciiBuf(pa[0..net.lenW(pa)], &ba);
    const lb = net.utf16ToAsciiBuf(pb[0..net.lenW(pb)], &bb);
    return net.dnsNameCompareAscii(ba[0..la], bb[0..lb]);
}

pub export fn DnsHostnameToComputerNameA(host: ?[*:0]const u8, out: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    const h = host orelse return 0;
    const lp = len_ptr orelse return 0;
    const hs = h[0..net.lenA(h)];
    const end = std.mem.indexOfScalar(u8, hs, '.') orelse hs.len;
    const label = hs[0..@min(end, 15)];
    if (out == null or lp.* <= label.len) {
        lp.* = @intCast(label.len + 1);
        return 0;
    }
    for (label, 0..) |c, i| out.?[i] = std.ascii.toUpper(c);
    out.?[label.len] = 0;
    lp.* = @intCast(label.len);
    return 1;
}

pub export fn DnsHostnameToComputerNameW(host: ?[*:0]const u16, out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) i32 {
    const h = host orelse return 0;
    const lp = len_ptr orelse return 0;
    var abuf: [64]u8 = @splat(0);
    const alen = net.utf16ToAsciiBuf(h[0..net.lenW(h)], &abuf);
    var cbuf: [32]u8 = @splat(0);
    var clen: u32 = cbuf.len;
    if (DnsHostnameToComputerNameA(@ptrCast(&abuf), &cbuf, &clen) == 0) {
        _ = alen;
        return 0;
    }
    if (out == null or lp.* <= clen) {
        lp.* = clen + 1;
        return 0;
    }
    _ = net.asciiToUtf16Buf(cbuf[0..clen], out.?[0..lp.*]);
    lp.* = clen;
    return 1;
}

pub export fn DnsFlushResolverCache() callconv(win_cc) i32 {
    return 1;
}

pub export fn DnsFlushResolverCacheEntry_A(_: ?[*:0]const u8) callconv(win_cc) i32 {
    return 1;
}

pub export fn DnsFlushResolverCacheEntry_UTF8(_: ?[*:0]const u8) callconv(win_cc) i32 {
    return 1;
}

pub export fn DnsFlushResolverCacheEntry_W(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return 1;
}

pub export fn DnsQueryConfig(cfg: u32, _: u32, _: ?[*:0]const u16, _: ?*anyopaque, buf: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) i32 {
    const lp = len_ptr orelse return @intCast(net.ERROR_INVALID_PARAMETER);
    if (cfg == 6) { // DnsConfigDnsServerList
        if (buf == null or lp.* < 8) {
            lp.* = 8;
            return @intCast(net.ERROR_MORE_DATA);
        }
        std.mem.writeInt(u32, buf.?[0..4], 1, .little);
        std.mem.writeInt(u32, buf.?[4..8], 0x0302000A, .little); // 10.0.2.3
        lp.* = 8;
        return 0;
    }
    lp.* = 0;
    return 0;
}

pub export fn DnsAcquireContextHandle_A(_: u32, _: ?*anyopaque, out: ?*usize) callconv(win_cc) i32 {
    if (out) |p| p.* = 0xD101;
    return 0;
}

pub export fn DnsAcquireContextHandle_UTF8(_: u32, _: ?*anyopaque, out: ?*usize) callconv(win_cc) i32 {
    if (out) |p| p.* = 0xD101;
    return 0;
}

pub export fn DnsAcquireContextHandle_W(_: u32, _: ?*anyopaque, out: ?*usize) callconv(win_cc) i32 {
    if (out) |p| p.* = 0xD101;
    return 0;
}

pub export fn DnsReleaseContextHandle(_: usize) callconv(win_cc) void {}

pub export fn DnsRecordCompare(a: ?*const net.DnsRecordA, b: ?*const net.DnsRecordA) callconv(win_cc) i32 {
    const ra = a orelse return 0;
    const rb = b orelse return 0;
    if (ra.wType != rb.wType or ra.wDataLength != rb.wDataLength) return 0;
    const n = @min(@as(usize, ra.wDataLength), 16);
    return if (std.mem.eql(u8, ra.Data[0..n], rb.Data[0..n])) 1 else 0;
}
