// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch d3dx11_43.dll — Direct3D 11 Extensions runtime (SDK version 43).
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("d3dx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const D3DX11_VERSION: u32 = 43;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

comptime {
    core.exportD3dx11(D3DX11_VERSION);
}

test "d3dx11_43.dll version check and texture creation" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    try std.testing.expectEqual(core.S_OK, core.checkD3dx11VersionImpl(D3DX11_VERSION, 7, D3DX11_VERSION));
    try std.testing.expectEqual(core.E_FAIL, core.checkD3dx11VersionImpl(D3DX11_VERSION, 7, D3DX11_VERSION + 1));

    var png: [33]u8 = @splat(0);
    @memcpy(png[0..8], &[_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A });
    std.mem.writeInt(u32, png[8..12], 13, .big);
    @memcpy(png[12..16], "IHDR");
    std.mem.writeInt(u32, png[16..20], 64, .big);
    std.mem.writeInt(u32, png[20..24], 64, .big);
    png[24] = 8;
    png[25] = 6;
    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.d3dx11CreateTextureFromMemory(null, &png, png.len, null, null, &tex_raw, null));
    const tex: *core.D3DTextureObj = @ptrCast(@alignCast(tex_raw.?));
    try std.testing.expectEqual(@as(u32, 64), tex.info.Width);
    _ = tex.lpVtbl.Release(tex_raw.?);
}
