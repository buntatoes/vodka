// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msdrm.dll (x86_64, i386, aarch64).
// From-scratch Active Directory Rights Management Services (AD RMS / MSDRM) client.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DRMRegisterContent(_: DllBool) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn DRMCloseHandle(_: u32) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn DRMCloseSession(_: u32) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return ec.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}
