// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wnaspi32.dll (x86_64, i386, aarch64).
// From-scratch Advanced SCSI Programming Interface (ASPI32) cdecl API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub const SS_COMP: u8 = 0x01;
pub const SS_INVALID_HA: u8 = 0x81;
pub const SS_NO_ADAPTERS: u8 = 0xE8;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn GetASPI32SupportInfo() callconv(.c) u32 {
    return @as(u32, SS_NO_ADAPTERS) << 8;
}

pub export fn SendASPI32Command(srb: ?[*]u8) callconv(.c) u32 {
    if (srb) |p| {
        p[1] = SS_INVALID_HA; // SRB_Status
    }
    return SS_INVALID_HA;
}

pub export fn GetASPI32DLLVersion() callconv(.c) u32 {
    return 0x00010002;
}

pub export fn TranslateASPI32Address(_: ?*u32, _: ?*u32) callconv(.c) i32 {
    return 0;
}

pub export fn GetASPI32Buffer(_: ?*anyopaque) callconv(.c) i32 {
    return 0;
}

pub export fn FreeASPI32Buffer(_: ?*anyopaque) callconv(.c) i32 {
    return 1;
}
