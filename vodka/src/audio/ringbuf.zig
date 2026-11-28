// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11: Lock-free SPSC audio PCM ring buffer, sample format conversion (i16/i24/i32/f32),
// multi-channel mixer (mono/stereo/5.1), and soft-clipping gain/mute ramp processor.
// Keeps Binks' Sake streaming smoothly at 48 kHz without a single underrun.

const std = @import("std");

pub const SampleFormat = enum(u32) {
    i16_le = 0,
    i24_le = 1,
    i32_le = 2,
    f32_le = 3,

    pub fn bytesPerSample(self: SampleFormat) usize {
        return switch (self) {
            .i16_le => 2,
            .i24_le => 3,
            .i32_le => 4,
            .f32_le => 4,
        };
    }

    pub fn name(self: SampleFormat) []const u8 {
        return switch (self) {
            .i16_le => "S16_LE",
            .i24_le => "S24_3LE",
            .i32_le => "S32_LE",
            .f32_le => "F32_LE",
        };
    }
};

pub const AudioFormat = struct {
    sample_rate: u32 = 48000,
    channels: u16 = 2,
    sample_format: SampleFormat = .f32_le,

    pub fn bytesPerFrame(self: AudioFormat) usize {
        return @as(usize, self.channels) * self.sample_format.bytesPerSample();
    }

    pub fn framesToBytes(self: AudioFormat, frames: usize) usize {
        return frames * self.bytesPerFrame();
    }

    pub fn bytesToFrames(self: AudioFormat, bytes: usize) usize {
        const bpf = self.bytesPerFrame();
        if (bpf == 0) return 0;
        return bytes / bpf;
    }

    pub fn durationUs(self: AudioFormat, frames: usize) u64 {
        if (self.sample_rate == 0) return 0;
        return (@as(u64, frames) * 1_000_000) / @as(u64, self.sample_rate);
    }

    pub fn framesForDuration100ns(self: AudioFormat, duration_100ns: u64) usize {
        const frames = (duration_100ns * @as(u64, self.sample_rate)) / 10_000_000;
        return @intCast(@max(frames, 1));
    }
};

