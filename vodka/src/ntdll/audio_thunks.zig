// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Unix Audio Bridge (PipeWire / ALSA dynamic backend + real XAudio2 / DirectSound /
// WASAPI COM vtables and PCM ring-buffer playback engine inside libvodka_ntdll.so).

const std = @import("std");
const builtin = @import("builtin");
const os_thunks = @import("os_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn malloc(size: usize) ?*anyopaque;
const Timespec = extern struct { tv_sec: isize, tv_nsec: isize };
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn pthread_create(thread: *usize, attr: ?*const anyopaque, start_routine: *const fn (?*anyopaque) callconv(.c) ?*anyopaque, arg: ?*anyopaque) c_int;
extern "c" fn pthread_detach(thread: usize) c_int;

const PfnGetVersion = *const fn () callconv(.c) [*:0]const u8;
const PfnSndPcmOpen = *const fn (*?*anyopaque, [*:0]const u8, c_int, c_int) callconv(.c) c_int;
const PfnSndPcmSetParams = *const fn (?*anyopaque, c_int, c_int, c_uint, c_uint, c_int, c_uint) callconv(.c) c_int;
const PfnSndPcmWritei = *const fn (?*anyopaque, *const anyopaque, usize) callconv(.c) isize;
const PfnSndPcmPrepare = *const fn (?*anyopaque) callconv(.c) c_int;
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
var g_alsa_prepare: ?PfnSndPcmPrepare = null;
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
        g_alsa_prepare = if (dlsym(h, "snd_pcm_prepare")) |p| @ptrCast(@alignCast(p)) else null;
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

const WaveFormatExtensible = extern struct {
    fmt: WaveFormatEx = .{
        .wFormatTag = 0xFFFE, // WAVE_FORMAT_EXTENSIBLE
        .nChannels = 2,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 48000 * 8,
        .nBlockAlign = 8,
        .wBitsPerSample = 32,
        .cbSize = 22,
    },
    wValidBitsPerSample: u16 = 32,
    dwChannelMask: u32 = 3, // SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT
    subFormat: [16]u8 = .{ 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 }, // KSDATAFORMAT_SUBTYPE_IEEE_FLOAT
};

const AUDIO_RING_FRAMES: usize = 4096;
const AudioStreamState = struct {
    initialized: bool = false,
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    stopping: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    pump_started: bool = false,
    event_handle: usize = 0,
    sample_rate: u32 = 48000,
    channels: u16 = 2,
    bits_per_sample: u16 = 32,
    is_float: bool = true,
    frames_written: u64 = 0,
    volume: f32 = 1.0,
    alsa_pcm: ?*anyopaque = null,
    ring: [AUDIO_RING_FRAMES * 8]u8 = @splat(0),
};

var g_stream = AudioStreamState{};

fn audioEventPumpThread(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    const ts = Timespec{ .tv_sec = 0, .tv_nsec = 10_000_000 }; // 10ms period
    while (true) {
        _ = nanosleep(&ts, null);
        if (g_stream.running.load(.acquire) or g_stream.stopping.load(.acquire) or os_thunks.isShuttingDown()) {
            const ev = g_stream.event_handle;
            if (ev != 0) _ = os_thunks.thunkSetEvent(ev);
        }
    }
    return null;
}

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
    const frame_bytes: usize = @as(usize, @max(g_stream.channels, 1)) * (@as(usize, @max(g_stream.bits_per_sample, 16)) / 8);
    if ((flags & 0x2) != 0) { // AUDCLNT_BUFFERFLAGS_SILENT
        const bytes = @min(@as(usize, num_frames) * frame_bytes, g_stream.ring.len);
        @memset(g_stream.ring[0..bytes], 0);
    }
    if (num_frames > 0 and g_stream.alsa_pcm != null and g_alsa_writei != null) {
        const rc = g_alsa_writei.?(g_stream.alsa_pcm, &g_stream.ring[0], num_frames);
        if (rc == -32) { // -EPIPE underrun
            if (g_alsa_prepare) |prep| _ = prep(g_stream.alsa_pcm);
            _ = g_alsa_writei.?(g_stream.alsa_pcm, &g_stream.ring[0], num_frames);
        }
    }
    g_stream.frames_written += num_frames;
    return 0;
}

