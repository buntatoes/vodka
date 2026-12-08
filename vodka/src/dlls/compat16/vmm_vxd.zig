// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vmm.vxd (x86_64, i386, aarch64).
// From-scratch Virtual Machine Manager VxD (VxDCall service dispatcher).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VxDCall(service: u32, ctx: ?*anyopaque) callconv(win_cc) u32 {
    return core.vmmVxDCall(service, ctx);
}

test "vmm_vxd version, system VM handle, and system time" {
    try std.testing.expectEqual(@as(u32, 0x00000400), VxDCall(core.VMM_GET_VERSION, null));
    try std.testing.expectEqual(@as(u32, 1), VxDCall(core.VMM_GET_CUR_VM_HANDLE, null));
    try std.testing.expectEqual(@as(u32, 1), VxDCall(core.VMM_GET_SYS_VM_HANDLE, null));
    try std.testing.expect(VxDCall(core.VMM_GET_SYSTEM_TIME, null) >= 1000);
}