/// Single-producer single-consumer lock-free PCM ring buffer with power-of-two frame capacity.
pub const PcmRingBuffer = struct {
    format: AudioFormat,
    capacity_frames: usize,
    mask: usize,
    data: []u8,
    read_pos: std.atomic.Value(usize),
    write_pos: std.atomic.Value(usize),
    underruns: std.atomic.Value(u64),
    overruns: std.atomic.Value(u64),

    pub fn init(allocator: std.mem.Allocator, format: AudioFormat, min_frames: usize) !PcmRingBuffer {
        const bpf = format.bytesPerFrame();
        if (bpf == 0 or format.channels == 0 or format.sample_rate == 0) return error.InvalidFormat;

        const target = @max(min_frames, 64);
        const cap = std.math.ceilPowerOfTwo(usize, target) catch return error.BufferTooLarge;
        const buf = try allocator.alloc(u8, cap * bpf);
        @memset(buf, 0);

        return .{
            .format = format,
            .capacity_frames = cap,
            .mask = cap - 1,
            .data = buf,
            .read_pos = std.atomic.Value(usize).init(0),
            .write_pos = std.atomic.Value(usize).init(0),
            .underruns = std.atomic.Value(u64).init(0),
            .overruns = std.atomic.Value(u64).init(0),
        };
    }

    pub fn deinit(self: *PcmRingBuffer, allocator: std.mem.Allocator) void {
        allocator.free(self.data);
        self.data = &.{};
        self.capacity_frames = 0;
        self.mask = 0;
    }

    pub fn capacityFrames(self: *const PcmRingBuffer) usize {
        return self.capacity_frames;
    }

    pub fn availableRead(self: *const PcmRingBuffer) usize {
        const w = self.write_pos.load(.acquire);
        const r = self.read_pos.load(.monotonic);
        return w -% r;
    }

    pub fn availableWrite(self: *const PcmRingBuffer) usize {
        const used = self.availableRead();
        if (used >= self.capacity_frames) return 0;
        return self.capacity_frames - used;
    }

    pub fn reset(self: *PcmRingBuffer) void {
        self.read_pos.store(0, .release);
        self.write_pos.store(0, .release);
    }

    pub fn underrunCount(self: *const PcmRingBuffer) u64 {
        return self.underruns.load(.monotonic);
    }

    pub fn overrunCount(self: *const PcmRingBuffer) u64 {
        return self.overruns.load(.monotonic);
    }

    /// Write raw PCM bytes formatted in `self.format`. Returns number of whole frames written.
    pub fn writeFrames(self: *PcmRingBuffer, src: []const u8) usize {
        const bpf = self.format.bytesPerFrame();
        if (bpf == 0 or self.capacity_frames == 0) return 0;
        const req_frames = src.len / bpf;
        if (req_frames == 0) return 0;

        const w = self.write_pos.load(.monotonic);
        const r = self.read_pos.load(.acquire);
        const avail = self.capacity_frames - (w -% r);
        const to_write = @min(req_frames, avail);
        if (to_write < req_frames) {
            _ = self.overruns.fetchAdd(1, .monotonic);
        }
        if (to_write == 0) return 0;

        const start_idx = w & self.mask;
        const first = @min(to_write, self.capacity_frames - start_idx);
        const first_bytes = first * bpf;
        @memcpy(self.data[start_idx * bpf .. start_idx * bpf + first_bytes], src[0..first_bytes]);

        const second = to_write - first;
        if (second > 0) {
            const second_bytes = second * bpf;
            @memcpy(self.data[0..second_bytes], src[first_bytes .. first_bytes + second_bytes]);
        }

        self.write_pos.store(w +% to_write, .release);
        return to_write;
    }

    /// Read raw PCM bytes formatted in `self.format`. Returns number of whole frames read.
    pub fn readFrames(self: *PcmRingBuffer, dst: []u8) usize {
        const bpf = self.format.bytesPerFrame();
        if (bpf == 0 or self.capacity_frames == 0) return 0;
        const req_frames = dst.len / bpf;
        if (req_frames == 0) return 0;

        const r = self.read_pos.load(.monotonic);
        const w = self.write_pos.load(.acquire);
        const avail = w -% r;
        const to_read = @min(req_frames, avail);
        if (to_read < req_frames) {
            _ = self.underruns.fetchAdd(1, .monotonic);
        }
        if (to_read == 0) return 0;

        const start_idx = r & self.mask;
        const first = @min(to_read, self.capacity_frames - start_idx);
        const first_bytes = first * bpf;
        @memcpy(dst[0..first_bytes], self.data[start_idx * bpf .. start_idx * bpf + first_bytes]);

        const second = to_read - first;
        if (second > 0) {
            const second_bytes = second * bpf;
            @memcpy(dst[first_bytes .. first_bytes + second_bytes], self.data[0..second_bytes]);
        }

        self.read_pos.store(r +% to_read, .release);
        return to_read;
    }

    /// Write interleaved f32 samples (auto-converted to the ring buffer's sample format).
    /// Returns number of whole frames written.
    pub fn writeF32(self: *PcmRingBuffer, samples: []const f32) usize {
        const ch: usize = self.format.channels;
        if (ch == 0) return 0;
        if (self.format.sample_format == .f32_le) {
            const frames = samples.len / ch;
            return self.writeFrames(std.mem.sliceAsBytes(samples[0 .. frames * ch]));
        }

        var scratch: [1024]u8 = undefined;
        const bpf = self.format.bytesPerFrame();
        const chunk_frames = @max(@as(usize, 1), scratch.len / bpf);
        const total_frames = samples.len / ch;
        var written_total: usize = 0;

        while (written_total < total_frames) {
            const n = @min(chunk_frames, total_frames - written_total);
            const s_off = written_total * ch;
            const s_slice = samples[s_off .. s_off + n * ch];
            const byte_len = n * bpf;
            _ = convertFromF32(s_slice, scratch[0..byte_len], self.format.sample_format);
            const w = self.writeFrames(scratch[0..byte_len]);
            written_total += w;
            if (w < n) break;
        }
        return written_total;
    }

    /// Read interleaved f32 samples (auto-converted from the ring buffer's sample format).
    /// Returns number of whole frames read.
    pub fn readF32(self: *PcmRingBuffer, out_samples: []f32) usize {
        const ch: usize = self.format.channels;
        if (ch == 0) return 0;
        if (self.format.sample_format == .f32_le) {
            const frames = out_samples.len / ch;
            return self.readFrames(std.mem.sliceAsBytes(out_samples[0 .. frames * ch]));
        }

        var scratch: [1024]u8 = undefined;
        const bpf = self.format.bytesPerFrame();
        const chunk_frames = @max(@as(usize, 1), scratch.len / bpf);
        const total_frames = out_samples.len / ch;
        var read_total: usize = 0;

        while (read_total < total_frames) {
            const n = @min(chunk_frames, total_frames - read_total);
            const byte_len = n * bpf;
            const r = self.readFrames(scratch[0..byte_len]);
            if (r == 0) break;
            const d_off = read_total * ch;
            _ = convertToF32(scratch[0 .. r * bpf], self.format.sample_format, out_samples[d_off .. d_off + r * ch]);
            read_total += r;
            if (r < n) break;
        }
        return read_total;
    }
};

