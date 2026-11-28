// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11: Native WASAPI audio engine (EndpointRegistry, AudioSession, and AudioClient).
// Implements shared/exclusive stream initialization, buffer padding, render/capture buffer
// acquire/release cycles, per-session volume/mute ramps, and event-driven readiness signals.
// Octavia's Mandachord stays locked in phase across every PipeWire & ALSA audio endpoint.

const std = @import("std");
const ringbuf = @import("ringbuf.zig");

pub const AudioDataFlow = enum(u32) {
    render = 0,
    capture = 1,
    all = 2,
};

pub const AudioShareMode = enum(u32) {
    shared = 0,
    exclusive = 1,
};

pub const StreamState = enum(u32) {
    uninitialized = 0,
    stopped = 1,
    running = 2,
    paused = 3,
    reset = 4,
};

pub const AUDCLNT_BUFFERFLAGS_SILENT: u32 = 0x2;

pub const AudioEndpoint = struct {
    id: [64]u8 = @splat(0),
    id_len: usize = 0,
    name: [128]u8 = @splat(0),
    name_len: usize = 0,
    flow: AudioDataFlow = .render,
    is_default: bool = false,
    active: bool = true,
    mix_format: ringbuf.AudioFormat = .{},
    backend_tag: [16]u8 = @splat(0),
    backend_tag_len: usize = 0,

    pub fn init(
        id_str: []const u8,
        name_str: []const u8,
        flow: AudioDataFlow,
        is_default: bool,
        mix_format: ringbuf.AudioFormat,
        backend_tag: []const u8,
    ) AudioEndpoint {
        var ep = AudioEndpoint{
            .flow = flow,
            .is_default = is_default,
            .active = true,
            .mix_format = mix_format,
        };
        const il = @min(id_str.len, ep.id.len - 1);
        @memcpy(ep.id[0..il], id_str[0..il]);
        ep.id_len = il;

        const nl = @min(name_str.len, ep.name.len - 1);
        @memcpy(ep.name[0..nl], name_str[0..nl]);
        ep.name_len = nl;

        const bl = @min(backend_tag.len, ep.backend_tag.len - 1);
        @memcpy(ep.backend_tag[0..bl], backend_tag[0..bl]);
        ep.backend_tag_len = bl;
        return ep;
    }

    pub fn idSlice(self: *const AudioEndpoint) []const u8 {
        return self.id[0..self.id_len];
    }

    pub fn nameSlice(self: *const AudioEndpoint) []const u8 {
        return self.name[0..self.name_len];
    }

    pub fn backendSlice(self: *const AudioEndpoint) []const u8 {
        return self.backend_tag[0..self.backend_tag_len];
    }
};

pub const EndpointRegistry = struct {
    allocator: std.mem.Allocator,
    endpoints: std.ArrayList(AudioEndpoint),

    pub fn init(allocator: std.mem.Allocator) EndpointRegistry {
        return .{
            .allocator = allocator,
            .endpoints = .empty,
        };
    }

    pub fn deinit(self: *EndpointRegistry) void {
        self.endpoints.deinit(self.allocator);
    }

    pub fn register(self: *EndpointRegistry, ep: AudioEndpoint) !void {
        if (ep.is_default) {
            for (self.endpoints.items) |*existing| {
                if (existing.flow == ep.flow) existing.is_default = false;
            }
        }
        try self.endpoints.append(self.allocator, ep);
    }

    pub fn populateDefaults(self: *EndpointRegistry, backend_name: []const u8) !void {
        const default_fmt = ringbuf.AudioFormat{
            .sample_rate = 48000,
            .channels = 2,
            .sample_format = .f32_le,
        };
        try self.register(AudioEndpoint.init(
            "vodka-render-default",
            "Vodka Default Audio Output",
            .render,
            true,
            default_fmt,
            backend_name,
        ));
        try self.register(AudioEndpoint.init(
            "vodka-capture-default",
            "Vodka Default Audio Input",
            .capture,
            true,
            default_fmt,
            backend_name,
        ));
    }

    pub fn getDefault(self: *const EndpointRegistry, flow: AudioDataFlow) ?*const AudioEndpoint {
        for (self.endpoints.items) |*ep| {
            if (ep.flow == flow and ep.is_default and ep.active) return ep;
        }
        for (self.endpoints.items) |*ep| {
            if (ep.flow == flow and ep.active) return ep;
        }
        return null;
    }

    pub fn findById(self: *const EndpointRegistry, id: []const u8) ?*const AudioEndpoint {
        for (self.endpoints.items) |*ep| {
            if (std.mem.eql(u8, ep.idSlice(), id)) return ep;
        }
        return null;
    }

    pub fn count(self: *const EndpointRegistry, flow: AudioDataFlow) usize {
        if (flow == .all) return self.endpoints.items.len;
        var n: usize = 0;
        for (self.endpoints.items) |ep| {
            if (ep.flow == flow) n += 1;
        }
        return n;
    }
};

