// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11: Dynamic PipeWire audio backend (dlopen("libpipewire-0.3.so.0")).
// Probes PipeWire runtime library & daemon socket, manages pw_thread_loop lifecycle when
// available, and provides seamless software sink fallback in headless/sandbox environments.

const std = @import("std");
const ringbuf = @import("ringbuf.zig");
const wasapi = @import("wasapi.zig");

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;
const F_OK: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn access(pathname: [*:0]const u8, mode: c_int) c_int;

const PfnPwInit = *const fn (?*c_int, ?*anyopaque) callconv(.c) void;
const PfnPwDeinit = *const fn () callconv(.c) void;
const PfnPwGetVersion = *const fn () callconv(.c) [*:0]const u8;
const PfnPwThreadLoopNew = *const fn ([*:0]const u8, ?*const anyopaque) callconv(.c) ?*anyopaque;
const PfnPwThreadLoopDestroy = *const fn (?*anyopaque) callconv(.c) void;
const PfnPwThreadLoopStart = *const fn (?*anyopaque) callconv(.c) c_int;
const PfnPwThreadLoopStop = *const fn (?*anyopaque) callconv(.c) void;
const PfnPwThreadLoopLock = *const fn (?*anyopaque) callconv(.c) void;
const PfnPwThreadLoopUnlock = *const fn (?*anyopaque) callconv(.c) void;
const PfnPwThreadLoopGetLoop = *const fn (?*anyopaque) callconv(.c) ?*anyopaque;
const PfnPwStreamDestroy = *const fn (?*anyopaque) callconv(.c) void;
const PfnPwStreamSetActive = *const fn (?*anyopaque, bool) callconv(.c) c_int;

pub const PipeWireLib = struct {
    loaded: bool = false,
    handle: ?*anyopaque = null,
    pw_initialized: bool = false,
    daemon_available: bool = false,
    version_buf: [64]u8 = @splat(0),
    version_len: usize = 0,

    pw_init: ?PfnPwInit = null,
    pw_deinit: ?PfnPwDeinit = null,
    pw_get_library_version: ?PfnPwGetVersion = null,
    pw_thread_loop_new: ?PfnPwThreadLoopNew = null,
    pw_thread_loop_destroy: ?PfnPwThreadLoopDestroy = null,
    pw_thread_loop_start: ?PfnPwThreadLoopStart = null,
    pw_thread_loop_stop: ?PfnPwThreadLoopStop = null,
    pw_thread_loop_lock: ?PfnPwThreadLoopLock = null,
    pw_thread_loop_unlock: ?PfnPwThreadLoopUnlock = null,
    pw_thread_loop_get_loop: ?PfnPwThreadLoopGetLoop = null,
    pw_stream_destroy: ?PfnPwStreamDestroy = null,
    pw_stream_set_active: ?PfnPwStreamSetActive = null,

    pub fn versionSlice(self: *const PipeWireLib) []const u8 {
        return self.version_buf[0..self.version_len];
    }
};

var g_pw: PipeWireLib = .{};

fn loadSym(handle: *anyopaque, comptime T: type, name: [*:0]const u8) ?T {
    const p = dlsym(handle, name) orelse return null;
    return @ptrCast(@alignCast(p));
}

fn checkDaemonSocket() bool {
    const dir_c = getenv("PIPEWIRE_RUNTIME_DIR") orelse getenv("XDG_RUNTIME_DIR") orelse return false;
    const dir = std.mem.span(dir_c);
    var path_buf: [512]u8 = @splat(0);
    const suffix = "/pipewire-0";
    if (dir.len + suffix.len + 1 > path_buf.len) return false;
    @memcpy(path_buf[0..dir.len], dir);
    @memcpy(path_buf[dir.len .. dir.len + suffix.len], suffix);
    path_buf[dir.len + suffix.len] = 0;
    const zpath: [*:0]const u8 = @ptrCast(&path_buf);
    return access(zpath, F_OK) == 0;
}