/// Convert packed PCM samples in `src_fmt` to normalized `[-1.0, 1.0]` f32 samples.
/// Returns the number of samples converted.
pub fn convertToF32(src: []const u8, src_fmt: SampleFormat, dst: []f32) usize {
    const bps = src_fmt.bytesPerSample();
    const count = @min(src.len / bps, dst.len);

    switch (src_fmt) {
        .i16_le => {
            for (0..count) |i| {
                const v = std.mem.readInt(i16, src[i * 2 ..][0..2], .little);
                dst[i] = @as(f32, @floatFromInt(v)) / 32768.0;
            }
        },
        .i24_le => {
            for (0..count) |i| {
                const b0: u32 = src[i * 3 + 0];
                const b1: u32 = src[i * 3 + 1];
                const b2: u32 = src[i * 3 + 2];
                const raw: u32 = b0 | (b1 << 8) | (b2 << 16);
                const shifted: i32 = @bitCast(raw << 8);
                const signed24: i32 = shifted >> 8;
                dst[i] = @as(f32, @floatFromInt(signed24)) / 8388608.0;
            }
        },
        .i32_le => {
            for (0..count) |i| {
                const v = std.mem.readInt(i32, src[i * 4 ..][0..4], .little);
                dst[i] = @as(f32, @floatFromInt(v)) / 2147483648.0;
            }
        },
        .f32_le => {
            for (0..count) |i| {
                const bits = std.mem.readInt(u32, src[i * 4 ..][0..4], .little);
                dst[i] = @bitCast(bits);
            }
        },
    }
    return count;
}

/// Convert normalized f32 samples to packed PCM in `dst_fmt` with clipping protection.
/// Returns the number of samples converted.
pub fn convertFromF32(src: []const f32, dst: []u8, dst_fmt: SampleFormat) usize {
    const bps = dst_fmt.bytesPerSample();
    const count = @min(src.len, dst.len / bps);

    switch (dst_fmt) {
        .i16_le => {
            for (0..count) |i| {
                const clamped = std.math.clamp(src[i], -1.0, 1.0);
                const scaled = std.math.clamp(clamped * 32767.0, -32768.0, 32767.0);
                const v: i16 = @intFromFloat(@round(scaled));
                std.mem.writeInt(i16, dst[i * 2 ..][0..2], v, .little);
            }
        },
        .i24_le => {
            for (0..count) |i| {
                const clamped = std.math.clamp(src[i], -1.0, 1.0);
                const scaled = std.math.clamp(clamped * 8388607.0, -8388608.0, 8388607.0);
                const v: i32 = @intFromFloat(@round(scaled));
                const u: u32 = @bitCast(v);
                dst[i * 3 + 0] = @truncate(u);
                dst[i * 3 + 1] = @truncate(u >> 8);
                dst[i * 3 + 2] = @truncate(u >> 16);
            }
        },
        .i32_le => {
            for (0..count) |i| {
                const clamped = std.math.clamp(src[i], -1.0, 1.0);
                const scaled = std.math.clamp(@as(f64, clamped) * 2147483647.0, -2147483648.0, 2147483647.0);
                const v: i32 = @intFromFloat(@round(scaled));
                std.mem.writeInt(i32, dst[i * 4 ..][0..4], v, .little);
            }
        },
        .f32_le => {
            for (0..count) |i| {
                const bits: u32 = @bitCast(src[i]);
                std.mem.writeInt(u32, dst[i * 4 ..][0..4], bits, .little);
            }
        },
    }
    return count;
}

