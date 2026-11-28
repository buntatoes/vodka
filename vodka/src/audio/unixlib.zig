// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11: C-ABI shared library exports for libvodka_audio.so.
// Bridges PipeWire, ALSA, and WASAPI ring-buffered streams to Vodka's ntdll/audio runtime.

const std = @import("std");
pub const ringbuf = @import("ringbuf.zig");
pub const wasapi = @import("wasapi.zig");
pub const pipewire = @import("pipewire.zig");
pub const alsa = @import("alsa.zig");

pub const BACKEND_SOFTWARE: u32 = 0;
pub const BACKEND_PIPEWIRE: u32 = 1;
pub const BACKEND_ALSA: u32 = 2;

pub const CEndpointInfo = extern struct {
    id: [64]u8,
    name: [128]u8,
    flow: u32,
    is_default: u32,
    sample_rate: u32,
    channels: u16,
    sample_format: u16,
};

const MAX_STREAMS: usize = 64;

const StreamSlot = struct {
    in_use: bool = false,
    id: u32 = 0,
    flow: wasapi.AudioDataFlow = .render,
    format: ringbuf.AudioFormat = .{},
    running: bool = false,
    client: ?wasapi.AudioClient = null,
};

const AudioRuntime = struct {
    initialized: bool = false,
    backend_kind: u32 = BACKEND_SOFTWARE,
    registry: ?wasapi.EndpointRegistry = null,
    next_stream_id: u32 = 1,
    slots: [MAX_STREAMS]StreamSlot = @splat(.{}),
};

var g_rt: AudioRuntime = .{};

fn findSlot(stream_id: u32) ?*StreamSlot {
    if (stream_id == 0) return null;
    for (&g_rt.slots) |*slot| {
        if (slot.in_use and slot.id == stream_id) return slot;
    }
    return null;
}

pub export fn vodka_audio_init() callconv(.c) i32 {
    if (g_rt.initialized) return 0;

    const allocator = std.heap.c_allocator;
    var reg = wasapi.EndpointRegistry.init(allocator);

    if (pipewire.isAvailable()) {
        g_rt.backend_kind = BACKEND_PIPEWIRE;
        pipewire.populateEndpoints(&reg) catch {
            reg.deinit();
            return -1;
        };
    } else if (alsa.isAvailable()) {
        g_rt.backend_kind = BACKEND_ALSA;
        alsa.populateEndpoints(&reg) catch {
            reg.deinit();
            return -1;
        };
    } else {
        g_rt.backend_kind = BACKEND_SOFTWARE;
        reg.populateDefaults("software") catch {
            reg.deinit();
            return -1;
        };
    }

    g_rt.registry = reg;
    g_rt.initialized = true;
    return 0;
}

pub export fn vodka_audio_shutdown() callconv(.c) void {
    if (!g_rt.initialized) return;
    for (&g_rt.slots) |*slot| {
        if (slot.in_use) {
            if (slot.client) |*c| c.deinit();
            slot.* = .{};
        }
    }
    if (g_rt.registry) |*reg| {
        reg.deinit();
        g_rt.registry = null;
    }
    g_rt.initialized = false;
    g_rt.backend_kind = BACKEND_SOFTWARE;
}

pub export fn vodka_audio_backend_kind() callconv(.c) u32 {
    if (!g_rt.initialized) _ = vodka_audio_init();
    return g_rt.backend_kind;
}

pub export fn vodka_audio_backend_version(buf: ?[*]u8, cap: usize) callconv(.c) usize {
    if (!g_rt.initialized) _ = vodka_audio_init();
    const ver: []const u8 = switch (g_rt.backend_kind) {
        BACKEND_PIPEWIRE => pipewire.libraryVersion(),
        BACKEND_ALSA => alsa.libraryVersion(),
        else => "vodka-software-0.11.0",
    };
    if (buf == null or cap == 0) return ver.len;
    const n = @min(ver.len, cap - 1);
    @memcpy(buf.?[0..n], ver[0..n]);
    buf.?[n] = 0;
    return n;
}

pub export fn vodka_audio_enum_endpoints(flow: u32, out_buf: ?[*]CEndpointInfo, max_count: u32) callconv(.c) u32 {
    if (!g_rt.initialized) {
        if (vodka_audio_init() != 0) return 0;
    }
    const reg = &(g_rt.registry orelse return 0);
    const filter: wasapi.AudioDataFlow = switch (flow) {
        0 => .render,
        1 => .capture,
        else => .all,
    };

    var count: u32 = 0;
    for (reg.endpoints.items) |ep| {
        if (filter != .all and ep.flow != filter) continue;
        if (out_buf) |dst| {
            if (count < max_count) {
                dst[count] = .{
                    .id = ep.id,
                    .name = ep.name,
                    .flow = @intFromEnum(ep.flow),
                    .is_default = if (ep.is_default) 1 else 0,
                    .sample_rate = ep.mix_format.sample_rate,
                    .channels = ep.mix_format.channels,
                    .sample_format = @intCast(@intFromEnum(ep.mix_format.sample_format)),
                };
            }
        }
        count += 1;
    }
    return if (out_buf != null) @min(count, max_count) else count;
}

