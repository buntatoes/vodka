// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Unix Audio Bridge (PipeWire / ALSA dynamic backend + real XAudio2 / DirectSound /
// WASAPI COM vtables and PCM ring-buffer playback engine inside libvodka_ntdll.so).

const std = @import("std");
const builtin = @import("builtin");
const os_thunks = @import("os_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

// Shoving Windows XAudio2/WASAPI PCM rings into PipeWire/ALSA in real time — one underrun and the speakers sound like a microwave full of forks screaming in Morse code.
const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn malloc(size: usize) ?*anyopaque;
extern "c" fn free(ptr: ?*anyopaque) void;
const Timespec = extern struct { tv_sec: isize, tv_nsec: isize };
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn pthread_create(thread: *usize, attr: ?*const anyopaque, start_routine: *const fn (?*anyopaque) callconv(.c) ?*anyopaque, arg: ?*anyopaque) c_int;
extern "c" fn pthread_detach(thread: usize) c_int;

const PfnGetVersion = *const fn () callconv(.c) [*:0]const u8;
const PfnSndPcmOpen = *const fn (*?*anyopaque, [*:0]const u8, c_int, c_int) callconv(.c) c_int;
const PfnSndPcmSetParams = *const fn (?*anyopaque, c_int, c_int, c_uint, c_uint, c_int, c_uint) callconv(.c) c_int;
const PfnSndPcmWritei = *const fn (?*anyopaque, *const anyopaque, usize) callconv(.c) isize;
const PfnSndPcmReadi = *const fn (?*anyopaque, *anyopaque, usize) callconv(.c) isize;
const PfnSndPcmPrepare = *const fn (?*anyopaque) callconv(.c) c_int;
const PfnSndPcmClose = *const fn (?*anyopaque) callconv(.c) c_int;
const PfnSndPcmDelay = *const fn (?*anyopaque, *isize) callconv(.c) c_int;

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
var g_alsa_readi: ?PfnSndPcmReadi = null;
var g_alsa_prepare: ?PfnSndPcmPrepare = null;
var g_alsa_close: ?PfnSndPcmClose = null;
var g_alsa_delay: ?PfnSndPcmDelay = null;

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
        g_alsa_readi = if (dlsym(h, "snd_pcm_readi")) |p| @ptrCast(@alignCast(p)) else null;
        g_alsa_prepare = if (dlsym(h, "snd_pcm_prepare")) |p| @ptrCast(@alignCast(p)) else null;
        g_alsa_close = if (dlsym(h, "snd_pcm_close")) |p| @ptrCast(@alignCast(p)) else null;
        g_alsa_delay = if (dlsym(h, "snd_pcm_delay")) |p| @ptrCast(@alignCast(p)) else null;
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
    wFormatTag: u16 align(1) = 3, // WAVE_FORMAT_IEEE_FLOAT
    nChannels: u16 align(1) = 2,
    nSamplesPerSec: u32 align(1) = 48000,
    nAvgBytesPerSec: u32 align(1) = 48000 * 8,
    nBlockAlign: u16 align(1) = 8,
    wBitsPerSample: u16 align(1) = 32,
    cbSize: u16 align(1) = 0,
};

const WaveFormatExtensible = extern struct {
    fmt: WaveFormatEx align(1) = .{
        .wFormatTag = 0xFFFE, // WAVE_FORMAT_EXTENSIBLE
        .nChannels = 2,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 48000 * 8,
        .nBlockAlign = 8,
        .wBitsPerSample = 32,
        .cbSize = 22,
    },
    wValidBitsPerSample: u16 align(1) = 32,
    dwChannelMask: u32 align(1) = 3, // SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT
    subFormat: [16]u8 align(1) = .{ 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 }, // KSDATAFORMAT_SUBTYPE_IEEE_FLOAT
};

comptime {
    if (@sizeOf(WaveFormatEx) != 18) @compileError("WAVEFORMATEX must be 18 bytes (#pragma pack(1))");
    if (@sizeOf(WaveFormatExtensible) != 40) @compileError("WAVEFORMATEXTENSIBLE must be 40 bytes (#pragma pack(1))");
    if (@offsetOf(WaveFormatExtensible, "wValidBitsPerSample") != 18) @compileError("wValidBitsPerSample offset must be 18");
    if (@offsetOf(WaveFormatExtensible, "dwChannelMask") != 20) @compileError("dwChannelMask offset must be 20");
    if (@offsetOf(WaveFormatExtensible, "subFormat") != 24) @compileError("subFormat offset must be 24");
}

// Never call snd_pcm_writei on the game's mixing thread unless you enjoy turning epic orchestral scores into a blender full of angry forks.
const AUDIO_RING_FRAMES: usize = 16384;
const AUDIO_RING_MASK: usize = AUDIO_RING_FRAMES - 1;
const AudioStreamState = struct {
    initialized: bool = false,
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    stopping: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    pump_started: bool = false,
    writer_started: bool = false,
    event_handle: usize = 0,
    owner_client: ?*anyopaque = null,
    sample_rate: u32 = 48000,
    channels: u16 = 2,
    bits_per_sample: u16 = 32,
    is_float: bool = true,
    buffer_frames: u32 = 960,
    frames_written: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    ring_write_pos: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    ring_read_pos: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    alsa_delay_frames: u64 = 0,
    alsa_delay_ns: u64 = 0,
    preroll_done: bool = false,
    volume: f32 = 1.0,
    alsa_pcm: ?*anyopaque = null,

    fn frameBytes(self: *const AudioStreamState) usize {
        return @as(usize, @max(self.channels, 1)) * (@as(usize, @max(self.bits_per_sample, 16)) / 8);
    }
};

var g_stream = AudioStreamState{};
var g_audio_staging: [AUDIO_RING_FRAMES * 32]u8 = @splat(0);
var g_audio_ring: [AUDIO_RING_FRAMES * 32]u8 = @splat(0);
var g_ring_lock: std.atomic.Mutex = .unlocked;
var g_alsa_lock: std.atomic.Mutex = .unlocked;

