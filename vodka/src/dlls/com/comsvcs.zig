// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE comsvcs.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch COM+ Services runtime backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CoCreateActivity(_: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn CoEnterServiceDomain(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoLeaveServiceDomain(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn CoLoadServices(_: ?*const core.Guid, _: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn CosGetCallContext(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn GetObjectContext(ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn SafeRef(_: ?*const core.Guid, punk: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    if (punk) |u| _ = core.unkAddRef(u);
    return punk;
}

pub export fn MTSCreateActivity(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn ComSvcsExceptionFilter(_: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return 0;
}

pub export fn ComSvcsLogError(_: i32, _: i32, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DispManGetContext(_: ?*usize, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn GetMTAThreadPoolMetrics(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn GetManagedExtensions(ex: ?*u32) callconv(win_cc) i32 {
    if (ex) |e| e.* = 0;
    return core.S_OK;
}

pub export fn GetTrkSvrObject(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn MiniDumpW(_: u32, _: u32, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn RecycleSurrogate(_: i32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

test "Vodka PE comsvcs service domain lifecycle" {
    try std.testing.expectEqual(core.S_OK, CoEnterServiceDomain(null));
    CoLeaveServiceDomain(null);
    try std.testing.expectEqual(core.S_OK, DllCanUnloadNow());
}
