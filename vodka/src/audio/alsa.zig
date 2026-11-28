// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11: Dynamic ALSA PCM audio backend (dlopen("libasound.so.2")).
// Supports snd_asoundlib_version, snd_pcm_open/set_params/writei/readi/drain/close,
// device enumeration, and seamless headless ring-buffer fallback when hardware PCM is unavailable.

const std = @import("std");
const ringbuf = @import("ringbuf.zig");
const wasapi = @import("wasapi.zig");

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;

pub const SND_PCM_STREAM_PLAYBACK: c_int = 0;
pub const SND_PCM_STREAM_CAPTURE: c_int = 1;
pub const SND_PCM_NONBLOCK: c_int = 0x00000001;
pub const SND_PCM_FORMAT_S16_LE: c_int = 2;
pub const SND_PCM_FORMAT_S32_LE: c_int = 10;
pub const SND_PCM_FORMAT_FLOAT_LE: c_int = 14;
pub const SND_PCM_ACCESS_RW_INTERLEAVED: c_int = 3;

const PfnSndVersion = *const fn () callconv(.c) [*:0]const u8;
const PfnSndPcmOpen = *const fn (*?*anyopaque, [*:0]const u8, c_int, c_int) callconv(.c) c_int;
const PfnSndPcmClose = *const fn (?*anyopaque) callconv(.c) c_int;
const PfnSndPcmSetParams = *const fn (?*anyopaque, c_int, c_int, c_uint, c_uint, c_int, c_uint) callconv(.c) c_int;
const PfnSndPcmWritei = *const fn (?*anyopaque, *const anyopaque, c_ulong) callconv(.c) c_long;
const PfnSndPcmReadi = *const fn (?*anyopaque, *anyopaque, c_ulong) callconv(.c) c_long;
const PfnSndPcmDrain = *const fn (?*anyopaque) callconv(.c) c_int;
const PfnSndPcmDrop = *const fn (?*anyopaque) callconv(.c) c_int;
const PfnSndPcmPrepare = *const fn (?*anyopaque) callconv(.c) c_int;
const PfnSndPcmRecover = *const fn (?*anyopaque, c_int, c_int) callconv(.c) c_int;

pub const AlsaLib = struct {
    loaded: bool = false,
    handle: ?*anyopaque = null,
    version_buf: [64]u8 = @splat(0),
    version_len: usize = 0,

    snd_asoundlib_version: ?PfnSndVersion = null,
    snd_pcm_open: ?PfnSndPcmOpen = null,
    snd_pcm_close: ?PfnSndPcmClose = null,
    snd_pcm_set_params: ?PfnSndPcmSetParams = null,
    snd_pcm_writei: ?PfnSndPcmWritei = null,
    snd_pcm_readi: ?PfnSndPcmReadi = null,
    snd_pcm_drain: ?PfnSndPcmDrain = null,
    snd_pcm_drop: ?PfnSndPcmDrop = null,
    snd_pcm_prepare: ?PfnSndPcmPrepare = null,
    snd_pcm_recover: ?PfnSndPcmRecover = null,

    pub fn versionSlice(self: *const AlsaLib) []const u8 {
        return self.version_buf[0..self.version_len];
    }
};

var g_alsa: AlsaLib = .{};

fn loadSym(handle: *anyopaque, comptime T: type, name: [*:0]const u8) ?T {
    const p = dlsym(handle, name) orelse return null;
    return @ptrCast(@alignCast(p));
}

