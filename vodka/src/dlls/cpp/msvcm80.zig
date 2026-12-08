// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcm80.dll — Visual C++ 2005 (8.0) Managed C++/CLI CRT startup
// and AppDomain lifetime bridge.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

// Notice from Shelby Company Limited: managed AppDomains settle their accounts on unload.
pub export fn DllMain(_: ?*anyopaque, reason: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    if (reason == 1) {
        _ = core.managedStartupInit();
    } else if (reason == 0) {
        _ = core.managedStartupShutdown();
    }
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 800;
}

pub export fn _CorDllMain_Bridge(hinst: ?*anyopaque, reason: u32, reserved: ?*anyopaque) callconv(win_cc) DllBool {
    return DllMain(hinst, reason, reserved);
}

pub export fn _mstartup_init() callconv(.c) c_int {
    return core.managedStartupInit();
}

pub export fn _mstartup_shutdown() callconv(.c) c_int {
    return core.managedStartupShutdown();
}

pub export fn _GetCurrentAppDomainId() callconv(.c) u32 {
    return core.managedGetCurrentDomainId();
}

pub export fn _SetCurrentAppDomainId(domain_id: u32) callconv(.c) u32 {
    return core.managedSetCurrentDomainId(domain_id);
}

pub export fn _RegisterAppDomainExitCallback(func: ?core.ManagedDomainCallback, ctx: ?*anyopaque) callconv(.c) c_int {
    return core.managedRegisterDomainExit(func, ctx);
}

pub export fn _RunAppDomainExitCallbacks(domain_id: u32) callconv(.c) void {
    core.managedRunDomainExitCallbacks(domain_id);
}

pub export fn __CxxRegisterExceptionObject(exc: ?*anyopaque, storage: ?*anyopaque) callconv(.c) c_int {
    return core.managedRegisterException(exc, storage);
}

pub export fn __CxxUnregisterExceptionObject(storage: ?*anyopaque, _: c_int) callconv(.c) void {
    core.managedUnregisterException(storage);
}

pub export fn __CxxDetectRethrow(exc: ?*anyopaque) callconv(.c) c_int {
    return if (exc != null and core.managedExceptionDepth() > 0) 1 else 0;
}

pub export fn __CxxQueryExceptionSize() callconv(.c) u32 {
    return 64;
}

pub export fn _amsg_exit_managed(code: c_int) callconv(.c) c_int {
    core.setLastStlError("msvcm80 managed runtime error", @bitCast(code));
    return code;
}

fn testDomExit(ctx: ?*anyopaque) callconv(.c) void {
    const out: *u32 = @ptrCast(@alignCast(ctx orelse return));
    out.* = 800;
}

test "msvcm80 managed CRT AppDomain bridge" {
    try std.testing.expectEqual(@as(u32, 800), VodkaGetStlVersion());
    try std.testing.expectEqual(@as(c_int, 0), _mstartup_init());
    const prev_dom = _SetCurrentAppDomainId(8);
    var marker: u32 = 0;
    try std.testing.expectEqual(@as(c_int, 0), _RegisterAppDomainExitCallback(testDomExit, &marker));
    _RunAppDomainExitCallbacks(8);
    try std.testing.expectEqual(@as(u32, 800), marker);
    _ = _SetCurrentAppDomainId(prev_dom);

    try std.testing.expectEqual(@as(c_int, 1), __CxxRegisterExceptionObject(&marker, null));
    try std.testing.expectEqual(@as(c_int, 1), __CxxDetectRethrow(&marker));
    __CxxUnregisterExceptionObject(null, 0);
}
