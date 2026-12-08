// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch httpapi.dll (Windows HTTP Server API / HTTP.sys).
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

pub export fn HttpInitialize(_: u32, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return net.httpApiInitialize();
}

pub export fn HttpTerminate(_: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return net.httpApiTerminate();
}

pub export fn HttpCreateHttpHandle(handle_out: ?*usize, _: u32) callconv(win_cc) u32 {
    return net.httpApiCreateRequestQueue(handle_out);
}

pub export fn HttpCreateServerSession(_: u32, id_out: ?*u64, _: u32) callconv(win_cc) u32 {
    return net.httpApiCreateServerSession(id_out);
}

pub export fn HttpCloseServerSession(id: u64) callconv(win_cc) u32 {
    return net.httpApiCloseServerSession(id);
}

pub export fn HttpSetServerSessionProperty(_: u64, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn HttpCreateUrlGroup(session_id: u64, group_out: ?*u64, _: u32) callconv(win_cc) u32 {
    return net.httpApiCreateUrlGroup(session_id, group_out);
}

pub export fn HttpCloseUrlGroup(group_id: u64) callconv(win_cc) u32 {
    return net.httpApiCloseUrlGroup(group_id);
}

pub export fn HttpAddUrlToUrlGroup(group_id: u64, url: ?[*:0]const u16, _: u64, _: u32) callconv(win_cc) u32 {
    return net.httpApiAddUrlToGroup(group_id, url);
}

pub export fn HttpRemoveUrlFromUrlGroup(group_id: u64, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return net.httpApiRemoveUrlFromGroup(group_id);
}

pub export fn HttpSetUrlGroupProperty(_: u64, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn HttpCreateRequestQueue(_: u32, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, handle_out: ?*usize) callconv(win_cc) u32 {
    return net.httpApiCreateRequestQueue(handle_out);
}

pub export fn HttpCloseRequestQueue(handle: usize) callconv(win_cc) u32 {
    return net.httpApiCloseRequestQueue(handle);
}

pub export fn HttpSetRequestQueueProperty(_: usize, _: u32, _: ?*const anyopaque, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn HttpAddUrl(_: usize, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn HttpRemoveUrl(_: usize, _: ?[*:0]const u16) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn HttpReceiveHttpRequest(_: usize, _: u64, _: u32, _: ?*anyopaque, _: u32, bytes: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (bytes) |b| b.* = 0;
    return net.ERROR_IO_PENDING;
}

pub export fn HttpReceiveRequestEntityBody(_: usize, _: u64, _: u32, _: ?*anyopaque, _: u32, bytes: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (bytes) |b| b.* = 0;
    return net.ERROR_NO_DATA;
}

pub export fn HttpSendHttpResponse(_: usize, _: u64, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, sent: ?*u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) u32 {
    if (sent) |s| s.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn HttpSendResponseEntityBody(_: usize, _: u64, _: u32, _: u16, _: ?*const anyopaque, sent: ?*u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) u32 {
    if (sent) |s| s.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn HttpQueryServiceConfiguration(_: usize, _: u32, _: ?*const anyopaque, _: u32, _: ?*anyopaque, _: u32, ret_len: ?*u32, _: ?*anyopaque) callconv(win_cc) u32 {
    if (ret_len) |r| r.* = 0;
    return net.ERROR_FILE_NOT_FOUND;
}

pub export fn HttpSetServiceConfiguration(_: usize, _: u32, _: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}

pub export fn HttpDeleteServiceConfiguration(_: usize, _: u32, _: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return net.ERROR_SUCCESS;
}