pub const AudioSession = struct {
    session_id: u32 = 1,
    volume: f32 = 1.0,
    muted: bool = false,
    channel_volumes: [8]f32 = .{ 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0 },
    gain_ramp: ringbuf.GainRamp = ringbuf.GainRamp.init(1.0, 128),

    pub fn setMasterVolume(self: *AudioSession, vol: f32) void {
        self.volume = std.math.clamp(vol, 0.0, 1.0);
        self.gain_ramp.setGain(self.volume);
    }

    pub fn setMute(self: *AudioSession, mute: bool) void {
        self.muted = mute;
        self.gain_ramp.setMuted(mute);
    }

    pub fn setChannelVolume(self: *AudioSession, ch: usize, vol: f32) void {
        if (ch < self.channel_volumes.len) {
            self.channel_volumes[ch] = std.math.clamp(vol, 0.0, 1.0);
        }
    }

    pub fn effectiveGain(self: *const AudioSession) f32 {
        return if (self.muted) 0.0 else self.volume;
    }
};

pub const EventCallback = *const fn (user_data: ?*anyopaque) void;

pub const AudioClient = struct {
    allocator: std.mem.Allocator,
    state: StreamState = .uninitialized,
    share_mode: AudioShareMode = .shared,
    flow: AudioDataFlow = .render,
    format: ringbuf.AudioFormat = .{},
    event_driven: bool = false,
    event_pending: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    event_callback: ?EventCallback = null,
    event_user_data: ?*anyopaque = null,
    session: AudioSession = .{},
    ring: ?ringbuf.PcmRingBuffer = null,
    staging_buf: []u8 = &.{},
    locked_render_frames: usize = 0,
    locked_capture_frames: usize = 0,
    frames_rendered: u64 = 0,
    frames_captured: u64 = 0,

    pub fn init(allocator: std.mem.Allocator) AudioClient {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *AudioClient) void {
        if (self.ring) |*r| {
            r.deinit(self.allocator);
            self.ring = null;
        }
        if (self.staging_buf.len > 0) {
            self.allocator.free(self.staging_buf);
            self.staging_buf = &.{};
        }
        self.state = .uninitialized;
    }

    pub fn initialize(
        self: *AudioClient,
        share_mode: AudioShareMode,
        flow: AudioDataFlow,
        format: ringbuf.AudioFormat,
        buffer_duration_100ns: u64,
        event_driven: bool,
    ) !void {
        if (self.state != .uninitialized) return error.AlreadyInitialized;
        const min_frames = format.framesForDuration100ns(@max(buffer_duration_100ns, 100_000));
        var rb = try ringbuf.PcmRingBuffer.init(self.allocator, format, min_frames);
        errdefer rb.deinit(self.allocator);

        const staging_bytes = rb.capacityFrames() * format.bytesPerFrame();
        const staging = try self.allocator.alloc(u8, staging_bytes);
        @memset(staging, 0);

        self.share_mode = share_mode;
        self.flow = flow;
        self.format = format;
        self.event_driven = event_driven;
        self.ring = rb;
        self.staging_buf = staging;
        self.state = .stopped;
        if (event_driven and flow == .render) {
            self.signalEvent();
        }
    }

    pub fn setEventCallback(self: *AudioClient, cb: ?EventCallback, user_data: ?*anyopaque) void {
        self.event_callback = cb;
        self.event_user_data = user_data;
    }

    pub fn signalEvent(self: *AudioClient) void {
        if (!self.event_driven) return;
        self.event_pending.store(true, .release);
        if (self.event_callback) |cb| cb(self.event_user_data);
    }

    pub fn pollEventSignal(self: *AudioClient) bool {
        return self.event_pending.swap(false, .acq_rel);
    }

    pub fn getBufferSize(self: *const AudioClient) !u32 {
        const r = &(self.ring orelse return error.NotInitialized);
        return @intCast(r.capacityFrames());
    }

    pub fn getCurrentPadding(self: *const AudioClient) !u32 {
        const r = &(self.ring orelse return error.NotInitialized);
        return @intCast(r.availableRead());
    }

    pub fn start(self: *AudioClient) !void {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (self.state == .running) return error.AlreadyRunning;
        self.state = .running;
        if (self.event_driven and self.flow == .render) {
            self.signalEvent();
        }
    }

    pub fn stop(self: *AudioClient) !void {
        if (self.state == .uninitialized) return error.NotInitialized;
        self.state = .stopped;
    }

    pub fn reset(self: *AudioClient) !void {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (self.state == .running) return error.StreamRunning;
        if (self.ring) |*r| r.reset();
        self.locked_render_frames = 0;
        self.locked_capture_frames = 0;
        self.frames_rendered = 0;
        self.frames_captured = 0;
        self.state = .reset;
    }

    /// Acquire a writable staging slice of `num_frames` for render submission.
    pub fn getRenderBuffer(self: *AudioClient, num_frames: u32) ![]u8 {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (self.flow != .render) return error.WrongDataFlow;
        if (self.locked_render_frames != 0) return error.BufferAlreadyLocked;

        const r = &(self.ring orelse return error.NotInitialized);
        if (num_frames > r.availableWrite()) return error.BufferTooLarge;

        const byte_len = self.format.framesToBytes(num_frames);
        self.locked_render_frames = num_frames;
        return self.staging_buf[0..byte_len];
    }

    /// Commit `num_frames` previously acquired by `getRenderBuffer`, applying session gain/mute ramp.
    pub fn releaseRenderBuffer(self: *AudioClient, num_frames: u32, flags: u32) !void {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (num_frames > self.locked_render_frames) return error.InvalidFrameCount;
        defer self.locked_render_frames = 0;

        if (num_frames == 0) return;
        const r = &(self.ring orelse return error.NotInitialized);
        const byte_len = self.format.framesToBytes(num_frames);
        const slice = self.staging_buf[0..byte_len];

        if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0) {
            @memset(slice, 0);
        } else if (self.format.sample_format == .f32_le) {
            const f32_slice = std.mem.bytesAsSlice(f32, @as([]align(@alignOf(f32)) u8, @alignCast(slice)));
            self.session.gain_ramp.processInPlace(f32_slice, self.format.channels);
        }

        const written = r.writeFrames(slice);
        self.frames_rendered += written;
    }

    /// Acquire readable capture frames currently queued in the ring buffer.
    pub fn getCaptureBuffer(self: *AudioClient) !struct { data: []const u8, frames: u32 } {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (self.flow != .capture) return error.WrongDataFlow;
        if (self.locked_capture_frames != 0) return error.BufferAlreadyLocked;

        const r = &(self.ring orelse return error.NotInitialized);
        const avail = r.availableRead();
        if (avail == 0) return .{ .data = &.{}, .frames = 0 };

        const byte_len = self.format.framesToBytes(avail);
        const got = r.readFrames(self.staging_buf[0..byte_len]);
        self.locked_capture_frames = got;
        return .{
            .data = self.staging_buf[0 .. got * self.format.bytesPerFrame()],
            .frames = @intCast(got),
        };
    }

    pub fn releaseCaptureBuffer(self: *AudioClient, num_frames: u32) !void {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (num_frames > self.locked_capture_frames) return error.InvalidFrameCount;
        self.frames_captured += num_frames;
        self.locked_capture_frames = 0;
    }

    /// Backend consumer helper: drain interleaved f32 frames from a render client.
    pub fn drainRenderF32(self: *AudioClient, out_f32: []f32) usize {
        const r = &(self.ring orelse return 0);
        const got = r.readF32(out_f32);
        if (got > 0 and self.event_driven and r.availableWrite() >= r.capacityFrames() / 2) {
            self.signalEvent();
        }
        return got;
    }

    /// Backend producer helper: feed interleaved f32 frames into a capture client.
    pub fn feedCaptureF32(self: *AudioClient, in_f32: []const f32) usize {
        const r = &(self.ring orelse return 0);
        const put = r.writeF32(in_f32);
        if (put > 0 and self.event_driven) {
            self.signalEvent();
        }
        return put;
    }
};