fn nowMonotonicNs() u64 {
    var ts = Timespec{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(1, &ts);
    return @intCast(@as(i64, ts.tv_sec) * 1_000_000_000 + @as(i64, ts.tv_nsec));
}

fn estimatedAlsaDelayFramesLocked() u64 {
    if (!g_stream.running.load(.acquire)) return 0;
    const base_delay = g_stream.alsa_delay_frames;
    if (base_delay == 0) return 0;
    const base_ns = g_stream.alsa_delay_ns;
    const now_ns = nowMonotonicNs();
    if (now_ns <= base_ns) return base_delay;
    const elapsed_ns = now_ns - base_ns;
    const sr: u64 = @max(g_stream.sample_rate, 8000);
    const drained: u64 = (elapsed_ns * sr) / 1_000_000_000;
    return if (base_delay > drained) base_delay - drained else 0;
}

fn updateAlsaDelayEstimateLocked(pcm: ?*anyopaque, written_frames: usize) void {
    var measured: u64 = 0;
    if (pcm != null) {
        if (g_alsa_delay) |delay_fn| {
            var d: isize = 0;
            if (delay_fn(pcm, &d) == 0 and d > 0) {
                measured = @intCast(d);
            }
        }
    }
    if (measured == 0) {
        measured = estimatedAlsaDelayFramesLocked() + written_frames;
    }
    g_stream.alsa_delay_ns = nowMonotonicNs();
    g_stream.alsa_delay_frames = measured;
}

/// Writes an entire interleaved PCM chunk to ALSA/PipeWire, continuing across
/// partial writes, `-EINTR` / `-EAGAIN`, and `-EPIPE` / `-ESTRPIPE` recovery so
/// individual audio frames are never silently dropped mid-buffer.
pub fn writeAlsaFramesWithRetry(
    pcm: ?*anyopaque,
    write_fn: PfnSndPcmWritei,
    prepare_fn: ?PfnSndPcmPrepare,
    data: [*]const u8,
    frame_bytes: usize,
    frame_count: usize,
) usize {
    if (frame_count == 0 or frame_bytes == 0) return 0;
    var sent: usize = 0;
    var retries: u32 = 0;
    const eagain_ts = Timespec{ .tv_sec = 0, .tv_nsec = 1_000_000 };
    while (sent < frame_count and retries < 32) {
        const ptr: *const anyopaque = @ptrCast(data + sent * frame_bytes);
        const rc = write_fn(pcm, ptr, frame_count - sent);
        if (rc > 0) {
            sent += @intCast(rc);
            continue;
        }
        retries += 1;
        if (rc == -4) { // -EINTR
            continue;
        }
        if (rc == -11) { // -EAGAIN
            _ = nanosleep(&eagain_ts, null);
            continue;
        }
        if (rc == -32 or rc == -86) { // -EPIPE underrun / -ESTRPIPE suspended
            if (prepare_fn) |prep| _ = prep(pcm);
            continue;
        }
        break;
    }
    return sent;
}

fn audioEventPumpThread(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    _ = os_thunks.splitCurrentThreadGuardPage();
    const ts = Timespec{ .tv_sec = 0, .tv_nsec = 10_000_000 }; // 10ms period matching GetDevicePeriod
    while (true) {
        _ = nanosleep(&ts, null);
        if (g_stream.running.load(.acquire) or g_stream.stopping.load(.acquire) or os_thunks.isShuttingDown()) {
            const ev = g_stream.event_handle;
            if (ev != 0) _ = os_thunks.thunkSetEvent(ev);
        }
    }
    return null;
}

fn audioPlaybackThread(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    _ = os_thunks.splitCurrentThreadGuardPage();
    const idle_ts = Timespec{ .tv_sec = 0, .tv_nsec = 2_000_000 }; // 2ms poll when idle/stopped
    const null_drain_ts = Timespec{ .tv_sec = 0, .tv_nsec = 10_000_000 }; // 10ms realtime pace when headless
    var local_buf: [960 * 32]u8 = undefined;
    var preroll_buf: [480 * 32]u8 = @splat(0);
    while (true) {
        if (os_thunks.isShuttingDown() or !g_stream.running.load(.acquire) or g_stream.stopping.load(.acquire)) {
            _ = nanosleep(&idle_ts, null);
            continue;
        }

        while (!g_alsa_lock.tryLock()) std.atomic.spinLoopHint();
        const pcm = g_stream.alsa_pcm;
        const write_fn = g_alsa_writei;
        if (pcm == null or write_fn == null) {
            g_alsa_lock.unlock();
            _ = nanosleep(&null_drain_ts, null);
            if (g_stream.running.load(.acquire) and !g_stream.stopping.load(.acquire)) {
                while (!g_ring_lock.tryLock()) std.atomic.spinLoopHint();
                const w = g_stream.ring_write_pos.load(.monotonic);
                const r = g_stream.ring_read_pos.load(.monotonic);
                if (w > r) {
                    const step: u64 = @min(w - r, @max(@as(u64, g_stream.sample_rate) / 100, 1));
                    g_stream.ring_read_pos.store(r + step, .release);
                }
                g_ring_lock.unlock();
            }
            continue;
        }

        // Pace draining g_audio_ring against real PipeWire/ALSA playback delay (~80ms high-water)
        // so clients see steady backpressure without overflowing ALSA or starving during frame hitches.
        const high_water: u64 = @max(@as(u64, g_stream.sample_rate) / 12, 3840);
        if (estimatedAlsaDelayFramesLocked() >= high_water) {
            g_alsa_lock.unlock();
            _ = nanosleep(&idle_ts, null);
            continue;
        }

        while (!g_ring_lock.tryLock()) std.atomic.spinLoopHint();
        const w = g_stream.ring_write_pos.load(.monotonic);
        const r = g_stream.ring_read_pos.load(.monotonic);
        const avail = if (w > r) w - r else 0;
        if (avail == 0) {
            g_ring_lock.unlock();
            g_alsa_lock.unlock();
            _ = nanosleep(&idle_ts, null);
            continue;
        }
        const chunk_frames: usize = @intCast(@min(avail, @as(u64, 960)));
        const fb = g_stream.frameBytes();
        const start_slot: usize = @intCast(r & AUDIO_RING_MASK);
        const first_frames = @min(chunk_frames, AUDIO_RING_FRAMES - start_slot);
        const second_frames = chunk_frames - first_frames;
        @memcpy(local_buf[0 .. first_frames * fb], g_audio_ring[start_slot * fb ..][0 .. first_frames * fb]);
        if (second_frames > 0) {
            @memcpy(local_buf[first_frames * fb ..][0 .. second_frames * fb], g_audio_ring[0 .. second_frames * fb]);
        }
        g_stream.ring_read_pos.store(r + chunk_frames, .release);
        const remaining_ring = avail - chunk_frames;
        g_ring_lock.unlock();

        // One-time initial silence pre-roll before the very first active audio chunk so PipeWire/ALSA
        // starts with an initial cushion rather than immediately hitting -EPIPE on the first quantum.
        if (!g_stream.preroll_done) {
            g_stream.preroll_done = true;
            const preroll_frames: usize = @min(@as(usize, @max(g_stream.sample_rate / 100, 240)), 480);
            const psent = writeAlsaFramesWithRetry(pcm, write_fn.?, g_alsa_prepare, &preroll_buf, fb, preroll_frames);
            updateAlsaDelayEstimateLocked(pcm, psent);
        }

        const written = writeAlsaFramesWithRetry(pcm, write_fn.?, g_alsa_prepare, &local_buf, fb, chunk_frames);
        updateAlsaDelayEstimateLocked(pcm, written);
        if (audioTraceEnabled() and g_alsa_write_trace < 12) {
            g_alsa_write_trace += 1;
            std.debug.print("vodka-audio: PlaybackThread chunk={d} written={d} rem_ring={d} delay={d}\n", .{ chunk_frames, written, remaining_ring, g_stream.alsa_delay_frames });
        }
        g_alsa_lock.unlock();

        // Wake event-driven WASAPI clients promptly when ring buffer space opens up.
        if (remaining_ring < @max(g_stream.buffer_frames, 480)) {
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
    // IAudioClient2 (slots 15..17)
    IsOffloadCapable: *const fn (*anyopaque, u32, *i32) callconv(win64_cc) i32,
    SetClientProperties: *const fn (*anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    GetBufferSizeLimits: *const fn (*anyopaque, ?*const WaveFormatEx, i32, ?*i64, ?*i64) callconv(win64_cc) i32,
    // IAudioClient3 (slots 18..20)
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
const CAPTURE_RING_FRAMES: usize = 8192;
const CAPTURE_RING_MASK: usize = CAPTURE_RING_FRAMES - 1;
const CAPTURE_MAX_PACKET_FRAMES: usize = 2048;

const CaptureClientState = struct {
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(1),
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    destroyed: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    thread_started: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    event_handle: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
    ring_lock: std.atomic.Mutex = .unlocked,
    ring_write_pos: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    ring_read_pos: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    dev_pos: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    sample_rate: u32 = 48000,
    channels: u16 = 2,
    bits_per_sample: u16 = 32,
    is_float: bool = true,
    frame_bytes: usize = 8,
    period_frames: usize = 480,
    has_hardware: bool = false,
    alsa_pcm: ?*anyopaque = null,
    ring: [CAPTURE_RING_FRAMES * 16]u8 = @splat(0),
    staging: [CAPTURE_MAX_PACKET_FRAMES * 16]u8 = @splat(0),

    fn retain(self: *CaptureClientState) void {
        _ = self.ref_count.fetchAdd(1, .acq_rel);
    }

    fn release(self: *CaptureClientState) void {
        if (self.ref_count.fetchSub(1, .acq_rel) == 1) {
            if (self.alsa_pcm) |p| {
                if (g_alsa_close) |c| _ = c(p);
                self.alsa_pcm = null;
            }
            std.heap.c_allocator.destroy(self);
        }
    }
};

fn openAlsaCapturePcm(channels: u16, sample_rate: u32, bits_per_sample: u16, is_float: bool, latency_us: c_uint) ?*anyopaque {
    const open_fn = g_alsa_open orelse return null;
    const set_params_fn = g_alsa_set_params orelse return null;
    // SND_PCM_STREAM_CAPTURE=1, SND_PCM_FORMAT_FLOAT_LE=14, SND_PCM_FORMAT_S32_LE=10, SND_PCM_FORMAT_S16_LE=2
    const alsa_fmt: c_int = if (is_float) 14 else if (bits_per_sample == 32) 10 else 2;
    const devs = [_][*:0]const u8{ "default", "pipewire", "pulse" };
    for (devs) |dev_name| {
        var pcm: ?*anyopaque = null;
        if (open_fn(&pcm, dev_name, 1, 0) == 0 and pcm != null) {
            if (set_params_fn(pcm, alsa_fmt, 3, channels, sample_rate, 1, latency_us) == 0) {
                return pcm;
            }
            if (g_alsa_close) |c| _ = c(pcm);
        }
    }
    return null;
}

pub fn readAlsaFramesWithRetry(
    pcm: ?*anyopaque,
    read_fn: PfnSndPcmReadi,
    prepare_fn: ?PfnSndPcmPrepare,
    dst: [*]u8,
    frame_bytes: usize,
    frame_count: usize,
) usize {
    if (frame_count == 0 or frame_bytes == 0) return 0;
    var got: usize = 0;
    var retries: u32 = 0;
    const eagain_ts = Timespec{ .tv_sec = 0, .tv_nsec = 1_000_000 };
    while (got < frame_count and retries < 32) {
        const ptr: *anyopaque = @ptrCast(dst + got * frame_bytes);
        const rc = read_fn(pcm, ptr, frame_count - got);
        if (rc > 0) {
            got += @intCast(rc);
            continue;
        }
        retries += 1;
        if (rc == -4) continue; // -EINTR
        if (rc == -11) { // -EAGAIN
            _ = nanosleep(&eagain_ts, null);
            continue;
        }
        if (rc == -32 or rc == -86) { // -EPIPE overrun / -ESTRPIPE suspended
            if (prepare_fn) |prep| _ = prep(pcm);
            continue;
        }
        break;
    }
    return got;
}

fn audioCaptureThread(raw_arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    _ = os_thunks.splitCurrentThreadGuardPage();
    const st: *CaptureClientState = @ptrCast(@alignCast(raw_arg.?));
    defer st.release();

    const idle_ts = Timespec{ .tv_sec = 0, .tv_nsec = 5_000_000 };
    const sim_ts = Timespec{ .tv_sec = 0, .tv_nsec = 10_000_000 };
    var local_buf: [960 * 16]u8 = @splat(0);

    while (!st.destroyed.load(.acquire) and !os_thunks.isShuttingDown()) {
        if (!st.running.load(.acquire)) {
            _ = nanosleep(&idle_ts, null);
            continue;
        }

        const fb: usize = @min(@max(st.frame_bytes, 2), 16);
        const want: usize = @min(@max(st.period_frames, 64), 960);
        var captured: usize = 0;

        if (st.alsa_pcm != null and g_alsa_readi != null) {
            captured = readAlsaFramesWithRetry(st.alsa_pcm, g_alsa_readi.?, g_alsa_prepare, &local_buf, fb, want);
            if (captured == 0) {
                _ = nanosleep(&idle_ts, null);
                continue;
            }
        } else {
            _ = nanosleep(&sim_ts, null);
            @memset(local_buf[0 .. want * fb], 0);
            captured = want;
        }

        while (!st.ring_lock.tryLock()) std.atomic.spinLoopHint();
        const w = st.ring_write_pos.load(.monotonic);
        const r = st.ring_read_pos.load(.monotonic);
        if (w >= r and (w - r) + captured > CAPTURE_RING_FRAMES) {
            st.ring_read_pos.store((w + captured) - CAPTURE_RING_FRAMES, .monotonic);
        }
        const start_slot: usize = @intCast(w & CAPTURE_RING_MASK);
        const first_frames = @min(captured, CAPTURE_RING_FRAMES - start_slot);
        const second_frames = captured - first_frames;
        @memcpy(st.ring[start_slot * fb ..][0 .. first_frames * fb], local_buf[0 .. first_frames * fb]);
        if (second_frames > 0) {
            @memcpy(st.ring[0 .. second_frames * fb], local_buf[first_frames * fb ..][0 .. second_frames * fb]);
        }
        st.ring_write_pos.store(w + captured, .release);
        st.ring_lock.unlock();

        const ev = st.event_handle.load(.acquire);
        if (ev != 0) _ = os_thunks.thunkSetEvent(ev);
    }
    return null;
}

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
    cap_state: ?*CaptureClientState = null,
    render_client: AudioRenderClientObj = .{ .lpVtbl = &g_render_client_vtbl, .owner = null },
    capture_client: AudioCaptureClientObj = .{ .lpVtbl = &g_capture_client_vtbl, .owner = null },

    fn clientFrameBytes(self: *const AudioClientObj) usize {
        return @as(usize, @max(self.channels, 1)) * (@as(usize, @max(self.bits_per_sample, 16)) / 8);
    }
};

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

fn clkGetFrequency(_: *anyopaque, out: *u64) callconv(win64_cc) i32 {
    out.* = @max(g_stream.sample_rate, 8000);
    return 0;
}
fn clkGetPosition(_: *anyopaque, out_pos: *u64, out_qpc: ?*u64) callconv(win64_cc) i32 {
    const r = g_stream.ring_read_pos.load(.acquire);
    const w = g_stream.frames_written.load(.acquire);
    out_pos.* = if (r > 0) r else w;
    if (out_qpc) |qp| {
        var ts = Timespec{ .tv_sec = 0, .tv_nsec = 0 };
        _ = clock_gettime(1, &ts); // CLOCK_MONOTONIC
        const ns: u64 = @intCast(@as(i64, ts.tv_sec) * 1_000_000_000 + @as(i64, ts.tv_nsec));
        qp.* = ns / 100; // 100ns units
    }
    return 0;
}
fn clkGetCharacteristics(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = 1; // AUDIOCLOCK_CHARACTERISTIC_FIXED_FREQ
    return 0;
}
const g_audio_clock_vtbl = IAudioClockVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetFrequency = &clkGetFrequency,
    .GetPosition = &clkGetPosition,
    .GetCharacteristics = &clkGetCharacteristics,
};
var g_audio_clock_obj = AudioClockObj{ .lpVtbl = &g_audio_clock_vtbl };

var g_alsa_write_trace: u32 = 0;
var g_pad_trace: u32 = 0;

fn rcGetBuffer(self_raw: *anyopaque, num_frames: u32, out_data: *?[*]u8) callconv(win64_cc) i32 {
    const rc: *AudioRenderClientObj = @ptrCast(@alignCast(self_raw));
    if (audioTraceEnabled() and g_rc_trace_count < 16) {
        std.debug.print("vodka-audio: WASAPI GetBuffer req={d}\n", .{num_frames});
    }
    if (rc.owner) |owner| {
        if (owner.is_primary == 0) {
            const need = @as(usize, num_frames) * owner.clientFrameBytes();
            if (need == 0) {
                out_data.* = @ptrCast(&g_secondary_silence[0]);
                return 0;
            }
            if (owner.staging_ptr == null or owner.staging_bytes < need) {
                if (owner.staging_ptr) |old| free(@ptrCast(old));
                owner.staging_ptr = null;
                owner.staging_bytes = 0;
                const raw = malloc(need) orelse return @bitCast(@as(u32, 0x8007000E));
                owner.staging_ptr = @ptrCast(raw);
                owner.staging_bytes = need;
            }
            out_data.* = owner.staging_ptr;
            return 0;
        }
    }
    if (num_frames > AUDIO_RING_FRAMES) return @bitCast(@as(u32, 0x88890006));
    out_data.* = @ptrCast(&g_audio_staging[0]);
    return 0;
}

var g_secondary_silence: [4096]u8 = @splat(0);
var g_rc_trace_count: u32 = 0;
fn rcReleaseBuffer(self_raw: *anyopaque, num_frames: u32, flags: u32) callconv(win64_cc) i32 {
    const rc: *AudioRenderClientObj = @ptrCast(@alignCast(self_raw));
    if (rc.owner) |owner| {
        if (owner.is_primary == 0) {
            if (owner.event_handle != 0) _ = os_thunks.thunkSetEvent(owner.event_handle);
            return 0;
        }
    }
    if (audioTraceEnabled() and g_rc_trace_count < 8) {
        g_rc_trace_count += 1;
        std.debug.print("vodka-audio: WASAPI ReleaseBuffer frames={d} flags=0x{x} total_written={d}\n", .{ num_frames, flags, g_stream.frames_written.load(.acquire) });
    }
    const fb = g_stream.frameBytes();
    const copy_frames: usize = @min(@as(usize, num_frames), AUDIO_RING_FRAMES);
    const total_bytes = copy_frames * fb;
    if ((flags & 0x2) != 0 or g_simple_mute != 0) { // AUDCLNT_BUFFERFLAGS_SILENT or muted
        @memset(g_audio_staging[0..total_bytes], 0);
    } else if (g_simple_vol < 0.999) {
        const gain: f32 = std.math.clamp(g_simple_vol, 0.0, 1.0);
        if (g_stream.is_float and g_stream.bits_per_sample == 32) {
            const count = total_bytes / 4;
            const samples: [*]align(1) f32 = @ptrCast(&g_audio_staging[0]);
            for (0..count) |i| samples[i] *= gain;
        } else if (!g_stream.is_float and g_stream.bits_per_sample == 16) {
            const count = total_bytes / 2;
            const samples: [*]align(1) i16 = @ptrCast(&g_audio_staging[0]);
            for (0..count) |i| {
                const scaled = @as(f32, @floatFromInt(samples[i])) * gain;
                samples[i] = @intFromFloat(std.math.clamp(scaled, -32768.0, 32767.0));
            }
        }
    }
    if (copy_frames > 0) {
        while (!g_ring_lock.tryLock()) std.atomic.spinLoopHint();
        const w = g_stream.ring_write_pos.load(.monotonic);
        const r = g_stream.ring_read_pos.load(.monotonic);
        if (w >= r and (w - r) + copy_frames > AUDIO_RING_FRAMES) {
            g_stream.ring_read_pos.store((w + copy_frames) - AUDIO_RING_FRAMES, .monotonic);
        }
        const start_slot: usize = @intCast(w & AUDIO_RING_MASK);
        const first_frames = @min(copy_frames, AUDIO_RING_FRAMES - start_slot);
        const second_frames = copy_frames - first_frames;
        @memcpy(g_audio_ring[start_slot * fb ..][0 .. first_frames * fb], g_audio_staging[0 .. first_frames * fb]);
        if (second_frames > 0) {
            @memcpy(g_audio_ring[0 .. second_frames * fb], g_audio_staging[first_frames * fb ..][0 .. second_frames * fb]);
        }
        g_stream.ring_write_pos.store(w + copy_frames, .release);
        g_ring_lock.unlock();
    }
    _ = g_stream.frames_written.fetchAdd(num_frames, .acq_rel);
    return 0;
}

fn openAlsaPcm(channels: u16, sample_rate: u32, bits_per_sample: u16, is_float: bool, latency_us: c_uint) ?*anyopaque {
    const open_fn = g_alsa_open orelse return null;
    const set_params_fn = g_alsa_set_params orelse return null;
    // SND_PCM_FORMAT_FLOAT_LE=14, SND_PCM_FORMAT_S32_LE=10, SND_PCM_FORMAT_S16_LE=2, SND_PCM_ACCESS_RW_INTERLEAVED=3
    const alsa_fmt: c_int = if (is_float) 14 else if (bits_per_sample == 32) 10 else 2;
    const devs = [_][*:0]const u8{ "default", "pipewire", "pulse" };
    for (devs) |dev_name| {
        var pcm: ?*anyopaque = null;
        if (open_fn(&pcm, dev_name, 0, 0) == 0 and pcm != null) {
            if (set_params_fn(pcm, alsa_fmt, 3, channels, sample_rate, 1, latency_us) == 0) {
                return pcm;
            }
            if (g_alsa_close) |c| _ = c(pcm);
        }
    }
    return null;
}

pub fn openDirectAlsaPcm(channels: u16, sample_rate: u32, bits_per_sample: u16, is_float: bool, latency_us: c_uint) ?*anyopaque {
    _ = probeAudioBackend();
    return openAlsaPcm(channels, sample_rate, bits_per_sample, is_float, latency_us);
}

pub fn writeDirectAlsaPcm(pcm: ?*anyopaque, data: *const anyopaque, frames: usize) isize {
    const p = pcm orelse return -1;
    const write_fn = g_alsa_writei orelse return -1;
    const n = write_fn(p, data, frames);
    if (n < 0) {
        if (g_alsa_prepare) |prep| _ = prep(p);
        return write_fn(p, data, frames);
    }
    return n;
}

pub fn closeDirectAlsaPcm(pcm: ?*anyopaque) void {
    const p = pcm orelse return;
    if (g_alsa_close) |c| _ = c(p);
}

fn audioTraceEnabled() bool {
    return std.c.getenv("VODKA_AUDIO_TRACE") != null;
}

fn acInitialize(self_raw: *anyopaque, share_mode: u32, stream_flags: u32, hns_buf_dur: i64, hns_periodicity: i64, fmt: ?*const WaveFormatEx, _: ?*const anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    if (audioTraceEnabled()) {
        const tag: u16 = if (fmt) |f| f.wFormatTag else 0;
        const sr: u32 = if (fmt) |f| f.nSamplesPerSec else 48000;
        const ch: u16 = if (fmt) |f| f.nChannels else 2;
        const bits: u16 = if (fmt) |f| f.wBitsPerSample else 32;
        const cb: u16 = if (fmt) |f| f.cbSize else 0;
        std.debug.print("vodka-audio: WASAPI Initialize self={*} share={d} flags=0x{x} dur={d} per={d} tag=0x{x} sr={d} ch={d} bits={d} cb={d}\n", .{ self_raw, share_mode, stream_flags, hns_buf_dur, hns_periodicity, tag, sr, ch, bits, cb });
    }
    var sr_val: u32 = 48000;
    var ch_val: u16 = 2;
    var bits_val: u16 = 32;
    var is_flt: bool = true;
    if (fmt) |f| {
        sr_val = @max(f.nSamplesPerSec, 8000);
        ch_val = @min(@max(f.nChannels, 1), 8);
        bits_val = if (f.wBitsPerSample == 16) 16 else 32;
        if (f.wFormatTag == 3) {
            is_flt = true;
        } else if (f.wFormatTag == 0xFFFE and f.cbSize >= 22) {
            const wfe: *const WaveFormatExtensible = @ptrCast(@alignCast(f));
            is_flt = (wfe.subFormat[0] == 3);
        } else {
            is_flt = false;
        }
    }
    const default_frames: u64 = @as(u64, sr_val) / 50; // 20ms default (960 @ 48kHz)
    const req_frames: u64 = if (hns_buf_dur > 0)
        (@as(u64, @intCast(hns_buf_dur)) * @as(u64, sr_val)) / 10_000_000
    else
        default_frames;
    const clamped_frames: u32 = @intCast(std.math.clamp(req_frames, 480, 4096));
    self.sample_rate = sr_val;
    self.channels = ch_val;
    self.bits_per_sample = bits_val;
    self.is_float = if (is_flt) 1 else 0;
    self.buffer_frames = clamped_frames;
    self.is_capture = if (self.is_capture != 0 or (stream_flags & 0x00020000) != 0) 1 else 0; // eCapture endpoint or AUDCLNT_STREAMFLAGS_LOOPBACK
    self.render_client.owner = self;
    self.capture_client.owner = self;

    if (self.is_capture != 0) {
        self.is_primary = 0;
        if (self.cap_state) |old| {
            old.running.store(false, .release);
            old.destroyed.store(true, .release);
            old.release();
            self.cap_state = null;
        }
        const st = std.heap.c_allocator.create(CaptureClientState) catch return @bitCast(@as(u32, 0x8007000E));
        const fb = self.clientFrameBytes();
        const is_loopback = (stream_flags & 0x00020000) != 0;
        const pcm = if (!is_loopback) openAlsaCapturePcm(ch_val, sr_val, bits_val, is_flt, 40_000) else null;
        st.* = .{
            .sample_rate = sr_val,
            .channels = ch_val,
            .bits_per_sample = bits_val,
            .is_float = is_flt,
            .frame_bytes = fb,
            .period_frames = std.math.clamp(@as(usize, sr_val) / 100, 128, 960),
            .has_hardware = pcm != null,
            .alsa_pcm = pcm,
        };
        st.event_handle.store(self.event_handle, .release);
        self.cap_state = st;
        if (audioTraceEnabled()) {
            std.debug.print("vodka-audio: WASAPI Initialize capture client self={*} sr={d} ch={d} bits={d} float={} hw={}\n", .{ self_raw, sr_val, ch_val, bits_val, is_flt, st.has_hardware });
        }
        return 0;
    }

    // Isolate concurrent secondary clients (e.g. voice chat / loopback probes) so initializing a
    // second IAudioClient never closes or reconfigures the active primary ALSA/PipeWire stream.
    const can_claim_primary = (self.is_capture == 0) and (g_stream.owner_client == null or g_stream.owner_client == self_raw);
    if (!can_claim_primary) {
        self.is_primary = 0;
        if (audioTraceEnabled()) {
            std.debug.print("vodka-audio: WASAPI Initialize secondary client self={*} buf_frames={d}\n", .{ self_raw, clamped_frames });
        }
        return 0;
    }

    self.is_primary = 1;
    g_stream.sample_rate = sr_val;
    g_stream.channels = ch_val;
    g_stream.bits_per_sample = bits_val;
    g_stream.is_float = is_flt;
    g_stream.buffer_frames = clamped_frames;
    const buf_us: u64 = (@as(u64, g_stream.buffer_frames) * 1_000_000) / @as(u64, g_stream.sample_rate);
    const alsa_latency: c_uint = @intCast(std.math.clamp(@max(buf_us * 4, 120_000), 120_000, 180_000));
    g_stream.running.store(false, .release);
    g_stream.stopping.store(true, .release);
    while (!g_alsa_lock.tryLock()) std.atomic.spinLoopHint();
    while (!g_ring_lock.tryLock()) std.atomic.spinLoopHint();
    g_stream.ring_write_pos.store(0, .release);
    g_stream.ring_read_pos.store(0, .release);
    g_stream.alsa_delay_frames = 0;
    g_stream.alsa_delay_ns = 0;
    g_stream.preroll_done = false;
    g_ring_lock.unlock();
    if (g_stream.alsa_pcm) |old_pcm| {
        if (g_alsa_close) |c| _ = c(old_pcm);
        g_stream.alsa_pcm = null;
    }
    g_stream.alsa_pcm = openAlsaPcm(g_stream.channels, g_stream.sample_rate, g_stream.bits_per_sample, g_stream.is_float, alsa_latency);
    const opened = g_stream.alsa_pcm != null;
    g_alsa_lock.unlock();
    g_stream.owner_client = self_raw;
    g_stream.initialized = true;
    if (audioTraceEnabled()) {
        std.debug.print("vodka-audio: WASAPI Initialize done buf_frames={d} is_float={} alsa_open={}\n", .{ g_stream.buffer_frames, g_stream.is_float, opened });
    }
    return 0;
}

fn acGetBufferSize(self_raw: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    out.* = if (self.is_primary != 0) @max(g_stream.buffer_frames, 480) else @max(self.buffer_frames, 480);
    if (audioTraceEnabled()) std.debug.print("vodka-audio: WASAPI GetBufferSize -> {d}\n", .{out.*});
    return 0;
}
fn acGetStreamLatency(_: *anyopaque, out: *i64) callconv(win64_cc) i32 {
    out.* = 100_000; // 10ms in 100ns units
    return 0;
}
fn acGetCurrentPadding(self_raw: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    if (self.is_capture != 0) {
        if (self.cap_state) |st| {
            const w = st.ring_write_pos.load(.acquire);
            const r = st.ring_read_pos.load(.acquire);
            out.* = @intCast(@min(if (w > r) w - r else 0, CAPTURE_RING_FRAMES));
            return 0;
        }
        out.* = 0;
        return 0;
    }
    if (self.is_primary == 0) {
        out.* = 0;
        return 0;
    }
    const w = g_stream.ring_write_pos.load(.acquire);
    const r = g_stream.ring_read_pos.load(.acquire);
    const ring_queued: u64 = if (w > r) w - r else 0;
    const buf_cap: u64 = @max(g_stream.buffer_frames, 480);
    // Per WASAPI spec, GetCurrentPadding reports only unread frames previously submitted by
    // the client via ReleaseBuffer so `client_buffer_size - padding` never underflows.
    out.* = @intCast(@min(ring_queued, buf_cap));
    if (audioTraceEnabled() and g_pad_trace < 25) {
        g_pad_trace += 1;
        std.debug.print("vodka-audio: WASAPI GetCurrentPadding -> {d} (w={d} r={d} cap={d} running={})\n", .{ out.*, w, r, buf_cap, g_stream.running.load(.acquire) });
    }
    return 0;
}
fn acIsFormatSupported(_: *anyopaque, share_mode: u32, fmt: ?*const WaveFormatEx, out_closest: ?*?*WaveFormatEx) callconv(win64_cc) i32 {
    if (audioTraceEnabled()) {
        const tag: u16 = if (fmt) |f| f.wFormatTag else 0;
        const sr: u32 = if (fmt) |f| f.nSamplesPerSec else 0;
        const ch: u16 = if (fmt) |f| f.nChannels else 0;
        const bits: u16 = if (fmt) |f| f.wBitsPerSample else 0;
        std.debug.print("vodka-audio: WASAPI IsFormatSupported share={d} tag=0x{x} sr={d} ch={d} bits={d} out_closest={*}\n", .{ share_mode, tag, sr, ch, bits, out_closest });
    }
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
fn acStart(self_raw: *anyopaque) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    self.running = 1;
    if (self.is_capture != 0) {
        if (self.cap_state) |st| {
            st.event_handle.store(self.event_handle, .release);
            st.running.store(true, .release);
            if (!st.thread_started.swap(true, .acq_rel)) {
                st.retain();
                var tid: usize = 0;
                if (pthread_create(&tid, null, audioCaptureThread, st) == 0) {
                    _ = pthread_detach(tid);
                } else {
                    st.thread_started.store(false, .release);
                    st.release();
                }
            }
        }
        return 0;
    }
    if (self.is_primary == 0) {
        if (self.event_handle != 0) _ = os_thunks.thunkSetEvent(self.event_handle);
        return 0;
    }
    if (audioTraceEnabled()) std.debug.print("vodka-audio: WASAPI Start ev=0x{x}\n", .{g_stream.event_handle});
    g_stream.stopping.store(false, .release);
    g_stream.running.store(true, .release);
    if (!g_stream.writer_started) {
        g_stream.writer_started = true;
        var wtid: usize = 0;
        if (pthread_create(&wtid, null, audioPlaybackThread, null) == 0) {
            _ = pthread_detach(wtid);
        }
    }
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
fn acStop(self_raw: *anyopaque) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    self.running = 0;
    if (self.is_capture != 0) {
        if (self.cap_state) |st| st.running.store(false, .release);
        if (self.event_handle != 0) _ = os_thunks.thunkSetEvent(self.event_handle);
        return 0;
    }
    if (self.is_primary == 0) {
        if (self.event_handle != 0) _ = os_thunks.thunkSetEvent(self.event_handle);
        return 0;
    }
    if (audioTraceEnabled()) std.debug.print("vodka-audio: WASAPI Stop self={*} owner={?}\n", .{ self_raw, g_stream.owner_client });
    if (g_stream.owner_client == null or g_stream.owner_client == self_raw) {
        g_stream.running.store(false, .release);
        g_stream.stopping.store(true, .release);
        if (g_stream.event_handle != 0) _ = os_thunks.thunkSetEvent(g_stream.event_handle);
    }
    return 0;
}
fn acReset(self_raw: *anyopaque) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    self.running = 0;
    if (self.is_capture != 0) {
        if (self.cap_state) |st| {
            st.running.store(false, .release);
            while (!st.ring_lock.tryLock()) std.atomic.spinLoopHint();
            st.ring_write_pos.store(0, .release);
            st.ring_read_pos.store(0, .release);
            st.ring_lock.unlock();
        }
        if (self.event_handle != 0) _ = os_thunks.thunkSetEvent(self.event_handle);
        return 0;
    }
    if (self.is_primary == 0) {
        if (self.event_handle != 0) _ = os_thunks.thunkSetEvent(self.event_handle);
        return 0;
    }
    if (audioTraceEnabled()) std.debug.print("vodka-audio: WASAPI Reset self={*} owner={?}\n", .{ self_raw, g_stream.owner_client });
    if (g_stream.owner_client == null or g_stream.owner_client == self_raw) {
        g_stream.running.store(false, .release);
        g_stream.stopping.store(true, .release);
        while (!g_alsa_lock.tryLock()) std.atomic.spinLoopHint();
        while (!g_ring_lock.tryLock()) std.atomic.spinLoopHint();
        g_stream.ring_write_pos.store(0, .release);
        g_stream.ring_read_pos.store(0, .release);
        g_stream.alsa_delay_frames = 0;
        g_stream.alsa_delay_ns = 0;
        g_stream.preroll_done = false;
        g_ring_lock.unlock();
        g_alsa_lock.unlock();
        if (g_stream.event_handle != 0) _ = os_thunks.thunkSetEvent(g_stream.event_handle);
    }
    return 0;
}
fn acSetEventHandle(self_raw: *anyopaque, h: usize) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    self.event_handle = h;
    if (self.is_capture != 0) {
        if (self.cap_state) |st| st.event_handle.store(h, .release);
        return 0;
    }
    if (self.is_primary != 0 or g_stream.owner_client == null or g_stream.owner_client == self_raw) {
        if (audioTraceEnabled()) std.debug.print("vodka-audio: WASAPI SetEventHandle h=0x{x}\n", .{h});
        g_stream.event_handle = h;
    }
    return 0;
}
fn acIsOffloadCapable(_: *anyopaque, _: u32, out_capable: *i32) callconv(win64_cc) i32 {
    out_capable.* = 0;
    return 0;
}
fn acSetClientProperties(_: *anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 0;
}
fn acGetBufferSizeLimits(_: *anyopaque, _: ?*const WaveFormatEx, _: i32, min_dur: ?*i64, max_dur: ?*i64) callconv(win64_cc) i32 {
    if (min_dur) |p| p.* = 100_000;
    if (max_dur) |p| p.* = 1_000_000;
    return 0;
}
fn acGetSharedModeEnginePeriod(_: *anyopaque, _: ?*const WaveFormatEx, def_frames: *u32, fund_frames: *u32, min_frames: *u32, max_frames: *u32) callconv(win64_cc) i32 {
    def_frames.* = 480;
    fund_frames.* = 480;
    min_frames.* = 480;
    max_frames.* = 960;
    return 0;
}
fn acGetCurrentSharedModeEnginePeriod(self_raw: *anyopaque, out_fmt: *?*WaveFormatEx, cur_frames: *u32) callconv(win64_cc) i32 {
    cur_frames.* = 480;
    return acGetMixFormat(self_raw, out_fmt);
}
fn acInitializeSharedAudioStream(self_raw: *anyopaque, flags: u32, period_frames: u32, fmt: ?*const WaveFormatEx, session_guid: ?*const anyopaque) callconv(win64_cc) i32 {
    const sr: u64 = if (fmt) |f| @max(f.nSamplesPerSec, 8000) else 48000;
    const hns: i64 = @intCast((@as(u64, @max(period_frames, 480)) * 10_000_000) / sr);
    return acInitialize(self_raw, 0, flags, hns, 0, fmt, session_guid);
}
const ComGuid = extern struct {
    d1: u32,
    d2: u16,
    d3: u16,
    d4: [8]u8,
};

fn guidEql(a: *const ComGuid, b: ComGuid) bool {
    return a.d1 == b.d1 and a.d2 == b.d2 and a.d3 == b.d3 and std.mem.eql(u8, &a.d4, &b.d4);
}

// Standard Windows WASAPI / MMDevice interface IIDs
const IID_IUnknown = ComGuid{ .d1 = 0x00000000, .d2 = 0x0000, .d3 = 0x0000, .d4 = .{ 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
const IID_IAudioClient = ComGuid{ .d1 = 0x1cb9ad4c, .d2 = 0xdbfa, .d3 = 0x4c32, .d4 = .{ 0xb1, 0x78, 0xc2, 0xf5, 0x68, 0xa7, 0x03, 0xb2 } };
const IID_IAudioClient2 = ComGuid{ .d1 = 0x726778cd, .d2 = 0xf60a, .d3 = 0x4eda, .d4 = .{ 0x82, 0xde, 0xe4, 0x76, 0x10, 0xcd, 0x78, 0xaa } };
const IID_IAudioClient3 = ComGuid{ .d1 = 0x7ed4ee07, .d2 = 0x8e67, .d3 = 0x4cd4, .d4 = .{ 0x8c, 0x1a, 0x2b, 0x7a, 0x59, 0x87, 0xad, 0x42 } };
const IID_IAudioRenderClient = ComGuid{ .d1 = 0xf294acfc, .d2 = 0x3146, .d3 = 0x4483, .d4 = .{ 0xa7, 0xbf, 0xad, 0xdc, 0xa7, 0xc2, 0x60, 0xe2 } };
const IID_IAudioCaptureClient = ComGuid{ .d1 = 0xc8adbd64, .d2 = 0xe71e, .d3 = 0x48a0, .d4 = .{ 0xa4, 0xde, 0x18, 0x5c, 0x39, 0x5c, 0xd3, 0x17 } };
const IID_IAudioClock = ComGuid{ .d1 = 0xcd63314f, .d2 = 0x3fba, .d3 = 0x4a1b, .d4 = .{ 0x81, 0x2c, 0xef, 0x96, 0x35, 0x87, 0x28, 0xe7 } };
const IID_ISimpleAudioVolume = ComGuid{ .d1 = 0x87ce5498, .d2 = 0x68d6, .d3 = 0x44e5, .d4 = .{ 0x92, 0x15, 0x6d, 0xa4, 0x7e, 0xf8, 0x83, 0xd8 } };
const IID_IAudioSessionControl = ComGuid{ .d1 = 0xf4b1a599, .d2 = 0x7266, .d3 = 0x4319, .d4 = .{ 0xa8, 0xca, 0xe7, 0x0a, 0xcb, 0x11, 0xe8, 0xcd } };
const IID_IAudioSessionControl2 = ComGuid{ .d1 = 0xbfb7ff88, .d2 = 0x7239, .d3 = 0x4fc9, .d4 = .{ 0x8f, 0xa2, 0x07, 0xc9, 0x50, 0xbe, 0x9c, 0x6d } };
const IID_IAudioSessionManager = ComGuid{ .d1 = 0xbfa971f1, .d2 = 0x4d5e, .d3 = 0x40bb, .d4 = .{ 0x93, 0x5e, 0x96, 0x70, 0x39, 0xbf, 0xbe, 0xe4 } };
const IID_IAudioSessionManager2 = ComGuid{ .d1 = 0x77aa99a0, .d2 = 0x1bd6, .d3 = 0x484f, .d4 = .{ 0x8b, 0xc7, 0x2c, 0x65, 0x4c, 0x9a, 0x9b, 0x6f } };
const IID_IMMDevice = ComGuid{ .d1 = 0xd666063f, .d2 = 0x1587, .d3 = 0x4e43, .d4 = .{ 0x81, 0xf1, 0xb9, 0x48, 0xe8, 0x07, 0x36, 0x3f } };
const IID_IMMEndpoint = ComGuid{ .d1 = 0x1be09788, .d2 = 0x6894, .d3 = 0x4089, .d4 = .{ 0x85, 0x86, 0x9a, 0x2a, 0x6c, 0x26, 0x5a, 0xc5 } };

// ISimpleAudioVolume COM object
const ISimpleAudioVolumeVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    SetMasterVolume: *const fn (*anyopaque, f32, ?*const anyopaque) callconv(win64_cc) i32,
    GetMasterVolume: *const fn (*anyopaque, *f32) callconv(win64_cc) i32,
    SetMute: *const fn (*anyopaque, i32, ?*const anyopaque) callconv(win64_cc) i32,
    GetMute: *const fn (*anyopaque, *i32) callconv(win64_cc) i32,
};
var g_simple_vol: f32 = 1.0;
var g_simple_mute: i32 = 0;
fn savSetMasterVolume(_: *anyopaque, level: f32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    g_simple_vol = level;
    return 0;
}
fn savGetMasterVolume(_: *anyopaque, out: *f32) callconv(win64_cc) i32 {
    out.* = g_simple_vol;
    return 0;
}
fn savSetMute(_: *anyopaque, mute: i32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    g_simple_mute = if (mute != 0) 1 else 0;
    return 0;
}
fn savGetMute(_: *anyopaque, out: *i32) callconv(win64_cc) i32 {
    out.* = g_simple_mute;
    return 0;
}
const g_simple_vol_vtbl = ISimpleAudioVolumeVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .SetMasterVolume = &savSetMasterVolume,
    .GetMasterVolume = &savGetMasterVolume,
    .SetMute = &savSetMute,
    .GetMute = &savGetMute,
};
const SimpleAudioVolumeObj = extern struct { lpVtbl: *const ISimpleAudioVolumeVtbl };
var g_simple_vol_obj = SimpleAudioVolumeObj{ .lpVtbl = &g_simple_vol_vtbl };

// IAudioSessionControl / IAudioSessionControl2 COM object (slots 0..16)
const IAudioSessionControl2Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetState: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    GetDisplayName: *const fn (*anyopaque, *?[*]u16) callconv(win64_cc) i32,
    SetDisplayName: *const fn (*anyopaque, ?[*:0]const u16, ?*const anyopaque) callconv(win64_cc) i32,
    GetIconPath: *const fn (*anyopaque, *?[*]u16) callconv(win64_cc) i32,
    SetIconPath: *const fn (*anyopaque, ?[*:0]const u16, ?*const anyopaque) callconv(win64_cc) i32,
    GetGroupingParam: *const fn (*anyopaque, *ComGuid) callconv(win64_cc) i32,
    SetGroupingParam: *const fn (*anyopaque, ?*const ComGuid, ?*const anyopaque) callconv(win64_cc) i32,
    RegisterAudioSessionNotification: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    UnregisterAudioSessionNotification: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    // IAudioSessionControl2 (slots 12..16)
    GetSessionIdentifier: *const fn (*anyopaque, *?[*]u16) callconv(win64_cc) i32,
    GetSessionInstanceIdentifier: *const fn (*anyopaque, *?[*]u16) callconv(win64_cc) i32,
    GetProcessId: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    IsSystemSoundsSession: *const fn (*anyopaque) callconv(win64_cc) i32,
    SetDuckingPreference: *const fn (*anyopaque, i32) callconv(win64_cc) i32,
};
fn ascGetState(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = 1; // AudioSessionStateActive
    return 0;
}
fn ascGetDisplayName(_: *anyopaque, out: *?[*]u16) callconv(win64_cc) i32 {
    out.* = allocUtf16Ascii("Vodka Audio Session");
    return if (out.* != null) 0 else @bitCast(@as(u32, 0x8007000E));
}
fn ascSetString(_: *anyopaque, _: ?[*:0]const u16, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 0;
}
fn ascGetIconPath(_: *anyopaque, out: *?[*]u16) callconv(win64_cc) i32 {
    out.* = allocUtf16Ascii("");
    return if (out.* != null) 0 else @bitCast(@as(u32, 0x8007000E));
}
fn ascGetGroupingParam(_: *anyopaque, out: *ComGuid) callconv(win64_cc) i32 {
    out.* = std.mem.zeroes(ComGuid);
    return 0;
}
fn ascSetGroupingParam(_: *anyopaque, _: ?*const ComGuid, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 0;
}
fn ascRegNotify(_: *anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}
fn ascGetSessionId(_: *anyopaque, out: *?[*]u16) callconv(win64_cc) i32 {
    out.* = allocUtf16Ascii("{0.0.0.00000000}.{vodka-session}");
    return if (out.* != null) 0 else @bitCast(@as(u32, 0x8007000E));
}
fn ascGetSessionInstanceId(_: *anyopaque, out: *?[*]u16) callconv(win64_cc) i32 {
    out.* = allocUtf16Ascii("{0.0.0.00000000}.{vodka-session}|1");
    return if (out.* != null) 0 else @bitCast(@as(u32, 0x8007000E));
}
fn ascGetProcessId(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = os_thunks.thunkGetCurrentProcessId();
    return 0;
}
fn ascIsSystemSoundsSession(_: *anyopaque) callconv(win64_cc) i32 {
    return 1; // S_FALSE
}
fn ascSetDuckingPreference(_: *anyopaque, _: i32) callconv(win64_cc) i32 {
    return 0; // S_OK
}
const g_session_ctrl_vtbl = IAudioSessionControl2Vtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetState = &ascGetState,
    .GetDisplayName = &ascGetDisplayName,
    .SetDisplayName = &ascSetString,
    .GetIconPath = &ascGetIconPath,
    .SetIconPath = &ascSetString,
    .GetGroupingParam = &ascGetGroupingParam,
    .SetGroupingParam = &ascSetGroupingParam,
    .RegisterAudioSessionNotification = &ascRegNotify,
    .UnregisterAudioSessionNotification = &ascRegNotify,
    .GetSessionIdentifier = &ascGetSessionId,
    .GetSessionInstanceIdentifier = &ascGetSessionInstanceId,
    .GetProcessId = &ascGetProcessId,
    .IsSystemSoundsSession = &ascIsSystemSoundsSession,
    .SetDuckingPreference = &ascSetDuckingPreference,
};
const AudioSessionControlObj = extern struct { lpVtbl: *const IAudioSessionControl2Vtbl };
var g_session_ctrl_obj = AudioSessionControlObj{ .lpVtbl = &g_session_ctrl_vtbl };

