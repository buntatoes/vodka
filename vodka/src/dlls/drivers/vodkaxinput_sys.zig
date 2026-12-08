// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch XInput HID Gamepad Filter Driver (vodkaxinput.sys).
// Manages 4 XInput controller slots (state, rumble vibration, capabilities)
// and translates XInput gamepad structures into standard 16-byte HID reports.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// XInput ABI Structures
// ---------------------------------------------------------------------------
pub const ERROR_DEVICE_NOT_CONNECTED: u32 = 1167;

pub const XINPUT_GAMEPAD = extern struct {
    buttons: u16 = 0,
    left_trigger: u8 = 0,
    right_trigger: u8 = 0,
    thumb_lx: i16 = 0,
    thumb_ly: i16 = 0,
    thumb_rx: i16 = 0,
    thumb_ry: i16 = 0,
};

pub const XINPUT_STATE = extern struct {
    packet_number: u32 = 0,
    gamepad: XINPUT_GAMEPAD = .{},
};

pub const XINPUT_VIBRATION = extern struct {
    left_motor_speed: u16 = 0,
    right_motor_speed: u16 = 0,
};

pub const XINPUT_CAPABILITIES = extern struct {
    dev_type: u8 = 0x01, // XINPUT_DEVTYPE_GAMEPAD
    sub_type: u8 = 0x01, // XINPUT_DEVSUBTYPE_GAMEPAD
    flags: u16 = 0x0004, // XINPUT_CAPS_FFB_SUPPORTED
    gamepad: XINPUT_GAMEPAD = .{
        .buttons = 0xF3FF,
        .left_trigger = 0xFF,
        .right_trigger = 0xFF,
        .thumb_lx = -64,
        .thumb_ly = -64,
        .thumb_rx = -64,
        .thumb_ry = -64,
    },
    vibration: XINPUT_VIBRATION = .{
        .left_motor_speed = 0xFFFF,
        .right_motor_speed = 0xFFFF,
    },
};

const ControllerSlot = struct {
    connected: bool = false,
    state: XINPUT_STATE = .{},
    vibration: XINPUT_VIBRATION = .{},
};

var g_lock: drv.SpinLock = .{};
// Slot 0 pre-connected as virtual controller 0; slots 1..3 disconnected until activated.
var g_slots = [4]ControllerSlot{
    .{ .connected = true, .state = .{ .packet_number = 1 } },
    .{},
    .{},
    .{},
};

// ---------------------------------------------------------------------------
// Exported VodkaXInput API (6 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaXInputGetState(user_index: u32, state_out: ?*XINPUT_STATE) callconv(win_cc) u32 {
    const out = state_out orelse return abi.ERROR_INVALID_PARAMETER;
    if (user_index >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    g_lock.lock();
    defer g_lock.unlock();
    if (!g_slots[user_index].connected) return ERROR_DEVICE_NOT_CONNECTED;
    out.* = g_slots[user_index].state;
    return abi.ERROR_SUCCESS;
}

