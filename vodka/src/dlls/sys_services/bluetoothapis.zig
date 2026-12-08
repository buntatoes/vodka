// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE bluetoothapis.dll (x86_64, i386, aarch64).
// From-scratch Bluetooth Radio, Device Discovery, Auth, GATT & SDP API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn BluetoothFindFirstRadio(_: ?*const anyopaque, out_radio: ?*?*anyopaque) callconv(win_cc) ?*anyopaque {
    return sc.btFindFirstRadio(out_radio);
}

pub export fn BluetoothFindNextRadio(find_handle: ?*anyopaque, out_radio: ?*?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.btFindNextRadio(find_handle, out_radio)) sc.dllTrue() else sc.dllFalse();
}

pub export fn BluetoothFindRadioClose(find_handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.btFindRadioClose(find_handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn BluetoothGetRadioInfo(radio_handle: ?*anyopaque, out_info: ?*sc.BLUETOOTH_RADIO_INFO) callconv(win_cc) u32 {
    return sc.btGetRadioInfo(radio_handle, out_info);
}

pub export fn BluetoothFindFirstDevice(_: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn BluetoothFindNextDevice(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllFalse();
}

pub export fn BluetoothFindDeviceClose(_: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn BluetoothGetDeviceInfo(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_NOT_FOUND;
}

pub export fn BluetoothRemoveDevice(_: ?*const anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_NOT_FOUND;
}

pub export fn BluetoothIsDiscoverable(_: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.btIsDiscoverable()) sc.dllTrue() else sc.dllFalse();
}

pub export fn BluetoothIsConnectable(_: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.btIsConnectable()) sc.dllTrue() else sc.dllFalse();
}

pub export fn BluetoothEnableDiscovery(_: ?*anyopaque, enable: i32) callconv(win_cc) DllBool {
    return if (sc.btEnableDiscovery(enable != 0)) sc.dllTrue() else sc.dllFalse();
}

pub export fn BluetoothEnableIncomingConnections(_: ?*anyopaque, enable: i32) callconv(win_cc) DllBool {
    return if (sc.btEnableIncoming(enable != 0)) sc.dllTrue() else sc.dllFalse();
}

pub export fn BluetoothAuthenticateDeviceEx(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn BluetoothRegisterForAuthenticationEx(_: ?*const anyopaque, out_reg: ?*?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    if (out_reg) |r| r.* = @ptrFromInt(0x42410001);
    return sc.ERROR_SUCCESS;
}

pub export fn BluetoothUnregisterAuthentication(_: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn BluetoothSendAuthenticationResponseEx(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn BluetoothGATTGetServices(_: ?*anyopaque, _: u16, _: ?*anyopaque, out_count: ?*u16, _: u32) callconv(win_cc) i32 {
    if (out_count) |c| c.* = 0;
    return sc.S_OK;
}

pub export fn BluetoothGATTGetCharacteristics(_: ?*anyopaque, _: ?*anyopaque, _: u16, _: ?*anyopaque, out_count: ?*u16, _: u32) callconv(win_cc) i32 {
    if (out_count) |c| c.* = 0;
    return sc.S_OK;
}

pub export fn BluetoothSdpEnumAttributes(_: ?[*]const u8, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllFalse();
}

pub export fn BluetoothSdpGetAttributeValue(_: ?[*]const u8, _: u32, _: u16, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_NOT_FOUND;
}

pub export fn BluetoothSdpGetContainerElementData(_: ?[*]const u8, _: u32, _: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_NO_MORE_ITEMS;
}

pub export fn BluetoothSdpGetElementData(_: ?[*]const u8, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_INVALID_PARAMETER;
}

test "bluetoothapis radio enumeration, info & state toggles" {
    var radio: ?*anyopaque = null;
    const find = BluetoothFindFirstRadio(null, &radio).?;
    try std.testing.expect(radio != null);
    var info = sc.BLUETOOTH_RADIO_INFO{};
    try std.testing.expectEqual(sc.ERROR_SUCCESS, BluetoothGetRadioInfo(radio, &info));
    try std.testing.expectEqual(@as(u64, 0x001122334455), info.address);
    try std.testing.expectEqual(sc.dllFalse(), BluetoothFindNextRadio(find, &radio));
    try std.testing.expectEqual(sc.dllTrue(), BluetoothFindRadioClose(find));

    try std.testing.expectEqual(sc.dllTrue(), BluetoothEnableDiscovery(null, 0));
    try std.testing.expectEqual(sc.dllFalse(), BluetoothIsDiscoverable(null));
    try std.testing.expectEqual(sc.dllTrue(), BluetoothEnableDiscovery(null, 1));
}