// IAudioSessionEnumerator COM object
const IAudioSessionEnumeratorVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetCount: *const fn (*anyopaque, *i32) callconv(win64_cc) i32,
    GetSession: *const fn (*anyopaque, i32, *?*anyopaque) callconv(win64_cc) i32,
};
fn aseGetCount(_: *anyopaque, out: *i32) callconv(win64_cc) i32 {
    out.* = 1;
    return 0;
}
fn aseGetSession(_: *anyopaque, idx: i32, out: *?*anyopaque) callconv(win64_cc) i32 {
    if (idx == 0) {
        out.* = &g_session_ctrl_obj;
        return 0;
    }
    out.* = null;
    return @bitCast(@as(u32, 0x80070057));
}
const g_session_enum_vtbl = IAudioSessionEnumeratorVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetCount = &aseGetCount,
    .GetSession = &aseGetSession,
};
const AudioSessionEnumObj = extern struct { lpVtbl: *const IAudioSessionEnumeratorVtbl };
var g_session_enum_obj = AudioSessionEnumObj{ .lpVtbl = &g_session_enum_vtbl };

// IAudioSessionManager / IAudioSessionManager2 COM object (slots 0..9)
const IAudioSessionManager2Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetAudioSessionControl: *const fn (*anyopaque, ?*const ComGuid, u32, *?*anyopaque) callconv(win64_cc) i32,
    GetSimpleAudioVolume: *const fn (*anyopaque, ?*const ComGuid, u32, *?*anyopaque) callconv(win64_cc) i32,
    // IAudioSessionManager2 (slots 5..9)
    GetSessionEnumerator: *const fn (*anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    RegisterSessionNotification: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    UnregisterSessionNotification: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    RegisterDuckNotification: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque) callconv(win64_cc) i32,
    UnregisterDuckNotification: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
};
fn asmGetAudioSessionControl(_: *anyopaque, _: ?*const ComGuid, _: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = &g_session_ctrl_obj;
    return 0;
}
fn asmGetSimpleAudioVolume(_: *anyopaque, _: ?*const ComGuid, _: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = &g_simple_vol_obj;
    return 0;
}
fn asmGetSessionEnumerator(_: *anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = &g_session_enum_obj;
    return 0;
}
fn asmRegSession(_: *anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}
fn asmRegDuck(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}
const g_session_mgr_vtbl = IAudioSessionManager2Vtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetAudioSessionControl = &asmGetAudioSessionControl,
    .GetSimpleAudioVolume = &asmGetSimpleAudioVolume,
    .GetSessionEnumerator = &asmGetSessionEnumerator,
    .RegisterSessionNotification = &asmRegSession,
    .UnregisterSessionNotification = &asmRegSession,
    .RegisterDuckNotification = &asmRegDuck,
    .UnregisterDuckNotification = &asmRegSession,
};
const AudioSessionManagerObj = extern struct { lpVtbl: *const IAudioSessionManager2Vtbl };
var g_session_mgr_obj = AudioSessionManagerObj{ .lpVtbl = &g_session_mgr_vtbl };

