// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch d3dx9_26.dll — Direct3D 9 Extensions runtime (SDK version 26).
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("d3dx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const D3DX9_VERSION: u32 = 26;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

comptime {
    core.exportD3dx9(D3DX9_VERSION);
}

test "d3dx9_26.dll version check and core math" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    try std.testing.expectEqual(core.dllTrue(), core.checkD3dx9VersionImpl(D3DX9_VERSION, 32, D3DX9_VERSION));
    try std.testing.expectEqual(core.dllFalse(), core.checkD3dx9VersionImpl(D3DX9_VERSION, 32, D3DX9_VERSION + 1));

    var id: core.D3DXMATRIX = undefined;
    _ = core.d3dxMatrixIdentity(&id);
    try std.testing.expectEqual(core.dllTrue(), core.d3dxMatrixIsIdentity(&id));
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), core.d3dxMatrixDeterminant(&id), 1e-6);
}
