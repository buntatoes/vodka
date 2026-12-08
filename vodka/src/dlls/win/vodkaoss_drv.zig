// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch OSS Audio & Mixer Driver (vodkaoss.drv).
// Implements WinMM driver entry points (DriverProc, wodMessage, widMessage,
// auxMessage, mxdMessage) and virtual OSS DSP device & volume mixer state.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

const OssDeviceSlot = struct {
    active: bool = false,
    handle: usize = 0,
    rate: u32 = 44100,
    channels: u16 = 2,
    bytes_written: u32 = 0,
};

const MAX_OSS_DEVS: usize = 8;
var g_oss_lock: core.SpinLock = .{};
var g_oss_devs: [MAX_OSS_DEVS]OssDeviceSlot = @splat(.{});
var g_next_oss_handle: usize = 0x0D000010;
var g_oss_master_volume: u32 = 0xFFFFFFFF; // Stereo 16-bit L/R full volume

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn VodkaOssGetDriverVersion() callconv(win_cc) u32 {
    return 0x00010500;
}

pub export fn VodkaOssGetDeviceCount() callconv(win_cc) u32 {
    return 1;
}

pub export fn VodkaOssOpenDevice(rate: u32, channels: u16, out_handle: ?*usize) callconv(win_cc) i32 {
    const out = out_handle orelse return 0;
    g_oss_lock.lock();
    defer g_oss_lock.unlock();
    for (&g_oss_devs) |*d| {
        if (!d.active) {
            const h = g_next_oss_handle;
            g_next_oss_handle += 4;
            d.* = .{
                .active = true,
                .handle = h,
                .rate = if (rate != 0) rate else 44100,
                .channels = if (channels != 0) channels else 2,
                .bytes_written = 0,
            };
            out.* = h;
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaOssCloseDevice(handle: usize) callconv(win_cc) i32 {
    g_oss_lock.lock();
    defer g_oss_lock.unlock();
    for (&g_oss_devs) |*d| {
        if (d.active and d.handle == handle) {
            d.* = .{};
            return 1;
        }
    }
    return 0;
}

pub export fn VodkaOssWritePcm(handle: usize, _: ?[*]const u8, byte_len: u32) callconv(win_cc) u32 {
    g_oss_lock.lock();
    defer g_oss_lock.unlock();
    for (&g_oss_devs) |*d| {
        if (d.active and d.handle == handle) {
            d.bytes_written +%= byte_len;
            return byte_len;
        }
    }
    return 0;
}

pub export fn VodkaOssSetVolume(vol: u32) callconv(win_cc) i32 {
    g_oss_lock.lock();
    defer g_oss_lock.unlock();
    g_oss_master_volume = vol;
    return 1;
}

pub export fn VodkaOssGetVolume() callconv(win_cc) u32 {
    g_oss_lock.lock();
    defer g_oss_lock.unlock();
    return g_oss_master_volume;
}

// WinMM driver interface exports
pub export fn DriverProc(_: usize, _: usize, msg: u32, _: isize, _: isize) callconv(win_cc) isize {
    return switch (msg) {
        1, 2, 3, 4, 5, 6 => 1,
        else => 0,
    };
}

pub export fn wodMessage(_: u32, msg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    return if (msg == 3) 1 else 0; // WODM_GETNUMDEVS
}

pub export fn widMessage(_: u32, msg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    return if (msg == 50) 1 else 0; // WIDM_GETNUMDEVS
}

pub export fn auxMessage(_: u32, msg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    return if (msg == 1) 1 else 0; // AUXDM_GETNUMDEVS
}

pub export fn mxdMessage(_: u32, msg: u32, _: usize, _: usize, _: usize) callconv(win_cc) u32 {
    return if (msg == 1) 1 else 0; // MXDM_GETNUMDEVS
}

test "vodkaoss.drv open/write/volume and WinMM driver messages" {
    try std.testing.expectEqual(@as(u32, 1), VodkaOssGetDeviceCount());
    try std.testing.expectEqual(@as(u32, 1), wodMessage(0, 3, 0, 0, 0));
    try std.testing.expectEqual(@as(u32, 1), mxdMessage(0, 1, 0, 0, 0));

    var h: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), VodkaOssOpenDevice(44100, 2, &h));
    try std.testing.expectEqual(@as(u32, 1024), VodkaOssWritePcm(h, null, 1024));
    try std.testing.expectEqual(@as(i32, 1), VodkaOssSetVolume(0x80008000));
    try std.testing.expectEqual(@as(u32, 0x80008000), VodkaOssGetVolume());
    try std.testing.expectEqual(@as(i32, 1), VodkaOssCloseDevice(h));
}