fn ccGetBuffer(self_raw: *anyopaque, out_data: *?[*]u8, out_frames: *u32, out_flags: *u32, out_dev_pos: ?*u64, out_qpc: ?*u64) callconv(win64_cc) i32 {
    const cc: *AudioCaptureClientObj = @ptrCast(@alignCast(self_raw));
    if (cc.owner) |owner| {
        if (owner.cap_state) |st| {
            while (!st.ring_lock.tryLock()) std.atomic.spinLoopHint();
            const w = st.ring_write_pos.load(.monotonic);
            const r = st.ring_read_pos.load(.monotonic);
            const avail: usize = if (w > r) @intCast(@min(w - r, CAPTURE_MAX_PACKET_FRAMES)) else 0;
            if (avail == 0) {
                st.ring_lock.unlock();
                out_data.* = @ptrCast(&g_secondary_silence[0]);
                out_frames.* = 0;
                out_flags.* = 0x2; // AUDCLNT_BUFFERFLAGS_SILENT
                if (out_dev_pos) |p| p.* = st.dev_pos.load(.acquire);
                if (out_qpc) |p| p.* = nowMonotonicNs() / 100;
                return 0x08890001; // AUDCLNT_S_BUFFER_EMPTY
            }
            const fb: usize = @min(@max(st.frame_bytes, 2), 16);
            const start_slot: usize = @intCast(r & CAPTURE_RING_MASK);
            const first_frames = @min(avail, CAPTURE_RING_FRAMES - start_slot);
            const second_frames = avail - first_frames;
            @memcpy(st.staging[0 .. first_frames * fb], st.ring[start_slot * fb ..][0 .. first_frames * fb]);
            if (second_frames > 0) {
                @memcpy(st.staging[first_frames * fb ..][0 .. second_frames * fb], st.ring[0 .. second_frames * fb]);
            }
            st.ring_lock.unlock();

            out_data.* = @ptrCast(&st.staging[0]);
            out_frames.* = @intCast(avail);
            out_flags.* = if (st.has_hardware) 0 else 0x2; // 0 = real mic PCM, 0x2 = AUDCLNT_BUFFERFLAGS_SILENT
            if (out_dev_pos) |p| p.* = st.dev_pos.load(.acquire);
            if (out_qpc) |p| p.* = nowMonotonicNs() / 100;
            return 0;
        }
    }
    out_data.* = @ptrCast(&g_secondary_silence[0]);
    out_frames.* = 0;
    out_flags.* = 0x2; // AUDCLNT_BUFFERFLAGS_SILENT
    if (out_dev_pos) |p| p.* = 0;
    if (out_qpc) |p| p.* = nowMonotonicNs() / 100;
    return 0x08890001; // AUDCLNT_S_BUFFER_EMPTY
}
fn ccReleaseBuffer(self_raw: *anyopaque, num_frames: u32) callconv(win64_cc) i32 {
    const cc: *AudioCaptureClientObj = @ptrCast(@alignCast(self_raw));
    if (cc.owner) |owner| {
        if (owner.cap_state) |st| {
            while (!st.ring_lock.tryLock()) std.atomic.spinLoopHint();
            const w = st.ring_write_pos.load(.monotonic);
            const r = st.ring_read_pos.load(.monotonic);
            const step: u64 = @min(@as(u64, num_frames), if (w > r) w - r else 0);
            st.ring_read_pos.store(r + step, .release);
            st.ring_lock.unlock();
            _ = st.dev_pos.fetchAdd(step, .acq_rel);
        }
    }
    return 0;
}
fn ccGetNextPacketSize(self_raw: *anyopaque, out_frames: *u32) callconv(win64_cc) i32 {
    const cc: *AudioCaptureClientObj = @ptrCast(@alignCast(self_raw));
    if (cc.owner) |owner| {
        if (owner.cap_state) |st| {
            const w = st.ring_write_pos.load(.acquire);
            const r = st.ring_read_pos.load(.acquire);
            out_frames.* = @intCast(@min(if (w > r) w - r else 0, CAPTURE_MAX_PACKET_FRAMES));
            return 0;
        }
    }
    out_frames.* = 0;
    return 0;
}
const g_capture_client_vtbl = IAudioCaptureClientVtbl{
    .QueryInterface = &comQI,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetBuffer = &ccGetBuffer,
    .ReleaseBuffer = &ccReleaseBuffer,
    .GetNextPacketSize = &ccGetNextPacketSize,
};

