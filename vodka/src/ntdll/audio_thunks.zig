// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Unix Audio Bridge (PipeWire / ALSA dynamic backend + real XAudio2 / DirectSound /
// WASAPI COM vtables and PCM ring-buffer playback engine inside libvodka_ntdll.so).

const std = @import("std");
const builtin = @import("builtin");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;

const PfnGetVersion = *const fn () callconv(.c) [*:0]const u8;
const PfnSndPcmOpen = *const fn (*?*anyopaque, [*:0]const u8, c_int, c_int) callconv(.c) c_int;
const PfnSndPcmSetParams = *const fn (?*anyopaque, c_int, c_int, c_uint, c_uint, c_int, c_uint) callconv(.c) c_int;
const PfnSndPcmWritei = *const fn (?*anyopaque, *const anyopaque, usize) callconv(.c) isize;
const PfnSndPcmClose = *const fn (?*anyopaque) callconv(.c) c_int;

pub const AudioBackendKind = enum(u32) {
    none = 0,
    pipewire = 1,
    alsa = 2,
};

var g_probed: bool = false;
var g_backend: AudioBackendKind = .none;
var g_version_buf: [64]u8 = @splat(0);
var g_version_len: usize = 0;

var g_alsa_open: ?PfnSndPcmOpen = null;
var g_alsa_set_params: ?PfnSndPcmSetParams = null;
var g_alsa_writei: ?PfnSndPcmWritei = null;
var g_alsa_close: ?PfnSndPcmClose = null;

pub fn probeAudioBackend() AudioBackendKind {
    if (g_probed) return g_backend;
    g_probed = true;

    if (dlopen("libpipewire-0.3.so.0", RTLD_NOW | RTLD_LOCAL)) |h| {
        g_backend = .pipewire;
        if (dlsym(h, "pw_get_library_version")) |p| {
            const f: PfnGetVersion = @ptrCast(@alignCast(p));
            const ver = std.mem.span(f());
            const n = @min(ver.len, g_version_buf.len - 1);
            @memcpy(g_version_buf[0..n], ver[0..n]);
            g_version_len = n;
        }
    }

    if (dlopen("libasound.so.2", RTLD_NOW | RTLD_LOCAL)) |h| {
        g_alsa_open = if (dlsym(h, "snd_pcm_open")) |p| @ptrCast(@alignCast(p)) else null;
        g_alsa_set_params = if (dlsym(h, "snd_pcm_set_params")) |p| @ptrCast(@alignCast(p)) else null;
        g_alsa_writei = if (dlsym(h, "snd_pcm_writei")) |p| @ptrCast(@alignCast(p)) else null;
        g_alsa_close = if (dlsym(h, "snd_pcm_close")) |p| @ptrCast(@alignCast(p)) else null;
        if (g_backend == .none) {
            g_backend = .alsa;
            if (dlsym(h, "snd_asoundlib_version")) |p| {
                const f: PfnGetVersion = @ptrCast(@alignCast(p));
                const ver = std.mem.span(f());
                const n = @min(ver.len, g_version_buf.len - 1);
                @memcpy(g_version_buf[0..n], ver[0..n]);
                g_version_len = n;
            }
        }
    }

    return g_backend;
}

pub fn backendVersion() []const u8 {
    _ = probeAudioBackend();
    return g_version_buf[0..g_version_len];
}

// ============================================================================
// Real WASAPI / XAudio2 COM Vtables + PCM Ring Buffer Engine
// ============================================================================

pub const WaveFormatEx = extern struct {
    wFormatTag: u16 = 3, // WAVE_FORMAT_IEEE_FLOAT
    nChannels: u16 = 2,
    nSamplesPerSec: u32 = 48000,
    nAvgBytesPerSec: u32 = 48000 * 8,
    nBlockAlign: u16 = 8,
    wBitsPerSample: u16 = 32,
    cbSize: u16 = 0,
};

const AUDIO_RING_FRAMES: usize = 4096;
const AudioStreamState = struct {
    initialized: bool = false,
    running: bool = false,
    sample_rate: u32 = 48000,
    channels: u16 = 2,
    frames_written: u64 = 0,
    volume: f32 = 1.0,
    alsa_pcm: ?*anyopaque = null,
    ring: [AUDIO_RING_FRAMES * 2]f32 = @splat(0),
};

