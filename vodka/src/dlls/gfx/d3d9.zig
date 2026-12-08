// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3d9.dll (x86_64, i386, aarch64).
// From-scratch Direct3D 9 / 9Ex, D3DPERF profiling markers, and shader validator.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

var g_perf_depth: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_perf_options: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_debug_muted: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

// IDirect3DShaderValidator9 COM vtable
const IDirect3DShaderValidator9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Begin: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    Instruction: *const fn (*anyopaque, ?[*:0]const u8, u32, ?*const u32, u32) callconv(win_cc) i32,
    End: *const fn (*anyopaque) callconv(win_cc) i32,
};

fn svBegin(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return gfx.S_OK;
}
fn svInst(_: *anyopaque, _: ?[*:0]const u8, _: u32, _: ?*const u32, _: u32) callconv(win_cc) i32 {
    return gfx.S_OK;
}
fn svEnd(_: *anyopaque) callconv(win_cc) i32 {
    return gfx.S_OK;
}

const g_sv_vtbl = IDirect3DShaderValidator9Vtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .Begin = svBegin,
    .Instruction = svInst,
    .End = svEnd,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn Direct3DCreate9(sdk_version: u32) callconv(win_cc) ?*anyopaque {
    return gfx.createD3D9Object(sdk_version, false);
}

pub export fn Direct3DCreate9Ex(sdk_version: u32, pp_d3d9ex: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_d3d9ex orelse return gfx.D3DERR_INVALIDCALL;
    const obj = gfx.createD3D9Object(sdk_version, true) orelse return gfx.E_OUTOFMEMORY;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn D3DPERF_BeginEvent(_: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return @intCast(g_perf_depth.fetchAdd(1, .acq_rel));
}

pub export fn D3DPERF_EndEvent() callconv(win_cc) i32 {
    const cur = g_perf_depth.load(.acquire);
    if (cur == 0) return 0;
    return @intCast(g_perf_depth.fetchSub(1, .acq_rel) - 1);
}

pub export fn D3DPERF_GetStatus() callconv(win_cc) u32 {
    return 0;
}

pub export fn D3DPERF_QueryRepeatFrame() callconv(win_cc) i32 {
    return 0;
}

pub export fn D3DPERF_SetMarker(_: u32, _: ?[*:0]const u16) callconv(win_cc) void {}

pub export fn D3DPERF_SetOptions(options: u32) callconv(win_cc) void {
    g_perf_options.store(options, .release);
}

pub export fn D3DPERF_SetRegion(_: u32, _: ?[*:0]const u16) callconv(win_cc) void {}

pub export fn DebugSetMute(mute: i32) callconv(win_cc) void {
    g_debug_muted.store(if (mute != 0) 1 else 0, .release);
}

pub export fn Direct3DShaderValidatorCreate9() callconv(win_cc) ?*anyopaque {
    return gfx.allocComObject(.d3d9_resource, &g_sv_vtbl);
}

test "Vodka PE d3d9 Direct3DCreate9Ex, device creation, D3DPERF, and shader validator" {
    var d3d9ex: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, Direct3DCreate9Ex(32, &d3d9ex));
    defer _ = gfx.comRelease(d3d9ex.?);

    const vtbl: *const gfx.IDirect3D9ExVtbl = @ptrCast(@alignCast(gfx.headerFromPtr(d3d9ex.?).lpVtbl));
    try std.testing.expectEqual(@as(u32, 1), vtbl.GetAdapterCount(d3d9ex.?));

    var dev: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, vtbl.CreateDeviceEx(d3d9ex.?, 0, 1, 0, 0x40, null, null, &dev));
    defer _ = gfx.comRelease(dev.?);
    const dvtbl: *const gfx.IDirect3DDevice9ExVtbl = @ptrCast(@alignCast(gfx.headerFromPtr(dev.?).lpVtbl));
    try std.testing.expectEqual(gfx.S_OK, dvtbl.SetRenderState(dev.?, 7, 1));
    var rs: u32 = 0;
    try std.testing.expectEqual(gfx.S_OK, dvtbl.GetRenderState(dev.?, 7, &rs));
    try std.testing.expectEqual(@as(u32, 1), rs);

    try std.testing.expectEqual(@as(i32, 0), D3DPERF_BeginEvent(0xFF00FF00, null));
    try std.testing.expectEqual(@as(i32, 0), D3DPERF_EndEvent());

    const val = Direct3DShaderValidatorCreate9();
    try std.testing.expect(val != null);
    _ = gfx.comRelease(val.?);
}
