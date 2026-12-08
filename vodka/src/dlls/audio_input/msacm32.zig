// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msacm32.dll (x86_64, i386, aarch64).
// From-scratch Audio Compression Manager (ACM) with real G.711 mu-law/A-law,
// IMA-ADPCM, MS-ADPCM, GSM 06.10, and MPEG Layer III stream conversions.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn acmGetVersion() callconv(win_cc) u32 {
    return core.acmGetVersionImpl();
}

pub export fn acmMetrics(hao: usize, uMetric: u32, pMetric: ?*anyopaque) callconv(win_cc) u32 {
    return core.acmMetricsImpl(hao, uMetric, pMetric);
}

pub export fn acmFormatSuggest(had: usize, pwfxSrc: ?*const core.WaveFormatEx, pwfxDst: ?*core.WaveFormatEx, cbwfxDst: u32, fdwSuggest: u32) callconv(win_cc) u32 {
    return core.acmFormatSuggestImpl(had, pwfxSrc, pwfxDst, cbwfxDst, fdwSuggest);
}

pub export fn acmStreamOpen(
    phas: ?*usize,
    had: usize,
    pwfxSrc: ?*const core.WaveFormatEx,
    pwfxDst: ?*const core.WaveFormatEx,
    pwfltr: ?*anyopaque,
    dwCallback: usize,
    dwInstance: usize,
    fdwOpen: u32,
) callconv(win_cc) u32 {
    return core.acmStreamOpenImpl(phas, had, pwfxSrc, pwfxDst, pwfltr, dwCallback, dwInstance, fdwOpen);
}

pub export fn acmStreamSize(has: usize, cbInput: u32, pdwOutputBytes: ?*u32, fdwSize: u32) callconv(win_cc) u32 {
    return core.acmStreamSizeImpl(has, cbInput, pdwOutputBytes, fdwSize);
}

pub export fn acmStreamPrepareHeader(has: usize, pash: ?*core.AcmStreamHeader, fdwPrepare: u32) callconv(win_cc) u32 {
    return core.acmStreamPrepareHeaderImpl(has, pash, fdwPrepare);
}

pub export fn acmStreamConvert(has: usize, pash: ?*core.AcmStreamHeader, fdwConvert: u32) callconv(win_cc) u32 {
    return core.acmStreamConvertImpl(has, pash, fdwConvert);
}

pub export fn acmStreamUnprepareHeader(has: usize, pash: ?*core.AcmStreamHeader, fdwUnprepare: u32) callconv(win_cc) u32 {
    return core.acmStreamUnprepareHeaderImpl(has, pash, fdwUnprepare);
}

pub export fn acmStreamReset(_: usize, _: u32) callconv(win_cc) u32 {
    return core.MMSYSERR_NOERROR;
}

pub export fn acmStreamClose(has: usize, fdwClose: u32) callconv(win_cc) u32 {
    return core.acmStreamCloseImpl(has, fdwClose);
}

pub export fn acmDriverEnum(fnCallback: ?core.AcmDriverEnumCb, dwInstance: usize, fdwEnum: u32) callconv(win_cc) u32 {
    return core.acmDriverEnumImpl(fnCallback, dwInstance, fdwEnum);
}

pub export fn acmDriverDetailsA(hadid: usize, padd: ?*core.AcmDriverDetailsA, fdwDetails: u32) callconv(win_cc) u32 {
    return core.acmDriverDetailsAImpl(hadid, padd, fdwDetails);
}

pub export fn acmDriverDetailsW(hadid: usize, padd: ?*core.AcmDriverDetailsW, fdwDetails: u32) callconv(win_cc) u32 {
    return core.acmDriverDetailsWImpl(hadid, padd, fdwDetails);
}

pub export fn acmDriverOpen(phad: ?*usize, hadid: usize, _: u32) callconv(win_cc) u32 {
    const out = phad orelse return core.MMSYSERR_INVALPARAM;
    out.* = if (hadid != 0) hadid else 0xAC01;
    return core.MMSYSERR_NOERROR;
}

pub export fn acmDriverClose(_: usize, _: u32) callconv(win_cc) u32 {
    return core.MMSYSERR_NOERROR;
}

pub export fn acmDriverID(hao: usize, phadid: ?*usize, _: u32) callconv(win_cc) u32 {
    const out = phadid orelse return core.MMSYSERR_INVALPARAM;
    out.* = if (hao != 0) 0xAC01 else 0;
    return core.MMSYSERR_NOERROR;
}

pub export fn acmDriverMessage(_: usize, _: u32, _: isize, _: isize) callconv(win_cc) isize {
    return 0;
}

fn testDrvEnum(_: usize, inst: usize, _: u32) callconv(win_cc) i32 {
    const cnt: *u32 = @ptrFromInt(inst);
    cnt.* += 1;
    return 1;
}

test "Vodka PE msacm32 PCM16 <-> G.711 mu-law stream conversion and driver enum" {
    try std.testing.expectEqual(@as(u32, 0x05000000), acmGetVersion());
    var drv_cnt: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), acmDriverEnum(testDrvEnum, @intFromPtr(&drv_cnt), 0));
    try std.testing.expectEqual(@as(u32, 5), drv_cnt);

    const pcm_fmt = core.WaveFormatEx{
        .wFormatTag = core.WAVE_FORMAT_PCM,
        .nChannels = 1,
        .nSamplesPerSec = 8000,
        .nAvgBytesPerSec = 16000,
        .nBlockAlign = 2,
        .wBitsPerSample = 16,
        .cbSize = 0,
    };
    const ulaw_fmt = core.WaveFormatEx{
        .wFormatTag = core.WAVE_FORMAT_MULAW,
        .nChannels = 1,
        .nSamplesPerSec = 8000,
        .nAvgBytesPerSec = 8000,
        .nBlockAlign = 1,
        .wBitsPerSample = 8,
        .cbSize = 0,
    };

    var has: usize = 0;
    try std.testing.expectEqual(@as(u32, 0), acmStreamOpen(&has, 0, &pcm_fmt, &ulaw_fmt, null, 0, 0, 0));
    var out_sz: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), acmStreamSize(has, 16, &out_sz, core.ACM_STREAMSIZEF_SOURCE));
    try std.testing.expectEqual(@as(u32, 8), out_sz);

    var src_pcm: [16]u8 = .{ 0, 0, 0, 4, 0, 8, 0, 16, 0, 0xFC, 0, 0xF8, 0, 0xF0, 0, 0x20 };
    var dst_ulaw: [8]u8 = @splat(0);
    var ash = std.mem.zeroes(core.AcmStreamHeader);
    ash.cbStruct = @sizeOf(core.AcmStreamHeader);
    ash.pbSrc = &src_pcm;
    ash.cbSrcLength = src_pcm.len;
    ash.pbDst = &dst_ulaw;
    ash.cbDstLength = dst_ulaw.len;

    try std.testing.expectEqual(@as(u32, 0), acmStreamPrepareHeader(has, &ash, 0));
    try std.testing.expectEqual(@as(u32, 0), acmStreamConvert(has, &ash, 0));
    try std.testing.expectEqual(@as(u32, 8), ash.cbDstLengthUsed);
    try std.testing.expectEqual(@as(u32, 0), acmStreamUnprepareHeader(has, &ash, 0));
    try std.testing.expectEqual(@as(u32, 0), acmStreamClose(has, 0));
}