pub export fn VodkaXInputSetVibration(user_index: u32, vibration: ?*const XINPUT_VIBRATION) callconv(win_cc) u32 {
    const vib = vibration orelse return abi.ERROR_INVALID_PARAMETER;
    if (user_index >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    g_lock.lock();
    defer g_lock.unlock();
    if (!g_slots[user_index].connected) return ERROR_DEVICE_NOT_CONNECTED;
    g_slots[user_index].vibration = vib.*;
    g_slots[user_index].state.packet_number +%= 1;
    return abi.ERROR_SUCCESS;
}

pub export fn VodkaXInputGetCapabilities(
    user_index: u32,
    _: u32,
    caps_out: ?*XINPUT_CAPABILITIES,
) callconv(win_cc) u32 {
    const out = caps_out orelse return abi.ERROR_INVALID_PARAMETER;
    if (user_index >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    g_lock.lock();
    defer g_lock.unlock();
    if (!g_slots[user_index].connected) return ERROR_DEVICE_NOT_CONNECTED;
    out.* = .{};
    return abi.ERROR_SUCCESS;
}

/// Encodes an `XINPUT_GAMEPAD` state into a standard 16-byte HID gamepad input
/// report:
///   [0]     Report ID (0x01)
///   [1..2]  Left Stick X  (u16 LE, unsigned 0..65535 = thumb_lx + 32768)
///   [3..4]  Left Stick Y  (u16 LE, inverted Y for HID convention)
///   [5..6]  Right Stick X (u16 LE)
///   [7..8]  Right Stick Y (u16 LE, inverted)
///   [9..10] Triggers      (u16 LE: combine LT/RT into 10-bit signed/unsigned axis)
///   [11]    Low buttons   (A, B, X, Y, LB, RB, Back, Start)
///   [12]    High buttons  (LS, RS) + 4-bit POV hat (0..8)
///   [13]    Raw LT byte
///   [14]    Raw RT byte
///   [15]    Reserved (0)
pub export fn VodkaXInputEncodeHidReport(
    gamepad: ?*const XINPUT_GAMEPAD,
    out_report: ?[*]u8,
    out_len: u32,
) callconv(win_cc) i32 {
    const gp = gamepad orelse return drv.STATUS_INVALID_PARAMETER;
    const dst = out_report orelse return drv.STATUS_INVALID_PARAMETER;
    if (out_len < 16) return drv.STATUS_BUFFER_TOO_SMALL;

    @memset(dst[0..16], 0);
    dst[0] = 0x01; // Report ID

    const lx_u: u16 = @intCast(@as(i32, gp.thumb_lx) + 32768);
    const ly_u: u16 = @intCast(32767 - @as(i32, gp.thumb_ly));
    const rx_u: u16 = @intCast(@as(i32, gp.thumb_rx) + 32768);
    const ry_u: u16 = @intCast(32767 - @as(i32, gp.thumb_ry));

    std.mem.writeInt(u16, dst[1..3], lx_u, .little);
    std.mem.writeInt(u16, dst[3..5], ly_u, .little);
    std.mem.writeInt(u16, dst[5..7], rx_u, .little);
    std.mem.writeInt(u16, dst[7..9], ry_u, .little);

    // Combined Z-axis (center=32768, LT pushes up, RT pushes down)
    const z_signed: i32 = 32768 + (@as(i32, gp.left_trigger) - @as(i32, gp.right_trigger)) * 128;
    const z_clamped: u16 = @intCast(@max(@as(i32, 0), @min(@as(i32, 65535), z_signed)));
    std.mem.writeInt(u16, dst[9..11], z_clamped, .little);

    // Map XInput button bitmask (0x1000=A, 0x2000=B, 0x4000=X, 0x8000=Y, 0x0100=LB, 0x0200=RB, 0x0020=Back, 0x0010=Start)
    var b0: u8 = 0;
    if ((gp.buttons & 0x1000) != 0) b0 |= 0x01;
    if ((gp.buttons & 0x2000) != 0) b0 |= 0x02;
    if ((gp.buttons & 0x4000) != 0) b0 |= 0x04;
    if ((gp.buttons & 0x8000) != 0) b0 |= 0x08;
    if ((gp.buttons & 0x0100) != 0) b0 |= 0x10;
    if ((gp.buttons & 0x0200) != 0) b0 |= 0x20;
    if ((gp.buttons & 0x0020) != 0) b0 |= 0x40;
    if ((gp.buttons & 0x0010) != 0) b0 |= 0x80;
    dst[11] = b0;

    // D-pad -> HID POV Hat (0=null, 1=N, 2=NE, 3=E, 4=SE, 5=S, 6=SW, 7=W, 8=NW)
    const up = (gp.buttons & 0x0001) != 0;
    const down = (gp.buttons & 0x0002) != 0;
    const left = (gp.buttons & 0x0004) != 0;
    const right = (gp.buttons & 0x0008) != 0;
    const hat: u8 = if (up and right) 2 else if (down and right) 4 else if (down and left) 6 else if (up and left) 8 else if (up) 1 else if (right) 3 else if (down) 5 else if (left) 7 else 0;

    var b1: u8 = (hat & 0x0F) << 2;
    if ((gp.buttons & 0x0040) != 0) b1 |= 0x01; // LThumb
    if ((gp.buttons & 0x0080) != 0) b1 |= 0x02; // RThumb
    dst[12] = b1;
    dst[13] = gp.left_trigger;
    dst[14] = gp.right_trigger;
    dst[15] = 0;

    return drv.STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "vodkaxinput state, vibration, capabilities, and HID report encoding" {
    var st: XINPUT_STATE = .{};
    try std.testing.expectEqual(abi.ERROR_SUCCESS, VodkaXInputGetState(0, &st));
    try std.testing.expectEqual(ERROR_DEVICE_NOT_CONNECTED, VodkaXInputGetState(3, &st));

    const vib = XINPUT_VIBRATION{ .left_motor_speed = 32000, .right_motor_speed = 16000 };
    try std.testing.expectEqual(abi.ERROR_SUCCESS, VodkaXInputSetVibration(0, &vib));

    var caps: XINPUT_CAPABILITIES = .{};
    try std.testing.expectEqual(abi.ERROR_SUCCESS, VodkaXInputGetCapabilities(0, 0, &caps));
    try std.testing.expectEqual(@as(u8, 0x01), caps.dev_type);

    const gp = XINPUT_GAMEPAD{
        .buttons = 0x1000 | 0x0001 | 0x0008, // A + Dpad Up-Right (NE=2)
        .left_trigger = 200,
        .right_trigger = 50,
        .thumb_lx = 0,
        .thumb_ly = 32767,
        .thumb_rx = -32768,
        .thumb_ry = 0,
    };
    var rep: [16]u8 = @splat(0);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaXInputEncodeHidReport(&gp, &rep, 16));
    try std.testing.expectEqual(@as(u8, 0x01), rep[0]);
    try std.testing.expectEqual(@as(u16, 32768), std.mem.readInt(u16, rep[1..3], .little));
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, rep[3..5], .little));
    try std.testing.expectEqual(@as(u8, 0x01), rep[11]); // A button
    try std.testing.expectEqual(@as(u8, 2 << 2), rep[12]); // POV NE
    try std.testing.expectEqual(@as(u8, 200), rep[13]);
    try std.testing.expectEqual(@as(u8, 50), rep[14]);
}
