// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Thin Zig bridge over the standalone H Unix Audio Engine (`audio_thunks.hln`).
// Wires Vodka's `os_thunks` callbacks into `audio_thunks.hln` and re-exports
// the C-ABI WASAPI / MMDevice / WinMM types and entry points for `libvodka_ntdll.so`.

const std = @import("std");
const builtin = @import("builtin");
const os_thunks = @import("os_thunks.zig");
const audio_h = @import("audio_thunks_h");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

pub const AudioBackendKind = enum(u32) {
    none = 0,
    pipewire = 1,
    alsa = 2,
};

pub const AudioTelemetry = audio_h.AudioTelemetry;

var g_hooks_installed = std.atomic.Value(u32).init(0);

fn hookSplitGuard() callconv(.c) bool {
    _ = os_thunks.splitCurrentThreadGuardPage();
    return true;
}

fn hookIsShuttingDown() callconv(.c) bool {
    return os_thunks.isShuttingDown();
}

fn hookSetEvent(h: usize) callconv(.c) i32 {
    return os_thunks.thunkSetEvent(h);
}

fn hookGetPid() callconv(.c) u32 {
    return os_thunks.thunkGetCurrentProcessId();
}

inline fn ensureHooksInstalled() void {
    if (g_hooks_installed.load(.acquire) == 2) return;
    if (g_hooks_installed.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
        audio_h.audio_thunks_h__audio_set_os_hooks(
            @ptrCast(@constCast(&hookSplitGuard)),
            @ptrCast(@constCast(&hookIsShuttingDown)),
            @ptrCast(@constCast(&hookSetEvent)),
            @ptrCast(@constCast(&hookGetPid)),
        );
        g_hooks_installed.store(2, .release);
    } else {
        while (g_hooks_installed.load(.acquire) != 2) {
            std.atomic.spinLoopHint();
        }
    }
}

pub fn probeAudioBackend() AudioBackendKind {
    ensureHooksInstalled();
    return @enumFromInt(audio_h.audio_thunks_h__audio_probe_backend());
}

pub fn backendVersion() []const u8 {
    ensureHooksInstalled();
    _ = audio_h.audio_thunks_h__audio_probe_backend();
    const len = audio_h.audio_thunks_h__audio_backend_version_len();
    const ptr = audio_h.audio_thunks_h__audio_backend_version_ptr();
    if (len == 0 or ptr == null) return "";
    return ptr[0..len];
}

pub fn getAudioTelemetry() AudioTelemetry {
    ensureHooksInstalled();
    var out: AudioTelemetry = std.mem.zeroes(AudioTelemetry);
    audio_h.audio_thunks_h__audio_get_telemetry(&out);
    return out;
}

// ============================================================================
// Re-exported Windows Audio ABI Structs (layout-identical to audio_thunks.hln)
// ============================================================================

pub const WaveFormatEx = extern struct {
    wFormatTag: u16 align(1) = 3,
    nChannels: u16 align(1) = 2,
    nSamplesPerSec: u32 align(1) = 48000,
    nAvgBytesPerSec: u32 align(1) = 48000 * 8,
    nBlockAlign: u16 align(1) = 8,
    wBitsPerSample: u16 align(1) = 32,
    cbSize: u16 align(1) = 0,
};

pub const IAudioRenderClientVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetBuffer: *const fn (*anyopaque, u32, *?[*]u8) callconv(win64_cc) i32,
    ReleaseBuffer: *const fn (*anyopaque, u32, u32) callconv(win64_cc) i32,
};

pub const IAudioClockVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetFrequency: *const fn (*anyopaque, *u64) callconv(win64_cc) i32,
    GetPosition: *const fn (*anyopaque, *u64, ?*u64) callconv(win64_cc) i32,
    GetCharacteristics: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
};

