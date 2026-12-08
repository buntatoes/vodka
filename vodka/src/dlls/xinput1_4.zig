// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE xinput1_4.dll (x86_64, i386, aarch64).
// From-scratch 4-slot XInput 1.4 controller state, vibration, capabilities,
// battery info, keystroke, and audio device GUIDs.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input/audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const ERROR_DEVICE_NOT_CONNECTED: u32 = core.ERROR_DEVICE_NOT_CONNECTED;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn XInputEnable(enable: i32) callconv(win_cc) void {
    core.xinputEnableImpl(enable);
}

pub export fn XInputGetState(dwUserIndex: u32, pState: ?*core.XInputState) callconv(win_cc) u32 {
    return core.xinputGetStateImpl(dwUserIndex, pState);
}

pub export fn XInputGetStateEx(dwUserIndex: u32, pState: ?*core.XInputState) callconv(win_cc) u32 {
    return core.xinputGetStateImpl(dwUserIndex, pState);
}

pub export fn XInputSetState(dwUserIndex: u32, pVibration: ?*const core.XInputVibration) callconv(win_cc) u32 {
    return core.xinputSetStateImpl(dwUserIndex, pVibration);
}

pub export fn XInputGetCapabilities(dwUserIndex: u32, dwFlags: u32, pCapabilities: ?*core.XInputCapabilities) callconv(win_cc) u32 {
    return core.xinputGetCapabilitiesImpl(dwUserIndex, dwFlags, pCapabilities);
}

pub export fn XInputGetBatteryInformation(dwUserIndex: u32, devType: u8, pBatteryInformation: ?*core.XInputBatteryInformation) callconv(win_cc) u32 {
    return core.xinputGetBatteryInfoImpl(dwUserIndex, devType, pBatteryInformation);
}

pub export fn XInputGetKeystroke(dwUserIndex: u32, dwReserved: u32, pKeystroke: ?*core.XInputKeystroke) callconv(win_cc) u32 {
    return core.xinputGetKeystrokeImpl(dwUserIndex, dwReserved, pKeystroke);
}

pub export fn XInputGetAudioDeviceIds(
    dwUserIndex: u32,
    pRenderDeviceId: ?[*]u16,
    pRenderCount: ?*u32,
    pCaptureDeviceId: ?[*]u16,
    pCaptureCount: ?*u32,
) callconv(win_cc) u32 {
    if (dwUserIndex >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    if (pRenderDeviceId) |p| p[0] = 0;
    if (pRenderCount) |c| c.* = 0;
    if (pCaptureDeviceId) |p| p[0] = 0;
    if (pCaptureCount) |c| c.* = 0;
    return core.ERROR_SUCCESS;
}

pub export fn XInputGetDSoundAudioDeviceGuids(dwUserIndex: u32, pDSoundRenderGuid: ?*core.Guid, pDSoundCaptureGuid: ?*core.Guid) callconv(win_cc) u32 {
    if (dwUserIndex >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    if (pDSoundRenderGuid) |g| g.* = std.mem.zeroes(core.Guid);
    if (pDSoundCaptureGuid) |g| g.* = std.mem.zeroes(core.Guid);
    return core.ERROR_SUCCESS;
}

test "Vodka PE xinput1_4 baseline exports" {
    XInputEnable(1);
    try std.testing.expectEqual(ERROR_DEVICE_NOT_CONNECTED, XInputGetCapabilities(0, 0, null));
}

test "Vodka PE xinput1_4 4-slot state, vibration, battery, and keystrokes" {
    defer core.xinputSetConnected(0, false);
    core.xinputInjectGamepad(0, .{
        .wButtons = 0x1000, // XINPUT_GAMEPAD_A
        .bLeftTrigger = 200,
        .bRightTrigger = 0,
        .sThumbLX = 12000,
        .sThumbLY = -4000,
        .sThumbRX = 0,
        .sThumbRY = 0,
    });

    var st: core.XInputState = undefined;
    try std.testing.expectEqual(@as(u32, 0), XInputGetState(0, &st));
    try std.testing.expectEqual(@as(u16, 0x1000), st.Gamepad.wButtons);
    try std.testing.expectEqual(@as(u8, 200), st.Gamepad.bLeftTrigger);

    var caps: core.XInputCapabilities = undefined;
    try std.testing.expectEqual(@as(u32, 0), XInputGetCapabilities(0, 0, &caps));
    try std.testing.expectEqual(@as(u8, 1), caps.Type);

    var vib = core.XInputVibration{ .wLeftMotorSpeed = 30000, .wRightMotorSpeed = 15000 };
    try std.testing.expectEqual(@as(u32, 0), XInputSetState(0, &vib));

    var bat: core.XInputBatteryInformation = undefined;
    try std.testing.expectEqual(@as(u32, 0), XInputGetBatteryInformation(0, 0, &bat));
    try std.testing.expectEqual(@as(u8, 3), bat.BatteryLevel);

    core.xinputInjectKeystroke(0, .{ .VirtualKey = 0x5800, .Unicode = 0, .Flags = 1, .UserIndex = 0, .HidCode = 0 });
    var ks: core.XInputKeystroke = undefined;
    try std.testing.expectEqual(@as(u32, 0), XInputGetKeystroke(0, 0, &ks));
    try std.testing.expectEqual(@as(u16, 0x5800), ks.VirtualKey);
}
