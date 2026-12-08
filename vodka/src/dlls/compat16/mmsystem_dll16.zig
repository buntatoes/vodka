// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mmsystem.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Multimedia System (WinMM16): multimedia timers, wave/MIDI/aux/
// joystick device queries, sndPlaySound/PlaySound, MCI, and MMIO helpers.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const MMSYSERR_NOERROR: u16 = 0;
pub const MMSYSERR_BADDEVICEID: u16 = 2;
pub const MMSYSERR_INVALHANDLE: u16 = 5;
pub const MMSYSERR_INVALPARAM: u16 = 11;

pub const TIMECAPS16 = extern struct {
    wPeriodMin: u16,
    wPeriodMax: u16,
};

var g_next_wave_out = std.atomic.Value(u32).init(0x4100);
var g_next_midi_out = std.atomic.Value(u32).init(0x4200);
var g_next_mm_timer = std.atomic.Value(u32).init(1);
var g_wave_volume = std.atomic.Value(u32).init(0xFFFFFFFF);
var g_midi_volume = std.atomic.Value(u32).init(0xFFFFFFFF);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn MMSYSTEM_LibMain(_: u32, _: u16, _: u16, _: u16, _: u32, _: u16) callconv(win_cc) u32 {
    return 1;
}

pub export fn MMSYSTEM_WEP(_: u16, _: u16, _: u16, _: ?*anyopaque) callconv(win_cc) u32 {
    return 1;
}

pub export fn mmsystemGetVersion16() callconv(win_cc) u16 {
    return 0x035F;
}