pub const IAudioClientVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    Initialize: *const fn (*anyopaque, u32, u32, i64, i64, ?*const WaveFormatEx, ?*const anyopaque) callconv(win64_cc) i32,
    GetBufferSize: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    GetStreamLatency: *const fn (*anyopaque, *i64) callconv(win64_cc) i32,
    GetCurrentPadding: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    IsFormatSupported: *const fn (*anyopaque, u32, ?*const WaveFormatEx, ?*?*WaveFormatEx) callconv(win64_cc) i32,
    GetMixFormat: *const fn (*anyopaque, *?*WaveFormatEx) callconv(win64_cc) i32,
    GetDevicePeriod: *const fn (*anyopaque, ?*i64, ?*i64) callconv(win64_cc) i32,
    Start: *const fn (*anyopaque) callconv(win64_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win64_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win64_cc) i32,
    SetEventHandle: *const fn (*anyopaque, usize) callconv(win64_cc) i32,
    GetService: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    IsOffloadCapable: *const fn (*anyopaque, u32, *i32) callconv(win64_cc) i32,
    SetClientProperties: *const fn (*anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    GetBufferSizeLimits: *const fn (*anyopaque, ?*const WaveFormatEx, i32, ?*i64, ?*i64) callconv(win64_cc) i32,
    GetSharedModeEnginePeriod: *const fn (*anyopaque, ?*const WaveFormatEx, *u32, *u32, *u32, *u32) callconv(win64_cc) i32,
    GetCurrentSharedModeEnginePeriod: *const fn (*anyopaque, *?*WaveFormatEx, *u32) callconv(win64_cc) i32,
    InitializeSharedAudioStream: *const fn (*anyopaque, u32, u32, ?*const WaveFormatEx, ?*const anyopaque) callconv(win64_cc) i32,
};

pub const IAudioCaptureClientVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetBuffer: *const fn (*anyopaque, *?[*]u8, *u32, *u32, ?*u64, ?*u64) callconv(win64_cc) i32,
    ReleaseBuffer: *const fn (*anyopaque, u32) callconv(win64_cc) i32,
    GetNextPacketSize: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
};

pub const AudioRenderClientObj = extern struct {
    lpVtbl: *const IAudioRenderClientVtbl,
    owner: ?*AudioClientObj = null,
};

pub const AudioCaptureClientObj = extern struct {
    lpVtbl: *const IAudioCaptureClientVtbl,
    owner: ?*AudioClientObj = null,
};

pub const AudioClockObj = extern struct { lpVtbl: *const IAudioClockVtbl };

pub const AudioClientObj = extern struct {
    lpVtbl: *const IAudioClientVtbl,
    ref_count: u32 = 1,
    is_static: u8 = 0,
    is_primary: u8 = 0,
    is_capture: u8 = 0,
    is_float: u8 = 1,
    sample_rate: u32 = 48000,
    channels: u16 = 2,
    bits_per_sample: u16 = 32,
    buffer_frames: u32 = 960,
    event_handle: usize = 0,
    running: u8 = 0,
    staging_ptr: ?[*]u8 = null,
    staging_bytes: usize = 0,
    cap_state: ?*anyopaque = null,
    render_client: AudioRenderClientObj = undefined,
    capture_client: AudioCaptureClientObj = undefined,
};

pub const WaveOutCapsA = extern struct {
    wMid: u16 align(1) = 1,
    wPid: u16 align(1) = 1,
    vDriverVersion: u32 align(1) = 0x00010000,
    szPname: [32]u8 align(1) = @splat(0),
    dwFormats: u32 align(1) = 0x000FFFFF,
    wChannels: u16 align(1) = 2,
    wReserved1: u16 align(1) = 0,
    dwSupport: u32 align(1) = 0x0004,
};

pub const WaveOutCapsW = extern struct {
    wMid: u16 align(1) = 1,
    wPid: u16 align(1) = 1,
    vDriverVersion: u32 align(1) = 0x00010000,
    szPname: [32]u16 align(1) = @splat(0),
    dwFormats: u32 align(1) = 0x000FFFFF,
    wChannels: u16 align(1) = 2,
    wReserved1: u16 align(1) = 0,
    dwSupport: u32 align(1) = 0x0004,
};

pub const WaveInCapsA = extern struct {
    wMid: u16 align(1) = 1,
    wPid: u16 align(1) = 2,
    vDriverVersion: u32 align(1) = 0x00010000,
    szPname: [32]u8 align(1) = @splat(0),
    dwFormats: u32 align(1) = 0x000FFFFF,
    wChannels: u16 align(1) = 2,
    wReserved1: u16 align(1) = 0,
};

pub const WaveInCapsW = extern struct {
    wMid: u16 align(1) = 1,
    wPid: u16 align(1) = 2,
    vDriverVersion: u32 align(1) = 0x00010000,
    szPname: [32]u16 align(1) = @splat(0),
    dwFormats: u32 align(1) = 0x000FFFFF,
    wChannels: u16 align(1) = 2,
    wReserved1: u16 align(1) = 0,
};

