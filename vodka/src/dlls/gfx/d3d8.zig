// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3d8.dll (x86_64, i386, aarch64).
// From-scratch Direct3D 8 interface creation and SM1.x vertex/pixel shader validation.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

var g_muted: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn Direct3DCreate8(sdk_version: u32) callconv(win_cc) ?*anyopaque {
    return gfx.createD3D8Object(sdk_version);
}

pub export fn ValidatePixelShader(
    shader: ?[*]const u32,
    _: ?*const anyopaque,
    _: i32,
    _: ?*?[*:0]u8,
) callconv(win_cc) i32 {
    const tokens = shader orelse return gfx.E_INVALIDARG;
    // Direct3D 8 pixel shader version token has 0xFFFF in upper 16 bits
    if ((tokens[0] & 0xFFFF0000) != 0xFFFF0000) return gfx.E_FAIL;
    return gfx.S_OK;
}

pub export fn ValidateVertexShader(
    shader: ?[*]const u32,
    _: ?*const u32,
    _: ?*const anyopaque,
    _: i32,
    _: ?*?[*:0]u8,
) callconv(win_cc) i32 {
    const tokens = shader orelse return gfx.E_INVALIDARG;
    // Direct3D 8 vertex shader version token has 0xFFFE in upper 16 bits
    if ((tokens[0] & 0xFFFF0000) != 0xFFFE0000) return gfx.E_FAIL;
    return gfx.S_OK;
}

pub export fn DebugSetMute(mute: i32) callconv(win_cc) void {
    g_muted.store(if (mute != 0) 1 else 0, .release);
}

test "Vodka PE d3d8 Direct3DCreate8 and shader token validation" {
    const d3d8 = Direct3DCreate8(220);
    try std.testing.expect(d3d8 != null);
    defer _ = gfx.comRelease(d3d8.?);

    const vtbl: *const gfx.IDirect3D8Vtbl = @ptrCast(@alignCast(gfx.headerFromPtr(d3d8.?).lpVtbl));
    try std.testing.expectEqual(@as(u32, 1), vtbl.GetAdapterCount(d3d8.?));

    const vs_toks = [_]u32{ 0xFFFE0101, 0x0000FFFF };
    const ps_toks = [_]u32{ 0xFFFF0104, 0x0000FFFF };
    try std.testing.expectEqual(gfx.S_OK, ValidateVertexShader(&vs_toks, null, null, 0, null));
    try std.testing.expectEqual(gfx.S_OK, ValidatePixelShader(&ps_toks, null, 0, null));
    try std.testing.expectEqual(gfx.E_FAIL, ValidatePixelShader(&vs_toks, null, 0, null));
}
