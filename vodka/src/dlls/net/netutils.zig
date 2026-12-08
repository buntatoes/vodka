// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch netutils.dll (Net Win32 API Helpers).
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

pub export fn NetApiBufferAllocate(byte_count: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferAllocate(byte_count, buf_out);
}

pub export fn NetapipBufferAllocate(byte_count: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferAllocate(byte_count, buf_out);
}

pub export fn NetApiBufferReallocate(old_buf: ?*anyopaque, new_size: u32, buf_out: ?*?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferReallocate(old_buf, new_size, buf_out);
}

pub export fn NetApiBufferFree(buf: ?*anyopaque) callconv(win_cc) u32 {
    return net.netApiBufferFree(buf);
}

pub export fn NetApiBufferSize(buf: ?*anyopaque, size_out: ?*u32) callconv(win_cc) u32 {
    return net.netApiBufferSize(buf, size_out);
}
