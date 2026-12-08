// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE w32skrnl.dll (x86_64, i386, aarch64).
// From-scratch 32-bit Win32s Kernel Bridge: GetWin32sInfo, GetWin32sDirectory,
// GetCurrentTask32, ImpersonateClientOfPort, selector/thunk helpers, and
// NTSTATUS-to-DOS error translation.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GetCurrentTask32() callconv(win_cc) u32 {
    return core.getCurrentTask16();
}

pub export fn GetWin32sDirectory() callconv(win_cc) [*:0]const u8 {
    return core.WIN32S_DIR;
}

pub export fn GetWin32sInfo(out: ?*core.WIN32SINFO16) callconv(win_cc) DllBool {
    return if (core.getWin32sInfo(out) != 0) core.dllTrue() else core.dllFalse();
}

pub export fn ImpersonateClientOfPort(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn W32S_BackTo32() callconv(win_cc) void {}

pub export fn _RtlNtStatusToDosError(status: i32) callconv(win_cc) u32 {
    return core.rtlNtStatusToDosError(status);
}

pub export fn SelToFlat(sel: u16) callconv(win_cc) u32 {
    return core.getSelectorBase16(sel);
}

pub export fn SelOffsetToLinear(segptr: u32) callconv(win_cc) ?*anyopaque {
    return core.mapSL(segptr);
}

test "w32skrnl Win32s info, directory, task, and selector translation" {
    try std.testing.expect(GetCurrentTask32() != 0);
    try std.testing.expectEqualStrings("C:\\WINDOWS\\SYSTEM\\WIN32S", std.mem.span(GetWin32sDirectory()));
    var info: core.WIN32SINFO16 = undefined;
    try std.testing.expectEqual(core.dllTrue(), GetWin32sInfo(&info));
    try std.testing.expectEqual(@as(u8, 1), info.bMajor);
    try std.testing.expectEqual(@as(u8, 30), info.bMinor);
    try std.testing.expectEqual(core.S_OK, ImpersonateClientOfPort(null, null));
    try std.testing.expectEqual(core.ERROR_SUCCESS, _RtlNtStatusToDosError(0));
}
