// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE fltlib.dll (x86_64, i386, aarch64).
// From-scratch File System Filter Manager user-mode communication API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn FilterConnectCommunicationPort(
    port_name: ?[*:0]const u16,
    _: u32,
    _: ?*const anyopaque,
    _: u16,
    _: ?*anyopaque,
    out_port: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return sc.fltConnectPort(port_name, out_port);
}

pub export fn FilterSendMessage(
    port: ?*anyopaque,
    in_buf: ?*const anyopaque,
    in_len: u32,
    out_buf: ?*anyopaque,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    return sc.fltSendMessage(port, in_buf, in_len, out_buf, out_len, bytes_returned);
}

pub export fn FilterGetMessage(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return sc.E_NOTIMPL;
}

pub export fn FilterReplyMessage(_: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn FilterLoad(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn FilterUnload(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn FilterCreate(name: ?[*:0]const u16, out_filter: ?*?*anyopaque) callconv(win_cc) i32 {
    return sc.fltConnectPort(name, out_filter);
}

pub export fn FilterClose(handle: ?*anyopaque) callconv(win_cc) i32 {
    return sc.fltClose(handle);
}

pub export fn FilterFindFirst(_: u32, _: ?*anyopaque, _: u32, bytes_returned: ?*u32, out_find: ?*?*anyopaque) callconv(win_cc) i32 {
    if (bytes_returned) |b| b.* = 0;
    if (out_find) |f| f.* = @ptrFromInt(std.math.maxInt(usize));
    return @bitCast(@as(u32, 0x80070103)); // HRESULT_FROM_WIN32(ERROR_NO_MORE_ITEMS)
}

pub export fn FilterFindNext(_: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, bytes_returned: ?*u32) callconv(win_cc) i32 {
    if (bytes_returned) |b| b.* = 0;
    return @bitCast(@as(u32, 0x80070103));
}

pub export fn FilterFindClose(_: ?*anyopaque) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn FilterGetDosName(_: ?[*:0]const u16, dst: ?[*]u16, cch: u32) callconv(win_cc) i32 {
    const out = dst orelse return sc.E_INVALIDARG;
    if (cch < 3) return @bitCast(@as(u32, 0x8007007A));
    _ = sc.copyAsciiToUtf16Z(out[0..cch], "C:");
    return sc.S_OK;
}

pub export fn FilterAttach(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?[*]u16) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn FilterDetach(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return sc.S_OK;
}

test "fltlib FilterConnectCommunicationPort and FilterSendMessage" {
    var port_name: [32]u16 = undefined;
    _ = sc.copyAsciiToUtf16Z(&port_name, "\\VodkaFilterPort");
    var port: ?*anyopaque = null;
    try std.testing.expectEqual(sc.S_OK, FilterConnectCommunicationPort(@ptrCast(&port_name), 0, null, 0, null, &port));
    const msg = "PING";
    var resp: [8]u8 = @splat(0);
    var ret: u32 = 0;
    try std.testing.expectEqual(sc.S_OK, FilterSendMessage(port, msg.ptr, msg.len, &resp, resp.len, &ret));
    try std.testing.expectEqual(@as(u32, 4), ret);
    try std.testing.expectEqualStrings("PING", resp[0..4]);
    try std.testing.expectEqual(sc.S_OK, FilterClose(port));
}
