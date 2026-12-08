// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vwin32.vxd (x86_64, i386, aarch64).
// From-scratch Win95 VWIN32 Virtual Device Driver: DeviceIoControl (VWIN32_DIOC_*
// DOS int21/int25/int26/int13/GetVersion) and VxDCall (int21/int31/int41).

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
    return core.vwin32DeviceIoControl(
        dwIoControlCode,
        lpvInBuffer,
        cbInBuffer,
        lpvOutBuffer,
        cbOutBuffer,
        lpcbBytesReturned,
        lpOverlapped,
    );
}

pub export fn VxDCall(service: u32, ctx: ?*anyopaque) callconv(win_cc) u32 {
    return core.vwin32VxDCall(service, ctx);
}

test "vwin32_vxd DeviceIoControl GETVERSION, DOS INT21, INT25, and VxDCall" {
    var ver: u32 = 0;
    var cb: u32 = 0;
    try std.testing.expectEqual(
        core.dllTrue(),
        DeviceIoControl(core.VWIN32_DIOC_GETVERSION, null, 0, &ver, 4, &cb, null),
    );
    try std.testing.expectEqual(@as(u32, 0x00000400), ver);

    var in_regs = std.mem.zeroes(core.DIOC_REGISTERS);
    in_regs.reg_EAX = 0x1900; // Get current drive (C: = 2)
    var out_regs = std.mem.zeroes(core.DIOC_REGISTERS);
    try std.testing.expectEqual(
        core.dllTrue(),
        DeviceIoControl(core.VWIN32_DIOC_DOS_IOCTL, &in_regs, @sizeOf(core.DIOC_REGISTERS), &out_regs, @sizeOf(core.DIOC_REGISTERS), &cb, null),
    );
    try std.testing.expectEqual(@as(u32, 2), out_regs.reg_EAX & 0xFF);
    try std.testing.expectEqual(@as(u32, 0x0000005A), VxDCall(core.VWIN32_INT31_DISPATCH, null));
}