pub export fn vodka_audio_stream_create(flow: u32, sample_rate: u32, channels: u16, buffer_frames: u32) callconv(.c) u32 {
    if (!g_rt.initialized) {
        if (vodka_audio_init() != 0) return 0;
    }
    if (sample_rate == 0 or channels == 0) return 0;

    const data_flow: wasapi.AudioDataFlow = if (flow == 1) .capture else .render;
    const fmt = ringbuf.AudioFormat{
        .sample_rate = sample_rate,
        .channels = channels,
        .sample_format = .f32_le,
    };
    const min_frames: u64 = @max(@as(u64, buffer_frames), 256);
    const dur_100ns = (min_frames * 10_000_000) / @as(u64, sample_rate);

    for (&g_rt.slots) |*slot| {
        if (!slot.in_use) {
            var client = wasapi.AudioClient.init(std.heap.c_allocator);
            client.initialize(.shared, data_flow, fmt, dur_100ns, true) catch return 0;
            const id = g_rt.next_stream_id;
            g_rt.next_stream_id +%= 1;
            if (g_rt.next_stream_id == 0) g_rt.next_stream_id = 1;

            slot.* = .{
                .in_use = true,
                .id = id,
                .flow = data_flow,
                .format = fmt,
                .running = false,
                .client = client,
            };
            return id;
        }
    }
    return 0;
}

pub export fn vodka_audio_stream_start(stream_id: u32) callconv(.c) i32 {
    const slot = findSlot(stream_id) orelse return -1;
    if (slot.running) return 0;
    const c = &(slot.client orelse return -1);
    c.start() catch return -2;
    slot.running = true;
    return 0;
}

pub export fn vodka_audio_stream_stop(stream_id: u32) callconv(.c) i32 {
    const slot = findSlot(stream_id) orelse return -1;
    if (!slot.running) return 0;
    const c = &(slot.client orelse return -1);
    c.stop() catch return -2;
    slot.running = false;
    return 0;
}

pub export fn vodka_audio_stream_write_f32(stream_id: u32, samples: ?[*]const f32, frame_count: u32) callconv(.c) i32 {
    const slot = findSlot(stream_id) orelse return -1;
    const src = samples orelse return -2;
    if (frame_count == 0) return 0;
    const c = &(slot.client orelse return -1);
    const r = &(c.ring orelse return -1);

    const total_samples = @as(usize, frame_count) * @as(usize, slot.format.channels);
    const written = r.writeF32(src[0..total_samples]);
    return @intCast(written);
}

pub export fn vodka_audio_stream_read_f32(stream_id: u32, out_samples: ?[*]f32, frame_count: u32) callconv(.c) i32 {
    const slot = findSlot(stream_id) orelse return -1;
    const dst = out_samples orelse return -2;
    if (frame_count == 0) return 0;
    const c = &(slot.client orelse return -1);
    const r = &(c.ring orelse return -1);

    const total_samples = @as(usize, frame_count) * @as(usize, slot.format.channels);
    const read_n = r.readF32(dst[0..total_samples]);
    return @intCast(read_n);
}

pub export fn vodka_audio_stream_padding(stream_id: u32) callconv(.c) u32 {
    const slot = findSlot(stream_id) orelse return 0;
    const c = &(slot.client orelse return 0);
    return c.getCurrentPadding() catch 0;
}

pub export fn vodka_audio_stream_destroy(stream_id: u32) callconv(.c) void {
    const slot = findSlot(stream_id) orelse return;
    if (slot.client) |*c| c.deinit();
    slot.* = .{};
}

test "libvodka_audio.so C-ABI init, endpoints, stream read/write, and shutdown" {
    try std.testing.expectEqual(@as(i32, 0), vodka_audio_init());
    defer vodka_audio_shutdown();

    const kind = vodka_audio_backend_kind();
    try std.testing.expect(kind == BACKEND_SOFTWARE or kind == BACKEND_PIPEWIRE or kind == BACKEND_ALSA);

    var ver_buf: [64]u8 = @splat(0);
    const vlen = vodka_audio_backend_version(&ver_buf, ver_buf.len);
    try std.testing.expect(vlen > 0);

    const total_eps = vodka_audio_enum_endpoints(2, null, 0);
    try std.testing.expect(total_eps >= 2);
    var eps: [4]CEndpointInfo = undefined;
    const got_eps = vodka_audio_enum_endpoints(2, &eps, eps.len);
    try std.testing.expect(got_eps >= 2);

    const sid = vodka_audio_stream_create(0, 48000, 2, 1024);
    try std.testing.expect(sid != 0);
    defer vodka_audio_stream_destroy(sid);

    try std.testing.expectEqual(@as(i32, 0), vodka_audio_stream_start(sid));
    const pcm_in = [_]f32{ 0.5, -0.5, 0.25, -0.25, 0.75, -0.75, 0.125, -0.125 };
    try std.testing.expectEqual(@as(i32, 4), vodka_audio_stream_write_f32(sid, &pcm_in, 4));
    try std.testing.expectEqual(@as(u32, 4), vodka_audio_stream_padding(sid));

    var pcm_out: [8]f32 = @splat(0);
    try std.testing.expectEqual(@as(i32, 4), vodka_audio_stream_read_f32(sid, &pcm_out, 4));
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), pcm_out[4], 1e-6);
    try std.testing.expectEqual(@as(u32, 0), vodka_audio_stream_padding(sid));
    try std.testing.expectEqual(@as(i32, 0), vodka_audio_stream_stop(sid));

    std.testing.refAllDecls(ringbuf);
    std.testing.refAllDecls(wasapi);
    std.testing.refAllDecls(pipewire);
    std.testing.refAllDecls(alsa);
}