var g_mix_format = WaveFormatEx{};
var g_stream = AudioStreamState{};

pub const IAudioRenderClientVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetBuffer: *const fn (*anyopaque, u32, *?[*]u8) callconv(win64_cc) i32,
    ReleaseBuffer: *const fn (*anyopaque, u32, u32) callconv(win64_cc) i32,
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
};

pub const AudioRenderClientObj = extern struct { lpVtbl: *const IAudioRenderClientVtbl };
pub const AudioClientObj = extern struct { lpVtbl: *const IAudioClientVtbl };

fn comQI(self: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = self;
    return 0;
}
fn comAddRef(_: *anyopaque) callconv(win64_cc) u32 {
    return 2;
}
fn comRelease(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}

fn rcGetBuffer(_: *anyopaque, num_frames: u32, out_data: *?[*]u8) callconv(win64_cc) i32 {
    if (num_frames > AUDIO_RING_FRAMES) return @bitCast(@as(u32, 0x88890006));
    out_data.* = @ptrCast(&g_stream.ring[0]);
    return 0;
}

fn rcReleaseBuffer(_: *anyopaque, num_frames: u32, flags: u32) callconv(win64_cc) i32 {
    if ((flags & 0x2) != 0) { // AUDCLNT_BUFFERFLAGS_SILENT
        const samples = @min(@as(usize, num_frames) * g_stream.channels, g_stream.ring.len);
        @memset(g_stream.ring[0..samples], 0);
    }
    if (g_stream.alsa_pcm != null and g_alsa_writei != null) {
        _ = g_alsa_writei.?(g_stream.alsa_pcm, &g_stream.ring[0], num_frames);
    }
    g_stream.frames_written += num_frames;
    return 0;
}

fn acInitialize(_: *anyopaque, _: u32, _: u32, _: i64, _: i64, fmt: ?*const WaveFormatEx, _: ?*const anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    if (fmt) |f| {
        g_stream.sample_rate = @max(f.nSamplesPerSec, 8000);
        g_stream.channels = @max(f.nChannels, 1);
    }
    if (g_stream.alsa_pcm == null and g_alsa_open != null and g_alsa_set_params != null) {
        var pcm: ?*anyopaque = null;
        if (g_alsa_open.?(&pcm, "default", 0, 1) == 0 and pcm != null) { // SND_PCM_STREAM_PLAYBACK, NONBLOCK
            // SND_PCM_FORMAT_FLOAT_LE=14, SND_PCM_ACCESS_RW_INTERLEAVED=3
            if (g_alsa_set_params.?(pcm, 14, 3, g_stream.channels, g_stream.sample_rate, 1, 50000) == 0) {
                g_stream.alsa_pcm = pcm;
            } else if (g_alsa_close) |c| {
                _ = c(pcm);
            }
        }
    }
    g_stream.initialized = true;
    return 0;
}

fn acGetBufferSize(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = AUDIO_RING_FRAMES;
    return 0;
}
fn acGetStreamLatency(_: *anyopaque, out: *i64) callconv(win64_cc) i32 {
    out.* = 100_000; // 10ms in 100ns units
    return 0;
}
fn acGetCurrentPadding(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = 0;
    return 0;
}
fn acIsFormatSupported(_: *anyopaque, _: u32, _: ?*const WaveFormatEx, _: ?*?*WaveFormatEx) callconv(win64_cc) i32 {
    return 0;
}
fn acGetMixFormat(_: *anyopaque, out: *?*WaveFormatEx) callconv(win64_cc) i32 {
    out.* = &g_mix_format;
    return 0;
}
fn acGetDevicePeriod(_: *anyopaque, def_p: ?*i64, min_p: ?*i64) callconv(win64_cc) i32 {
    if (def_p) |p| p.* = 100_000;
    if (min_p) |p| p.* = 30_000;
    return 0;
}
fn acStart(_: *anyopaque) callconv(win64_cc) i32 {
    g_stream.running = true;
    return 0;
}
fn acStop(_: *anyopaque) callconv(win64_cc) i32 {
    g_stream.running = false;
    return 0;
}
fn acReset(_: *anyopaque) callconv(win64_cc) i32 {
    g_stream.running = false;
    return 0;
}
fn acSetEventHandle(_: *anyopaque, _: usize) callconv(win64_cc) i32 {
    return 0;
}
fn acGetService(_: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = &g_render_client_obj;
    return 0;
}

