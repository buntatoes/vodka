// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE vga.dll (Standard VGA/SVGA/XGA Display Mode Resource DLL).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const VGA_MODE_FLAG_PLANAR: u32 = 0x0001;
pub const VGA_MODE_FLAG_LINEAR: u32 = 0x0002;
pub const VGA_MODE_FLAG_PALETTIZED: u32 = 0x0004;
pub const VGA_MODE_FLAG_TRUECOLOR: u32 = 0x0008;

pub const VgaModeDescriptor = extern struct {
    mode_id: u32,
    width: u32,
    height: u32,
    bpp: u32,
    refresh_hz: u32,
    pitch_bytes: u32,
    flags: u32,
};

const g_vga_modes = [_]VgaModeDescriptor{
    .{
        .mode_id = 0x12,
        .width = 640,
        .height = 480,
        .bpp = 4,
        .refresh_hz = 60,
        .pitch_bytes = 320,
        .flags = VGA_MODE_FLAG_PLANAR | VGA_MODE_FLAG_PALETTIZED,
    },
    .{
        .mode_id = 0x101,
        .width = 640,
        .height = 480,
        .bpp = 8,
        .refresh_hz = 60,
        .pitch_bytes = 640,
        .flags = VGA_MODE_FLAG_LINEAR | VGA_MODE_FLAG_PALETTIZED,
    },
    .{
        .mode_id = 0x112,
        .width = 640,
        .height = 480,
        .bpp = 32,
        .refresh_hz = 60,
        .pitch_bytes = 2560,
        .flags = VGA_MODE_FLAG_LINEAR | VGA_MODE_FLAG_TRUECOLOR,
    },
    .{
        .mode_id = 0x103,
        .width = 800,
        .height = 600,
        .bpp = 8,
        .refresh_hz = 60,
        .pitch_bytes = 800,
        .flags = VGA_MODE_FLAG_LINEAR | VGA_MODE_FLAG_PALETTIZED,
    },
    .{
        .mode_id = 0x115,
        .width = 800,
        .height = 600,
        .bpp = 32,
        .refresh_hz = 60,
        .pitch_bytes = 3200,
        .flags = VGA_MODE_FLAG_LINEAR | VGA_MODE_FLAG_TRUECOLOR,
    },
    .{
        .mode_id = 0x105,
        .width = 1024,
        .height = 768,
        .bpp = 8,
        .refresh_hz = 60,
        .pitch_bytes = 1024,
        .flags = VGA_MODE_FLAG_LINEAR | VGA_MODE_FLAG_PALETTIZED,
    },
    .{
        .mode_id = 0x118,
        .width = 1024,
        .height = 768,
        .bpp = 32,
        .refresh_hz = 60,
        .pitch_bytes = 4096,
        .flags = VGA_MODE_FLAG_LINEAR | VGA_MODE_FLAG_TRUECOLOR,
    },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn VodkaVgaQueryMode(index: u32, out_desc: ?*VgaModeDescriptor) callconv(abi.win_cc) u32 {
    const dst = out_desc orelse return abi.ERROR_INVALID_PARAMETER;
    if (index >= g_vga_modes.len) return abi.ERROR_NO_MORE_ITEMS;
    dst.* = g_vga_modes[index];
    return abi.ERROR_SUCCESS;
}

test "vga VodkaVgaQueryMode standard 640x480, 800x600, 1024x768 modes" {
    var mode: VgaModeDescriptor = undefined;
    var has_640 = false;
    var has_800 = false;
    var has_1024 = false;

    var idx: u32 = 0;
    while (VodkaVgaQueryMode(idx, &mode) == abi.ERROR_SUCCESS) : (idx += 1) {
        if (mode.width == 640 and mode.height == 480) has_640 = true;
        if (mode.width == 800 and mode.height == 600) has_800 = true;
        if (mode.width == 1024 and mode.height == 768) has_1024 = true;
        try std.testing.expectEqual((mode.width * mode.bpp) / 8, mode.pitch_bytes);
    }

    try std.testing.expect(has_640 and has_800 and has_1024);
    try std.testing.expectEqual(abi.ERROR_NO_MORE_ITEMS, VodkaVgaQueryMode(99, &mode));
    try std.testing.expectEqual(abi.ERROR_INVALID_PARAMETER, VodkaVgaQueryMode(0, null));
}