test "EndpointRegistry default registration and lookup" {
    const allocator = std.testing.allocator;
    var reg = EndpointRegistry.init(allocator);
    defer reg.deinit();

    try reg.populateDefaults("pipewire");
    try std.testing.expectEqual(@as(usize, 2), reg.count(.all));
    try std.testing.expectEqual(@as(usize, 1), reg.count(.render));
    try std.testing.expectEqual(@as(usize, 1), reg.count(.capture));

    const def_out = reg.getDefault(.render) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings("vodka-render-default", def_out.idSlice());
    try std.testing.expect(reg.findById("vodka-capture-default") != null);
}

test "AudioClient render, capture, event-driven notifications, and reset" {
    const allocator = std.testing.allocator;
    const fmt = ringbuf.AudioFormat{ .sample_rate = 48000, .channels = 2, .sample_format = .f32_le };

    var cb_count: u32 = 0;
    const Cb = struct {
        fn onEvent(ud: ?*anyopaque) void {
            const p: *u32 = @ptrCast(@alignCast(ud.?));
            p.* += 1;
        }
    };

    var render = AudioClient.init(allocator);
    defer render.deinit();
    render.setEventCallback(Cb.onEvent, &cb_count);
    try render.initialize(.shared, .render, fmt, 200_000, true); // 20ms
    try std.testing.expect(try render.getBufferSize() >= 960);
    try std.testing.expect(render.pollEventSignal());
    try std.testing.expectEqual(@as(u32, 1), cb_count);

    try render.start();
    const raw = try render.getRenderBuffer(128);
    const f32s = std.mem.bytesAsSlice(f32, @as([]align(@alignOf(f32)) u8, @alignCast(raw)));
    for (f32s) |*s| s.* = 0.5;
    try render.releaseRenderBuffer(128, 0);
    try std.testing.expectEqual(@as(u32, 128), try render.getCurrentPadding());

    var out_f32: [256]f32 = @splat(0);
    try std.testing.expectEqual(@as(usize, 128), render.drainRenderF32(&out_f32));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), out_f32[0], 1e-5);
    try std.testing.expectEqual(@as(u32, 0), try render.getCurrentPadding());

    try render.stop();
    try render.reset();
    try std.testing.expectEqual(StreamState.reset, render.state);

    // Capture path test
    var cap = AudioClient.init(allocator);
    defer cap.deinit();
    try cap.initialize(.shared, .capture, fmt, 200_000, true);
    try cap.start();
    const mic = [_]f32{ 0.25, -0.25, 0.5, -0.5 };
    try std.testing.expectEqual(@as(usize, 2), cap.feedCaptureF32(&mic));
    try std.testing.expect(cap.pollEventSignal());
    const pkt = try cap.getCaptureBuffer();
    try std.testing.expectEqual(@as(u32, 2), pkt.frames);
    try cap.releaseCaptureBuffer(pkt.frames);
    try std.testing.expectEqual(@as(u64, 2), cap.frames_captured);
}
