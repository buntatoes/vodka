// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE difxapi.dll (Driver Install Frameworks API).
// From-scratch DriverPackageInstall/Preinstall/Uninstall/GetPath and log callbacks.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverPackageInstallA(inf_path: ?[*:0]const u8, _: u32, _: ?*const anyopaque, pb_reboot: ?*i32) callconv(win_cc) u32 {
    if (inf_path == null) return core.ERROR_INVALID_PARAMETER;
    if (pb_reboot) |r| r.* = 0;
    return core.ERROR_SUCCESS;
}

pub export fn DriverPackageInstallW(inf_path: ?[*:0]const u16, _: u32, _: ?*const anyopaque, pb_reboot: ?*i32) callconv(win_cc) u32 {
    if (inf_path == null) return core.ERROR_INVALID_PARAMETER;
    if (pb_reboot) |r| r.* = 0;
    return core.ERROR_SUCCESS;
}

pub export fn DriverPackagePreinstallA(inf_path: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return if (inf_path != null) core.ERROR_SUCCESS else core.ERROR_INVALID_PARAMETER;
}

pub export fn DriverPackagePreinstallW(inf_path: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return if (inf_path != null) core.ERROR_SUCCESS else core.ERROR_INVALID_PARAMETER;
}

pub export fn DriverPackageUninstallA(inf_path: ?[*:0]const u8, _: u32, _: ?*const anyopaque, pb_reboot: ?*i32) callconv(win_cc) u32 {
    if (inf_path == null) return core.ERROR_INVALID_PARAMETER;
    if (pb_reboot) |r| r.* = 0;
    return core.ERROR_SUCCESS;
}

pub export fn DriverPackageUninstallW(inf_path: ?[*:0]const u16, _: u32, _: ?*const anyopaque, pb_reboot: ?*i32) callconv(win_cc) u32 {
    if (inf_path == null) return core.ERROR_INVALID_PARAMETER;
    if (pb_reboot) |r| r.* = 0;
    return core.ERROR_SUCCESS;
}

pub export fn DriverPackageGetPathA(inf_path: ?[*:0]const u8, dst: ?[*]u8, pcch: ?*u32) callconv(win_cc) u32 {
    const cap = pcch orelse return core.ERROR_INVALID_PARAMETER;
    if (inf_path == null) return core.ERROR_INVALID_PARAMETER;
    const p = "C:\\Windows\\inf\\oem0.inf";
    if (dst == null or cap.* <= p.len) {
        cap.* = @intCast(p.len + 1);
        return core.ERROR_INSUFFICIENT_BUFFER;
    }
    _ = core.copyStrA(dst.?, cap.*, p);
    cap.* = @intCast(p.len + 1);
    return core.ERROR_SUCCESS;
}

pub export fn DriverPackageGetPathW(inf_path: ?[*:0]const u16, dst: ?[*]u16, pcch: ?*u32) callconv(win_cc) u32 {
    const cap = pcch orelse return core.ERROR_INVALID_PARAMETER;
    if (inf_path == null) return core.ERROR_INVALID_PARAMETER;
    const p = "C:\\Windows\\inf\\oem0.inf";
    if (dst == null or cap.* <= p.len) {
        cap.* = @intCast(p.len + 1);
        return core.ERROR_INSUFFICIENT_BUFFER;
    }
    _ = core.copyAsciiToW(dst.?, cap.*, p);
    cap.* = @intCast(p.len + 1);
    return core.ERROR_SUCCESS;
}

pub export fn DIFXAPISetLogCallbackA(_: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn DIFXAPISetLogCallbackW(_: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn SetDifxLogCallbackA(_: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn SetDifxLogCallbackW(_: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) void {}

test "Vodka PE difxapi DriverPackageInstall and GetPath" {
    var reboot: i32 = 1;
    try std.testing.expectEqual(core.ERROR_SUCCESS, DriverPackageInstallA("drv.inf", 0, null, &reboot));
    try std.testing.expectEqual(@as(i32, 0), reboot);
    var path: [64]u8 = @splat(0);
    var len: u32 = 64;
    try std.testing.expectEqual(core.ERROR_SUCCESS, DriverPackageGetPathA("drv.inf", &path, &len));
    try std.testing.expectEqualStrings("C:\\Windows\\inf\\oem0.inf", std.mem.sliceTo(&path, 0));
}
