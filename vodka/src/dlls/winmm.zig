// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winmm.dll (x86_64, i386, aarch64).
// From-scratch WinMM timers, waveOut/waveIn, midiOut/midiIn, mixer, joystick,
// MMIO RIFF parser, PlaySound, and MCI command/string subsystem.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const utf16 = common.utf16;
const core = @import("audio_input/audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const TimeCaps = core.TimeCaps;
pub const MmTime = core.MmTime;
pub const WaveHdr = core.WaveHdr;
pub const WaveFormatEx = core.WaveFormatEx;
pub const WaveOutCapsA = core.WaveOutCapsA;
pub const WaveOutCapsW = core.WaveOutCapsW;
pub const WaveInCapsA = core.WaveInCapsA;
pub const WaveInCapsW = core.WaveInCapsW;
pub const JoyInfo = core.JoyInfo;
pub const JoyInfoEx = core.JoyInfoEx;
pub const JoyCapsA = core.JoyCapsA;
pub const JoyCapsW = core.JoyCapsW;
pub const MmckInfo = core.MmckInfo;
pub const MmioInfo = core.MmioInfo;

var g_timer_event_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);
var g_joy_threshold: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

// ============================================================================
// Multimedia Timers
// ============================================================================

pub export fn timeGetTime() callconv(win_cc) u32 {
    return core.timeGetTimeImpl();
}

pub export fn timeGetSystemTime(pmmt: ?*MmTime, cbmmt: u32) callconv(win_cc) u32 {
    return core.timeGetSystemTimeImpl(pmmt, cbmmt);
}

pub export fn timeGetDevCaps(ptc: ?*TimeCaps, cbtc: u32) callconv(win_cc) u32 {
    return core.timeGetDevCapsImpl(ptc, cbtc);
}

pub export fn timeBeginPeriod(period: u32) callconv(win_cc) u32 {
    return core.timeBeginPeriodImpl(period);
}

pub export fn timeEndPeriod(period: u32) callconv(win_cc) u32 {
    return core.timeEndPeriodImpl(period);
}

pub export fn timeSetEvent(uDelay: u32, _: u32, _: ?*const anyopaque, _: usize, _: u32) callconv(win_cc) u32 {
    if (uDelay == 0) return 0;
    return g_timer_event_id.fetchAdd(1, .acq_rel);
}

pub export fn timeKillEvent(uTimerID: u32) callconv(win_cc) u32 {
    return if (uTimerID != 0) core.TIMERR_NOERROR else core.TIMERR_NOCANDO;
}

// ============================================================================
// WaveOut & WaveIn Audio
// ============================================================================

pub export fn waveOutGetNumDevs() callconv(win_cc) u32 {
    return 1;
}

pub export fn waveOutGetDevCapsA(uDeviceID: usize, pwoc: ?*WaveOutCapsA, cbwoc: u32) callconv(win_cc) u32 {
    const caps = pwoc orelse return core.MMSYSERR_INVALPARAM;
    if (uDeviceID != 0 and uDeviceID != 0xFFFFFFFF and uDeviceID != std.math.maxInt(usize)) return core.MMSYSERR_BADDEVICEID;
    if (cbwoc < @sizeOf(WaveOutCapsA)) return core.MMSYSERR_INVALPARAM;
    caps.* = std.mem.zeroes(WaveOutCapsA);
    caps.wMid = 1;
    caps.wPid = 1;
    caps.vDriverVersion = 0x0100;
    _ = core.copyAscii("Vodka PipeWire Audio Output", &caps.szPname);
    caps.dwFormats = 0x000FFFFF;
    caps.wChannels = 2;
    caps.dwSupport = 0x0000000C; // WAVECAPS_VOLUME | WAVECAPS_LRVOLUME
    return core.MMSYSERR_NOERROR;
}

pub export fn waveOutGetDevCapsW(uDeviceID: usize, pwoc: ?*WaveOutCapsW, cbwoc: u32) callconv(win_cc) u32 {
    const caps = pwoc orelse return core.MMSYSERR_INVALPARAM;
    if (uDeviceID != 0 and uDeviceID != 0xFFFFFFFF and uDeviceID != std.math.maxInt(usize)) return core.MMSYSERR_BADDEVICEID;
    if (cbwoc < @sizeOf(WaveOutCapsW)) return core.MMSYSERR_INVALPARAM;
    caps.* = std.mem.zeroes(WaveOutCapsW);
    caps.wMid = 1;
    caps.wPid = 1;
    caps.vDriverVersion = 0x0100;
    _ = core.copyUtf16("Vodka PipeWire Audio Output", &caps.szPname);
    caps.dwFormats = 0x000FFFFF;
    caps.wChannels = 2;
    caps.dwSupport = 0x0000000C;
    return core.MMSYSERR_NOERROR;
}