/// Mix/remix interleaved f32 frames between mono (1ch), stereo (2ch), 5.1 (6ch), or arbitrary channel counts.
/// Returns number of frames processed.
pub fn mixChannels(src: []const f32, src_channels: u16, dst: []f32, dst_channels: u16) usize {
    if (src_channels == 0 or dst_channels == 0) return 0;
    const sc: usize = src_channels;
    const dc: usize = dst_channels;
    const frames = @min(src.len / sc, dst.len / dc);

    if (sc == dc) {
        @memcpy(dst[0 .. frames * dc], src[0 .. frames * sc]);
        return frames;
    }

    const inv_sqrt2: f32 = 0.70710678;

    for (0..frames) |f| {
        const s = src[f * sc .. (f + 1) * sc];
        const d = dst[f * dc .. (f + 1) * dc];

        if (sc == 1 and dc == 2) {
            // Mono -> Stereo
            d[0] = s[0];
            d[1] = s[0];
        } else if (sc == 2 and dc == 1) {
            // Stereo -> Mono
            d[0] = 0.5 * (s[0] + s[1]);
        } else if (sc == 6 and dc == 2) {
            // 5.1 (FL, FR, FC, LFE, RL, RR) -> Stereo ITU-R BS.775 downmix
            const fl = s[0];
            const fr = s[1];
            const fc = s[2];
            const rl = s[4];
            const rr = s[5];
            d[0] = softClip(fl + inv_sqrt2 * fc + inv_sqrt2 * rl);
            d[1] = softClip(fr + inv_sqrt2 * fc + inv_sqrt2 * rr);
        } else if (sc == 2 and dc == 6) {
            // Stereo -> 5.1 upmix (FL, FR, FC=0, LFE=0, RL, RR)
            d[0] = s[0];
            d[1] = s[1];
            d[2] = 0.5 * (s[0] + s[1]) * 0.5;
            d[3] = 0.0;
            d[4] = s[0] * 0.5;
            d[5] = s[1] * 0.5;
        } else if (sc == 6 and dc == 1) {
            // 5.1 -> Mono
            d[0] = softClip(0.35 * (s[0] + s[1]) + 0.5 * s[2] + 0.25 * (s[4] + s[5]));
        } else {
            // Generic N -> M mapping
            for (0..dc) |c| {
                d[c] = if (c < sc) s[c] else 0.0;
            }
        }
    }
    return frames;
}

/// Smooth soft-clipping limiter keeping output strictly inside [-1.0, 1.0].
/// Transparent inside [-0.75, 0.75] and smoothly compresses peaks above +/-0.75.
pub fn softClip(x: f32) f32 {
    const abs_x = @abs(x);
    if (abs_x <= 0.75) return x;
    const excess = abs_x - 0.75;
    const compressed = 0.75 + 0.25 * (excess / (0.25 + excess));
    return if (x < 0.0) -compressed else compressed;
}

/// Smooth per-frame gain & mute ramp to eliminate audible clicks/pops on volume changes.
pub const GainRamp = struct {
    current_gain: f32 = 1.0,
    target_gain: f32 = 1.0,
    step_per_frame: f32 = 0.002,
    muted: bool = false,

    pub fn init(initial_gain: f32, ramp_frames: u32) GainRamp {
        const g = std.math.clamp(initial_gain, 0.0, 4.0);
        const step = if (ramp_frames == 0) 1.0 else 1.0 / @as(f32, @floatFromInt(ramp_frames));
        return .{
            .current_gain = g,
            .target_gain = g,
            .step_per_frame = step,
            .muted = false,
        };
    }

    pub fn setGain(self: *GainRamp, gain: f32) void {
        self.target_gain = std.math.clamp(gain, 0.0, 4.0);
    }

    pub fn setMuted(self: *GainRamp, muted: bool) void {
        self.muted = muted;
    }

    pub fn effectiveTarget(self: *const GainRamp) f32 {
        return if (self.muted) 0.0 else self.target_gain;
    }

    pub fn processInPlace(self: *GainRamp, samples: []f32, channels: u16) void {
        if (channels == 0) return;
        const ch: usize = channels;
        const frames = samples.len / ch;
        const goal = self.effectiveTarget();

        for (0..frames) |f| {
            const diff = goal - self.current_gain;
            if (@abs(diff) <= self.step_per_frame) {
                self.current_gain = goal;
            } else if (diff > 0.0) {
                self.current_gain += self.step_per_frame;
            } else {
                self.current_gain -= self.step_per_frame;
            }

            const g = self.current_gain;
            for (0..ch) |c| {
                samples[f * ch + c] = softClip(samples[f * ch + c] * g);
            }
        }
    }
};

