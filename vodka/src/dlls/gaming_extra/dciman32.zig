// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dciman32.dll (x86_64, i386, aarch64).
// From-scratch Display Control Interface (DCI) provider and WinWatch helpers.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllEntryPoint(hinst: ?*anyopaque, reason: u32, reserved: ?*anyopaque) callconv(win_cc) DllBool {
    return DllMain(hinst, reason, reserved);
}

pub export fn DCIOpenProvider() callconv(win_cc) usize {
    return core.dciOpenProviderImpl();
}

pub export fn DCICloseProvider(_: usize) callconv(win_cc) void {}

pub export fn DCICreatePrimary(hdc: usize, out_surface: ?*?*core.DCISurfaceInfo) callconv(win_cc) i32 {
    return core.dciCreatePrimaryImpl(hdc, out_surface);
}

pub export fn DCICreateOffscreen(_: usize, _: u32, _: u32, _: u32, _: u32, _: u32, _: u32, _: u32, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.DCI_FAIL_UNSUPPORTED;
}

pub export fn DCICreateOverlay(_: usize, _: ?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.DCI_FAIL_UNSUPPORTED;
}

pub export fn DCIDestroy(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn DCIBeginAccess(_: ?*anyopaque, _: i32, _: i32, _: i32, _: i32) callconv(win_cc) i32 {
    return core.DCI_OK;
}

pub export fn DCIEndAccess(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn DCIDraw(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.DCI_OK;
}

pub export fn DCIEnum(_: usize, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.DCI_OK;
}

pub export fn DCISetClipList(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.DCI_OK;
}

pub export fn DCISetDestination(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.DCI_OK;
}

pub export fn DCISetSrcDestClip(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.DCI_OK;
}

pub export fn GetDCRegionData(_: usize, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn GetWindowRegionData(_: usize, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn WinWatchOpen(hwnd: usize) callconv(win_cc) usize {
    return core.dciWinWatchOpenImpl(hwnd);
}

pub export fn WinWatchClose(_: usize) callconv(win_cc) void {}

pub export fn WinWatchDidStatusChange(_: usize) callconv(win_cc) DllBool {
    return core.dllFalse();
}

pub export fn WinWatchGetClipList(_: usize, _: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn WinWatchNotify(_: usize, _: ?*anyopaque, _: isize) callconv(win_cc) DllBool {
    return core.dllTrue();
}

test "dciman32 provider and primary surface creation" {
    const prov = DCIOpenProvider();
    try std.testing.expect(prov != 0);
    var surf: ?*core.DCISurfaceInfo = null;
    try std.testing.expectEqual(core.DCI_OK, DCICreatePrimary(prov, &surf));
    try std.testing.expect(surf != null);
    try std.testing.expectEqual(@as(u32, 32), surf.?.dwBitCount);
    DCICloseProvider(prov);
}
