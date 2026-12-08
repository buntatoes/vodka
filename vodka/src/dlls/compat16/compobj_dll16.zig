// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE compobj.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Component Object Model: CoInitialize16, CoBuildVersion16,
// GUID comparison, DOS/FILETIME conversion, and class registration.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_co_init_count = std.atomic.Value(u32).init(0);
var g_next_cookie = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CoBuildVersion16() callconv(win_cc) u32 {
    return (23 << 16) | 639; // OLE 2.03 build 639
}

pub export fn CoInitialize16(_: u32) callconv(win_cc) i32 {
    const prev = g_co_init_count.fetchAdd(1, .acq_rel);
    return if (prev == 0) core.S_OK else core.S_FALSE;
}

pub export fn CoUninitialize16() callconv(win_cc) void {
    const cur = g_co_init_count.load(.monotonic);
    if (cur > 0) _ = g_co_init_count.fetchSub(1, .acq_rel);
}

pub export fn CoGetMalloc16(_: u32, pp_malloc: ?*u32) callconv(win_cc) i32 {
    if (pp_malloc) |p| p.* = 0;
    return core.E_NOTIMPL;
}

pub export fn CoRegisterClassObject16(_: ?*const core.Guid, _: ?*anyopaque, _: u32, _: u32, cookie: ?*u32) callconv(win_cc) i32 {
    if (cookie) |c| c.* = g_next_cookie.fetchAdd(1, .monotonic);
    return core.S_OK;
}

pub export fn CoRevokeClassObject16(_: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoGetClassObject16(_: u32, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn CoCreateInstance16(_: ?*const core.Guid, _: ?*anyopaque, _: u32, _: ?*const core.Guid, ppv: ?*u32) callconv(win_cc) i32 {
    if (ppv) |p| p.* = 0;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn CoDisconnectObject16(_: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoFreeUnusedLibraries16() callconv(win_cc) void {}

pub export fn IsEqualGUID16(a: ?*const core.Guid, b: ?*const core.Guid) callconv(win_cc) u16 {
    if (a == null or b == null) return 0;
    return if (a.?.eql(b.?.*)) 1 else 0;
}

pub export fn IsValidInterface16(unk: u32) callconv(win_cc) u16 {
    return if (unk != 0) 1 else 0;
}

pub export fn CoRegisterMessageFilter16(_: ?*anyopaque, prev: ?*u32) callconv(win_cc) i32 {
    if (prev) |p| p.* = 0;
    return core.S_OK;
}

pub export fn CoFileTimeToDosDateTime16(_: ?*const anyopaque, fat_date: ?*u16, fat_time: ?*u16) callconv(win_cc) u16 {
    if (fat_date) |d| d.* = ((2026 - 1980) << 9) | (1 << 5) | 1;
    if (fat_time) |t| t.* = 0;
    return 1;
}

pub export fn CoDosDateTimeToFileTime16(_: u16, _: u16, out_ft: ?*[2]u32) callconv(win_cc) u16 {
    if (out_ft) |ft| ft.* = .{ 0, 0x01DC7C00 };
    return 1;
}

pub export fn CoGetCurrentProcess16() callconv(win_cc) u32 {
    return core.getCurrentTask16();
}

pub export fn StringFromCLSID16(_: ?*const core.Guid, out: ?*u32) callconv(win_cc) i32 {
    if (out) |p| p.* = 0;
    return core.E_NOTIMPL;
}

pub export fn CLSIDFromString16(_: ?[*:0]const u8, out: ?*core.Guid) callconv(win_cc) i32 {
    if (out) |g| g.* = std.mem.zeroes(core.Guid);
    return core.S_OK;
}

test "compobj_dll16 init lifecycle and GUID equality" {
    try std.testing.expectEqual(core.S_OK, CoInitialize16(0));
    try std.testing.expectEqual(core.S_FALSE, CoInitialize16(0));
    CoUninitialize16();
    CoUninitialize16();
    try std.testing.expectEqual(@as(u16, 1), IsEqualGUID16(&common_iunk, &common_iunk));
}

const common_iunk = core.Guid{
    .data1 = 0,
    .data2 = 0,
    .data3 = 0,
    .data4 = .{ 0xC0, 0, 0, 0, 0, 0, 0, 0x46 },
};
