// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE xinputuap.dll (x86_64, i386, aarch64).
// From-scratch Universal App Platform XInput 4-slot controller engine.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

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
    if (dwUserIndex >= 4) return core.ERROR_DEVICE_NOT_CONNECTED;
    if (pRenderDeviceId) |p| p[0] = 0;
    if (pRenderCount) |c| c.* = 0;
    if (pCaptureDeviceId) |p| p[0] = 0;
    if (pCaptureCount) |c| c.* = 0;
    return core.ERROR_SUCCESS;
}

test "Vodka PE xinputuap controller polling" {
    defer core.xinputSetConnected(1, false);
    core.xinputInjectGamepad(1, .{
        .wButtons = 0x2000, // XINPUT_GAMEPAD_B
        .bLeftTrigger = 0,
        .bRightTrigger = 255,
        .sThumbLX = 0,
        .sThumbLY = 0,
        .sThumbRX = 16000,
        .sThumbRY = -16000,
    });
    var st: core.XInputState = undefined;
    try std.testing.expectEqual(@as(u32, 0), XInputGetStateEx(1, &st));
    try std.testing.expectEqual(@as(u16, 0x2000), st.Gamepad.wButtons);
    try std.testing.expectEqual(@as(u8, 255), st.Gamepad.bRightTrigger);
}
