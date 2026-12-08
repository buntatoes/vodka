// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE xaudio2_9.dll (x86_64, i386, aarch64 Windows PE).
// Full from-scratch XAudio2 2.9 runtime including bundled X3DAudio and XAPOFX
// surfaces backed by xaudio/xaudio_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("xaudio/xaudio_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const XAUDIO2_MINOR_VERSION: u32 = 9;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetXAudioVersion() callconv(.c) u32 {
    return 29;
}

pub export fn XAudio2Create(pp_xa2: ?*?*anyopaque, flags: u32, processor: u32) callconv(win_cc) i32 {
    return core.xaudio2CreateImpl(XAUDIO2_MINOR_VERSION, pp_xa2, flags, processor);
}

pub export fn XAudio2CreateWithVersionInfo(pp_xa2: ?*?*anyopaque, flags: u32, processor: u32, _: u32) callconv(win_cc) i32 {
    return core.xaudio2CreateImpl(XAUDIO2_MINOR_VERSION, pp_xa2, flags, processor);
}

pub export fn CreateAudioVolumeMeter(pp_apo: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createAudioVolumeMeterImpl(pp_apo);
}

pub export fn CreateAudioReverb(pp_apo: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createAudioReverbImpl(pp_apo);
}

pub export fn X3DAudioInitialize(speaker_mask: u32, speed_of_sound: f32, p_instance: ?*core.X3DAUDIO_HANDLE) callconv(win_cc) i32 {
    return core.x3daudioInitializeImpl(speaker_mask, speed_of_sound, p_instance);
}

pub export fn X3DAudioCalculate(
    p_instance: ?*const core.X3DAUDIO_HANDLE,
    p_listener: ?*const core.X3DAUDIO_LISTENER,
    p_emitter: ?*const core.X3DAUDIO_EMITTER,
    flags: u32,
    p_dsp: ?*core.X3DAUDIO_DSP_SETTINGS,
) callconv(win_cc) void {
    core.x3daudioCalculateImpl(p_instance, p_listener, p_emitter, flags, p_dsp);
}

pub export fn CreateFX(clsid: ?*const core.GUID, pp_effect: ?*?*anyopaque, p_init: ?*const anyopaque, init_size: u32) callconv(.c) i32 {
    return core.createFxImpl(clsid, pp_effect, p_init, init_size);
}

pub export fn DllGetClassObject(clsid: ?*const core.GUID, riid: ?*const core.GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.dllGetClassObjectXAudio2Impl(XAUDIO2_MINOR_VERSION, clsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.dllCanUnloadNowImpl();
}

test "Vodka PE xaudio2_9 XAudio2Create" {
    var xa: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), XAudio2Create(&xa, 0, 1));
    try std.testing.expect(xa != null);
    const obj: *core.XAudio2Obj = @ptrCast(@alignCast(xa.?));
    const vtbl: *const core.IXAudio2Vtbl = @ptrCast(@alignCast(obj.lpVtbl));
    try std.testing.expectEqual(@as(u32, 0), vtbl.Release(xa.?));
}

test "Vodka PE xaudio2_9 full surface: voice mixing, X3DAudio, XAPOFX & VolumeMeter" {
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));
    try std.testing.expectEqual(@as(u32, 29), VodkaGetXAudioVersion());

    var xa_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, XAudio2CreateWithVersionInfo(&xa_raw, 0, 1, 10));
    const xa: *core.XAudio2Obj = @ptrCast(@alignCast(xa_raw.?));
    const vtbl: *const core.IXAudio2Vtbl = @ptrCast(@alignCast(xa.lpVtbl));

    var vm_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateAudioVolumeMeter(&vm_raw));
    const vm: *core.IXAPO = @ptrCast(@alignCast(vm_raw.?));

    var rev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateAudioReverb(&rev_raw));
    const rev: *core.IXAPO = @ptrCast(@alignCast(rev_raw.?));

    var fx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateFX(&core.CLSID_FXEQ, &fx_raw, null, 0));
    const fx: *core.IXAPO = @ptrCast(@alignCast(fx_raw.?));

    var h3d: core.X3DAUDIO_HANDLE = @splat(0);
    try std.testing.expectEqual(core.S_OK, X3DAudioInitialize(core.SPEAKER_STEREO, core.X3DAUDIO_SPEED_OF_SOUND, &h3d));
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
        .Position = .{ .x = -10, .y = 0, .z = 0 },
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
        .CurveDistanceScaler = 10.0,
        .DopplerScaler = 1.0,
    };
    var mat = [2]f32{ 0, 0 };
    var dsp = std.mem.zeroes(core.X3DAUDIO_DSP_SETTINGS);
    dsp.pMatrixCoefficients = &mat;
    dsp.SrcChannelCount = 1;
    dsp.DstChannelCount = 2;
    X3DAudioCalculate(&h3d, &listener, &emitter, core.X3DAUDIO_CALCULATE_MATRIX, &dsp);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), mat[0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), mat[1], 1e-4);

    _ = fx.lpVtbl.Release(fx_raw.?);
    _ = rev.lpVtbl.Release(rev_raw.?);
    _ = vm.lpVtbl.Release(vm_raw.?);
    try std.testing.expectEqual(@as(u32, 0), vtbl.Release(xa_raw.?));
}
