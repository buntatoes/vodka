// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch websocket.dll (Windows WebSocket Protocol Component API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const WebSocketHttpHeader = extern struct {
    pcName: ?[*]const u8,
    ulNameLength: u32,
    pcValue: ?[*]const u8,
    ulValueLength: u32,
};

var g_ws_client_headers = [_]WebSocketHttpHeader{
    .{ .pcName = "Upgrade", .ulNameLength = 7, .pcValue = "websocket", .ulValueLength = 9 },
    .{ .pcName = "Connection", .ulNameLength = 10, .pcValue = "Upgrade", .ulValueLength = 7 },
    .{ .pcName = "Sec-WebSocket-Version", .ulNameLength = 21, .pcValue = "13", .ulValueLength = 2 },
    .{ .pcName = "Sec-WebSocket-Key", .ulNameLength = 17, .pcValue = "dGhlIHNhbXBsZSBub25jZQ==", .ulValueLength = 24 },
};

var g_ws_next_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn WebSocketCreateClientHandle(_: ?*const anyopaque, _: u32, handle_out: ?*usize) callconv(win_cc) i32 {
    const out = handle_out orelse return net.E_INVALIDARG;
    out.* = 0x5700 + g_ws_next_id.fetchAdd(1, .monotonic);
    return net.S_OK;
}

pub export fn WebSocketCreateServerHandle(_: ?*const anyopaque, _: u32, handle_out: ?*usize) callconv(win_cc) i32 {
    const out = handle_out orelse return net.E_INVALIDARG;
    out.* = 0x5800 + g_ws_next_id.fetchAdd(1, .monotonic);
    return net.S_OK;
}

pub export fn WebSocketBeginClientHandshake(
    handle: usize,
    _: ?[*]?[*:0]const u8,
    _: u32,
    _: ?[*]?[*:0]const u8,
    _: u32,
    _: ?*const WebSocketHttpHeader,
    _: u32,
    out_hdrs: ?*?[*]WebSocketHttpHeader,
    out_count: ?*u32,
) callconv(win_cc) i32 {
    if (handle == 0) return net.E_INVALIDARG;
    if (out_hdrs) |p| p.* = &g_ws_client_headers;
    if (out_count) |c| c.* = g_ws_client_headers.len;
    return net.S_OK;
}

pub export fn WebSocketEndClientHandshake(
    handle: usize,
    _: ?*const WebSocketHttpHeader,
    _: u32,
    _: ?*u32,
    _: ?*u32,
    _: ?*u32,
) callconv(win_cc) i32 {
    return if (handle != 0) net.S_OK else net.E_INVALIDARG;
}

pub export fn WebSocketBeginServerHandshake(
    handle: usize,
    _: ?[*:0]const u8,
    _: ?[*]?[*:0]const u8,
    _: u32,
    _: ?*const WebSocketHttpHeader,
    _: u32,
    out_hdrs: ?*?[*]WebSocketHttpHeader,
    out_count: ?*u32,
) callconv(win_cc) i32 {
    if (handle == 0) return net.E_INVALIDARG;
    if (out_hdrs) |p| p.* = &g_ws_client_headers;
    if (out_count) |c| c.* = 2;
    return net.S_OK;
}

pub export fn WebSocketEndServerHandshake(handle: usize) callconv(win_cc) i32 {
    return if (handle != 0) net.S_OK else net.E_INVALIDARG;
}

pub export fn WebSocketSend(handle: usize, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (handle != 0) net.S_OK else net.E_INVALIDARG;
}

pub export fn WebSocketReceive(handle: usize, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (handle != 0) net.S_OK else net.E_INVALIDARG;
}

pub export fn WebSocketGetAction(
    handle: usize,
    _: u32,
    _: ?*anyopaque,
    buf_count: ?*u32,
    action: ?*u32,
    _: ?*u32,
    _: ?*?*anyopaque,
    _: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (handle == 0) return net.E_INVALIDARG;
    if (buf_count) |c| c.* = 0;
    if (action) |a| a.* = 0; // WEB_SOCKET_NO_ACTION
    return net.S_OK;
}

pub export fn WebSocketCompleteAction(_: usize, _: ?*anyopaque, _: u32) callconv(win_cc) void {}

pub export fn WebSocketAbortHandle(_: usize) callconv(win_cc) void {}

pub export fn WebSocketDeleteHandle(_: usize) callconv(win_cc) void {}
