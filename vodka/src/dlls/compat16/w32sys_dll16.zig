// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE w32sys.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Win32s System Helper (version, PE format check, info).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn IsPeFormat16(_: ?[*:0]const u8, _: u16) callconv(win_cc) u16 {
    return 0;
}

pub export fn GetW32SysVersion16() callconv(win_cc) u32 {
    return 0x0001001E; // Win32s 1.30
}

pub export fn GetPEResourceTable16(_: u16) callconv(win_cc) u16 {
    return 0;
}

pub export fn LoadPeResource16(_: u16, _: ?*const anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn GetWin32sInfo16(out: ?*core.WIN32SINFO16) callconv(win_cc) u16 {
    return core.getWin32sInfo(out);
}

test "w32sys_dll16 version and Win32s info" {
    try std.testing.expectEqual(@as(u32, 0x0001001E), GetW32SysVersion16());
    var info: core.WIN32SINFO16 = undefined;
    try std.testing.expectEqual(@as(u16, 1), GetWin32sInfo16(&info));
    try std.testing.expectEqual(@as(u8, 1), info.bMajor);
    try std.testing.expectEqual(@as(u8, 30), info.bMinor);
}
