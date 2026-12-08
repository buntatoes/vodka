// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows HID Mouse Filter Driver (mouhid.sys).
// Decodes standard 3/4/5-byte USB HID boot/wheel mouse reports into Windows
// MOUSE_INPUT_DATA packets with button edge transitions and wheel deltas.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// Windows MOUSE_INPUT_DATA ABI
// ---------------------------------------------------------------------------
pub const MOUSE_MOVE_RELATIVE: u16 = 0x0000;
pub const MOUSE_LEFT_BUTTON_DOWN: u16 = 0x0001;
pub const MOUSE_LEFT_BUTTON_UP: u16 = 0x0002;
pub const MOUSE_RIGHT_BUTTON_DOWN: u16 = 0x0004;
pub const MOUSE_RIGHT_BUTTON_UP: u16 = 0x0008;
pub const MOUSE_MIDDLE_BUTTON_DOWN: u16 = 0x0010;
pub const MOUSE_MIDDLE_BUTTON_UP: u16 = 0x0020;
pub const MOUSE_BUTTON_4_DOWN: u16 = 0x0040;
pub const MOUSE_BUTTON_4_UP: u16 = 0x0080;
pub const MOUSE_BUTTON_5_DOWN: u16 = 0x0100;
pub const MOUSE_BUTTON_5_UP: u16 = 0x0200;
pub const MOUSE_WHEEL: u16 = 0x0400;

pub const MOUSE_INPUT_DATA = extern struct {
    unit_id: u16 = 0,
    flags: u16 = MOUSE_MOVE_RELATIVE,
    button_flags: u16 = 0,
    button_data: u16 = 0,
    raw_buttons: u32 = 0,
    last_x: i32 = 0,
    last_y: i32 = 0,
    extra_information: u32 = 0,
};

// ---------------------------------------------------------------------------
// Exported MOUHID API (3 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

/// Decodes a 3-byte (buttons, dx, dy) or 4-byte (buttons, dx, dy, wheel) HID
/// mouse report (with optional leading 0x00/ReportID if `report_len >= 5`)
/// into Windows `MOUSE_INPUT_DATA`, computing button press/release edges from
/// `prev_buttons_in_out`.
pub export fn VodkaMouHidDecodeReport(
    report: ?[*]const u8,
    report_len: u32,
    prev_buttons_in_out: ?*u8,
    out_data: ?*MOUSE_INPUT_DATA,
) callconv(win_cc) i32 {
    const rep = report orelse return drv.STATUS_INVALID_PARAMETER;
    const out = out_data orelse return drv.STATUS_INVALID_PARAMETER;
    if (report_len < 3) return drv.STATUS_BUFFER_TOO_SMALL;

    // 5+ byte report carries leading Report ID byte; 3-4 bytes are raw boot mouse format
    const base: usize = if (report_len >= 5) 1 else 0;
    const buttons: u8 = rep[base];
    const dx: i8 = @bitCast(rep[base + 1]);
    const dy: i8 = @bitCast(rep[base + 2]);
    const wheel: i8 = if (base + 3 < report_len) @bitCast(rep[base + 3]) else 0;

    const prev: u8 = if (prev_buttons_in_out) |p| p.* else 0;
    if (prev_buttons_in_out) |p| p.* = buttons;

    const pressed = buttons & ~prev;
    const released = prev & ~buttons;
    var bflags: u16 = 0;

    if ((pressed & 0x01) != 0) bflags |= MOUSE_LEFT_BUTTON_DOWN;
    if ((released & 0x01) != 0) bflags |= MOUSE_LEFT_BUTTON_UP;
    if ((pressed & 0x02) != 0) bflags |= MOUSE_RIGHT_BUTTON_DOWN;
    if ((released & 0x02) != 0) bflags |= MOUSE_RIGHT_BUTTON_UP;
    if ((pressed & 0x04) != 0) bflags |= MOUSE_MIDDLE_BUTTON_DOWN;
    if ((released & 0x04) != 0) bflags |= MOUSE_MIDDLE_BUTTON_UP;
    if ((pressed & 0x08) != 0) bflags |= MOUSE_BUTTON_4_DOWN;
    if ((released & 0x08) != 0) bflags |= MOUSE_BUTTON_4_UP;
    if ((pressed & 0x10) != 0) bflags |= MOUSE_BUTTON_5_DOWN;
    if ((released & 0x10) != 0) bflags |= MOUSE_BUTTON_5_UP;

    var bdata: u16 = 0;
    if (wheel != 0) {
        bflags |= MOUSE_WHEEL;
        const delta: i16 = @as(i16, wheel) * 120;
        bdata = @bitCast(delta);
    }

    out.* = .{
        .unit_id = 0,
        .flags = MOUSE_MOVE_RELATIVE,
        .button_flags = bflags,
        .button_data = bdata,
        .raw_buttons = buttons,
        .last_x = dx,
        .last_y = dy,
        .extra_information = 0,
    };
    return drv.STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "mouhid decodes 4-byte boot mouse report with button edges and scroll wheel" {
    var prev: u8 = 0;
    var pkt: MOUSE_INPUT_DATA = .{};

    // Left button pressed, dx=+15, dy=-8, wheel=+2 (+240)
    const rep1 = [_]u8{ 0x01, 15, @bitCast(@as(i8, -8)), 2 };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMouHidDecodeReport(&rep1, 4, &prev, &pkt));
    try std.testing.expectEqual(MOUSE_LEFT_BUTTON_DOWN | MOUSE_WHEEL, pkt.button_flags);
    try std.testing.expectEqual(@as(i16, 240), @as(i16, @bitCast(pkt.button_data)));
    try std.testing.expectEqual(@as(i32, 15), pkt.last_x);
    try std.testing.expectEqual(@as(i32, -8), pkt.last_y);

    // Release left, press right, wheel=-1 (-120)
    const rep2 = [_]u8{ 0x02, 0, 0, @bitCast(@as(i8, -1)) };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMouHidDecodeReport(&rep2, 4, &prev, &pkt));
    try std.testing.expectEqual(MOUSE_LEFT_BUTTON_UP | MOUSE_RIGHT_BUTTON_DOWN | MOUSE_WHEEL, pkt.button_flags);
    try std.testing.expectEqual(@as(i16, -120), @as(i16, @bitCast(pkt.button_data)));
}