fn acGetService(self_raw: *anyopaque, riid_raw: ?*const anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    self.render_client.owner = self;
    self.capture_client.owner = self;
    if (riid_raw) |raw| {
        const riid: *const ComGuid = @ptrCast(@alignCast(raw));
        if (audioTraceEnabled()) {
            std.debug.print("vodka-audio: WASAPI GetService riid={x:0>8}-{x:0>4}-{x:0>4}-{x:0>2}{x:0>2}\n", .{ riid.d1, riid.d2, riid.d3, riid.d4[0], riid.d4[1] });
        }
        if (guidEql(riid, IID_IAudioRenderClient)) {
            out.* = if (self.is_primary != 0) @as(*anyopaque, &g_render_client_obj) else @as(*anyopaque, &self.render_client);
            return 0;
        }
        if (guidEql(riid, IID_IAudioCaptureClient)) {
            out.* = &self.capture_client;
            return 0;
        }
        if (guidEql(riid, IID_IAudioClock)) {
            out.* = &g_audio_clock_obj;
            return 0;
        }
        if (guidEql(riid, IID_ISimpleAudioVolume)) {
            out.* = &g_simple_vol_obj;
            return 0;
        }
        if (guidEql(riid, IID_IAudioSessionControl) or guidEql(riid, IID_IAudioSessionControl2)) {
            out.* = &g_session_ctrl_obj;
            return 0;
        }
        if (audioTraceEnabled()) {
            std.debug.print("vodka-audio: WASAPI GetService E_NOINTERFACE riid={x:0>8}-{x:0>4}-{x:0>4}\n", .{ riid.d1, riid.d2, riid.d3 });
        }
        out.* = null;
        return @bitCast(@as(u32, 0x80004002)); // E_NOINTERFACE
    }
    out.* = if (self.is_primary != 0) @as(*anyopaque, &g_render_client_obj) else @as(*anyopaque, &self.render_client);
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
    val1: usize = 0,
    val2: usize = 0,
};

// PKEY_AudioEngine_DeviceFormat fmtid {f19f064d-082c-4e27-bc73-6882a1bb8e4c}
const FMTID_AUDIO_ENGINE = [16]u8{ 0x4d, 0x06, 0x9f, 0xf1, 0x2c, 0x08, 0x27, 0x4e, 0xbc, 0x73, 0x68, 0x82, 0xa1, 0xbb, 0x8e, 0x4c };
// PKEY_AudioEndpoint fmtid {1da5d803-d492-4edd-8c23-e0c0ffee7f0e}
const FMTID_AUDIO_ENDPOINT = [16]u8{ 0x03, 0xd8, 0xa5, 0x1d, 0x92, 0xd4, 0xdd, 0x4e, 0x8c, 0x23, 0xe0, 0xc0, 0xff, 0xee, 0x7f, 0x0e };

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
fn psGetValue(self_raw: *anyopaque, key: *const PropertyKey, out: *PropVariant) callconv(win64_cc) i32 {
    const self: *const PropStoreObj = @ptrCast(@alignCast(self_raw));
    const is_cap = self.is_capture != 0;
    out.* = .{};
    // PKEY_AudioEngine_DeviceFormat (pid=0) / PKEY_AudioEngine_OEMFormat (pid=3) -> VT_BLOB (65)
    if (std.mem.eql(u8, &key.fmtid, &FMTID_AUDIO_ENGINE) and (key.pid == 0 or key.pid == 3)) {
        if (malloc(@sizeOf(WaveFormatExtensible))) |raw| {
            const wfe: *WaveFormatExtensible = @ptrCast(@alignCast(raw));
            wfe.* = .{};
            out.vt = 65; // VT_BLOB
            out.val1 = @sizeOf(WaveFormatExtensible);
            out.val2 = @intFromPtr(raw);
        }
        return 0;
    }
    // PKEY_AudioEndpoint_FormFactor (pid=0) / PhysicalSpeakers (pid=3) -> VT_UI4 (19)
    if (std.mem.eql(u8, &key.fmtid, &FMTID_AUDIO_ENDPOINT)) {
        if (key.pid == 0) {
            out.vt = 19; // VT_UI4
            out.val1 = if (is_cap) 4 else 1; // 4=Microphone, 1=Speakers
            return 0;
        }
        if (key.pid == 3) {
            out.vt = 19; // VT_UI4
            out.val1 = 3; // SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT
            return 0;
        }
    }
    // PKEY_Device_FriendlyName (pid=14) or DeviceDesc (pid=2) -> VT_LPWSTR (31)
    if (key.pid == 14 or key.pid == 2 or key.pid == 24) {
        out.vt = 31;
        out.val1 = @intFromPtr(allocUtf16Ascii(if (is_cap) "Vodka PipeWire Microphone" else "Vodka PipeWire Audio"));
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
const PropStoreObj = extern struct { lpVtbl: *const IPropertyStoreVtbl, is_capture: u8 = 0 };
var g_prop_store_obj = PropStoreObj{ .lpVtbl = &g_prop_store_vtbl, .is_capture = 0 };
var g_capture_prop_store_obj = PropStoreObj{ .lpVtbl = &g_prop_store_vtbl, .is_capture = 1 };

fn allocAudioClientObj(is_capture: u8) *AudioClientObj {
    if (malloc(@sizeOf(AudioClientObj))) |raw| {
        const obj: *AudioClientObj = @ptrCast(@alignCast(raw));
        obj.* = .{
            .lpVtbl = &g_audio_client_vtbl,
            .ref_count = 1,
            .is_static = 0,
            .is_capture = is_capture,
        };
        return obj;
    }
    return &g_audio_client_obj;
}

const IMMDeviceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    Activate: *const fn (*anyopaque, ?*const anyopaque, u32, ?*anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    OpenPropertyStore: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win64_cc) i32,
    GetId: *const fn (*anyopaque, *?[*]u16) callconv(win64_cc) i32,
    GetState: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
};
fn devActivate(self_raw: *anyopaque, riid_raw: ?*const anyopaque, _: u32, _: ?*anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    const dev: *const MMDeviceObj = @ptrCast(@alignCast(self_raw));
    if (riid_raw) |raw| {
        const riid: *const ComGuid = @ptrCast(@alignCast(raw));
        if (audioTraceEnabled()) {
            std.debug.print("vodka-audio: MMDevice Activate cap={d} riid={x:0>8}-{x:0>4}-{x:0>4}\n", .{ dev.is_capture, riid.d1, riid.d2, riid.d3 });
        }
        if (guidEql(riid, IID_IAudioSessionManager) or guidEql(riid, IID_IAudioSessionManager2)) {
            out.* = &g_session_mgr_obj;
            return 0;
        }
        if (guidEql(riid, IID_IAudioClient) or guidEql(riid, IID_IAudioClient2) or guidEql(riid, IID_IAudioClient3)) {
            out.* = allocAudioClientObj(dev.is_capture);
            return 0;
        }
        if (guidEql(riid, IID_ISimpleAudioVolume)) {
            out.* = &g_simple_vol_obj;
            return 0;
        }
        if (audioTraceEnabled()) {
            std.debug.print("vodka-audio: MMDevice Activate E_NOINTERFACE riid={x:0>8}-{x:0>4}-{x:0>4}\n", .{ riid.d1, riid.d2, riid.d3 });
        }
        out.* = null;
        return @bitCast(@as(u32, 0x80004002)); // E_NOINTERFACE
    }
    out.* = allocAudioClientObj(dev.is_capture);
    return 0;
}
fn devOpenPropertyStore(self_raw: *anyopaque, _: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    const dev: *const MMDeviceObj = @ptrCast(@alignCast(self_raw));
    out.* = if (dev.is_capture != 0) @as(*anyopaque, &g_capture_prop_store_obj) else @as(*anyopaque, &g_prop_store_obj);
    return 0;
}
fn devGetId(self_raw: *anyopaque, out: *?[*]u16) callconv(win64_cc) i32 {
    const dev: *const MMDeviceObj = @ptrCast(@alignCast(self_raw));
    out.* = allocUtf16Ascii(if (dev.is_capture != 0) "{0.0.1.00000000}.{vodka-default-mic}" else "{0.0.0.00000000}.{vodka-default}");
    return if (out.* != null) 0 else @bitCast(@as(u32, 0x8007000E));
}
fn devGetState(_: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    out.* = 1; // DEVICE_STATE_ACTIVE
    return 0;
}
const IMMEndpointVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetDataFlow: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
};
fn epGetDataFlow(self_raw: *anyopaque, out_flow: *u32) callconv(win64_cc) i32 {
    const ep: *const MMEndpointObj = @ptrCast(@alignCast(self_raw));
    out_flow.* = if (ep.is_capture != 0) 1 else 0; // eCapture (1) vs eRender (0)
    return 0;
}
fn mmdevQueryInterface(self_raw: *anyopaque, riid_raw: ?*const anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    const is_cap = (self_raw == @as(*anyopaque, &g_capture_mmdevice_obj) or self_raw == @as(*anyopaque, &g_capture_mmendpoint_obj));
    if (riid_raw) |raw| {
        const riid: *const ComGuid = @ptrCast(@alignCast(raw));
        if (guidEql(riid, IID_IMMEndpoint)) {
            out.* = if (is_cap) @as(*anyopaque, &g_capture_mmendpoint_obj) else @as(*anyopaque, &g_mmendpoint_obj);
            return 0;
        }
        if (guidEql(riid, IID_IUnknown) or guidEql(riid, IID_IMMDevice)) {
            out.* = if (is_cap) @as(*anyopaque, &g_capture_mmdevice_obj) else @as(*anyopaque, &g_mmdevice_obj);
            return 0;
        }
        out.* = null;
        return @bitCast(@as(u32, 0x80004002)); // E_NOINTERFACE
    }
    out.* = self_raw;
    return 0;
}
const g_mmendpoint_vtbl = IMMEndpointVtbl{
    .QueryInterface = &mmdevQueryInterface,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .GetDataFlow = &epGetDataFlow,
};
const MMEndpointObj = extern struct { lpVtbl: *const IMMEndpointVtbl, is_capture: u8 = 0 };
var g_mmendpoint_obj = MMEndpointObj{ .lpVtbl = &g_mmendpoint_vtbl, .is_capture = 0 };
var g_capture_mmendpoint_obj = MMEndpointObj{ .lpVtbl = &g_mmendpoint_vtbl, .is_capture = 1 };

