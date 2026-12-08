// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vtdapi.vxd (x86_64, i386, aarch64).
// From-scratch Virtual Timer Device API (VTDAPI) VxD for Win95 multimedia timers.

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
    return core.vtdapiDeviceIoControl(
        dwIoControlCode,
        lpvInBuffer,
        cbInBuffer,
        lpvOutBuffer,
        cbOutBuffer,
        lpcbBytesReturned,
        lpOverlapped,
    );
}

test "vtdapi_vxd version, system time, period, and user timer" {
    var val: u32 = 0;
    var cb: u32 = 0;
    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(core.VTDAPI_GET_VERSION, null, 0, &val, 4, &cb, null));
    try std.testing.expectEqual(@as(u32, 0x00000400), val);

    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(core.VTDAPI_GET_SYS_TIME, null, 0, &val, 4, &cb, null));
    try std.testing.expect(val >= 1000);

    var period: u32 = 1;
    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(core.VTDAPI_BEGIN_MIN_INT_PERIOD, &period, 4, &val, 4, &cb, null));
    try std.testing.expectEqual(@as(u32, 0), val);

    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(core.VTDAPI_START_USER_TIMER, null, 0, &val, 4, &cb, null));
    try std.testing.expect(val >= 1);
    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(core.VTDAPI_STOP_USER_TIMER, &val, 4, null, 0, &cb, null));
}
