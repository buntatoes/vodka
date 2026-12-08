// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wevtapi.dll (x86_64, i386, aarch64).
// From-scratch Windows Event Log (WevtAPI) session, channel & query engine.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn EvtOpenSession(_: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.session, null);
}

pub export fn EvtClose(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.evtCloseHandle(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn EvtQuery(_: ?*anyopaque, path: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.query, path);
}

pub export fn EvtNext(result_set: ?*anyopaque, _: u32, _: ?[*]?*anyopaque, _: u32, _: u32, out_returned: ?*u32) callconv(win_cc) DllBool {
    if (out_returned) |r| r.* = 0;
    if (!sc.evtIsValidHandle(result_set)) return sc.dllFalse();
    return sc.dllFalse();
}

pub export fn EvtCreateBookmark(xml: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.bookmark, xml);
}

pub export fn EvtUpdateBookmark(bookmark: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.evtIsValidHandle(bookmark)) sc.dllTrue() else sc.dllFalse();
}

pub export fn EvtCreateRenderContext(_: u32, _: ?[*]const ?[*:0]const u16, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.render_ctx, null);
}

pub export fn EvtRender(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, _: ?*anyopaque, used: ?*u32, prop_count: ?*u32) callconv(win_cc) DllBool {
    if (used) |u| u.* = 0;
    if (prop_count) |c| c.* = 0;
    return sc.dllTrue();
}

pub export fn EvtOpenChannelEnum(_: ?*anyopaque, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.channel_enum, null);
}

pub export fn EvtNextChannelPath(enum_h: ?*anyopaque, buf_len: u32, buf: ?[*]u16, used_out: ?*u32) callconv(win_cc) DllBool {
    return if (sc.evtNextChannelPath(enum_h, buf_len, buf, used_out)) sc.dllTrue() else sc.dllFalse();
}

pub export fn EvtOpenChannelConfig(_: ?*anyopaque, path: ?[*:0]const u16, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.channel_config, path);
}

pub export fn EvtGetChannelConfigProperty(
    config: ?*anyopaque,
    _: u32,
    _: u32,
    buf_size: u32,
    buf: ?*anyopaque,
    used_out: ?*u32,
) callconv(win_cc) DllBool {
    if (!sc.evtIsValidHandle(config)) return sc.dllFalse();
    if (used_out) |u| u.* = 16;
    if (buf == null or buf_size < 16) return sc.dllFalse();
    const bytes: [*]u8 = @ptrCast(buf.?);
    @memset(bytes[0..16], 0);
    return sc.dllTrue();
}

pub export fn EvtSetChannelConfigProperty(config: ?*anyopaque, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) DllBool {
    return if (sc.evtIsValidHandle(config)) sc.dllTrue() else sc.dllFalse();
}

pub export fn EvtSaveChannelConfig(config: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return if (sc.evtIsValidHandle(config)) sc.dllTrue() else sc.dllFalse();
}

pub export fn EvtOpenLog(_: ?*anyopaque, path: ?[*:0]const u16, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.log, path);
}

pub export fn EvtGetLogInfo(log_h: ?*anyopaque, _: u32, buf_size: u32, buf: ?*anyopaque, used_out: ?*u32) callconv(win_cc) DllBool {
    if (!sc.evtIsValidHandle(log_h)) return sc.dllFalse();
    if (used_out) |u| u.* = 16;
    if (buf == null or buf_size < 16) return sc.dllFalse();
    const bytes: [*]u8 = @ptrCast(buf.?);
    @memset(bytes[0..16], 0);
    return sc.dllTrue();
}

pub export fn EvtExportLog(_: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn EvtClearLog(_: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn EvtSubscribe(_: ?*anyopaque, _: ?*anyopaque, path: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.subscription, path);
}

pub export fn EvtCancel(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.evtIsValidHandle(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn EvtSeek(result_set: ?*anyopaque, _: i64, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) DllBool {
    return if (sc.evtIsValidHandle(result_set)) sc.dllTrue() else sc.dllFalse();
}

pub export fn EvtOpenPublisherEnum(_: ?*anyopaque, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.publisher_enum, null);
}

pub export fn EvtNextPublisherId(_: ?*anyopaque, _: u32, _: ?[*]u16, used_out: ?*u32) callconv(win_cc) DllBool {
    if (used_out) |u| u.* = 0;
    return sc.dllFalse();
}

pub export fn EvtOpenPublisherMetadata(_: ?*anyopaque, id: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.evtAllocHandle(.publisher_meta, id);
}

pub export fn EvtFormatMessage(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, _: ?*anyopaque, _: u32, _: u32, _: ?[*]u16, used_out: ?*u32) callconv(win_cc) DllBool {
    if (used_out) |u| u.* = 0;
    return sc.dllFalse();
}

pub export fn EvtGetExtendedStatus(_: u32, _: ?[*]u16, used_out: ?*u32) callconv(win_cc) DllBool {
    if (used_out) |u| u.* = 0;
    return sc.dllTrue();
}

test "wevtapi session, query and channel enumeration" {
    const sess = EvtOpenSession(1, null, 0, 0).?;
    const q = EvtQuery(sess, null, null, 0).?;
    var ret: u32 = 99;
    try std.testing.expectEqual(sc.dllFalse(), EvtNext(q, 1, null, 0, 0, &ret));
    try std.testing.expectEqual(@as(u32, 0), ret);

    const cen = EvtOpenChannelEnum(sess, 0).?;
    var cbuf: [64]u16 = undefined;
    var used: u32 = 0;
    try std.testing.expectEqual(sc.dllTrue(), EvtNextChannelPath(cen, 64, &cbuf, &used));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(cbuf[0 .. used - 1], "Application"));

    try std.testing.expectEqual(sc.dllTrue(), EvtClose(cen));
    try std.testing.expectEqual(sc.dllTrue(), EvtClose(q));
    try std.testing.expectEqual(sc.dllTrue(), EvtClose(sess));
}