const g_mmdevice_vtbl = IMMDeviceVtbl{
    .QueryInterface = &mmdevQueryInterface,
    .AddRef = &comAddRef,
    .Release = &comRelease,
    .Activate = &devActivate,
    .OpenPropertyStore = &devOpenPropertyStore,
    .GetId = &devGetId,
    .GetState = &devGetState,
};
const MMDeviceObj = extern struct { lpVtbl: *const IMMDeviceVtbl, is_capture: u8 = 0 };
var g_mmdevice_obj = MMDeviceObj{ .lpVtbl = &g_mmdevice_vtbl, .is_capture = 0 };
var g_capture_mmdevice_obj = MMDeviceObj{ .lpVtbl = &g_mmdevice_vtbl, .is_capture = 1 };

const IMMDeviceCollectionVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetCount: *const fn (*anyopaque, *u32) callconv(win64_cc) i32,
    Item: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win64_cc) i32,
};
const MMDeviceCollectionObj = extern struct {
    lpVtbl: *const IMMDeviceCollectionVtbl,
    count: u32,
    flow_kind: u32, // 0=render, 1=capture, 2=all
};
fn colGetCount(self_raw: *anyopaque, out: *u32) callconv(win64_cc) i32 {
    const self: *const MMDeviceCollectionObj = @ptrCast(@alignCast(self_raw));
    out.* = self.count;
    return 0;
}
fn colItem(self_raw: *anyopaque, idx: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    const self: *const MMDeviceCollectionObj = @ptrCast(@alignCast(self_raw));
    if (idx < self.count) {
        if (self.flow_kind == 1 or (self.flow_kind == 2 and idx == 1)) {
            out.* = &g_capture_mmdevice_obj;
        } else {
            out.* = &g_mmdevice_obj;
        }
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
var g_render_col_obj = MMDeviceCollectionObj{ .lpVtbl = &g_col_vtbl, .count = 1, .flow_kind = 0 };
var g_capture_col_obj = MMDeviceCollectionObj{ .lpVtbl = &g_col_vtbl, .count = 1, .flow_kind = 1 };
var g_all_col_obj = MMDeviceCollectionObj{ .lpVtbl = &g_col_vtbl, .count = 2, .flow_kind = 2 };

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
    out.* = switch (data_flow) {
        1 => &g_capture_col_obj,
        2 => &g_all_col_obj,
        else => &g_render_col_obj,
    };
    return 0;
}
fn enumGetDefault(_: *anyopaque, data_flow: u32, _: u32, out: *?*anyopaque) callconv(win64_cc) i32 {
    _ = probeAudioBackend();
    out.* = if (data_flow == 1) @as(*anyopaque, &g_capture_mmdevice_obj) else @as(*anyopaque, &g_mmdevice_obj);
    return 0;
}
fn isCaptureDeviceIdW(id_opt: ?[*:0]const u16) bool {
    const id = id_opt orelse return false;
    var i: usize = 0;
    while (id[i] != 0 and i < 128) : (i += 1) {
        if (i == 5 and id[i] == '1') return true; // {0.0.1.00000000}...
        if (id[i] == 'm' and id[i + 1] == 'i' and id[i + 2] == 'c') return true;
    }
    return false;
}
fn enumGetDevice(_: *anyopaque, id_w: ?[*:0]const u16, out: *?*anyopaque) callconv(win64_cc) i32 {
    out.* = if (isCaptureDeviceIdW(id_w)) @as(*anyopaque, &g_capture_mmdevice_obj) else @as(*anyopaque, &g_mmdevice_obj);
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

pub fn copyRingFramesForTest(out_buf: []u8) usize {
    while (!g_ring_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_ring_lock.unlock();
    const w = g_stream.ring_write_pos.load(.monotonic);
    const r = g_stream.ring_read_pos.load(.monotonic);
    const avail: usize = if (w > r) @intCast(@min(w - r, AUDIO_RING_FRAMES)) else 0;
    const fb = g_stream.frameBytes();
    if (fb == 0) return 0;
    const max_frames = @min(avail, out_buf.len / fb);
    if (max_frames == 0) return 0;
    const start_slot: usize = @intCast(r & AUDIO_RING_MASK);
    const first_frames = @min(max_frames, AUDIO_RING_FRAMES - start_slot);
    const second_frames = max_frames - first_frames;
    @memcpy(out_buf[0 .. first_frames * fb], g_audio_ring[start_slot * fb ..][0 .. first_frames * fb]);
    if (second_frames > 0) {
        @memcpy(out_buf[first_frames * fb ..][0 .. second_frames * fb], g_audio_ring[0 .. second_frames * fb]);
    }
    return max_frames;
}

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
fn acQueryInterface(self_raw: *anyopaque, riid_raw: ?*const anyopaque, out: *?*anyopaque) callconv(win64_cc) i32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    if (riid_raw) |raw| {
        const riid: *const ComGuid = @ptrCast(@alignCast(raw));
        if (guidEql(riid, IID_IUnknown) or guidEql(riid, IID_IAudioClient) or
            guidEql(riid, IID_IAudioClient2) or guidEql(riid, IID_IAudioClient3))
        {
            self.ref_count +%= 1;
            out.* = self_raw;
            return 0;
        }
        out.* = null;
        return @bitCast(@as(u32, 0x80004002)); // E_NOINTERFACE
    }
    self.ref_count +%= 1;
    out.* = self_raw;
    return 0;
}
fn acAddRef(self_raw: *anyopaque) callconv(win64_cc) u32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    self.ref_count +%= 1;
    return self.ref_count;
}
fn acRelease(self_raw: *anyopaque) callconv(win64_cc) u32 {
    const self: *AudioClientObj = @ptrCast(@alignCast(self_raw));
    if (audioTraceEnabled()) std.debug.print("vodka-audio: WASAPI Release self={*} ref={d} owner={?}\n", .{ self_raw, self.ref_count, g_stream.owner_client });
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    if (g_stream.owner_client == self_raw) {
        g_stream.running.store(false, .release);
        g_stream.stopping.store(true, .release);
        g_stream.owner_client = null;
        if (g_stream.event_handle != 0) _ = os_thunks.thunkSetEvent(g_stream.event_handle);
    }
    if (self.cap_state) |st| {
        st.running.store(false, .release);
        st.destroyed.store(true, .release);
        st.release();
        self.cap_state = null;
    }
    if (self.staging_ptr) |sp| {
        free(@ptrCast(sp));
        self.staging_ptr = null;
        self.staging_bytes = 0;
    }
    if (self.is_static == 0) {
        free(self_raw);
    }
    return 0;
}
const g_audio_client_vtbl = IAudioClientVtbl{
    .QueryInterface = &acQueryInterface,
    .AddRef = &acAddRef,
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
    .IsOffloadCapable = &acIsOffloadCapable,
    .SetClientProperties = &acSetClientProperties,
    .GetBufferSizeLimits = &acGetBufferSizeLimits,
    .GetSharedModeEnginePeriod = &acGetSharedModeEnginePeriod,
    .GetCurrentSharedModeEnginePeriod = &acGetCurrentSharedModeEnginePeriod,
    .InitializeSharedAudioStream = &acInitializeSharedAudioStream,
};

var g_render_client_obj = AudioRenderClientObj{ .lpVtbl = &g_render_client_vtbl };
var g_audio_client_obj = AudioClientObj{ .lpVtbl = &g_audio_client_vtbl, .ref_count = 1, .is_static = 1 };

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

pub const WaveOutCapsA = extern struct {
    wMid: u16 align(1) = 1,
    wPid: u16 align(1) = 1,
    vDriverVersion: u32 align(1) = 0x00010000,
    szPname: [32]u8 align(1) = @splat(0),
    dwFormats: u32 align(1) = 0x000FFFFF,
    wChannels: u16 align(1) = 2,
    wReserved1: u16 align(1) = 0,
    dwSupport: u32 align(1) = 0x0004, // WAVECAPS_VOLUME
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

comptime {
    if (@sizeOf(WaveOutCapsA) != 52) @compileError("WAVEOUTCAPSA must be 52 bytes");
    if (@sizeOf(WaveOutCapsW) != 84) @compileError("WAVEOUTCAPSW must be 84 bytes");
    if (@sizeOf(WaveInCapsA) != 48) @compileError("WAVEINCAPSA must be 48 bytes");
    if (@sizeOf(WaveInCapsW) != 80) @compileError("WAVEINCAPSW must be 80 bytes");
}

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

const WaveOutSession = struct {
    handle: usize = 0,
    callback: usize = 0,
    instance: usize = 0,
    flags: u32 = 0,
};

const CALLBACK_TYPEMASK: u32 = 0x00070000;
const CALLBACK_FUNCTION: u32 = 0x00030000;
const CALLBACK_EVENT: u32 = 0x00050000;
const WOM_OPEN: u32 = 0x03BB;
const WOM_CLOSE: u32 = 0x03BC;
const WOM_DONE: u32 = 0x03BD;
const WIM_OPEN: u32 = 0x03BE;
const WIM_CLOSE: u32 = 0x03BF;
const WIM_DATA: u32 = 0x03C0;
const WHDR_DONE: u32 = 0x00000001;
const WHDR_PREPARED: u32 = 0x00000002;
const WHDR_INQUEUE: u32 = 0x00000010;
const MMSYSERR_BADDEVICEID: u32 = 2;
const WAVE_MAPPER: usize = 0xFFFF_FFFF;

const WaveInSession = struct {
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(1),
    handle: usize = 0,
    callback: usize = 0,
    instance: usize = 0,
    flags: u32 = 0,
    sample_rate: u32 = 48000,
    channels: u16 = 1,
    bits_per_sample: u16 = 16,
    is_float: bool = false,
    frame_bytes: usize = 2,
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    closed: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    thread_started: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    alsa_pcm: ?*anyopaque = null,
    q_lock: std.atomic.Mutex = .unlocked,
    q_bufs: [64]?*WaveHdr = @splat(null),
    q_head: usize = 0,
    q_tail: usize = 0,

    fn retain(self: *WaveInSession) void {
        _ = self.ref_count.fetchAdd(1, .acq_rel);
    }

    fn release(self: *WaveInSession) void {
        if (self.ref_count.fetchSub(1, .acq_rel) == 1) {
            if (self.alsa_pcm) |p| {
                if (g_alsa_close) |c| _ = c(p);
                self.alsa_pcm = null;
            }
            std.heap.c_allocator.destroy(self);
        }
    }
};

var g_wavein_lock: std.atomic.Mutex = .unlocked;
var g_wavein_sessions: [16]?*WaveInSession = @splat(null);
var g_wavein_next_handle: usize = 0xB001;

fn deliverWaveInCallback(sess: *const WaveInSession, msg: u32, param1: usize) void {
    const cb_type = sess.flags & CALLBACK_TYPEMASK;
    if (cb_type == CALLBACK_FUNCTION and sess.callback >= 0x10000) {
        const Fn = *const fn (usize, u32, usize, usize, usize) callconv(win64_cc) void;
        const f: Fn = @ptrFromInt(sess.callback);
        f(sess.handle, msg, sess.instance, param1, 0);
    } else if (cb_type == CALLBACK_EVENT and sess.callback != 0) {
        _ = os_thunks.thunkSetEvent(sess.callback);
    }
}

fn findWaveInSessionRetained(hwi: usize) ?*WaveInSession {
    if (hwi == 0) return null;
    while (!g_wavein_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_wavein_lock.unlock();
    for (g_wavein_sessions) |slot_opt| {
        if (slot_opt) |s| {
            if (s.handle == hwi) {
                s.retain();
                return s;
            }
        }
    }
    return null;
}

fn waveInCaptureThread(raw_arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    _ = os_thunks.splitCurrentThreadGuardPage();
    const sess: *WaveInSession = @ptrCast(@alignCast(raw_arg.?));
    defer sess.release();
    const idle_ts = Timespec{ .tv_sec = 0, .tv_nsec = 5_000_000 };

    while (!sess.closed.load(.acquire) and !os_thunks.isShuttingDown()) {
        if (!sess.running.load(.acquire)) {
            _ = nanosleep(&idle_ts, null);
            continue;
        }
        var hdr_opt: ?*WaveHdr = null;
        while (!sess.q_lock.tryLock()) std.atomic.spinLoopHint();
        if (sess.q_head != sess.q_tail) {
            hdr_opt = sess.q_bufs[sess.q_head & 63];
            sess.q_bufs[sess.q_head & 63] = null;
            sess.q_head +%= 1;
        }
        sess.q_lock.unlock();

        const hdr = hdr_opt orelse {
            _ = nanosleep(&idle_ts, null);
            continue;
        };
        const fb = @max(sess.frame_bytes, 1);
        const total_frames: usize = @as(usize, hdr.dwBufferLength) / fb;
        if (hdr.lpData) |dst| {
            if (total_frames > 0 and sess.alsa_pcm != null and g_alsa_readi != null) {
                const got = readAlsaFramesWithRetry(sess.alsa_pcm, g_alsa_readi.?, g_alsa_prepare, dst, fb, total_frames);
                hdr.dwBytesRecorded = @intCast(got * fb);
            } else {
                const dur_ns: isize = @intCast(std.math.clamp((@as(u64, total_frames) * 1_000_000_000) / @as(u64, @max(sess.sample_rate, 8000)), 5_000_000, 50_000_000));
                var ts = Timespec{ .tv_sec = 0, .tv_nsec = dur_ns };
                _ = nanosleep(&ts, null);
                if (hdr.dwBufferLength > 0) @memset(dst[0..hdr.dwBufferLength], 0);
                hdr.dwBytesRecorded = hdr.dwBufferLength;
            }
        } else {
            hdr.dwBytesRecorded = 0;
        }
        hdr.dwFlags = (hdr.dwFlags & ~WHDR_INQUEUE) | WHDR_DONE;
        deliverWaveInCallback(sess, WIM_DATA, @intFromPtr(hdr));
    }
    return null;
}

pub fn thunkWaveInGetNumDevs() callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    return 1;
}

pub fn thunkWaveInGetDevCapsA(u_device_id: usize, pwic: ?*anyopaque, cbwic: u32) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    const id32: u32 = @truncate(u_device_id);
    if (id32 != 0 and id32 != @as(u32, @truncate(WAVE_MAPPER))) return MMSYSERR_BADDEVICEID;
    const dst = pwic orelse return 11; // MMSYSERR_INVALPARAM
    var caps = WaveInCapsA{};
    const name = "Vodka PipeWire Microphone";
    @memcpy(caps.szPname[0..name.len], name);
    caps.szPname[name.len] = 0;
    const src_bytes = std.mem.asBytes(&caps);
    const copy_n = @min(@as(usize, cbwic), src_bytes.len);
    if (copy_n > 0) @memcpy(@as([*]u8, @ptrCast(dst))[0..copy_n], src_bytes[0..copy_n]);
    return 0;
}

pub fn thunkWaveInGetDevCapsW(u_device_id: usize, pwic: ?*anyopaque, cbwic: u32) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    const id32: u32 = @truncate(u_device_id);
    if (id32 != 0 and id32 != @as(u32, @truncate(WAVE_MAPPER))) return MMSYSERR_BADDEVICEID;
    const dst = pwic orelse return 11; // MMSYSERR_INVALPARAM
    var caps = WaveInCapsW{};
    const name = "Vodka PipeWire Microphone";
    for (name, 0..) |ch, i| caps.szPname[i] = ch;
    caps.szPname[name.len] = 0;
    const src_bytes = std.mem.asBytes(&caps);
    const copy_n = @min(@as(usize, cbwic), src_bytes.len);
    if (copy_n > 0) @memcpy(@as([*]u8, @ptrCast(dst))[0..copy_n], src_bytes[0..copy_n]);
    return 0;
}