pub const WaveHdr = extern struct {
    lpData: ?[*]u8,
    dwBufferLength: u32,
    dwBytesRecorded: u32,
    dwUser: usize,
    dwFlags: u32,
    dwLoops: u32,
    lpNext: ?*WaveHdr,
    reserved: usize,
};

comptime {
    if (@sizeOf(WaveFormatEx) != @sizeOf(audio_h.WaveFormatEx)) @compileError("WaveFormatEx ABI mismatch");
    if (@sizeOf(WaveOutCapsA) != 52) @compileError("WAVEOUTCAPSA must be 52 bytes");
    if (@sizeOf(WaveOutCapsW) != 84) @compileError("WAVEOUTCAPSW must be 84 bytes");
    if (@sizeOf(WaveInCapsA) != 48) @compileError("WAVEINCAPSA must be 48 bytes");
    if (@sizeOf(WaveInCapsW) != 80) @compileError("WAVEINCAPSW must be 80 bytes");
    if (@sizeOf(WaveHdr) != @sizeOf(audio_h.WaveHdr)) @compileError("WaveHdr ABI mismatch");
}

// ============================================================================
// Direct ALSA & Test Helpers (delegated to audio_thunks.hln)
// ============================================================================

const PfnSndPcmWritei = *const fn (?*anyopaque, *const anyopaque, usize) callconv(.c) isize;
const PfnSndPcmReadi = *const fn (?*anyopaque, *anyopaque, usize) callconv(.c) isize;
const PfnSndPcmPrepare = *const fn (?*anyopaque) callconv(.c) c_int;

pub fn writeAlsaFramesWithRetry(
    pcm: ?*anyopaque,
    write_fn: PfnSndPcmWritei,
    prepare_fn: ?PfnSndPcmPrepare,
    data: [*]const u8,
    frame_bytes: usize,
    frame_count: usize,
) usize {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__write_alsa_frames_with_retry(
        @ptrCast(pcm),
        @ptrCast(@constCast(write_fn)),
        if (prepare_fn) |p| @ptrCast(@constCast(p)) else null,
        @constCast(data),
        frame_bytes,
        frame_count,
    );
}

pub fn readAlsaFramesWithRetry(
    pcm: ?*anyopaque,
    read_fn: PfnSndPcmReadi,
    prepare_fn: ?PfnSndPcmPrepare,
    dst: [*]u8,
    frame_bytes: usize,
    frame_count: usize,
) usize {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__read_alsa_frames_with_retry(
        @ptrCast(pcm),
        @ptrCast(@constCast(read_fn)),
        if (prepare_fn) |p| @ptrCast(@constCast(p)) else null,
        dst,
        frame_bytes,
        frame_count,
    );
}

pub fn openDirectAlsaPcm(channels: u16, sample_rate: u32, bits_per_sample: u16, is_float: bool, latency_us: c_uint) ?*anyopaque {
    ensureHooksInstalled();
    return @ptrCast(audio_h.audio_thunks_h__audio_open_direct_alsa_pcm(channels, sample_rate, bits_per_sample, is_float, latency_us));
}

pub fn writeDirectAlsaPcm(pcm: ?*anyopaque, data: *const anyopaque, frames: usize) isize {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__audio_write_direct_alsa_pcm(@ptrCast(pcm), @ptrCast(@constCast(data)), frames);
}

pub fn closeDirectAlsaPcm(pcm: ?*anyopaque) void {
    ensureHooksInstalled();
    audio_h.audio_thunks_h__audio_close_direct_alsa_pcm(@ptrCast(pcm));
}

pub fn copyRingFramesForTest(out_buf: []u8) usize {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__audio_copy_ring_frames_for_test(if (out_buf.len > 0) out_buf.ptr else null, out_buf.len);
}

pub fn getMMDeviceEnumerator() *anyopaque {
    ensureHooksInstalled();
    return @ptrCast(audio_h.audio_thunks_h__audio_get_mm_device_enumerator());
}

// ============================================================================
// Win64 Thunk Entry Points (delegated directly to audio_thunks.hln)
// ============================================================================

pub fn thunkXAudio2Create(pp_xa2: ?*?*anyopaque, flags: u32, proc: u32) callconv(win64_cc) i32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_xaudio2_create(@ptrCast(pp_xa2), flags, proc);
}