pub fn probe() *const AlsaLib {
    if (g_alsa.loaded) return &g_alsa;
    g_alsa.loaded = true;

    const handle = dlopen("libasound.so.2", RTLD_NOW | RTLD_LOCAL) orelse
        dlopen("libasound.so", RTLD_NOW | RTLD_LOCAL) orelse return &g_alsa;
    g_alsa.handle = handle;

    g_alsa.snd_asoundlib_version = loadSym(handle, PfnSndVersion, "snd_asoundlib_version");
    g_alsa.snd_pcm_open = loadSym(handle, PfnSndPcmOpen, "snd_pcm_open");
    g_alsa.snd_pcm_close = loadSym(handle, PfnSndPcmClose, "snd_pcm_close");
    g_alsa.snd_pcm_set_params = loadSym(handle, PfnSndPcmSetParams, "snd_pcm_set_params");
    g_alsa.snd_pcm_writei = loadSym(handle, PfnSndPcmWritei, "snd_pcm_writei");
    g_alsa.snd_pcm_readi = loadSym(handle, PfnSndPcmReadi, "snd_pcm_readi");
    g_alsa.snd_pcm_drain = loadSym(handle, PfnSndPcmDrain, "snd_pcm_drain");
    g_alsa.snd_pcm_drop = loadSym(handle, PfnSndPcmDrop, "snd_pcm_drop");
    g_alsa.snd_pcm_prepare = loadSym(handle, PfnSndPcmPrepare, "snd_pcm_prepare");
    g_alsa.snd_pcm_recover = loadSym(handle, PfnSndPcmRecover, "snd_pcm_recover");

    if (g_alsa.snd_asoundlib_version) |ver_fn| {
        const ver = std.mem.span(ver_fn());
        const n = @min(ver.len, g_alsa.version_buf.len - 1);
        @memcpy(g_alsa.version_buf[0..n], ver[0..n]);
        g_alsa.version_len = n;
    }

    return &g_alsa;
}

pub fn isAvailable() bool {
    return probe().handle != null;
}

pub fn libraryVersion() []const u8 {
    return probe().versionSlice();
}

pub const AlsaDeviceDescriptor = struct {
    pcm_name: []const u8,
    display_name: []const u8,
    flow: wasapi.AudioDataFlow,
};

pub const STANDARD_ALSA_DEVICES = [_]AlsaDeviceDescriptor{
    .{ .pcm_name = "default", .display_name = "ALSA Default Playback Device", .flow = .render },
    .{ .pcm_name = "default", .display_name = "ALSA Default Capture Device", .flow = .capture },
};

pub fn populateEndpoints(reg: *wasapi.EndpointRegistry) !void {
    const tag = if (isAvailable()) "alsa" else "software";
    const fmt = ringbuf.AudioFormat{ .sample_rate = 48000, .channels = 2, .sample_format = .f32_le };
    try reg.register(wasapi.AudioEndpoint.init("alsa-default-out", "ALSA Default Playback Device", .render, true, fmt, tag));
    try reg.register(wasapi.AudioEndpoint.init("alsa-default-in", "ALSA Default Capture Device", .capture, true, fmt, tag));
}

