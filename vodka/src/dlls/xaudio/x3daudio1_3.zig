// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch x3daudio1_3.dll — X3DAudio 1.3 3D Spatial Audio math runtime.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("xaudio_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const X3DAUDIO_MINOR: u32 = 3;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

comptime {
    core.exportX3DAudio(X3DAUDIO_MINOR);
}

test "x3daudio1_3.dll spatial calculate" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    var h: core.X3DAUDIO_HANDLE = @splat(0);
    try std.testing.expectEqual(core.S_OK, core.x3daudioInitializeImpl(core.SPEAKER_STEREO, core.X3DAUDIO_SPEED_OF_SOUND, &h));
    const listener = core.X3DAUDIO_LISTENER{
        .OrientFront = .{ .x = 0, .y = 0, .z = 1 },
        .OrientTop = .{ .x = 0, .y = 1, .z = 0 },
        .Position = .{ .x = 0, .y = 0, .z = 0 },
        .Velocity = .{ .x = 0, .y = 0, .z = 0 },
        .pCone = null,
    };
    const emitter = core.X3DAUDIO_EMITTER{
        .pCone = null,
        .OrientFront = .{ .x = 0, .y = 0, .z = -1 },
        .OrientTop = .{ .x = 0, .y = 1, .z = 0 },
        .Position = .{ .x = 5, .y = 0, .z = 0 },
        .Velocity = .{ .x = 0, .y = 0, .z = 0 },
        .InnerRadius = 0,
        .InnerRadiusAngle = 0,
        .ChannelCount = 1,
        .ChannelRadius = 0,
        .pChannelAzimuths = null,
        .pVolumeCurve = null,
        .pLFECurve = null,
        .pLPFDirectCurve = null,
        .pLPFReverbCurve = null,
        .pReverbCurve = null,
        .CurveDistanceScaler = 5.0,
        .DopplerScaler = 1.0,
    };
    var mat = [2]f32{ 0, 0 };
    var dsp = std.mem.zeroes(core.X3DAUDIO_DSP_SETTINGS);
    dsp.pMatrixCoefficients = &mat;
    dsp.SrcChannelCount = 1;
    dsp.DstChannelCount = 2;
    core.x3daudioCalculateImpl(&h, &listener, &emitter, core.X3DAUDIO_CALCULATE_MATRIX, &dsp);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), mat[0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), mat[1], 1e-4);
}
