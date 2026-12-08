// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch webservices.dll (Windows Web Services API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

var g_ws_obj_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

fn allocWsHandle(out: ?*usize) i32 {
    const p = out orelse return net.E_INVALIDARG;
    p.* = 0x8000 + g_ws_obj_id.fetchAdd(1, .monotonic);
    return net.S_OK;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn WsCreateError(_: ?*const anyopaque, _: u32, out: ?*usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsFreeError(_: usize) callconv(win_cc) void {}
pub export fn WsResetError(_: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsCreateHeap(_: usize, _: usize, _: ?*const anyopaque, _: u32, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsFreeHeap(_: usize) callconv(win_cc) void {}
pub export fn WsResetHeap(_: usize, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsAlloc(_: usize, size: usize, ptr_out: ?*?*anyopaque, _: usize) callconv(win_cc) i32 {
    return if (net.netApiBufferAllocate(@truncate(size), ptr_out) == net.ERROR_SUCCESS) net.S_OK else net.E_OUTOFMEMORY;
}
pub export fn WsCreateChannel(_: u32, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsOpenChannel(_: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsCloseChannel(_: usize, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsAbortChannel(_: usize, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsFreeChannel(_: usize) callconv(win_cc) void {}
pub export fn WsCreateListener(_: u32, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsOpenListener(_: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsCloseListener(_: usize, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsFreeListener(_: usize) callconv(win_cc) void {}
pub export fn WsCreateMessage(_: u32, _: u32, _: ?*const anyopaque, _: u32, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsFreeMessage(_: usize) callconv(win_cc) void {}
pub export fn WsResetMessage(_: usize, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsCreateReader(_: ?*const anyopaque, _: u32, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsFreeReader(_: usize) callconv(win_cc) void {}
pub export fn WsCreateWriter(_: ?*const anyopaque, _: u32, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsFreeWriter(_: usize) callconv(win_cc) void {}
pub export fn WsCreateServiceProxy(_: u32, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
pub export fn WsOpenServiceProxy(_: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsCloseServiceProxy(_: usize, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsAbortServiceProxy(_: usize, _: usize) callconv(win_cc) i32 {
    return net.S_OK;
}
pub export fn WsFreeServiceProxy(_: usize) callconv(win_cc) void {}
pub export fn WsCreateXmlBuffer(_: usize, _: ?*const anyopaque, _: u32, out: ?*usize, _: usize) callconv(win_cc) i32 {
    return allocWsHandle(out);
}