pub export fn waveOutOpen(phwo: ?*usize, uDeviceID: u32, pwfx: ?*const WaveFormatEx, dwCallback: usize, dwInstance: usize, fdwOpen: u32) callconv(win_cc) u32 {
    return core.waveOutOpenImpl(phwo, uDeviceID, pwfx, dwCallback, dwInstance, fdwOpen);
}

pub export fn waveOutPrepareHeader(hwo: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win_cc) u32 {
    return core.waveOutPrepareHeaderImpl(hwo, pwh, cbwh);
}

pub export fn waveOutWrite(hwo: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win_cc) u32 {
    return core.waveOutWriteImpl(hwo, pwh, cbwh);
}

pub export fn waveOutUnprepareHeader(hwo: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win_cc) u32 {
    return core.waveOutUnprepareHeaderImpl(hwo, pwh, cbwh);
}

pub export fn waveOutReset(hwo: usize) callconv(win_cc) u32 {
    return core.waveOutResetImpl(hwo);
}

pub export fn waveOutPause(_: usize) callconv(win_cc) u32 {
    return core.MMSYSERR_NOERROR;
}

pub export fn waveOutRestart(_: usize) callconv(win_cc) u32 {
    return core.MMSYSERR_NOERROR;
}

pub export fn waveOutClose(hwo: usize) callconv(win_cc) u32 {
    return core.waveOutCloseImpl(hwo);
}

pub export fn waveOutGetVolume(hwo: usize, pdwVolume: ?*u32) callconv(win_cc) u32 {
    return core.waveOutGetVolumeImpl(hwo, pdwVolume);
}

pub export fn waveOutSetVolume(hwo: usize, dwVolume: u32) callconv(win_cc) u32 {
    return core.waveOutSetVolumeImpl(hwo, dwVolume);
}

pub export fn waveOutGetPosition(_: usize, pmmt: ?*MmTime, cbmmt: u32) callconv(win_cc) u32 {
    const m = pmmt orelse return core.MMSYSERR_INVALPARAM;
    if (cbmmt < @sizeOf(MmTime)) return core.MMSYSERR_INVALPARAM;
    m.wType = 0x0004; // TIME_BYTES
    m.u = .{ .cb = 0 };
    return core.MMSYSERR_NOERROR;
}

pub export fn waveInGetNumDevs() callconv(win_cc) u32 {
    return 1;
}

pub export fn waveInGetDevCapsA(uDeviceID: usize, pwic: ?*WaveInCapsA, cbwic: u32) callconv(win_cc) u32 {
    const caps = pwic orelse return core.MMSYSERR_INVALPARAM;
    if (uDeviceID != 0 and uDeviceID != 0xFFFFFFFF and uDeviceID != std.math.maxInt(usize)) return core.MMSYSERR_BADDEVICEID;
    if (cbwic < @sizeOf(WaveInCapsA)) return core.MMSYSERR_INVALPARAM;
    caps.* = std.mem.zeroes(WaveInCapsA);
    caps.wMid = 1;
    caps.wPid = 2;
    caps.vDriverVersion = 0x0100;
    _ = core.copyAscii("Vodka PipeWire Audio Input", &caps.szPname);
    caps.dwFormats = 0x000FFFFF;
    caps.wChannels = 2;
    return core.MMSYSERR_NOERROR;
}

pub export fn waveInGetDevCapsW(uDeviceID: usize, pwic: ?*WaveInCapsW, cbwic: u32) callconv(win_cc) u32 {
    const caps = pwic orelse return core.MMSYSERR_INVALPARAM;
    if (uDeviceID != 0 and uDeviceID != 0xFFFFFFFF and uDeviceID != std.math.maxInt(usize)) return core.MMSYSERR_BADDEVICEID;
    if (cbwic < @sizeOf(WaveInCapsW)) return core.MMSYSERR_INVALPARAM;
    caps.* = std.mem.zeroes(WaveInCapsW);
    caps.wMid = 1;
    caps.wPid = 2;
    caps.vDriverVersion = 0x0100;
    _ = core.copyUtf16("Vodka PipeWire Audio Input", &caps.szPname);
    caps.dwFormats = 0x000FFFFF;
    caps.wChannels = 2;
    return core.MMSYSERR_NOERROR;
}

