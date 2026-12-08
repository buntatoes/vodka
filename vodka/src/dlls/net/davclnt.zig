// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch davclnt.dll (WebDAV Client API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

var g_dav_cb_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return net.S_OK;
}

pub export fn DavRegisterAuthCallback(_: ?*const anyopaque, _: u32) callconv(win_cc) u32 {
    return g_dav_cb_id.fetchAdd(1, .monotonic);
}

pub export fn DavUnregisterAuthCallback(_: u32) callconv(win_cc) void {}

pub export fn DavGetHTTPFromUNCPath(unc: ?[*:0]const u16, http_out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) u32 {
    if (unc == null or len_ptr == null) return net.ERROR_INVALID_PARAMETER;
    if (http_out != null and len_ptr.?.* > 0) http_out.?[0] = 0;
    len_ptr.?.* = 0;
    return net.ERROR_NOT_SUPPORTED;
}

pub export fn DavGetUNCFromHTTPPath(http: ?[*:0]const u16, unc_out: ?[*]u16, len_ptr: ?*u32) callconv(win_cc) u32 {
    if (http == null or len_ptr == null) return net.ERROR_INVALID_PARAMETER;
    if (unc_out != null and len_ptr.?.* > 0) unc_out.?[0] = 0;
    len_ptr.?.* = 0;
    return net.ERROR_NOT_SUPPORTED;
}
