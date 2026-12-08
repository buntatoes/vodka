// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch fwpuclnt.dll (Windows Filtering Platform User-Mode API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

var g_fwpm_next_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn FwpmEngineOpen0(_: ?[*:0]const u16, _: u32, _: ?*anyopaque, _: ?*const anyopaque, engine_out: ?*usize) callconv(win_cc) u32 {
    const out = engine_out orelse return net.ERROR_INVALID_PARAMETER;
    out.* = 0xF100 + g_fwpm_next_id.fetchAdd(1, .monotonic);
    return net.ERROR_SUCCESS;
}

pub export fn FwpmEngineClose0(engine: usize) callconv(win_cc) u32 {
    return if (engine != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}

pub export fn FwpmFilterAdd0(engine: usize, _: ?*const anyopaque, _: ?*anyopaque, id_out: ?*u64) callconv(win_cc) u32 {
    if (engine == 0) return net.ERROR_INVALID_HANDLE;
    if (id_out) |p| p.* = g_fwpm_next_id.fetchAdd(1, .monotonic);
    return net.ERROR_SUCCESS;
}

pub export fn FwpmFilterCreateEnumHandle0(engine: usize, _: ?*const anyopaque, enum_out: ?*usize) callconv(win_cc) u32 {
    if (engine == 0) return net.ERROR_INVALID_HANDLE;
    const out = enum_out orelse return net.ERROR_INVALID_PARAMETER;
    out.* = 0xF200 + g_fwpm_next_id.fetchAdd(1, .monotonic);
    return net.ERROR_SUCCESS;
}

pub export fn FwpmFilterEnum0(engine: usize, enum_h: usize, _: u32, entries: ?*?*anyopaque, count_out: ?*u32) callconv(win_cc) u32 {
    if (engine == 0 or enum_h == 0) return net.ERROR_INVALID_HANDLE;
    if (entries) |e| e.* = null;
    if (count_out) |c| c.* = 0;
    return net.ERROR_SUCCESS;
}

pub export fn FwpmFilterDestroyEnumHandle0(engine: usize, enum_h: usize) callconv(win_cc) u32 {
    return if (engine != 0 and enum_h != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}

pub export fn FwpmSubLayerAdd0(engine: usize, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return if (engine != 0) net.ERROR_SUCCESS else net.ERROR_INVALID_HANDLE;
}

pub export fn FwpmSubLayerGetByKey0(engine: usize, _: ?*const net.Guid, out: ?*?*anyopaque) callconv(win_cc) u32 {
    if (engine == 0) return net.ERROR_INVALID_HANDLE;
    if (out) |p| p.* = null;
    return 0x80320002; // FWP_E_SUBLAYER_NOT_FOUND
}

pub export fn FwpmFreeMemory0(p: ?*?*anyopaque) callconv(win_cc) void {
    if (p) |pp| pp.* = null;
}