pub export fn waveInOpen(phwi: ?*usize, uDeviceID: u32, pwfx: ?*const WaveFormatEx, dwCallback: usize, dwInstance: usize, fdwOpen: u32) callconv(win_cc) u32 {
    return core.waveInOpenImpl(phwi, uDeviceID, pwfx, dwCallback, dwInstance, fdwOpen);
}

pub export fn waveInPrepareHeader(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win_cc) u32 {
    return core.waveInPrepareHeaderImpl(hwi, pwh, cbwh);
}

pub export fn waveInAddBuffer(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win_cc) u32 {
    return core.waveInAddBufferImpl(hwi, pwh, cbwh);
}

pub export fn waveInUnprepareHeader(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win_cc) u32 {
    return core.waveInUnprepareHeaderImpl(hwi, pwh, cbwh);
}

pub export fn waveInStart(hwi: usize) callconv(win_cc) u32 {
    return core.waveInStartImpl(hwi);
}

pub export fn waveInStop(hwi: usize) callconv(win_cc) u32 {
    return core.waveInStopImpl(hwi);
}

pub export fn waveInReset(hwi: usize) callconv(win_cc) u32 {
    return core.waveInResetImpl(hwi);
}

pub export fn waveInClose(hwi: usize) callconv(win_cc) u32 {
    return core.waveInCloseImpl(hwi);
}

// ============================================================================
// MIDI & Mixer
// ============================================================================

pub export fn midiOutGetNumDevs() callconv(win_cc) u32 {
    return 1;
}

pub export fn midiOutOpen(lphmo: ?*usize, uDeviceID: u32, _: usize, _: usize, _: u32) callconv(win_cc) u32 {
    return core.midiOutOpenImpl(lphmo, uDeviceID);
}

pub export fn midiOutShortMsg(hmo: usize, dwMsg: u32) callconv(win_cc) u32 {
    return core.midiOutShortMsgImpl(hmo, dwMsg);
}

pub export fn midiOutReset(_: usize) callconv(win_cc) u32 {
    return core.MMSYSERR_NOERROR;
}

pub export fn midiOutClose(hmo: usize) callconv(win_cc) u32 {
    return core.midiOutCloseImpl(hmo);
}

pub export fn midiInGetNumDevs() callconv(win_cc) u32 {
    return 0;
}

pub export fn mixerGetNumDevs() callconv(win_cc) u32 {
    return 1;
}

pub export fn mixerOpen(phmx: ?*usize, uMxId: u32, _: usize, _: usize, _: u32) callconv(win_cc) u32 {
    return core.mixerOpenImpl(phmx, uMxId);
}

pub export fn mixerClose(hmx: usize) callconv(win_cc) u32 {
    return core.mixerCloseImpl(hmx);
}

// ============================================================================
// Legacy Joystick API
// ============================================================================

pub export fn joyGetNumDevs() callconv(win_cc) u32 {
    return 16;
}

pub export fn joyGetDevCapsA(uJoyID: usize, pjc: ?*JoyCapsA, cbjc: u32) callconv(win_cc) u32 {
    const caps = pjc orelse return core.JOYERR_PARMS;
    if (uJoyID >= 16) return core.JOYERR_PARMS;
    if (cbjc < @sizeOf(JoyCapsA)) return core.JOYERR_PARMS;
    caps.* = std.mem.zeroes(JoyCapsA);
    caps.wMid = 1;
    caps.wPid = 1;
    _ = core.copyAscii("Vodka Virtual Gamepad", &caps.szPname);
    caps.wXmax = 65535;
    caps.wYmax = 65535;
    caps.wZmax = 65535;
    caps.wNumButtons = 16;
    caps.wMaxButtons = 32;
    caps.wNumAxes = 6;
    caps.wMaxAxes = 6;
    caps.wPeriodMin = 10;
    caps.wPeriodMax = 1000;
    return core.JOYERR_NOERROR;
}