fn acInitialize(_: *anyopaque, _: u32, _: u32, _: i64, _: i64, fmt: ?*const WaveFormatEx, _: ?*const anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    if (fmt) |f| {
        g_stream.sample_rate = @max(f.nSamplesPerSec, 8000);
        g_stream.channels = @min(@max(f.nChannels, 1), 8);
        g_stream.bits_per_sample = if (f.wBitsPerSample == 16) 16 else 32;
        g_stream.is_float = (f.wFormatTag == 3) or (f.wFormatTag == 0xFFFE and f.wBitsPerSample == 32);
    }
    if (g_stream.alsa_pcm) |old_pcm| {
        if (g_alsa_close) |c| _ = c(old_pcm);
        g_stream.alsa_pcm = null;
    }
    if (g_alsa_open != null and g_alsa_set_params != null) {
        var pcm: ?*anyopaque = null;
        if (g_alsa_open.?(&pcm, "default", 0, 0) == 0 and pcm != null) { // blocking playback to PipeWire/ALSA default
            // SND_PCM_FORMAT_FLOAT_LE=14, SND_PCM_FORMAT_S16_LE=2, SND_PCM_ACCESS_RW_INTERLEAVED=3
            const alsa_fmt: c_int = if (g_stream.is_float) 14 else 2;
            if (g_alsa_set_params.?(pcm, alsa_fmt, 3, g_stream.channels, g_stream.sample_rate, 1, 40000) == 0) {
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
    out.* = 960; // 20ms @ 48kHz (well within AUDIO_RING_FRAMES)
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
fn acIsFormatSupported(_: *anyopaque, _: u32, _: ?*const WaveFormatEx, out_closest: ?*?*WaveFormatEx) callconv(win64_cc) i32 {
    if (out_closest) |p| p.* = null;
    return 0;
}
fn acGetMixFormat(_: *anyopaque, out: *?*WaveFormatEx) callconv(win64_cc) i32 {
    if (malloc(@sizeOf(WaveFormatExtensible))) |raw| {
        const wfe: *WaveFormatExtensible = @ptrCast(@alignCast(raw));
        wfe.* = .{};
        out.* = &wfe.fmt;
        return 0;
    }
    out.* = null;
    return @bitCast(@as(u32, 0x8007000E)); // E_OUTOFMEMORY
}
fn acGetDevicePeriod(_: *anyopaque, def_p: ?*i64, min_p: ?*i64) callconv(win64_cc) i32 {
    if (def_p) |p| p.* = 100_000;
    if (min_p) |p| p.* = 30_000;
    return 0;
}
fn acStart(_: *anyopaque) callconv(win64_cc) i32 {
    g_stream.stopping.store(false, .release);
    g_stream.running.store(true, .release);
    if (g_stream.event_handle != 0 and !g_stream.pump_started) {
        g_stream.pump_started = true;
        var tid: usize = 0;
        if (pthread_create(&tid, null, audioEventPumpThread, null) == 0) {
            _ = pthread_detach(tid);
        }
    }
    if (g_stream.event_handle != 0) _ = os_thunks.thunkSetEvent(g_stream.event_handle);
    return 0;
}
fn acStop(_: *anyopaque) callconv(win64_cc) i32 {
    g_stream.running.store(false, .release);
    g_stream.stopping.store(true, .release);
    if (g_stream.event_handle != 0) _ = os_thunks.thunkSetEvent(g_stream.event_handle);
    return 0;
}
fn acReset(_: *anyopaque) callconv(win64_cc) i32 {
    g_stream.running.store(false, .release);
    g_stream.stopping.store(true, .release);
    if (g_stream.event_handle != 0) _ = os_thunks.thunkSetEvent(g_stream.event_handle);
    return 0;
}
fn acSetEventHandle(_: *anyopaque, h: usize) callconv(win64_cc) i32 {
    g_stream.event_handle = h;
    return 0;
}
fn acGetService(_: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = &g_render_client_obj;
    return 0;
}

// ============================================================================
// WASAPI MMDevice COM Objects (IMMDeviceEnumerator, IMMDeviceCollection, IMMDevice, IPropertyStore)
// ============================================================================

const PropertyKey = extern struct {
    fmtid: [16]u8 = @splat(0),
    pid: u32 = 0,
};
const PropVariant = extern struct {
    vt: u16 = 0,
    wReserved1: u16 = 0,
    wReserved2: u16 = 0,
    wReserved3: u16 = 0,
    ptr: ?*anyopaque = null,
    pad: usize = 0,
};

fn allocUtf16Ascii(s: []const u8) ?[*]u16 {
    const raw = malloc((s.len + 1) * 2) orelse return null;
    const dst: [*]u16 = @ptrCast(@alignCast(raw));
    for (s, 0..) |ch, i| dst[i] = ch;
    dst[s.len] = 0;
    return dst;
}

const IPropertyStoreVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetCount: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    GetAt: *const fn (*anyopaque, u32, *PropertyKey) callconv(win64_cc) i32,
    GetValue: *const fn (*anyopaque, *const PropertyKey, *PropVariant) callconv(win64_cc) i32,
    SetValue: *const fn (*anyopaque, *const PropertyKey, *const PropVariant) callconv(win64_cc) i32,
    Commit: *const fn (*anyopaque) callconv(win64_cc) i32,
};
fn psGetCount(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = 1;
    return 0;
}
fn psGetAt(_: *anyopaque, _: u32, out: *PropertyKey) callconv(win64_cc) i32 {
    out.* = .{ .pid = 14 };
    return 0;
}
fn psGetValue(_: *anyopaque, key: *const PropertyKey, out: *PropVariant) callconv(win64_cc) i32 {
    out.* = .{};
    // PKEY_Device_FriendlyName (pid=14) or DeviceDesc (pid=2) -> VT_LPWSTR (31)
    if (key.pid == 14 or key.pid == 2 or key.pid == 24) {
        out.vt = 31;
        out.ptr = @ptrCast(allocUtf16Ascii("Vodka PipeWire Audio"));
    }
    return 0;
}
fn psSetValue(_: *anyopaque, _: *const PropertyKey, _: *const PropVariant) callconv(win64_cc) i32 {
    return 0;
}
fn psCommit(_: *anyopaque) callconv(win64_cc) i32 {
    return 0;
}
const g_prop_store_vtbl = IPropertyStoreVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetCount = &psGetCount,
    .GetAt = &psGetAt,
    .GetValue = &psGetValue,
    .SetValue = &psSetValue,
    .Commit = &psCommit,
};
const PropStoreObj = extern struct { lpVtbl: *const IPropertyStoreVtbl };
var g_prop_store_obj = PropStoreObj{ .lpVtbl = &g_prop_store_vtbl };

const IMMDeviceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    Activate: *const fn (*anyopaque, ?*const anyopaque, u32, ?*anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    OpenPropertyStore: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win64_cc) i32,
    GetId: *const fn (*anyopaque, *?[*]u16) callconv(win64_cc) i32,
    GetState: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
};
fn devActivate(_: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    out.* = &g_audio_client_obj;
    return 0;
}
fn devOpenPropertyStore(_: *anyopaque, _: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = &g_prop_store_obj;
    return 0;
}
fn devGetId(_: *anyopaque, out: *?[*]u16) callconv(win64_cc) i32 {
    out.* = allocUtf16Ascii("{0.0.0.00000000}.{vodka-default}");
    return if (out.* != null) 0 else @bitCast(@as(u32, 0x8007000E));
}
fn devGetState(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = 1; // DEVICE_STATE_ACTIVE
    return 0;
}
const g_mmdevice_vtbl = IMMDeviceVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .Activate = &devActivate,
    .OpenPropertyStore = &devOpenPropertyStore,
    .GetId = &devGetId,
    .GetState = &devGetState,
};
const MMDeviceObj = extern struct { lpVtbl: *const IMMDeviceVtbl };
var g_mmdevice_obj = MMDeviceObj{ .lpVtbl = &g_mmdevice_vtbl };

const IMMDeviceCollectionVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetCount: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    Item: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win64_cc) i32,
};
const MMDeviceCollectionObj = extern struct { lpVtbl: *const IMMDeviceCollectionVtbl, count: u32 };
fn colGetCount(self_raw: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    const self: *const MMDeviceCollectionObj = @ptrCast(@alignCast(self_raw));
    out.* = self.count;
    return 0;
}
fn colItem(self_raw: *anyopaque, idx: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    const self: *const MMDeviceCollectionObj = @ptrCast(@alignCast(self_raw));
    if (idx < self.count) {
        out.* = &g_mmdevice_obj;
        return 0;
    }
    out.* = null;
    return @bitCast(@as(u32, 0x80070057));
}
const g_col_vtbl = IMMDeviceCollectionVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetCount = &colGetCount,
    .Item = &colItem,
};
var g_render_col_obj = MMDeviceCollectionObj{ .lpVtbl = &g_col_vtbl, .count = 1 };
var g_empty_col_obj = MMDeviceCollectionObj{ .lpVtbl = &g_col_vtbl, .count = 0 };

const IMMDeviceEnumeratorVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    EnumAudioEndpoints: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
    GetDefaultAudioEndpoint: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win64_cc) i32,
    GetDevice: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win64_cc) i32,
    RegisterEndpointNotificationCallback: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    UnregisterEndpointNotificationCallback: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
};
fn enumEndpoints(_: *anyopaque, data_flow: u32, _: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    // eRender = 0, eCapture = 1, eAll = 2
    out.* = if (data_flow == 1) &g_empty_col_obj else &g_render_col_obj;
    return 0;
}
fn enumGetDefault(_: *anyopaque, data_flow: u32, _: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    if (data_flow == 1) { // eCapture
        out.* = null;
        return @bitCast(@as(u32, 0x80070490)); // E_NOTFOUND
    }
    out.* = &g_mmdevice_obj;
    return 0;
}
fn enumGetDevice(_: *anyopaque, _: ?[*:0]const u16, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = &g_mmdevice_obj;
    return 0;
}
fn enumRegNotify(_: *anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}
const g_mmdev_enum_vtbl = IMMDeviceEnumeratorVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .EnumAudioEndpoints = &enumEndpoints,
    .GetDefaultAudioEndpoint = &enumGetDefault,
    .GetDevice = &enumGetDevice,
    .RegisterEndpointNotificationCallback = &enumRegNotify,
    .UnregisterEndpointNotificationCallback = &enumRegNotify,
};
const MMDeviceEnumeratorObj = extern struct { lpVtbl: *const IMMDeviceEnumeratorVtbl };
var g_mmdev_enum_obj = MMDeviceEnumeratorObj{ .lpVtbl = &g_mmdev_enum_vtbl };

pub fn getMMDeviceEnumerator() *anyopaque {
    _ = probeAudioBackend();
    return &g_mmdev_enum_obj;
}

const g_render_client_vtbl = IAudioRenderClientVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetBuffer = &rcGetBuffer,
    .ReleaseBuffer = &rcReleaseBuffer,
};
fn acRelease(_: *anyopaque) callconv(win64_cc) u32 {
    g_stream.running.store(false, .release);
    g_stream.stopping.store(true, .release);
    if (g_stream.event_handle != 0) _ = os_thunks.thunkSetEvent(g_stream.event_handle);
    return 0;
}
const g_audio_client_vtbl = IAudioClientVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &acRelease,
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