test "PcmRingBuffer wraparound, padding, and underrun/overrun tracking" {
    const allocator = std.testing.allocator;
    const fmt = AudioFormat{ .sample_rate = 48000, .channels = 2, .sample_format = .f32_le };
    var rb = try PcmRingBuffer.init(allocator, fmt, 64);
    defer rb.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 64), rb.capacityFrames());
    try std.testing.expectEqual(@as(usize, 0), rb.availableRead());
    try std.testing.expectEqual(@as(usize, 64), rb.availableWrite());

    // Write 40 frames, read 30 frames, write 50 frames (forces wraparound!)
    var in_buf: [100]f32 = undefined;
    for (&in_buf, 0..) |*s, i| s.* = @as(f32, @floatFromInt(i)) / 100.0;
    try std.testing.expectEqual(@as(usize, 40), rb.writeF32(in_buf[0..80]));
    try std.testing.expectEqual(@as(usize, 40), rb.availableRead());

    var out_buf: [120]f32 = @splat(0);
    try std.testing.expectEqual(@as(usize, 30), rb.readF32(out_buf[0..60]));
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), out_buf[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.59), out_buf[59], 1e-6);
    try std.testing.expectEqual(@as(usize, 10), rb.availableRead());

    // Write 50 more -> 60 used, wraps past index 64
    try std.testing.expectEqual(@as(usize, 50), rb.writeF32(in_buf[0..100]));
    try std.testing.expectEqual(@as(usize, 60), rb.availableRead());

    // Overrun test: try writing 10 when only 4 free
    try std.testing.expectEqual(@as(usize, 4), rb.writeF32(in_buf[0..20]));
    try std.testing.expectEqual(@as(u64, 1), rb.overrunCount());

    // Read all 64 frames + trigger underrun
    var drain: [140]f32 = @splat(0);
    try std.testing.expectEqual(@as(usize, 64), rb.readF32(drain[0..128]));
    try std.testing.expectEqual(@as(usize, 0), rb.readF32(drain[0..16]));
    try std.testing.expectEqual(@as(u64, 1), rb.underrunCount());
}

test "PCM sample format conversion round-trip for i16, i24, i32, f32" {
    const src = [_]f32{ -1.0, -0.5, 0.0, 0.25, 0.75, 1.0 };
    const formats = [_]SampleFormat{ .i16_le, .i24_le, .i32_le, .f32_le };

    for (formats) |fmt| {
        var raw: [64]u8 = @splat(0);
        var back: [6]f32 = @splat(0);
        try std.testing.expectEqual(@as(usize, 6), convertFromF32(&src, &raw, fmt));
        try std.testing.expectEqual(@as(usize, 6), convertToF32(raw[0 .. 6 * fmt.bytesPerSample()], fmt, &back));
        const tol: f32 = if (fmt == .i16_le) 1e-3 else 1e-5;
        for (src, back) |a, b| {
            try std.testing.expectApproxEqAbs(a, b, tol);
        }
    }
}

test "mixChannels mono, stereo, and 5.1 plus GainRamp and softClip" {
    const mono = [_]f32{ 0.5, -0.25 };
    var stereo: [4]f32 = @splat(0);
    try std.testing.expectEqual(@as(usize, 2), mixChannels(&mono, 1, &stereo, 2));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), stereo[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), stereo[1], 1e-6);

    const sur51 = [_]f32{ 0.4, 0.2, 0.5, 0.1, 0.2, 0.3 };
    var down2: [2]f32 = @splat(0);
    try std.testing.expectEqual(@as(usize, 1), mixChannels(&sur51, 6, &down2, 2));
    try std.testing.expect(down2[0] > 0.7 and down2[0] <= 1.0);
    try std.testing.expect(down2[1] > 0.6 and down2[1] <= 1.0);

    var ramp = GainRamp.init(1.0, 4);
    ramp.setMuted(true);
    var buf = [_]f32{ 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0 };
    ramp.processInPlace(&buf, 2);
    // By frame 4 (indices 8,9), gain should have ramped down to 0.0
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), buf[8], 1e-5);
    try std.testing.expect(softClip(3.0) < 1.0 and softClip(3.0) > 0.9);
    try std.testing.expect(softClip(-3.0) > -1.0 and softClip(-3.0) < -0.9);
}
