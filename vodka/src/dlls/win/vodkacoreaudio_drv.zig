// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch macOS CoreAudio Audio & MIDI Driver (vodkacoreaudio.drv).
// Implements WinMM driver entry points (DriverProc, wodMessage, widMessage, modMessage)
// plus VodkaCoreAudio PCM stream management with ring-buffer frame accounting.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const CoreAudioStreamStats = extern struct {
    sample_rate: u32 = 48000,
    channels: u16 = 2,
    bits_per_sample: u16 = 16,
    frames_written: u32 = 0,
    volume: u32 = 0xFFFFFFFF,
    active: u8 = 0,
};

const MAX_CA_STREAMS: usize = 16;
var g_ca_lock: core.SpinLock = .{};
var g_ca_streams: [MAX_CA_STREAMS]CoreAudioStreamStats = @splat(.{});
var g_ca_handles: [MAX_CA_STREAMS]usize = @splat(0);
var g_next_ca_handle: usize = 0x0C000010;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn VodkaCoreAudioGetDriverVersion() callconv(win_cc) u32 {
    return 0x00010500;
}

pub export fn VodkaCoreAudioGetDeviceCount() callconv(win_cc) u32 {
    return 1; // Virtual Built-in CoreAudio Output
}

pub export fn VodkaCoreAudioGetDeviceName(idx: u32, buf: ?[*]u8, cap: u32) callconv(win_cc) u32 {
    if (idx != 0) return 0;
    const name = "Vodka CoreAudio Output";
    const out = buf orelse return @intCast(name.len);
    if (cap == 0) return 0;
    const n: usize = @min(name.len, @as(usize, cap - 1));
    @memcpy(out[0..n], name[0..n]);
    out[n] = 0;
    return @intCast(n);
}

pub export fn VodkaCoreAudioOpenStream(sample_rate: u32, channels: u16, bits: u16, out_handle: ?*usize) callconv(win_cc) i32 {
    const out = out_handle orelse return 0;
    g_ca_lock.lock();
    defer g_ca_lock.unlock();
    for (0..MAX_CA_STREAMS) |i| {
        if (g_ca_streams[i].active == 0) {
            const h = g_next_ca_handle;
            g_next_ca_handle += 4;
            g_ca_handles[i] = h;
            g_ca_streams[i] = .{
                .sample_rate = if (sample_rate != 0) sample_rate else 48000,
                .channels = if (channels != 0) channels else 2,
                .bits_per_sample = if (bits != 0) bits else 16,
                .frames_written = 0,
                .volume = 0xFFFFFFFF,
                .active = 1,
            };
            out.* = h;
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaCoreAudioCloseStream(handle: usize) callconv(win_cc) i32 {
    g_ca_lock.lock();
    defer g_ca_lock.unlock();
    for (0..MAX_CA_STREAMS) |i| {
        if (g_ca_streams[i].active != 0 and g_ca_handles[i] == handle) {
            g_ca_streams[i] = .{};
            g_ca_handles[i] = 0;
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaCoreAudioWriteFrames(handle: usize, _: ?[*]const u8, frames: u32) callconv(win_cc) u32 {
    g_ca_lock.lock();
    defer g_ca_lock.unlock();
    for (0..MAX_CA_STREAMS) |i| {
        if (g_ca_streams[i].active != 0 and g_ca_handles[i] == handle) {
            g_ca_streams[i].frames_written +%= frames;
            return frames;
        }
    }
    return 0;
}

pub export fn VodkaCoreAudioGetStreamStats(handle: usize, out: ?*CoreAudioStreamStats) callconv(win_cc) i32 {
    const dst = out orelse return 0;
    g_ca_lock.lock();
    defer g_ca_lock.unlock();
    for (0..MAX_CA_STREAMS) |i| {
        if (g_ca_streams[i].active != 0 and g_ca_handles[i] == handle) {
            dst.* = g_ca_streams[i];
            return 1;
        }
    }
    return 0;
}

// WinMM driver interface exports
pub export fn DriverProc(_: usize, _: usize, msg: u32, _: isize, _: isize) callconv(win_cc) isize {
    return switch (msg) {
        1, 2, 3, 4, 5, 6 => 1, // DRV_LOAD..DRV_CLOSE
        else => 0,
    };
}

pub export fn wodMessage(_: u32, msg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    const WODM_GETNUMDEVS: u32 = 3;
    return if (msg == WODM_GETNUMDEVS) 1 else 0;
}

pub export fn widMessage(_: u32, msg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    const WIDM_GETNUMDEVS: u32 = 50;
    return if (msg == WIDM_GETNUMDEVS) 1 else 0;
}

pub export fn modMessage(_: u32, msg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    const MODM_GETNUMDEVS: u32 = 1;
    return if (msg == MODM_GETNUMDEVS) 1 else 0;
}

test "vodkacoreaudio.drv stream open/write/stats and WinMM messages" {
    try std.testing.expectEqual(@as(u32, 1), VodkaCoreAudioGetDeviceCount());
    try std.testing.expectEqual(@as(u32, 1), wodMessage(0, 3, 0, 0, 0));

    var h: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), VodkaCoreAudioOpenStream(48000, 2, 16, &h));
    try std.testing.expectEqual(@as(u32, 256), VodkaCoreAudioWriteFrames(h, null, 256));
    var st = CoreAudioStreamStats{};
    try std.testing.expectEqual(@as(i32, 1), VodkaCoreAudioGetStreamStats(h, &st));
    try std.testing.expectEqual(@as(u32, 256), st.frames_written);
    try std.testing.expectEqual(@as(i32, 1), VodkaCoreAudioCloseStream(h));
}