pub fn thunkWaveInOpen(phwi: ?*usize, u_device_id: u32, pwfx: ?*const WaveFormatEx, dw_callback: usize, dw_instance: usize, fdw_open: u32) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    if (u_device_id != 0 and u_device_id != 0xFFFF_FFFF) return MMSYSERR_BADDEVICEID;
    if ((fdw_open & 0x0001) != 0) return 0; // WAVE_FORMAT_QUERY
    const sess = std.heap.c_allocator.create(WaveInSession) catch return 7; // MMSYSERR_NOMEM
    var sr: u32 = 48000;
    var ch: u16 = 1;
    var bits: u16 = 16;
    var is_flt: bool = false;
    if (pwfx) |f| {
        sr = @max(f.nSamplesPerSec, 8000);
        ch = @min(@max(f.nChannels, 1), 2);
        bits = if (f.wBitsPerSample == 32) 32 else 16;
        is_flt = (f.wFormatTag == 3);
    }
    const pcm = openAlsaCapturePcm(ch, sr, bits, is_flt, 40_000);
    while (!g_wavein_lock.tryLock()) std.atomic.spinLoopHint();
    const h = g_wavein_next_handle;
    g_wavein_next_handle += 1;
    sess.* = .{
        .handle = h,
        .callback = dw_callback,
        .instance = dw_instance,
        .flags = fdw_open,
        .sample_rate = sr,
        .channels = ch,
        .bits_per_sample = bits,
        .is_float = is_flt,
        .frame_bytes = @as(usize, ch) * (@as(usize, bits) / 8),
        .alsa_pcm = pcm,
    };
    var stored = false;
    for (&g_wavein_sessions) |*slot| {
        if (slot.* == null) {
            slot.* = sess;
            stored = true;
            break;
        }
    }
    g_wavein_lock.unlock();
    if (!stored) {
        sess.release();
        return 4; // MMSYSERR_ALLOCATED
    }
    if (phwi) |p| p.* = h;
    deliverWaveInCallback(sess, WIM_OPEN, 0);
    return 0;
}

pub fn thunkWaveInPrepareHeader(_: usize, pwh: ?*WaveHdr, _: u32) callconv(win64_cc) u32 {
    if (pwh) |h| h.dwFlags |= WHDR_PREPARED;
    return 0;
}

pub fn thunkWaveInUnprepareHeader(_: usize, pwh: ?*WaveHdr, _: u32) callconv(win64_cc) u32 {
    if (pwh) |h| h.dwFlags &= ~WHDR_PREPARED;
    return 0;
}

pub fn thunkWaveInAddBuffer(hwi: usize, pwh: ?*WaveHdr, _: u32) callconv(win64_cc) u32 {
    const hdr = pwh orelse return 11;
    const sess = findWaveInSessionRetained(hwi) orelse return 5; // MMSYSERR_INVALHANDLE
    defer sess.release();
    hdr.dwBytesRecorded = 0;
    hdr.dwFlags = (hdr.dwFlags & ~WHDR_DONE) | WHDR_INQUEUE;
    while (!sess.q_lock.tryLock()) std.atomic.spinLoopHint();
    if (sess.q_tail -% sess.q_head < 64) {
        sess.q_bufs[sess.q_tail & 63] = hdr;
        sess.q_tail +%= 1;
    }
    sess.q_lock.unlock();
    return 0;
}

pub fn thunkWaveInStart(hwi: usize) callconv(win64_cc) u32 {
    const sess = findWaveInSessionRetained(hwi) orelse return 5;
    defer sess.release();
    sess.running.store(true, .release);
    if (!sess.thread_started.swap(true, .acq_rel)) {
        sess.retain();
        var tid: usize = 0;
        if (pthread_create(&tid, null, waveInCaptureThread, sess) == 0) {
            _ = pthread_detach(tid);
        } else {
            sess.thread_started.store(false, .release);
            sess.release();
        }
    }
    return 0;
}

pub fn thunkWaveInStop(hwi: usize) callconv(win64_cc) u32 {
    const sess = findWaveInSessionRetained(hwi) orelse return 5;
    defer sess.release();
    sess.running.store(false, .release);
    return 0;
}

pub fn thunkWaveInReset(hwi: usize) callconv(win64_cc) u32 {
    const sess = findWaveInSessionRetained(hwi) orelse return 5;
    defer sess.release();
    sess.running.store(false, .release);
    while (true) {
        var hdr_opt: ?*WaveHdr = null;
        while (!sess.q_lock.tryLock()) std.atomic.spinLoopHint();
        if (sess.q_head != sess.q_tail) {
            hdr_opt = sess.q_bufs[sess.q_head & 63];
            sess.q_bufs[sess.q_head & 63] = null;
            sess.q_head +%= 1;
        }
        sess.q_lock.unlock();
        const hdr = hdr_opt orelse break;
        hdr.dwBytesRecorded = 0;
        hdr.dwFlags = (hdr.dwFlags & ~WHDR_INQUEUE) | WHDR_DONE;
        deliverWaveInCallback(sess, WIM_DATA, @intFromPtr(hdr));
    }
    return 0;
}

pub fn thunkWaveInClose(hwi: usize) callconv(win64_cc) u32 {
    var removed: ?*WaveInSession = null;
    while (!g_wavein_lock.tryLock()) std.atomic.spinLoopHint();
    for (&g_wavein_sessions) |*slot| {
        if (slot.*) |s| {
            if (s.handle == hwi and hwi != 0) {
                removed = s;
                slot.* = null;
                break;
            }
        }
    }
    g_wavein_lock.unlock();
    if (removed) |sess| {
        sess.running.store(false, .release);
        sess.closed.store(true, .release);
        deliverWaveInCallback(sess, WIM_CLOSE, 0);
        sess.release();
    }
    return 0;
}

var g_waveout_lock: std.atomic.Mutex = .unlocked;
var g_waveout_sessions: [32]WaveOutSession = @splat(.{});
var g_waveout_next_handle: usize = 0xA001;

fn deliverWaveOutCallback(sess: WaveOutSession, msg: u32, param1: usize) void {
    const cb_type = sess.flags & CALLBACK_TYPEMASK;
    if (cb_type == CALLBACK_FUNCTION and sess.callback >= 0x10000) {
        const Fn = *const fn (usize, u32, usize, usize, usize) callconv(win64_cc) void;
        const f: Fn = @ptrFromInt(sess.callback);
        f(sess.handle, msg, sess.instance, param1, 0);
    } else if (cb_type == CALLBACK_EVENT and sess.callback != 0) {
        _ = os_thunks.thunkSetEvent(sess.callback);
    }
}

fn findWaveOutSession(hwo: usize) ?WaveOutSession {
    while (!g_waveout_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_waveout_lock.unlock();
    for (&g_waveout_sessions) |*s| {
        if (s.handle == hwo and hwo != 0) return s.*;
    }
    return null;
}

pub fn thunkWaveOutGetNumDevs() callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    return 1;
}

pub fn thunkWaveOutGetDevCapsA(u_device_id: usize, pwoc: ?*anyopaque, cbwoc: u32) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    const id32: u32 = @truncate(u_device_id);
    if (id32 != 0 and id32 != @as(u32, @truncate(WAVE_MAPPER))) return MMSYSERR_BADDEVICEID;
    const dst = pwoc orelse return 11; // MMSYSERR_INVALPARAM
    var caps = WaveOutCapsA{};
    const name = "Vodka PipeWire Audio";
    @memcpy(caps.szPname[0..name.len], name);
    caps.szPname[name.len] = 0;
    const src_bytes = std.mem.asBytes(&caps);
    const copy_n = @min(@as(usize, cbwoc), src_bytes.len);
    if (copy_n > 0) @memcpy(@as([*]u8, @ptrCast(dst))[0..copy_n], src_bytes[0..copy_n]);
    return 0;
}