pub fn thunkDirectSoundCreate8(guid: ?*const anyopaque, pp_ds: ?*?*anyopaque, outer: ?*anyopaque) callconv(win64_cc) i32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_direct_sound_create8(@ptrCast(@constCast(guid)), @ptrCast(pp_ds), @ptrCast(outer));
}

pub fn thunkWaveInGetNumDevs() callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_get_num_devs();
}

pub fn thunkWaveInGetDevCapsA(u_device_id: usize, pwic: ?*anyopaque, cbwic: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_get_dev_caps_a(u_device_id, @ptrCast(pwic), cbwic);
}

pub fn thunkWaveInGetDevCapsW(u_device_id: usize, pwic: ?*anyopaque, cbwic: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_get_dev_caps_w(u_device_id, @ptrCast(pwic), cbwic);
}

pub fn thunkWaveInOpen(phwi: ?*usize, u_device_id: u32, pwfx: ?*const WaveFormatEx, dw_callback: usize, dw_instance: usize, fdw_open: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_open(phwi, u_device_id, @ptrCast(@constCast(pwfx)), dw_callback, dw_instance, fdw_open);
}

pub fn thunkWaveInPrepareHeader(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_prepare_header(hwi, @ptrCast(pwh), cbwh);
}

pub fn thunkWaveInUnprepareHeader(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_unprepare_header(hwi, @ptrCast(pwh), cbwh);
}

pub fn thunkWaveInAddBuffer(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_add_buffer(hwi, @ptrCast(pwh), cbwh);
}

pub fn thunkWaveInStart(hwi: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_start(hwi);
}

pub fn thunkWaveInStop(hwi: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_stop(hwi);
}

pub fn thunkWaveInReset(hwi: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_reset(hwi);
}

pub fn thunkWaveInClose(hwi: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_close(hwi);
}

pub fn thunkWaveOutGetNumDevs() callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_get_num_devs();
}

pub fn thunkWaveOutGetDevCapsA(u_device_id: usize, pwoc: ?*anyopaque, cbwoc: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_get_dev_caps_a(u_device_id, @ptrCast(pwoc), cbwoc);
}

pub fn thunkWaveOutGetDevCapsW(u_device_id: usize, pwoc: ?*anyopaque, cbwoc: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_get_dev_caps_w(u_device_id, @ptrCast(pwoc), cbwoc);
}

pub fn thunkWaveOutOpen(phwo: ?*usize, u_device_id: u32, pwfx: ?*const WaveFormatEx, dw_callback: usize, dw_instance: usize, fdw_open: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_open(phwo, u_device_id, @ptrCast(@constCast(pwfx)), dw_callback, dw_instance, fdw_open);
}

pub fn thunkWaveOutWrite(hwo: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_write(hwo, @ptrCast(pwh), cbwh);
}

pub fn thunkWaveOutReset(hwo: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_reset(hwo);
}

pub fn thunkWaveOutClose(hwo: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_close(hwo);
}

pub fn thunkWaveOutMessage(hwo: usize, u_msg: u32, dw1: usize, dw2: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_out_message(hwo, u_msg, dw1, dw2);
}

pub fn thunkWaveInMessage(hwi: usize, u_msg: u32, dw1: usize, dw2: usize) callconv(win64_cc) u32 {
    ensureHooksInstalled();
    return audio_h.audio_thunks_h__thunk_wave_in_message(hwi, u_msg, dw1, dw2);
}

pub fn resolveAudioThunk(func_name: []const u8) ?usize {
    ensureHooksInstalled();
    const addr = audio_h.audio_thunks_h__audio_resolve_thunk(
        if (func_name.len > 0) @constCast(func_name.ptr) else null,
        func_name.len,
    );
    return if (addr != 0) addr else null;
}

test "audio_thunks standalone H bridge WASAPI / WinMM contract" {
    _ = probeAudioBackend();
    const en = getMMDeviceEnumerator();
    try std.testing.expect(@intFromPtr(en) != 0);
    try std.testing.expectEqual(@as(u32, 1), thunkWaveOutGetNumDevs());
    try std.testing.expect(resolveAudioThunk("waveOutOpen") != null);
    try std.testing.expect(resolveAudioThunk("XAudio2Create") == null);
    try std.testing.expect(resolveAudioThunk("DirectSoundCreate8") == null);
}
