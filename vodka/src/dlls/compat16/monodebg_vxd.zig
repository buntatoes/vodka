// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE monodebg.vxd (x86_64, i386, aarch64).
// From-scratch Monochrome Debug Monitor Virtual Device Driver.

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
    return core.monodebgDeviceIoControl(
        dwIoControlCode,
        lpvInBuffer,
        cbInBuffer,
        lpvOutBuffer,
        cbOutBuffer,
        lpcbBytesReturned,
        lpOverlapped,
    );
}

test "monodebg_vxd write and clear debug output" {
    const msg = "Vodka debug line";
    var cb: u32 = 0;
    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(1, msg.ptr, msg.len, null, 0, &cb, null));
    try std.testing.expectEqual(@as(u32, msg.len), cb);
    try std.testing.expectEqual(core.dllTrue(), DeviceIoControl(2, null, 0, null, 0, &cb, null));
}