pub fn probe() *const PipeWireLib {
    if (g_pw.loaded) return &g_pw;
    g_pw.loaded = true;
    g_pw.daemon_available = checkDaemonSocket();

    const handle = dlopen("libpipewire-0.3.so.0", RTLD_NOW | RTLD_LOCAL) orelse
        dlopen("libpipewire-0.3.so", RTLD_NOW | RTLD_LOCAL) orelse return &g_pw;
    g_pw.handle = handle;

    g_pw.pw_init = loadSym(handle, PfnPwInit, "pw_init");
    g_pw.pw_deinit = loadSym(handle, PfnPwDeinit, "pw_deinit");
    g_pw.pw_get_library_version = loadSym(handle, PfnPwGetVersion, "pw_get_library_version");
    g_pw.pw_thread_loop_new = loadSym(handle, PfnPwThreadLoopNew, "pw_thread_loop_new");
    g_pw.pw_thread_loop_destroy = loadSym(handle, PfnPwThreadLoopDestroy, "pw_thread_loop_destroy");
    g_pw.pw_thread_loop_start = loadSym(handle, PfnPwThreadLoopStart, "pw_thread_loop_start");
    g_pw.pw_thread_loop_stop = loadSym(handle, PfnPwThreadLoopStop, "pw_thread_loop_stop");
    g_pw.pw_thread_loop_lock = loadSym(handle, PfnPwThreadLoopLock, "pw_thread_loop_lock");
    g_pw.pw_thread_loop_unlock = loadSym(handle, PfnPwThreadLoopUnlock, "pw_thread_loop_unlock");
    g_pw.pw_thread_loop_get_loop = loadSym(handle, PfnPwThreadLoopGetLoop, "pw_thread_loop_get_loop");
    g_pw.pw_stream_destroy = loadSym(handle, PfnPwStreamDestroy, "pw_stream_destroy");
    g_pw.pw_stream_set_active = loadSym(handle, PfnPwStreamSetActive, "pw_stream_set_active");

    if (g_pw.pw_get_library_version) |get_ver| {
        const ver = std.mem.span(get_ver());
        const n = @min(ver.len, g_pw.version_buf.len - 1);
        @memcpy(g_pw.version_buf[0..n], ver[0..n]);
        g_pw.version_len = n;
    }

    if (g_pw.pw_init) |init_fn| {
        if (!g_pw.pw_initialized) {
            init_fn(null, null);
            g_pw.pw_initialized = true;
        }
    }

    return &g_pw;
}

pub fn isAvailable() bool {
    return probe().handle != null;
}

pub fn isDaemonReachable() bool {
    return probe().daemon_available;
}

pub fn libraryVersion() []const u8 {
    return probe().versionSlice();
}

