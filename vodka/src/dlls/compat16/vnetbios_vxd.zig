// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vnetbios.vxd (x86_64, i386, aarch64).
// From-scratch Virtual NetBIOS VxD.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DeviceIoControl(
    dwIoControlCode: u32,
    lpvInBuffer: ?*const anyopaque,
    cbInBuffer: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(win_cc) DllBool {
    return core.vnetbiosDeviceIoControl(
        dwIoControlCode,
        lpvInBuffer,
        cbInBuffer,
        lpvOutBuffer,
        cbOutBuffer,
        lpcbBytesReturned,
        lpOverlapped,
    );
}

test "vnetbios_vxd NCB submission" {
    var ncb_in = [_]u8{ 0x32, 0, 0, 0 };
    var ncb_out = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF };
    var cb: u32 = 0;
    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(1, &ncb_in, 4, &ncb_out, 4, &cb, null));
    try std.testing.expectEqual(@as(u8, 0), ncb_out[0]);
}