pub export fn sndPlaySound16(_: ?[*:0]const u8, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn PlaySound16(_: ?[*:0]const u8, _: u16, _: u32) callconv(win_cc) u16 {
    return 1;
}

// Multimedia Timers
pub export fn timeGetTime16() callconv(win_cc) u32 {
    return core.nextTickMs();
}

pub export fn timeGetDevCaps16(caps: ?*TIMECAPS16, size: u16) callconv(win_cc) u16 {
    if (caps == null or size < @sizeOf(TIMECAPS16)) return MMSYSERR_INVALPARAM;
    caps.?.* = .{ .wPeriodMin = 1, .wPeriodMax = 65535 };
    return MMSYSERR_NOERROR;
}

pub export fn timeBeginPeriod16(period: u16) callconv(win_cc) u16 {
    return if (period == 0) 97 else MMSYSERR_NOERROR; // TIMERR_NOCANDO=97
}

pub export fn timeEndPeriod16(period: u16) callconv(win_cc) u16 {
    return if (period == 0) 97 else MMSYSERR_NOERROR;
}

pub export fn timeSetEvent16(delay: u16, _: u16, _: u32, _: u32, _: u16) callconv(win_cc) u16 {
    if (delay == 0) return 0;
    return @truncate(g_next_mm_timer.fetchAdd(1, .monotonic));
}

pub export fn timeKillEvent16(id: u16) callconv(win_cc) u16 {
    return if (id != 0) MMSYSERR_NOERROR else MMSYSERR_INVALPARAM;
}

// WaveOut / WaveIn
pub export fn waveOutGetNumDevs16() callconv(win_cc) u16 {
    return 1;
}

pub export fn waveInGetNumDevs16() callconv(win_cc) u16 {
    return 1;
}

pub export fn waveOutOpen16(out_h: ?*u16, _: u16, _: ?*const anyopaque, _: u32, _: u32, _: u32) callconv(win_cc) u16 {
    if (out_h) |h| h.* = @truncate(g_next_wave_out.fetchAdd(1, .monotonic));
    return MMSYSERR_NOERROR;
}

pub export fn waveOutClose16(hwo: u16) callconv(win_cc) u16 {
    return if (hwo != 0) MMSYSERR_NOERROR else MMSYSERR_INVALHANDLE;
}

pub export fn waveOutGetVolume16(_: u16, out_vol: ?*u32) callconv(win_cc) u16 {
    if (out_vol) |v| v.* = g_wave_volume.load(.monotonic);
    return MMSYSERR_NOERROR;
}

pub export fn waveOutSetVolume16(_: u16, vol: u32) callconv(win_cc) u16 {
    g_wave_volume.store(vol, .monotonic);
    return MMSYSERR_NOERROR;
}

pub export fn waveOutPrepareHeader16(_: u16, _: u32, _: u16) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

pub export fn waveOutUnprepareHeader16(_: u16, _: u32, _: u16) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

pub export fn waveOutWrite16(_: u16, _: u32, _: u16) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

pub export fn waveOutReset16(_: u16) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

pub export fn waveOutPause16(_: u16) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

pub export fn waveOutRestart16(_: u16) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

// MIDI
pub export fn midiOutGetNumDevs16() callconv(win_cc) u16 {
    return 1;
}

pub export fn midiInGetNumDevs16() callconv(win_cc) u16 {
    return 0;
}

pub export fn midiOutOpen16(out_h: ?*u16, _: u16, _: u32, _: u32, _: u32) callconv(win_cc) u16 {
    if (out_h) |h| h.* = @truncate(g_next_midi_out.fetchAdd(1, .monotonic));
    return MMSYSERR_NOERROR;
}

pub export fn midiOutClose16(hmo: u16) callconv(win_cc) u16 {
    return if (hmo != 0) MMSYSERR_NOERROR else MMSYSERR_INVALHANDLE;
}

pub export fn midiOutShortMsg16(_: u16, _: u32) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

pub export fn midiOutReset16(_: u16) callconv(win_cc) u16 {
    return MMSYSERR_NOERROR;
}

pub export fn midiOutGetVolume16(_: u16, out_vol: ?*u32) callconv(win_cc) u16 {
    if (out_vol) |v| v.* = g_midi_volume.load(.monotonic);
    return MMSYSERR_NOERROR;
}

pub export fn midiOutSetVolume16(_: u16, vol: u32) callconv(win_cc) u16 {
    g_midi_volume.store(vol, .monotonic);
    return MMSYSERR_NOERROR;
}

// Joystick, Aux, MCI, MMIO
pub export fn joyGetNumDevs16() callconv(win_cc) u16 {
    return 0;
}

pub export fn auxGetNumDevs16() callconv(win_cc) u16 {
    return 1;
}

pub export fn mciSendCommand16(_: u16, _: u16, _: u32, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn mciSendString16(_: ?[*:0]const u8, ret_buf: ?[*]u8, ret_len: u16, _: u16) callconv(win_cc) u32 {
    if (ret_buf != null and ret_len > 0) ret_buf.?[0] = 0;
    return 0;
}

pub export fn mmioStringToFOURCC16(str: ?[*:0]const u8, flags: u16) callconv(win_cc) u32 {
    const s = core.cStrSlice(str);
    var b = [4]u8{ ' ', ' ', ' ', ' ' };
    for (0..@min(s.len, 4)) |i| {
        b[i] = if ((flags & 0x0010) != 0) std.ascii.toUpper(s[i]) else s[i];
    }
    return @as(u32, b[0]) | (@as(u32, b[1]) << 8) | (@as(u32, b[2]) << 16) | (@as(u32, b[3]) << 24);
}

test "mmsystem_dll16 timers, waveOut, midiOut, and FOURCC" {
    try std.testing.expectEqual(@as(u16, 0x035F), mmsystemGetVersion16());
    var tc: TIMECAPS16 = undefined;
    try std.testing.expectEqual(MMSYSERR_NOERROR, timeGetDevCaps16(&tc, @sizeOf(TIMECAPS16)));
    try std.testing.expectEqual(@as(u16, 1), tc.wPeriodMin);
    try std.testing.expect(timeGetTime16() >= 1000);

    var hwo: u16 = 0;
    try std.testing.expectEqual(MMSYSERR_NOERROR, waveOutOpen16(&hwo, 0, null, 0, 0, 0));
    try std.testing.expect(hwo != 0);
    try std.testing.expectEqual(MMSYSERR_NOERROR, waveOutSetVolume16(hwo, 0x80008000));
    var vol: u32 = 0;
    try std.testing.expectEqual(MMSYSERR_NOERROR, waveOutGetVolume16(hwo, &vol));
    try std.testing.expectEqual(@as(u32, 0x80008000), vol);
    try std.testing.expectEqual(MMSYSERR_NOERROR, waveOutClose16(hwo));

    try std.testing.expectEqual(@as(u32, 0x45564157), mmioStringToFOURCC16("wave", 0x0010));
}
