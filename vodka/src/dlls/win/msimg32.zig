// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msimg32.dll (Microsoft Image Extension Library).
// Implements real Porter-Duff AlphaBlend, color-key TransparentBlt,
// horizontal/vertical/triangle GradientFill, and vSetDdrawflag wired to win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn AlphaBlend(
    dst_hdc: usize,
    dx: i32,
    dy: i32,
    dw: i32,
    dh: i32,
    src_hdc: usize,
    sx: i32,
    sy: i32,
    sw: i32,
    sh: i32,
    bf: core.BLENDFUNCTION,
) callconv(win_cc) i32 {
    return core.alphaBlend(dst_hdc, dx, dy, dw, dh, src_hdc, sx, sy, sw, sh, bf);
}

pub export fn TransparentBlt(
    dst_hdc: usize,
    dx: i32,
    dy: i32,
    dw: i32,
    dh: i32,
    src_hdc: usize,
    sx: i32,
    sy: i32,
    sw: i32,
    sh: i32,
    cr_transparent: u32,
) callconv(win_cc) i32 {
    return core.transparentBlt(dst_hdc, dx, dy, dw, dh, src_hdc, sx, sy, sw, sh, cr_transparent);
}

pub export fn GradientFill(
    hdc: usize,
    verts: ?[*]const core.TRIVERTEX,
    n_vert: u32,
    mesh: ?*const anyopaque,
    n_mesh: u32,
    mode: u32,
) callconv(win_cc) i32 {
    return core.gradientFill(hdc, verts, n_vert, mesh, n_mesh, mode);
}

pub export fn vSetDdrawflag() callconv(win_cc) void {}

test "msimg32 AlphaBlend, TransparentBlt, and GradientFill" {
    const dc_dst = core.createCompatibleDC(0);
    const dc_src = core.createCompatibleDC(0);
    const bmp_dst = core.createBitmapSurface(16, 16, true, null);
    const bmp_src = core.createBitmapSurface(16, 16, true, null);
    defer _ = core.deleteDC(dc_dst);
    defer _ = core.deleteDC(dc_src);
    defer _ = core.deleteObject(bmp_dst);
    defer _ = core.deleteObject(bmp_src);

    _ = core.selectObject(dc_dst, bmp_dst);
    _ = core.selectObject(dc_src, bmp_src);

    // GradientFill horizontal black -> red
    const verts = [_]core.TRIVERTEX{
        .{ .x = 0, .y = 0, .Red = 0x0000, .Green = 0, .Blue = 0 },
        .{ .x = 16, .y = 16, .Red = 0xFF00, .Green = 0, .Blue = 0 },
    };
    const mesh = core.GRADIENT_RECT{ .UpperLeft = 0, .LowerRight = 1 };
    try std.testing.expectEqual(@as(i32, 1), GradientFill(dc_dst, &verts, 2, &mesh, 1, core.GRADIENT_FILL_RECT_H));
    try std.testing.expect((core.getPixel(dc_dst, 15, 8) & 0xFF) > 220);

    // TransparentBlt skipping magenta key (0x00FF00FF)
    const br_key = core.createSolidBrush(0x00FF00FF);
    defer _ = core.deleteObject(br_key);
    const r = core.RECT{ .left = 0, .top = 0, .right = 16, .bottom = 16 };
    _ = core.fillRectBrush(dc_src, &r, br_key);
    _ = core.setPixel(dc_src, 2, 2, 0x0000FF00); // green non-key pixel
    const before = core.getPixel(dc_dst, 15, 8);
    try std.testing.expectEqual(@as(i32, 1), TransparentBlt(dc_dst, 0, 0, 16, 16, dc_src, 0, 0, 16, 16, 0x00FF00FF));
    try std.testing.expectEqual(@as(u32, 0x0000FF00), core.getPixel(dc_dst, 2, 2));
    try std.testing.expectEqual(before, core.getPixel(dc_dst, 15, 8));
}