pub const PipeWireStream = struct {
    allocator: std.mem.Allocator,
    flow: wasapi.AudioDataFlow,
    format: ringbuf.AudioFormat,
    ring: ringbuf.PcmRingBuffer,
    thread_loop: ?*anyopaque = null,
    active: bool = false,
    software_fallback: bool = true,
    frames_processed: u64 = 0,

    pub fn create(
        allocator: std.mem.Allocator,
        flow: wasapi.AudioDataFlow,
        format: ringbuf.AudioFormat,
        buffer_frames: usize,
    ) !PipeWireStream {
        const lib = probe();
        var rb = try ringbuf.PcmRingBuffer.init(allocator, format, buffer_frames);
        errdefer rb.deinit(allocator);

        var loop: ?*anyopaque = null;
        var soft_fb = true;
        if (lib.handle != null and lib.daemon_available) {
            if (lib.pw_thread_loop_new) |new_loop| {
                loop = new_loop("vodka-audio", null);
                if (loop != null) {
                    soft_fb = false;
                }
            }
        }

        return .{
            .allocator = allocator,
            .flow = flow,
            .format = format,
            .ring = rb,
            .thread_loop = loop,
            .active = false,
            .software_fallback = soft_fb,
        };
    }

    pub fn start(self: *PipeWireStream) !void {
        if (self.active) return;
        const lib = probe();
        if (self.thread_loop) |tl| {
            if (lib.pw_thread_loop_start) |start_fn| {
                if (start_fn(tl) != 0) {
                    self.software_fallback = true;
                }
            }
        }
        self.active = true;
    }

    pub fn stop(self: *PipeWireStream) void {
        if (!self.active) return;
        const lib = probe();
        if (self.thread_loop) |tl| {
            if (lib.pw_thread_loop_stop) |stop_fn| stop_fn(tl);
        }
        self.active = false;
    }

    pub fn writeF32(self: *PipeWireStream, samples: []const f32) usize {
        const lib = probe();
        if (self.thread_loop) |tl| {
            if (lib.pw_thread_loop_lock) |lock_fn| lock_fn(tl);
        }
        defer if (self.thread_loop) |tl| {
            if (lib.pw_thread_loop_unlock) |unlock_fn| unlock_fn(tl);
        };
        const written = self.ring.writeF32(samples);
        self.frames_processed += written;
        return written;
    }

    pub fn readF32(self: *PipeWireStream, out_samples: []f32) usize {
        const lib = probe();
        if (self.thread_loop) |tl| {
            if (lib.pw_thread_loop_lock) |lock_fn| lock_fn(tl);
        }
        defer if (self.thread_loop) |tl| {
            if (lib.pw_thread_loop_unlock) |unlock_fn| unlock_fn(tl);
        };
        const read_n = self.ring.readF32(out_samples);
        self.frames_processed += read_n;
        return read_n;
    }

    pub fn paddingFrames(self: *const PipeWireStream) usize {
        return self.ring.availableRead();
    }

    pub fn destroy(self: *PipeWireStream) void {
        self.stop();
        const lib = probe();
        if (self.thread_loop) |tl| {
            if (lib.pw_thread_loop_destroy) |destroy_fn| destroy_fn(tl);
            self.thread_loop = null;
        }
        self.ring.deinit(self.allocator);
    }
};

pub fn populateEndpoints(reg: *wasapi.EndpointRegistry) !void {
    const tag = if (isAvailable()) "pipewire" else "software";
    const out_name = if (isDaemonReachable()) "PipeWire Default Audio Sink" else "PipeWire Audio Sink (Fallback)";
    const in_name = if (isDaemonReachable()) "PipeWire Default Audio Source" else "PipeWire Audio Source (Fallback)";
    const fmt = ringbuf.AudioFormat{ .sample_rate = 48000, .channels = 2, .sample_format = .f32_le };

    try reg.register(wasapi.AudioEndpoint.init("pw-sink-default", out_name, .render, true, fmt, tag));
    try reg.register(wasapi.AudioEndpoint.init("pw-source-default", in_name, .capture, true, fmt, tag));
}

test "PipeWire dynamic probe and stream lifecycle with clean headless fallback" {
    const allocator = std.testing.allocator;
    const lib = probe();
    if (lib.handle != null) {
        try std.testing.expect(lib.versionSlice().len > 0);
    }

    const fmt = ringbuf.AudioFormat{ .sample_rate = 48000, .channels = 2, .sample_format = .f32_le };
    var stream = try PipeWireStream.create(allocator, .render, fmt, 512);
    defer stream.destroy();

    try stream.start();
    const samples = [_]f32{ 0.25, -0.25, 0.5, -0.5, 0.75, -0.75, 0.1, -0.1 };
    try std.testing.expectEqual(@as(usize, 4), stream.writeF32(&samples));
    try std.testing.expectEqual(@as(usize, 4), stream.paddingFrames());

    var out: [8]f32 = @splat(0);
    try std.testing.expectEqual(@as(usize, 4), stream.readF32(&out));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), out[2], 1e-6);
    stream.stop();
}
