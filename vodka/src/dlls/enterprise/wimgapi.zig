// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wimgapi.dll (x86_64, i386, aarch64).
// From-scratch Windows Imaging Format (WIM) API (WIMCreateFile, WIMCloseHandle, WIMGetImageCount).

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return ec.S_FALSE;
}

pub export fn WIMCreateFile(
    path: ?[*:0]const u16,
    _: u32,
    creation_disp: u32,
    _: u32,
    _: u32,
    creation_result: ?*u32,
) callconv(win_cc) usize {
    return ec.wimCreateFile(path, creation_disp, creation_result);
}

pub export fn WIMCloseHandle(h_obj: usize) callconv(win_cc) DllBool {
    return ec.wimCloseHandle(h_obj);
}

pub export fn WIMGetImageCount(h_wim: usize) callconv(win_cc) u32 {
    return ec.wimGetImageCount(h_wim);
}

pub export fn WIMLoadImage(h_wim: usize, idx: u32) callconv(win_cc) usize {
    if (ec.wimGetImageCount(h_wim) == 0 or idx == 0) return 0;
    return h_wim;
}

pub export fn WIMSetTemporaryPath(h_wim: usize, path: ?[*:0]const u16) callconv(win_cc) DllBool {
    if (h_wim == 0 or ec.sliceFromWString(path).len == 0) return ec.dllFalse();
    return ec.dllTrue();
}

pub export fn WIMGetMountedImages(_: ?*anyopaque, pcb_len: ?*u32) callconv(win_cc) DllBool {
    if (pcb_len) |p| p.* = 0;
    return ec.dllTrue();
}

pub export fn WIMRegisterMessageCallback(_: usize, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn WIMUnregisterMessageCallback(_: usize, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

test "wimgapi WIMCreateFile, WIMGetImageCount, WIMCloseHandle" {
    var path_w: [32]u16 = undefined;
    _ = ec.copyWStringFromAscii(&path_w, "boot.wim");
    var res: u32 = 0;
    const h = WIMCreateFile(@ptrCast(&path_w[0]), 0x80000000, 3, 0, 0, &res);
    try std.testing.expect(h != 0);
    try std.testing.expectEqual(@as(u32, 1), res);
    try std.testing.expectEqual(@as(u32, 1), WIMGetImageCount(h));
    try std.testing.expectEqual(ec.dllTrue(), WIMCloseHandle(h));
    try std.testing.expectEqual(ec.dllFalse(), WIMCloseHandle(h));
}
