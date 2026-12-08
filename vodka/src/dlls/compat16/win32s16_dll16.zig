// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE win32s16.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Win32s Universal Thunk & Task Bridge.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn BootTask16() callconv(win_cc) u16 {
    return core.getCurrentTask16();
}

pub export fn ContinueDebugEvent16(_: u32, _: u32, _: u32) callconv(win_cc) u32 {
    return 1;
}

pub export fn ReadProcessMemory16(_: u32, _: ?*const anyopaque, _: ?*anyopaque, _: u32, out_read: ?*u32) callconv(win_cc) u32 {
    if (out_read) |r| r.* = 0;
    return 0;
}

pub export fn GetLastError16() callconv(win_cc) u32 {
    return core.getLastError16();
}

pub export fn CloseHandle16(_: u32) callconv(win_cc) u32 {
    return 1;
}

pub export fn GetExitCodeThread16(_: u32, out_code: ?*u32) callconv(win_cc) u32 {
    if (out_code) |c| c.* = 0;
    return 1;
}

pub export fn VirtualQueryEx16(_: u32, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn VirtualProtectEx16(_: u32, _: ?*anyopaque, _: u32, new_prot: u32, old_prot: ?*u32) callconv(win_cc) u32 {
    if (old_prot) |p| p.* = new_prot;
    return 1;
}

pub export fn StackLinearToSegmented16(sel: u16, off: u16) callconv(win_cc) u32 {
    return (@as(u32, sel) << 16) | off;
}

pub export fn UTSelectorOffsetToLinear16(seg_ptr: ?*const u32) callconv(win_cc) u32 {
    const sp = seg_ptr orelse return 0;
    const flat = core.mapSL(sp.*) orelse return 0;
    return @truncate(@intFromPtr(flat));
}

pub export fn UTLinearToSelectorOffset16(lin_ptr: ?*const u32) callconv(win_cc) u32 {
    const lp = lin_ptr orelse return 0;
    if (lp.* == 0) return 0;
    const sel = core.allocSelector16(0);
    if (sel == 0) return 0;
    _ = core.setSelectorBase16(sel, lp.*);
    return @as(u32, sel) << 16;
}

test "win32s16_dll16 boot task and linear/segmented helpers" {
    try std.testing.expect(BootTask16() != 0);
    var lin: u32 = 0x00402000;
    const seg = UTLinearToSelectorOffset16(&lin);
    try std.testing.expect(seg != 0);
    const sel: u16 = @truncate(seg >> 16);
    try std.testing.expectEqual(@as(u32, 0x00402000), core.getSelectorBase16(sel));
    _ = core.freeSelector16(sel);
}
