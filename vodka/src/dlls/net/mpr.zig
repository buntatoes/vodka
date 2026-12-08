// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch mpr.dll (Multiple Provider Router / WNet API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const NetResourceA = extern struct {
    dwScope: u32,
    dwType: u32,
    dwDisplayType: u32,
    dwUsage: u32,
    lpLocalName: ?[*:0]const u8,
    lpRemoteName: ?[*:0]const u8,
    lpComment: ?[*:0]const u8,
    lpProvider: ?[*:0]const u8,
};

pub const NetResourceW = extern struct {
    dwScope: u32,
    dwType: u32,
    dwDisplayType: u32,
    dwUsage: u32,
    lpLocalName: ?[*:0]const u16,
    lpRemoteName: ?[*:0]const u16,
    lpComment: ?[*:0]const u16,
    lpProvider: ?[*:0]const u16,
};

pub const UniversalNameInfoA = extern struct {
    lpUniversalName: ?[*:0]u8,
};

pub const UniversalNameInfoW = extern struct {
    lpUniversalName: ?[*:0]u16,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn WNetAddConnectionA(remote: ?[*:0]const u8, _: ?[*:0]const u8, local: ?[*:0]const u8) callconv(win_cc) u32 {
    const r = remote orelse return net.ERROR_BAD_NET_NAME;
    const ls = if (local) |l| l[0..net.lenA(l)] else "";
    return net.wnetAddConnection(ls, r[0..net.lenA(r)]);
}

pub export fn WNetAddConnectionW(remote: ?[*:0]const u16, _: ?[*:0]const u16, local: ?[*:0]const u16) callconv(win_cc) u32 {
    const r = remote orelse return net.ERROR_BAD_NET_NAME;
    var ra: [256]u8 = @splat(0);
    var la: [32]u8 = @splat(0);
    const rl = net.utf16ToAsciiBuf(r[0..net.lenW(r)], &ra);
    const ll = if (local) |l| net.utf16ToAsciiBuf(l[0..net.lenW(l)], &la) else 0;
    return net.wnetAddConnection(la[0..ll], ra[0..rl]);
}

pub export fn WNetAddConnection2A(nr: ?*const NetResourceA, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    const r = nr orelse return net.ERROR_INVALID_PARAMETER;
    return WNetAddConnectionA(r.lpRemoteName, null, r.lpLocalName);
}

pub export fn WNetAddConnection2W(nr: ?*const NetResourceW, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    const r = nr orelse return net.ERROR_INVALID_PARAMETER;
    return WNetAddConnectionW(r.lpRemoteName, null, r.lpLocalName);
}

pub export fn WNetAddConnection3A(_: usize, nr: ?*const NetResourceA, p: ?[*:0]const u8, u: ?[*:0]const u8, fl: u32) callconv(win_cc) u32 {
    return WNetAddConnection2A(nr, p, u, fl);
}

pub export fn WNetAddConnection3W(_: usize, nr: ?*const NetResourceW, p: ?[*:0]const u16, u: ?[*:0]const u16, fl: u32) callconv(win_cc) u32 {
    return WNetAddConnection2W(nr, p, u, fl);
}

pub export fn WNetCancelConnectionA(name: ?[*:0]const u8, _: i32) callconv(win_cc) u32 {
    const n = name orelse return net.ERROR_INVALID_PARAMETER;
    return net.wnetCancelConnection(n[0..net.lenA(n)]);
}

pub export fn WNetCancelConnectionW(name: ?[*:0]const u16, _: i32) callconv(win_cc) u32 {
    const n = name orelse return net.ERROR_INVALID_PARAMETER;
    var abuf: [256]u8 = @splat(0);
    const al = net.utf16ToAsciiBuf(n[0..net.lenW(n)], &abuf);
    return net.wnetCancelConnection(abuf[0..al]);
}

pub export fn WNetCancelConnection2A(name: ?[*:0]const u8, _: u32, force: i32) callconv(win_cc) u32 {
    return WNetCancelConnectionA(name, force);
}

pub export fn WNetCancelConnection2W(name: ?[*:0]const u16, _: u32, force: i32) callconv(win_cc) u32 {
    return WNetCancelConnectionW(name, force);
}

pub export fn WNetGetConnectionA(local: ?[*:0]const u8, remote_out: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) u32 {
    const l = local orelse return net.ERROR_INVALID_PARAMETER;
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    var tmp: [256]u8 = @splat(0);
    const n = net.wnetGetConnection(l[0..net.lenA(l)], &tmp) orelse return net.ERROR_NOT_CONNECTED;
    if (remote_out == null or lp.* <= n) {
        lp.* = @intCast(n + 1);
        return net.ERROR_MORE_DATA;
    }
    _ = net.copyAsciiToBuf(tmp[0..n], remote_out.?[0..lp.*]);
    lp.* = @intCast(n);
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetConnectionW(local: ?[*:0]const u16, remote_out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) u32 {
    const l = local orelse return net.ERROR_INVALID_PARAMETER;
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    var la: [32]u8 = @splat(0);
    const ll = net.utf16ToAsciiBuf(l[0..net.lenW(l)], &la);
    var tmp: [256]u8 = @splat(0);
    const n = net.wnetGetConnection(la[0..ll], &tmp) orelse return net.ERROR_NOT_CONNECTED;
    if (remote_out == null or lp.* <= n) {
        lp.* = @intCast(n + 1);
        return net.ERROR_MORE_DATA;
    }
    _ = net.asciiToUtf16Buf(tmp[0..n], remote_out.?[0..lp.*]);
    lp.* = @intCast(n);
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetUserA(_: ?[*:0]const u8, user_out: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) u32 {
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    const uname = "vodka";
    if (user_out == null or lp.* <= uname.len) {
        lp.* = @intCast(uname.len + 1);
        return net.ERROR_MORE_DATA;
    }
    _ = net.copyAsciiToBuf(uname, user_out.?[0..lp.*]);
    lp.* = @intCast(uname.len);
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetUserW(_: ?[*:0]const u16, user_out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) u32 {
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    const uname = "vodka";
    if (user_out == null or lp.* <= uname.len) {
        lp.* = @intCast(uname.len + 1);
        return net.ERROR_MORE_DATA;
    }
    _ = net.asciiToUtf16Buf(uname, user_out.?[0..lp.*]);
    lp.* = @intCast(uname.len);
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetUniversalNameA(local: ?[*:0]const u8, info_level: u32, buf: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) u32 {
    const l = local orelse return net.ERROR_INVALID_PARAMETER;
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    if (info_level != 1 and info_level != 2) return net.ERROR_INVALID_LEVEL;
    const ls = l[0..net.lenA(l)];
    if (ls.len < 2 or ls[1] != ':') return net.ERROR_NOT_CONNECTED;
    var remote: [256]u8 = @splat(0);
    const rn = net.wnetGetConnection(ls[0..2], &remote) orelse return net.ERROR_NOT_CONNECTED;
    const total: u32 = @intCast(@sizeOf(UniversalNameInfoA) + rn + ls.len - 2 + 1);
    if (buf == null or lp.* < total) {
        lp.* = total;
        return net.ERROR_MORE_DATA;
    }
    const hdr: *UniversalNameInfoA = @ptrCast(@alignCast(buf.?));
    const str_dst = buf.? + @sizeOf(UniversalNameInfoA);
    @memcpy(str_dst[0..rn], remote[0..rn]);
    @memcpy(str_dst[rn .. rn + ls.len - 2], ls[2..]);
    str_dst[rn + ls.len - 2] = 0;
    hdr.lpUniversalName = @ptrCast(str_dst);
    lp.* = total;
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetUniversalNameW(local: ?[*:0]const u16, info_level: u32, buf: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) u32 {
    const l = local orelse return net.ERROR_INVALID_PARAMETER;
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    if (info_level != 1 and info_level != 2) return net.ERROR_INVALID_LEVEL;
    var la: [256]u8 = @splat(0);
    const ll = net.utf16ToAsciiBuf(l[0..net.lenW(l)], &la);
    if (ll < 2 or la[1] != ':') return net.ERROR_NOT_CONNECTED;
    var remote: [256]u8 = @splat(0);
    const rn = net.wnetGetConnection(la[0..2], &remote) orelse return net.ERROR_NOT_CONNECTED;
    const chars = rn + ll - 2;
    const total: u32 = @intCast(@sizeOf(UniversalNameInfoW) + (chars + 1) * 2);
    if (buf == null or lp.* < total) {
        lp.* = total;
        return net.ERROR_MORE_DATA;
    }
    const hdr: *UniversalNameInfoW = @ptrCast(@alignCast(buf.?));
    const wdst: [*]u16 = @ptrCast(@alignCast(buf.? + @sizeOf(UniversalNameInfoW)));
    for (0..rn) |i| wdst[i] = remote[i];
    for (2..ll) |i| wdst[rn + i - 2] = la[i];
    wdst[chars] = 0;
    hdr.lpUniversalName = @ptrCast(wdst);
    lp.* = total;
    return net.ERROR_SUCCESS;
}

pub export fn WNetOpenEnumA(_: u32, _: u32, _: u32, _: ?*const NetResourceA, handle_out: ?*usize) callconv(win_cc) u32 {
    const out = handle_out orelse return net.ERROR_INVALID_PARAMETER;
    out.* = 0x4D01;
    return net.ERROR_SUCCESS;
}

pub export fn WNetOpenEnumW(_: u32, _: u32, _: u32, _: ?*const NetResourceW, handle_out: ?*usize) callconv(win_cc) u32 {
    const out = handle_out orelse return net.ERROR_INVALID_PARAMETER;
    out.* = 0x4D02;
    return net.ERROR_SUCCESS;
}

pub export fn WNetEnumResourceA(_: usize, count: ?*u32, _: ?*anyopaque, _: ?*u32) callconv(win_cc) u32 {
    if (count) |c| c.* = 0;
    return net.ERROR_NO_MORE_ITEMS;
}

pub export fn WNetEnumResourceW(_: usize, count: ?*u32, _: ?*anyopaque, _: ?*u32) callconv(win_cc) u32 {
    if (count) |c| c.* = 0;
    return net.ERROR_NO_MORE_ITEMS;
}

pub export fn WNetCloseEnum(h: usize) callconv(win_cc) u32 {
    return if (h != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}

pub export fn WNetGetLastErrorA(err_out: ?*u32, desc: ?[*]u8, dlen: u32, name: ?[*]u8, nlen: u32) callconv(win_cc) u32 {
    if (err_out) |e| e.* = 0;
    if (desc != null and dlen > 0) desc.?[0] = 0;
    if (name != null and nlen > 0) name.?[0] = 0;
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetLastErrorW(err_out: ?*u32, desc: ?[*]u16, dlen: u32, name: ?[*]u16, nlen: u32) callconv(win_cc) u32 {
    if (err_out) |e| e.* = 0;
    if (desc != null and dlen > 0) desc.?[0] = 0;
    if (name != null and nlen > 0) name.?[0] = 0;
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetProviderNameA(_: u32, out: ?[*]u8, len_ptr: ?*u32) callconv(win_cc) u32 {
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    const p = "Vodka Network";
    if (out == null or lp.* <= p.len) {
        lp.* = @intCast(p.len + 1);
        return net.ERROR_MORE_DATA;
    }
    _ = net.copyAsciiToBuf(p, out.?[0..lp.*]);
    lp.* = @intCast(p.len);
    return net.ERROR_SUCCESS;
}

pub export fn WNetGetProviderNameW(_: u32, out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) u32 {
    const lp = len_ptr orelse return net.ERROR_INVALID_PARAMETER;
    const p = "Vodka Network";
    if (out == null or lp.* <= p.len) {
        lp.* = @intCast(p.len + 1);
        return net.ERROR_MORE_DATA;
    }
    _ = net.asciiToUtf16Buf(p, out.?[0..lp.*]);
    lp.* = @intCast(p.len);
    return net.ERROR_SUCCESS;
}
