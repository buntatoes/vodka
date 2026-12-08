// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch d3dx10_34.dll — Direct3D 10 Extensions runtime (SDK version 34).
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("d3dx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const D3DX10_VERSION: u32 = 34;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

comptime {
    core.exportD3dx10(D3DX10_VERSION);
}

test "d3dx10_34.dll version check and shader compile" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    try std.testing.expectEqual(core.S_OK, core.checkD3dx10VersionImpl(D3DX10_VERSION, 29, D3DX10_VERSION));
    try std.testing.expectEqual(core.E_FAIL, core.checkD3dx10VersionImpl(D3DX10_VERSION, 29, D3DX10_VERSION + 1));

    const src = "float4 main() : SV_Target { return float4(1,1,1,1); }";
    var blob_raw: ?*anyopaque = null;
    var hr_out: i32 = -1;
    try std.testing.expectEqual(core.S_OK, core.d3dx10CompileFromMemory(src.ptr, src.len, null, null, null, "main", "ps_4_0", 0, 0, null, &blob_raw, null, &hr_out));
    try std.testing.expectEqual(core.S_OK, hr_out);
    const blob: *core.D3DXBufferObj = @ptrCast(@alignCast(blob_raw.?));
    _ = blob.lpVtbl.Release(blob_raw.?);
}
