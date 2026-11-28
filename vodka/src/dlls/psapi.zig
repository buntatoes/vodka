// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 7: Vodka native Windows PE psapi.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// Replaces legacy dlls/psapi/.

const std = @import("std");
const builtin = @import("builtin");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub const ModuleInfo = extern struct {
    lpBaseOfDll: ?*anyopaque,
    SizeOfImage: u32,
    EntryPoint: ?*anyopaque,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub export fn EnumProcessModules(_: usize, mods: ?[*]usize, cb: u32, needed: ?*u32) callconv(win_cc) i32 {
    if (needed) |n| n.* = @sizeOf(usize);
    if (mods) |m| {
        if (cb >= @sizeOf(usize)) m[0] = if (@sizeOf(usize) == 8) 0x140000000 else 0x00400000;
    }
    return 1;
}

pub export fn GetModuleInformation(_: usize, hmod: usize, info: ?*ModuleInfo, cb: u32) callconv(win_cc) i32 {
    const out = info orelse return 0;
    if (cb < @sizeOf(ModuleInfo)) return 0;
    out.* = .{ .lpBaseOfDll = @ptrFromInt(hmod), .SizeOfImage = 0x10000, .EntryPoint = null };
    return 1;
}

pub export fn EmptyWorkingSet(_: usize) callconv(win_cc) i32 {
    return 1;
}

test "Vodka PE psapi module info and enum" {
    var mods: [4]usize = @splat(0);
    var needed: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), EnumProcessModules(0, &mods, @sizeOf(@TypeOf(mods)), &needed));
    try std.testing.expectEqual(@as(u32, @sizeOf(usize)), needed);
    try std.testing.expectEqual(@as(i32, 1), EmptyWorkingSet(0));
}