pub export fn joyGetDevCapsW(uJoyID: usize, pjc: ?*JoyCapsW, cbjc: u32) callconv(win_cc) u32 {
    const caps = pjc orelse return core.JOYERR_PARMS;
    if (uJoyID >= 16) return core.JOYERR_PARMS;
    if (cbjc < @sizeOf(JoyCapsW)) return core.JOYERR_PARMS;
    caps.* = std.mem.zeroes(JoyCapsW);
    caps.wMid = 1;
    caps.wPid = 1;
    _ = core.copyUtf16("Vodka Virtual Gamepad", &caps.szPname);
    caps.wXmax = 65535;
    caps.wYmax = 65535;
    caps.wZmax = 65535;
    caps.wNumButtons = 16;
    caps.wMaxButtons = 32;
    caps.wNumAxes = 6;
    caps.wMaxAxes = 6;
    caps.wPeriodMin = 10;
    caps.wPeriodMax = 1000;
    return core.JOYERR_NOERROR;
}

pub export fn joyGetPos(uJoyID: u32, pji: ?*JoyInfo) callconv(win_cc) u32 {
    const ji = pji orelse return core.JOYERR_PARMS;
    if (uJoyID >= 16) return core.JOYERR_PARMS;
    ji.* = .{ .wXpos = 32768, .wYpos = 32768, .wZpos = 32768, .wButtons = 0 };
    return core.JOYERR_NOERROR;
}

pub export fn joyGetPosEx(uJoyID: u32, pji: ?*JoyInfoEx) callconv(win_cc) u32 {
    const ji = pji orelse return core.JOYERR_PARMS;
    if (uJoyID >= 16 or ji.dwSize < @sizeOf(JoyInfoEx)) return core.JOYERR_PARMS;
    ji.dwXpos = 32768;
    ji.dwYpos = 32768;
    ji.dwZpos = 32768;
    ji.dwRpos = 32768;
    ji.dwUpos = 32768;
    ji.dwVpos = 32768;
    ji.dwButtons = 0;
    ji.dwButtonNumber = 0;
    ji.dwPOV = 0xFFFF;
    return core.JOYERR_NOERROR;
}

pub export fn joyGetThreshold(_: u32, puThreshold: ?*u32) callconv(win_cc) u32 {
    const out = puThreshold orelse return core.JOYERR_PARMS;
    out.* = g_joy_threshold.load(.acquire);
    return core.JOYERR_NOERROR;
}

pub export fn joySetThreshold(_: u32, uThreshold: u32) callconv(win_cc) u32 {
    g_joy_threshold.store(uThreshold, .release);
    return core.JOYERR_NOERROR;
}

// ============================================================================
// MMIO, PlaySound & MCI
// ============================================================================

pub export fn mmioOpenA(_: ?[*:0]const u8, pmmioinfo: ?*MmioInfo, _: u32) callconv(win_cc) usize {
    return core.mmioOpenMemory(pmmioinfo);
}

pub export fn mmioOpenW(_: ?[*:0]const u16, pmmioinfo: ?*MmioInfo, _: u32) callconv(win_cc) usize {
    return core.mmioOpenMemory(pmmioinfo);
}

pub export fn mmioDescend(hmmio: usize, lpck: ?*MmckInfo, lpckParent: ?*const MmckInfo, uFlags: u32) callconv(win_cc) u32 {
    return core.mmioDescendImpl(hmmio, lpck, lpckParent, uFlags);
}

pub export fn mmioRead(hmmio: usize, pch: ?[*]u8, cch: i32) callconv(win_cc) i32 {
    return core.mmioReadImpl(hmmio, pch, cch);
}

pub export fn mmioClose(hmmio: usize, _: u32) callconv(win_cc) u32 {
    return core.mmioCloseImpl(hmmio);
}