pub fn thunkWaveOutGetDevCapsW(u_device_id: usize, pwoc: ?*anyopaque, cbwoc: u32) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    const id32: u32 = @truncate(u_device_id);
    if (id32 != 0 and id32 != @as(u32, @truncate(WAVE_MAPPER))) return MMSYSERR_BADDEVICEID;
    const dst = pwoc orelse return 11;
    var caps = WaveOutCapsW{};
    const name = "Vodka PipeWire Audio";
    for (name, 0..) |ch, i| caps.szPname[i] = ch;
    caps.szPname[name.len] = 0;
    const src_bytes = std.mem.asBytes(&caps);
    const copy_n = @min(@as(usize, cbwoc), src_bytes.len);
    if (copy_n > 0) @memcpy(@as([*]u8, @ptrCast(dst))[0..copy_n], src_bytes[0..copy_n]);
    return 0;
}

pub fn thunkWaveOutOpen(phwo: ?*usize, u_device_id: u32, _: ?*const WaveFormatEx, dw_callback: usize, dw_instance: usize, fdw_open: u32) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    if (u_device_id != 0 and u_device_id != 0xFFFF_FFFF) return MMSYSERR_BADDEVICEID;
    if ((fdw_open & 0x0001) != 0) return 0; // WAVE_FORMAT_QUERY
    var sess = WaveOutSession{
        .handle = 0xA001,
        .callback = dw_callback,
        .instance = dw_instance,
        .flags = fdw_open,
    };
    while (!g_waveout_lock.tryLock()) std.atomic.spinLoopHint();
    const h = g_waveout_next_handle;
    g_waveout_next_handle += 1;
    sess.handle = h;
    for (&g_waveout_sessions) |*slot| {
        if (slot.handle == 0) {
            slot.* = sess;
            break;
        }
    }
    g_waveout_lock.unlock();
    if (phwo) |p| p.* = h;
    deliverWaveOutCallback(sess, WOM_OPEN, 0);
    return 0;
}

pub fn thunkWaveOutWrite(hwo: usize, pwh: ?*WaveHdr, _: u32) callconv(win64_cc) u32 {
    if (pwh) |h| h.dwFlags |= WHDR_DONE;
    if (findWaveOutSession(hwo)) |sess| {
        deliverWaveOutCallback(sess, WOM_DONE, if (pwh) |h| @intFromPtr(h) else 0);
    }
    return 0;
}

pub fn thunkWaveOutReset(_: usize) callconv(win64_cc) u32 {
    return 0;
}

pub fn thunkWaveOutClose(hwo: usize) callconv(win64_cc) u32 {
    var removed: ?WaveOutSession = null;
    while (!g_waveout_lock.tryLock()) std.atomic.spinLoopHint();
    for (&g_waveout_sessions) |*slot| {
        if (slot.handle == hwo and hwo != 0) {
            removed = slot.*;
            slot.* = .{};
            break;
        }
    }
    g_waveout_lock.unlock();
    if (removed) |sess| deliverWaveOutCallback(sess, WOM_CLOSE, 0);
    return 0;
}

const DRV_QUERYFUNCTIONINSTANCEIDSIZE: u32 = 0x0811;
const DRV_QUERYFUNCTIONINSTANCEID: u32 = 0x0812;
const MMSYSERR_NOTSUPPORTED: u32 = 8;

fn waveDeviceMessageCommon(dev_id: []const u8, u_msg: u32, dw1: usize, dw2: usize) u32 {
    if (u_msg == DRV_QUERYFUNCTIONINSTANCEIDSIZE) {
        if (dw1 >= 0x10000) {
            const out_bytes: *u32 = @ptrFromInt(dw1);
            out_bytes.* = @intCast((dev_id.len + 1) * 2);
            return 0;
        }
        return 11; // MMSYSERR_INVALPARAM
    }
    if (u_msg == DRV_QUERYFUNCTIONINSTANCEID) {
        if (dw1 >= 0x10000 and dw2 >= 2) {
            const dst: [*]u16 = @ptrFromInt(dw1);
            const max_chars = @min(dw2 / 2 - 1, dev_id.len);
            for (0..max_chars) |i| dst[i] = dev_id[i];
            dst[max_chars] = 0;
            return 0;
        }
        return 11; // MMSYSERR_INVALPARAM
    }
    return MMSYSERR_NOTSUPPORTED;
}

pub fn thunkWaveOutMessage(_: usize, u_msg: u32, dw1: usize, dw2: usize) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    return waveDeviceMessageCommon("{0.0.0.00000000}.{vodka-default}", u_msg, dw1, dw2);
}

pub fn thunkWaveInMessage(_: usize, u_msg: u32, dw1: usize, dw2: usize) callconv(win64_cc) u32 {
    _ = probeAudioBackend();
    return waveDeviceMessageCommon("{0.0.1.00000000}.{vodka-default-mic}", u_msg, dw1, dw2);
}

pub fn resolveAudioThunk(func_name: []const u8) ?usize {
    // Note: Do NOT hijack XAudio2Create or DirectSoundCreate(8) here:
    // - XAudio2Create must resolve to the loaded xaudio2_9redist.dll / xaudio2_9.dll (which drives our WASAPI backend).
    // - DirectSoundCreate(8) resolves to ucrt_sys_thunks' real IDirectSound8 COM implementation.
    const map = .{
        .{ "waveOutGetNumDevs", @intFromPtr(&thunkWaveOutGetNumDevs) },
        .{ "waveOutGetDevCapsA", @intFromPtr(&thunkWaveOutGetDevCapsA) },
        .{ "waveOutGetDevCapsW", @intFromPtr(&thunkWaveOutGetDevCapsW) },
        .{ "waveOutOpen", @intFromPtr(&thunkWaveOutOpen) },
        .{ "waveOutWrite", @intFromPtr(&thunkWaveOutWrite) },
        .{ "waveOutReset", @intFromPtr(&thunkWaveOutReset) },
        .{ "waveOutClose", @intFromPtr(&thunkWaveOutClose) },
        .{ "waveOutMessage", @intFromPtr(&thunkWaveOutMessage) },
        .{ "waveInGetNumDevs", @intFromPtr(&thunkWaveInGetNumDevs) },
        .{ "waveInGetDevCapsA", @intFromPtr(&thunkWaveInGetDevCapsA) },
        .{ "waveInGetDevCapsW", @intFromPtr(&thunkWaveInGetDevCapsW) },
        .{ "waveInOpen", @intFromPtr(&thunkWaveInOpen) },
        .{ "waveInPrepareHeader", @intFromPtr(&thunkWaveInPrepareHeader) },
        .{ "waveInUnprepareHeader", @intFromPtr(&thunkWaveInUnprepareHeader) },
        .{ "waveInAddBuffer", @intFromPtr(&thunkWaveInAddBuffer) },
        .{ "waveInStart", @intFromPtr(&thunkWaveInStart) },
        .{ "waveInStop", @intFromPtr(&thunkWaveInStop) },
        .{ "waveInReset", @intFromPtr(&thunkWaveInReset) },
        .{ "waveInClose", @intFromPtr(&thunkWaveInClose) },
        .{ "waveInMessage", @intFromPtr(&thunkWaveInMessage) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "audio_thunks WASAPI IAudioClient / IAudioRenderClient / IAudioClock and waveOut" {
    _ = probeAudioBackend();
    try std.testing.expect(resolveAudioThunk("XAudio2Create") == null);
    try std.testing.expect(resolveAudioThunk("DirectSoundCreate8") == null);
    try std.testing.expect(resolveAudioThunk("waveOutGetNumDevs") != null);

    // IMMDeviceEnumerator -> IMMDevice -> Activate(IID_IAudioClient)
    const dev_enum: *MMDeviceEnumeratorObj = @ptrCast(@alignCast(getMMDeviceEnumerator()));
    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev_enum.lpVtbl.GetDefaultAudioEndpoint(dev_enum, 0, 0, &dev_raw));
    try std.testing.expect(dev_raw != null);
    const dev: *MMDeviceObj = @ptrCast(@alignCast(dev_raw.?));

    // Probe client released without stopping active client
    var probe_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev.lpVtbl.Activate(dev_raw.?, &IID_IAudioClient, 0x17, null, &probe_raw));
    try std.testing.expect(probe_raw != null);

    var obj: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev.lpVtbl.Activate(dev_raw.?, &IID_IAudioClient3, 0x17, null, &obj));
    try std.testing.expect(obj != null);

    const ac: *AudioClientObj = @ptrCast(@alignCast(obj.?));
    var mix_fmt: ?*WaveFormatEx = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetMixFormat(obj.?, &mix_fmt));
    try std.testing.expectEqual(@as(u32, 48000), mix_fmt.?.nSamplesPerSec);
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.SetClientProperties(obj.?, null));
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Initialize(obj.?, 0, 0, 200_000, 0, mix_fmt, null));

    // Pre-Start buffer fill deterministically increments GetCurrentPadding and Reset zeroes it.
    var rc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetService(obj.?, &IID_IAudioRenderClient, &rc_raw));
    const rc: *AudioRenderClientObj = @ptrCast(@alignCast(rc_raw.?));
    var buf: ?[*]u8 = null;
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.GetBuffer(rc_raw.?, 256, &buf));
    try std.testing.expect(buf != null);
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.ReleaseBuffer(rc_raw.?, 256, 0x2));
    var pad: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetCurrentPadding(obj.?, &pad));
    try std.testing.expectEqual(@as(u32, 256), pad);
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Reset(obj.?));
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetCurrentPadding(obj.?, &pad));
    try std.testing.expectEqual(@as(u32, 0), pad);

    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Start(obj.?));

    // Releasing the probe client must NOT stop the active playback stream
    const probe_ac: *AudioClientObj = @ptrCast(@alignCast(probe_raw.?));
    try std.testing.expectEqual(@as(u32, 0), probe_ac.lpVtbl.Release(probe_raw.?));
    try std.testing.expect(g_stream.running.load(.acquire));

    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.GetBuffer(rc_raw.?, 256, &buf));
    try std.testing.expect(buf != null);
    try std.testing.expectEqual(@as(i32, 0), rc.lpVtbl.ReleaseBuffer(rc_raw.?, 256, 0x2));
    try std.testing.expect(g_stream.frames_written.load(.acquire) >= 512);

    // IAudioClock service
    var clk_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.GetService(obj.?, &IID_IAudioClock, &clk_raw));
    const clk: *AudioClockObj = @ptrCast(@alignCast(clk_raw.?));
    var freq: u64 = 0;
    var pos: u64 = 0;
    var qpc: u64 = 0;
    try std.testing.expectEqual(@as(i32, 0), clk.lpVtbl.GetFrequency(clk_raw.?, &freq));
    try std.testing.expectEqual(@as(u64, 48000), freq);
    try std.testing.expectEqual(@as(i32, 0), clk.lpVtbl.GetPosition(clk_raw.?, &pos, &qpc));
    try std.testing.expect(pos >= 256);

    try std.testing.expectEqual(@as(i32, 0), ac.lpVtbl.Stop(obj.?));
    try std.testing.expectEqual(@as(u32, 0), ac.lpVtbl.Release(obj.?));

    // IPropertyStore PKEY_AudioEngine_DeviceFormat
    var ps_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev.lpVtbl.OpenPropertyStore(dev_raw.?, 0, &ps_raw));
    const ps: *PropStoreObj = @ptrCast(@alignCast(ps_raw.?));
    const dev_fmt_key = PropertyKey{ .fmtid = FMTID_AUDIO_ENGINE, .pid = 0 };
    var pv = PropVariant{};
    try std.testing.expectEqual(@as(i32, 0), ps.lpVtbl.GetValue(ps_raw.?, &dev_fmt_key, &pv));
    try std.testing.expectEqual(@as(u16, 65), pv.vt);
    try std.testing.expectEqual(@as(usize, @sizeOf(WaveFormatExtensible)), pv.val1);

    // IMMDevice::Activate(IID_IAudioSessionManager2) -> GetAudioSessionControl -> QueryInterface(IID_IAudioSessionControl2) -> SetDuckingPreference
    var mgr_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), dev.lpVtbl.Activate(dev_raw.?, &IID_IAudioSessionManager2, 0x17, null, &mgr_raw));
    try std.testing.expect(mgr_raw != null);
    const mgr: *AudioSessionManagerObj = @ptrCast(@alignCast(mgr_raw.?));

    var ctrl_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), mgr.lpVtbl.GetAudioSessionControl(mgr_raw.?, null, 0, &ctrl_raw));
    try std.testing.expect(ctrl_raw != null);
    const ctrl: *AudioSessionControlObj = @ptrCast(@alignCast(ctrl_raw.?));

    var ctrl2_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), ctrl.lpVtbl.QueryInterface(ctrl_raw.?, &IID_IAudioSessionControl2, &ctrl2_raw));
    try std.testing.expect(ctrl2_raw != null);
    const ctrl2: *AudioSessionControlObj = @ptrCast(@alignCast(ctrl2_raw.?));
    try std.testing.expectEqual(@as(i32, 0), ctrl2.lpVtbl.SetDuckingPreference(ctrl2_raw.?, 1));

    var vol_raw: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), mgr.lpVtbl.GetSimpleAudioVolume(mgr_raw.?, null, 0, &vol_raw));
    try std.testing.expect(vol_raw != null);
    const vol: *SimpleAudioVolumeObj = @ptrCast(@alignCast(vol_raw.?));
    try std.testing.expectEqual(@as(i32, 0), vol.lpVtbl.SetMasterVolume(vol_raw.?, 0.75, null));
    var level: f32 = 0.0;
    try std.testing.expectEqual(@as(i32, 0), vol.lpVtbl.GetMasterVolume(vol_raw.?, &level));
    try std.testing.expectEqual(@as(f32, 0.75), level);
}
