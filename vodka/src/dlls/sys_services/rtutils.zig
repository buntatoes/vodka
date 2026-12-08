// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE rtutils.dll (x86_64, i386, aarch64).
// From-scratch Routing & Remote Access Tracing Utilities API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn TraceRegisterExA(_: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return sc.traceRegister();
}

pub export fn TraceRegisterExW(_: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return sc.traceRegister();
}

pub export fn TraceDeregisterA(_: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TraceDeregisterW(_: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TraceDeregisterExA(_: u32, _: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TraceDeregisterExW(_: u32, _: u32) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TracePutsExA(_: u32, _: u32, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TracePutsExW(_: u32, _: u32, _: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TraceDumpExA(_: u32, _: u32, _: ?[*]const u8, _: u32, _: u32, _: i32, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TraceDumpExW(_: u32, _: u32, _: ?[*]const u8, _: u32, _: u32, _: i32, _: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn RouterLogRegisterA(_: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x52540001);
}

pub export fn RouterLogRegisterW(_: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x52540001);
}

pub export fn RouterLogDeregisterA(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn RouterLogDeregisterW(_: ?*anyopaque) callconv(win_cc) void {}