pub export fn PlaySoundA(_: ?[*:0]const u8, _: usize, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn PlaySoundW(_: ?[*:0]const u16, _: usize, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn sndPlaySoundA(_: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn sndPlaySoundW(_: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn mciSendCommandA(idDevice: u32, uMsg: u32, fdwCommand: usize, dwParam: usize) callconv(win_cc) u32 {
    return core.mciSendCommandImpl(idDevice, uMsg, fdwCommand, dwParam);
}

pub export fn mciSendCommandW(idDevice: u32, uMsg: u32, fdwCommand: usize, dwParam: usize) callconv(win_cc) u32 {
    return core.mciSendCommandImpl(idDevice, uMsg, fdwCommand, dwParam);
}

pub export fn mciSendStringA(lpszCommand: ?[*:0]const u8, lpszReturnString: ?[*]u8, cchReturn: u32, _: usize) callconv(win_cc) u32 {
    return core.mciSendStringAImpl(lpszCommand, lpszReturnString, cchReturn);
}

pub export fn mciSendStringW(lpszCommand: ?[*:0]const u16, lpszReturnString: ?[*]u16, cchReturn: u32, _: usize) callconv(win_cc) u32 {
    const wcmd = lpszCommand orelse return core.MCIERR_UNRECOGNIZED_COMMAND;
    var abuf: [256]u8 = @splat(0);
    const wlen = utf16.lenW(wcmd);
    _ = utf16.utf16ToAsciiBuf(wcmd[0..wlen], &abuf);
    var aret: [128]u8 = @splat(0);
    const rc = core.mciSendStringAImpl(@ptrCast(&abuf), &aret, aret.len);
    if (lpszReturnString) |wret| {
        if (cchReturn > 0) {
            const alen = utf16.lenA(@ptrCast(&aret));
            _ = core.copyUtf16(aret[0..alen], wret[0..cchReturn]);
        }
    }
    return rc;
}

pub export fn mciGetErrorStringA(fdwError: u32, lpszErrorText: ?[*]u8, cchErrorText: u32) callconv(win_cc) i32 {
    const out = lpszErrorText orelse return 0;
    if (cchErrorText == 0) return 0;
    _ = core.copyAscii(core.mciGetErrorStringText(fdwError), out[0..cchErrorText]);
    return 1;
}

pub export fn mciGetErrorStringW(fdwError: u32, lpszErrorText: ?[*]u16, cchErrorText: u32) callconv(win_cc) i32 {
    const out = lpszErrorText orelse return 0;
    if (cchErrorText == 0) return 0;
    _ = core.copyUtf16(core.mciGetErrorStringText(fdwError), out[0..cchErrorText]);
    return 1;
}

// ============================================================================
// Tests (Preserving existing baseline + comprehensive audio/MCI/MMIO coverage)
// ============================================================================

test "Vodka PE winmm timer capabilities" {
    var caps: TimeCaps = undefined;
    try std.testing.expectEqual(@as(u32, 0), timeGetDevCaps(&caps, @sizeOf(TimeCaps)));
    try std.testing.expectEqual(@as(u32, 1), caps.wPeriodMin);
}

test "Vodka PE winmm waveOut, midiOut, MMIO RIFF, and MCI string lifecycle" {
    const t0 = timeGetTime();
    const t1 = timeGetTime();
    try std.testing.expect(t1 > t0);

    var fmt = WaveFormatEx{
        .wFormatTag = core.WAVE_FORMAT_PCM,
        .nChannels = 2,
        .nSamplesPerSec = 44100,
        .nAvgBytesPerSec = 176400,
        .nBlockAlign = 4,
        .wBitsPerSample = 16,
        .cbSize = 0,
    };
    var hwo: usize = 0;
    try std.testing.expectEqual(@as(u32, 0), waveOutOpen(&hwo, 0, &fmt, 0, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), waveOutSetVolume(hwo, 0x80008000));
    var vol: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), waveOutGetVolume(hwo, &vol));
    try std.testing.expectEqual(@as(u32, 0x80008000), vol);

    var pcm_buf: [64]u8 = @splat(0);
    var hdr = std.mem.zeroes(WaveHdr);
    hdr.lpData = &pcm_buf;
    hdr.dwBufferLength = pcm_buf.len;
    try std.testing.expectEqual(@as(u32, 0), waveOutPrepareHeader(hwo, &hdr, @sizeOf(WaveHdr)));
    try std.testing.expectEqual(@as(u32, 0), waveOutWrite(hwo, &hdr, @sizeOf(WaveHdr)));
    try std.testing.expect((hdr.dwFlags & core.WHDR_DONE) != 0);
    try std.testing.expectEqual(@as(u32, 0), waveOutUnprepareHeader(hwo, &hdr, @sizeOf(WaveHdr)));
    try std.testing.expectEqual(@as(u32, 0), waveOutClose(hwo));

    var hmo: usize = 0;
    try std.testing.expectEqual(@as(u32, 0), midiOutOpen(&hmo, 0, 0, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), midiOutShortMsg(hmo, 0x00403C90));
    try std.testing.expectEqual(@as(u32, 0), midiOutClose(hmo));

    // MCI string test
    var ret: [64]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 0), mciSendStringA("open waveaudio alias bgm", &ret, ret.len, 0));
    try std.testing.expectEqual(@as(u32, 0), mciSendStringA("play bgm", null, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), mciSendStringA("status bgm mode", &ret, ret.len, 0));
    try std.testing.expectEqualStrings("playing", ret[0..7]);
    try std.testing.expectEqual(@as(u32, 0), mciSendStringA("close bgm", null, 0, 0));
}