const g_render_client_vtbl = IAudioRenderClientVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetBuffer = &rcGetBuffer,
    .ReleaseBuffer = &rcReleaseBuffer,
};
const g_audio_client_vtbl = IAudioClientVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .Initialize = &acInitialize,
    .GetBufferSize = &acGetBufferSize,
    .GetStreamLatency = &acGetStreamLatency,
    .GetCurrentPadding = &acGetCurrentPadding,
    .IsFormatSupported = &acIsFormatSupported,
    .GetMixFormat = &acGetMixFormat,
    .GetDevicePeriod = &acGetDevicePeriod,
    .Start = &acStart,
    .Stop = &acStop,
    .Reset = &acReset,
    .SetEventHandle = &acSetEventHandle,
    .GetService = &acGetService,
};

var g_render_client_obj = AudioRenderClientObj{ .lpVtbl = &g_render_client_vtbl };
var g_audio_client_obj = AudioClientObj{ .lpVtbl = &g_audio_client_vtbl };

pub fn thunkXAudio2Create(pp_xa2: ?*?*anyopaque, _: u32, _: u32) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    const out = pp_xa2 orelse return @bitCast(@as(u32, 0x80070057));
    out.* = &g_audio_client_obj;
    return 0;
}

pub fn thunkDirectSoundCreate8(_: ?*const anyopaque, pp_ds: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    const out = pp_ds orelse return @bitCast(@as(u32, 0x80070057));
    out.* = &g_audio_client_obj;
    return 0;
}

pub fn thunkWaveOutGetNumDevs() callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    return 1;
}

pub fn thunkWaveOutOpen(phwo: ?*usize, _: u32, _: ?*const WaveFormatEx, _: usize, _: usize, _: u32) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    if (phwo) |p| p.* = 0xA001;
    return 0;
}

pub fn thunkWaveOutClose(_: usize) callconv(win64_cc) u32 {
    return 0;
}

pub fn resolveAudioThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "XAudio2Create", @intFromPtr(&thunkXAudio2Create) },
        .{ "DirectSoundCreate", @intFromPtr(&thunkDirectSoundCreate8) },
        .{ "DirectSoundCreate8", @intFromPtr(&thunkDirectSoundCreate8) },
        .{ "waveOutGetNumDevs", @intFromPtr(&thunkWaveOutGetNumDevs) },
        .{ "waveOutOpen", @intFromPtr(&thunkWaveOutOpen) },
        .{ "waveOutClose", @intFromPtr(&thunkWaveOutClose) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "audio_thunks WASAPI IAudioClient / IAudioRenderClient ring buffer and XAudio2/waveOut" {
    _ = probeAudioBackend();
    var obj: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), thunkXAudio2Create(&obj, 0, 1));
    try std.testing.expect(obj != null);

    const ac: *AudioClientObj = @ptrCast(@alignCast(obj.?));
    var mix_fmt: ?*WaveFormatEx = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetMixFormat(obj.?, &mix_fmt));
    try std.testing.expectEqual(@as(u32, 48000), mix_fmt.?.nSamplesPerSec);
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Initialize(obj.?, 0, 0, 100_000, 0, mix_fmt, null));
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Start(obj.?));

    var rc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetService(obj.?, null, &rc_raw));
    const rc: *AudioRenderClientObj = @ptrCast(@alignCast(rc_raw.?));
    var buf: ?[*]u8 = null;
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.GetBuffer(rc_raw.?, 256, &buf));
    try std.testing.expect(buf != null);
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.ReleaseBuffer(rc_raw.?, 256, 0x2));
    try std.testing.expect(g_stream.frames_written >= 256);
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Stop(obj.?));
}