pub const AlsaStream = struct {
    allocator: std.mem.Allocator,
    flow: wasapi.AudioDataFlow,
    format: ringbuf.AudioFormat,
    ring: ringbuf.PcmRingBuffer,
    pcm: ?*anyopaque = null,
    active: bool = false,
    software_fallback: bool = true,
    frames_processed: u64 = 0,

    pub fn open(
        allocator: std.mem.Allocator,
        device_name: [*:0]const u8,
        flow: wasapi.AudioDataFlow,
        format: ringbuf.AudioFormat,
        buffer_frames: usize,
        try_hardware: bool,
    ) !AlsaStream {
        var rb = try ringbuf.PcmRingBuffer.init(allocator, format, buffer_frames);
        errdefer rb.deinit(allocator);

        var pcm: ?*anyopaque = null;
        var soft_fb = true;

        if (try_hardware) {
            const lib = probe();
            if (lib.snd_pcm_open) |open_fn| {
                const dir: c_int = if (flow == .capture) SND_PCM_STREAM_CAPTURE else SND_PCM_STREAM_PLAYBACK;
                if (open_fn(&pcm, device_name, dir, SND_PCM_NONBLOCK) == 0 and pcm != null) {
                    const alsa_fmt: c_int = switch (format.sample_format) {
                        .i16_le => SND_PCM_FORMAT_S16_LE,
                        .i24_le, .i32_le => SND_PCM_FORMAT_S32_LE,
                        .f32_le => SND_PCM_FORMAT_FLOAT_LE,
                    };
                    const latency_us: c_uint = @intCast(@max(format.durationUs(buffer_frames), 20_000));
                    if (lib.snd_pcm_set_params) |set_fn| {
                        if (set_fn(
                            pcm,
                            alsa_fmt,
                            SND_PCM_ACCESS_RW_INTERLEAVED,
                            format.channels,
                            format.sample_rate,
                            1,
                            latency_us,
                        ) == 0) {
                            soft_fb = false;
                        } else {
                            if (lib.snd_pcm_close) |close_fn| _ = close_fn(pcm);
                            pcm = null;
                        }
                    }
                }
            }
        }

        return .{
            .allocator = allocator,
            .flow = flow,
            .format = format,
            .ring = rb,
            .pcm = pcm,
            .active = false,
            .software_fallback = soft_fb,
        };
    }

    pub fn start(self: *AlsaStream) void {
        const lib = probe();
        if (self.pcm) |p| {
            if (lib.snd_pcm_prepare) |prep| _ = prep(p);
        }
        self.active = true;
    }

    pub fn stop(self: *AlsaStream) void {
        const lib = probe();
        if (self.pcm) |p| {
            if (lib.snd_pcm_drop) |drop_fn| _ = drop_fn(p);
        }
        self.active = false;
    }

    pub fn drain(self: *AlsaStream) void {
        const lib = probe();
        if (self.pcm) |p| {
            if (lib.snd_pcm_drain) |drain_fn| _ = drain_fn(p);
        }
    }

    pub fn writeF32(self: *AlsaStream, samples: []const f32) usize {
        const ch: usize = self.format.channels;
        if (ch == 0) return 0;
        const frames = samples.len / ch;
        if (frames == 0) return 0;

        if (!self.software_fallback and self.pcm != null and self.format.sample_format == .f32_le) {
            const lib = probe();
            if (lib.snd_pcm_writei) |write_fn| {
                const rc = write_fn(self.pcm, @ptrCast(samples.ptr), @intCast(frames));
                if (rc >= 0) {
                    const n: usize = @intCast(rc);
                    self.frames_processed += n;
                    return n;
                }
                if (lib.snd_pcm_recover) |rec_fn| {
                    _ = rec_fn(self.pcm, @intCast(rc), 1);
                }
            }
        }

        const w = self.ring.writeF32(samples);
        self.frames_processed += w;
        return w;
    }

    pub fn readF32(self: *AlsaStream, out_samples: []f32) usize {
        const ch: usize = self.format.channels;
        if (ch == 0) return 0;
        const frames = out_samples.len / ch;
        if (frames == 0) return 0;

        if (!self.software_fallback and self.pcm != null and self.format.sample_format == .f32_le) {
            const lib = probe();
            if (lib.snd_pcm_readi) |read_fn| {
                const rc = read_fn(self.pcm, @ptrCast(out_samples.ptr), @intCast(frames));
                if (rc >= 0) {
                    const n: usize = @intCast(rc);
                    self.frames_processed += n;
                    return n;
                }
            }
        }

        const r = self.ring.readF32(out_samples);
        self.frames_processed += r;
        return r;
    }

    pub fn paddingFrames(self: *const AlsaStream) usize {
        return self.ring.availableRead();
    }

    pub fn close(self: *AlsaStream) void {
        self.stop();
        const lib = probe();
        if (self.pcm) |p| {
            if (lib.snd_pcm_close) |close_fn| _ = close_fn(p);
            self.pcm = null;
        }
        self.ring.deinit(self.allocator);
    }
};

test "ALSA dynamic probe, version query, and fallback stream lifecycle" {
    const allocator = std.testing.allocator;
    const lib = probe();
    if (lib.handle != null) {
        try std.testing.expect(lib.versionSlice().len > 0);
    }

    const fmt = ringbuf.AudioFormat{ .sample_rate = 48000, .channels = 2, .sample_format = .f32_le };
    var stream = try AlsaStream.open(allocator, "null", .render, fmt, 512, false);
    defer stream.close();

    stream.start();
    const samples = [_]f32{ 0.125, -0.125, 0.25, -0.25 };
    try std.testing.expectEqual(@as(usize, 2), stream.writeF32(&samples));
    try std.testing.expectEqual(@as(usize, 2), stream.paddingFrames());

    var out: [4]f32 = @splat(0);
    try std.testing.expectEqual(@as(usize, 2), stream.readF32(&out));
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), out[2], 1e-6);
    stream.drain();
}
