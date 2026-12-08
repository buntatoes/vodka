// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winsta.dll (x86_64, i386, aarch64).
// From-scratch WinStation / Terminal Services low-level API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WinStationOpenServerW(_: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x57530001);
}

pub export fn WinStationCloseServer(_: ?*anyopaque) callconv(win_cc) u8 {
    return 1;
}

pub export fn WinStationFreeMemory(ptr: ?*anyopaque) callconv(win_cc) u8 {
    sc.wtsFreeMem(ptr);
    return 1;
}

pub export fn WinStationEnumerateW(_: ?*anyopaque, out_sessions: ?*?*sc.WTS_SESSION_INFOW, out_count: ?*u32) callconv(win_cc) u8 {
    return if (sc.wtsEnumerateSessionsW(out_sessions, out_count)) 1 else 0;
}

pub export fn WinStationGetAllProcesses(_: ?*anyopaque, _: u32, out_count: ?*u32, out_procs: ?*?*sc.WTS_PROCESS_INFOW) callconv(win_cc) u8 {
    return if (sc.wtsEnumerateProcessesW(out_procs, out_count)) 1 else 0;
}

pub export fn WinStationGetProcessSid(_: ?*anyopaque, _: u32, _: i64, _: ?*anyopaque, out_len: ?*u32) callconv(win_cc) u8 {
    if (out_len) |l| l.* = 0;
    return 0;
}

pub export fn WinStationQueryInformationA(_: ?*anyopaque, _: u32, _: u32, info_buf: ?*anyopaque, info_len: u32, out_len: ?*u32) callconv(win_cc) u8 {
    if (info_buf) |p| {
        const bytes: [*]u8 = @ptrCast(p);
        @memset(bytes[0..info_len], 0);
    }
    if (out_len) |l| l.* = info_len;
    return 1;
}

pub export fn WinStationQueryInformationW(_: ?*anyopaque, _: u32, _: u32, info_buf: ?*anyopaque, info_len: u32, out_len: ?*u32) callconv(win_cc) u8 {
    if (info_buf) |p| {
        const bytes: [*]u8 = @ptrCast(p);
        @memset(bytes[0..info_len], 0);
    }
    if (out_len) |l| l.* = info_len;
    return 1;
}

pub export fn WinStationRegisterConsoleNotification(_: ?*anyopaque, hwnd: ?*anyopaque, flags: u32) callconv(win_cc) u8 {
    return if (sc.wtsRegisterNotification(@intFromPtr(hwnd), flags)) 1 else 0;
}

pub export fn WinStationUnRegisterConsoleNotification(_: ?*anyopaque, hwnd: ?*anyopaque) callconv(win_cc) u8 {
    return if (sc.wtsUnregisterNotification(@intFromPtr(hwnd))) 1 else 0;
}

pub export fn WinStationVirtualOpen(_: ?*anyopaque, _: u32, name: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    return sc.wtsChannelOpen(name);
}
