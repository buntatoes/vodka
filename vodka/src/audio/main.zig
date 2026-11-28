// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11: `vodka-audio` native PipeWire + ALSA audio diagnostic and self-test CLI.
// Provides --probe, --list, --selftest, --version, and --help commands plus unified unit tests.

const std = @import("std");
pub const ringbuf = @import("ringbuf.zig");
pub const wasapi = @import("wasapi.zig");
pub const pipewire = @import("pipewire.zig");
pub const alsa = @import("alsa.zig");
pub const unixlib = @import("unixlib.zig");

extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

fn backendName(kind: u32) []const u8 {
    return switch (kind) {
        unixlib.BACKEND_PIPEWIRE => "pipewire",
        unixlib.BACKEND_ALSA => "alsa",
        else => "software",
    };
}

fn cmdProbe(allocator: std.mem.Allocator) !u8 {
    _ = unixlib.vodka_audio_init();
    defer unixlib.vodka_audio_shutdown();

    const kind = unixlib.vodka_audio_backend_kind();
    var ver_buf: [64]u8 = @splat(0);
    const vlen = unixlib.vodka_audio_backend_version(&ver_buf, ver_buf.len);
    const ep_count = unixlib.vodka_audio_enum_endpoints(2, null, 0);

    const out = try std.fmt.allocPrint(
        allocator,
        "vodka-audio: backend={s} version={s} pipewire_lib={s} pipewire_daemon={s} alsa_lib={s} endpoints={d}\n",
        .{
            backendName(kind),
            ver_buf[0..vlen],
            if (pipewire.isAvailable()) "yes" else "no",
            if (pipewire.isDaemonReachable()) "yes" else "no",
            if (alsa.isAvailable()) "yes" else "no",
            ep_count,
        },
    );
    defer allocator.free(out);
    writeFd(1, out);
    return 0;
}

fn cmdList(allocator: std.mem.Allocator) !u8 {
    _ = unixlib.vodka_audio_init();
    defer unixlib.vodka_audio_shutdown();

    var eps: [16]unixlib.CEndpointInfo = undefined;
    const n = unixlib.vodka_audio_enum_endpoints(2, &eps, eps.len);
    for (eps[0..n]) |ep| {
        const id = std.mem.sliceTo(&ep.id, 0);
        const name = std.mem.sliceTo(&ep.name, 0);
        const flow_str = if (ep.flow == 1) "capture" else "render";
        const def_str = if (ep.is_default != 0) " [default]" else "";
        const line = try std.fmt.allocPrint(
            allocator,
            "{s}\t{s}\t{d}Hz {d}ch\t{s}{s}\n",
            .{ id, flow_str, ep.sample_rate, ep.channels, name, def_str },
        );
        defer allocator.free(line);
        writeFd(1, line);
    }
    return 0;
}

pub fn runSelfTest(allocator: std.mem.Allocator) !bool {
    const fmt = ringbuf.AudioFormat{ .sample_rate = 48000, .channels = 2, .sample_format = .f32_le };
    var client = wasapi.AudioClient.init(allocator);
    defer client.deinit();

    try client.initialize(.shared, .render, fmt, 200_000, true);
    try client.start();

    const n_frames: u32 = 256;
    const raw = try client.getRenderBuffer(n_frames);
    const samples = std.mem.bytesAsSlice(f32, @as([]align(@alignOf(f32)) u8, @alignCast(raw)));
    const two_pi: f64 = 2.0 * std.math.pi;
    for (0..n_frames) |f| {
        const phase = two_pi * 440.0 * @as(f64, @floatFromInt(f)) / 48000.0;
        const val: f32 = @floatCast(0.5 * @sin(phase));
        samples[f * 2 + 0] = val;
        samples[f * 2 + 1] = val;
    }
    try client.releaseRenderBuffer(n_frames, 0);
    if ((try client.getCurrentPadding()) != n_frames) return false;

    var drained: [512]f32 = @splat(0);
    const got = client.drainRenderF32(&drained);
    if (got != n_frames) return false;

    var energy: f64 = 0.0;
    for (drained) |s| energy += @as(f64, s) * @as(f64, s);
    const rms = @sqrt(energy / @as(f64, @floatFromInt(drained.len)));

    try client.stop();
    try client.reset();
    return rms > 0.2 and rms < 0.5;
}

fn cmdSelfTest(allocator: std.mem.Allocator) !u8 {
    _ = unixlib.vodka_audio_init();
    defer unixlib.vodka_audio_shutdown();

    const ok = try runSelfTest(allocator);
    if (!ok) {
        writeFd(2, "vodka-audio: selftest failed\n");
        return 1;
    }

    const kind = unixlib.vodka_audio_backend_kind();
    var ver_buf: [64]u8 = @splat(0);
    const vlen = unixlib.vodka_audio_backend_version(&ver_buf, ver_buf.len);
    const msg = try std.fmt.allocPrint(
        allocator,
        "VODKA_AUDIO_SELFTEST_OK (backend={s} version={s})\n",
        .{ backendName(kind), ver_buf[0..vlen] },
    );
    defer allocator.free(msg);
    writeFd(1, msg);
    return 0;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const argv = init.minimal.args.vector;

    if (argv.len <= 1) {
        return cmdProbe(allocator);
    }

    const arg = std.mem.span(argv[1]);
    if (std.mem.eql(u8, arg, "--probe")) {
        return cmdProbe(allocator);
    } else if (std.mem.eql(u8, arg, "--list")) {
        return cmdList(allocator);
    } else if (std.mem.eql(u8, arg, "--selftest")) {
        return cmdSelfTest(allocator);
    } else if (std.mem.eql(u8, arg, "--version")) {
        writeFd(1, "vodka-audio 0.11.0 (PipeWire + ALSA native audio engine)\n");
        return 0;
    } else if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
        writeFd(1, "Usage: vodka-audio [--probe | --list | --selftest | --version | --help]\n");
        return 0;
    }

    writeFd(2, "vodka-audio: unknown option (use --help)\n");
    return 1;
}

test "vodka-audio end-to-end sine wave pipeline self-test and all submodules" {
    try std.testing.expect(try runSelfTest(std.testing.allocator));
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ringbuf);
    std.testing.refAllDecls(wasapi);
    std.testing.refAllDecls(pipewire);
    std.testing.refAllDecls(alsa);
    std.testing.refAllDecls(unixlib);
}
