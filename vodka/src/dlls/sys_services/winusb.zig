// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winusb.dll (x86_64, i386, aarch64).
// From-scratch WinUSB user-mode USB device interface API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WinUsb_Initialize(device_handle: ?*anyopaque, out_iface: ?*?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.winUsbInitialize(device_handle, out_iface)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_Free(iface_handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.winUsbFree(iface_handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_GetAssociatedInterface(iface_handle: ?*anyopaque, _: u8, out_assoc: ?*?*anyopaque) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    return if (sc.winUsbInitialize(iface_handle, out_assoc)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_SetCurrentAlternateSetting(iface_handle: ?*anyopaque, alt: u8) callconv(win_cc) DllBool {
    return if (sc.winUsbSetAlt(iface_handle, alt)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_GetCurrentAlternateSetting(iface_handle: ?*anyopaque, out_alt: ?*u8) callconv(win_cc) DllBool {
    return if (sc.winUsbGetAlt(iface_handle, out_alt)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_GetDescriptor(iface_handle: ?*anyopaque, _: u8, _: u8, _: u16, _: ?[*]u8, _: u32, out_transferred: ?*u32) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (out_transferred) |t| t.* = 0;
    return sc.dllTrue();
}

pub export fn WinUsb_QueryDeviceInformation(iface_handle: ?*anyopaque, info_type: u32, buf_len: ?*u32, buf: ?[*]u8) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    const bl = buf_len orelse return sc.dllFalse();
    if (info_type == 1) { // DEVICE_SPEED
        if (buf == null or bl.* < 1) {
            bl.* = 1;
            return sc.dllFalse();
        }
        buf.?[0] = 3; // HighSpeed
        bl.* = 1;
        return sc.dllTrue();
    }
    return sc.dllFalse();
}

pub export fn WinUsb_QueryInterfaceSettings(iface_handle: ?*anyopaque, _: u8, desc: ?*anyopaque) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (desc) |d| {
        const bytes: [*]u8 = @ptrCast(d);
        @memset(bytes[0..9], 0);
        bytes[0] = 9; // bLength
        bytes[1] = 4; // USB_INTERFACE_DESCRIPTOR_TYPE
    }
    return sc.dllTrue();
}

pub export fn WinUsb_QueryPipe(iface_handle: ?*anyopaque, _: u8, _: u8, _: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.winUsbIsValid(iface_handle)) sc.dllFalse() else sc.dllFalse();
}

pub export fn WinUsb_SetPipePolicy(iface_handle: ?*anyopaque, _: u8, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) DllBool {
    return if (sc.winUsbIsValid(iface_handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_GetPipePolicy(iface_handle: ?*anyopaque, _: u8, _: u32, len: ?*u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (len) |l| l.* = 0;
    return sc.dllTrue();
}

pub export fn WinUsb_ReadPipe(iface_handle: ?*anyopaque, _: u8, _: ?[*]u8, _: u32, out_transferred: ?*u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (out_transferred) |t| t.* = 0;
    return sc.dllTrue();
}

pub export fn WinUsb_WritePipe(iface_handle: ?*anyopaque, _: u8, _: ?[*]const u8, len: u32, out_transferred: ?*u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (out_transferred) |t| t.* = len;
    return sc.dllTrue();
}

pub export fn WinUsb_ControlTransfer(iface_handle: ?*anyopaque, _: u64, _: ?[*]u8, _: u32, out_transferred: ?*u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (out_transferred) |t| t.* = 0;
    return sc.dllTrue();
}

pub export fn WinUsb_ResetPipe(iface_handle: ?*anyopaque, _: u8) callconv(win_cc) DllBool {
    return if (sc.winUsbIsValid(iface_handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_AbortPipe(iface_handle: ?*anyopaque, _: u8) callconv(win_cc) DllBool {
    return if (sc.winUsbIsValid(iface_handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_FlushPipe(iface_handle: ?*anyopaque, _: u8) callconv(win_cc) DllBool {
    return if (sc.winUsbIsValid(iface_handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_SetPowerPolicy(iface_handle: ?*anyopaque, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) DllBool {
    return if (sc.winUsbIsValid(iface_handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WinUsb_GetPowerPolicy(iface_handle: ?*anyopaque, _: u32, len: ?*u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (len) |l| l.* = 0;
    return sc.dllTrue();
}

pub export fn WinUsb_GetOverlappedResult(iface_handle: ?*anyopaque, _: ?*anyopaque, out_transferred: ?*u32, _: i32) callconv(win_cc) DllBool {
    if (!sc.winUsbIsValid(iface_handle)) return sc.dllFalse();
    if (out_transferred) |t| t.* = 0;
    return sc.dllTrue();
}

test "winusb Initialize, AltSetting, QueryDeviceInformation & Free" {
    var iface: ?*anyopaque = null;
    try std.testing.expectEqual(sc.dllTrue(), WinUsb_Initialize(@ptrFromInt(0x100), &iface));
    try std.testing.expectEqual(sc.dllTrue(), WinUsb_SetCurrentAlternateSetting(iface, 2));
    var alt: u8 = 0;
    try std.testing.expectEqual(sc.dllTrue(), WinUsb_GetCurrentAlternateSetting(iface, &alt));
    try std.testing.expectEqual(@as(u8, 2), alt);

    var speed: u8 = 0;
    var blen: u32 = 1;
    try std.testing.expectEqual(sc.dllTrue(), WinUsb_QueryDeviceInformation(iface, 1, &blen, @ptrCast(&speed)));
    try std.testing.expectEqual(@as(u8, 3), speed);
    try std.testing.expectEqual(sc.dllTrue(), WinUsb_Free(iface));
}
