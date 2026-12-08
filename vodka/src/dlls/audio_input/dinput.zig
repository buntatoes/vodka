// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dinput.dll (x86_64, i386, aarch64).
// From-scratch DirectInput 1-7 COM server exposing DirectInputCreateA/W/Ex.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

fn diFactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const obj = core.createDirectInput8(false) orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_di_factory_vtbl = core.makeClassFactory(diFactoryCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_di_factory_vtbl) orelse {
        out.* = null;
        return core.E_OUTOFMEMORY;
    };
    out.* = fac;
    return core.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DirectInputCreateA(_: usize, _: u32, pp_di: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = pp_di orelse return core.DIERR_INVALIDPARAM;
    const di = core.createDirectInput8(false) orelse return core.E_OUTOFMEMORY;
    out.* = di;
    return core.DI_OK;
}

pub export fn DirectInputCreateW(_: usize, _: u32, pp_di: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = pp_di orelse return core.DIERR_INVALIDPARAM;
    const di = core.createDirectInput8(true) orelse return core.E_OUTOFMEMORY;
    out.* = di;
    return core.DI_OK;
}

pub export fn DirectInputCreateEx(_: usize, _: u32, _: ?*const anyopaque, pp_di: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = pp_di orelse return core.DIERR_INVALIDPARAM;
    const di = core.createDirectInput8(false) orelse return core.E_OUTOFMEMORY;
    out.* = di;
    return core.DI_OK;
}

test "Vodka PE dinput DirectInputCreateA/W/Ex mouse state polling" {
    var di: ?*anyopaque = null;
    try std.testing.expectEqual(core.DI_OK, DirectInputCreateA(0, 0x0700, &di, null));
    defer _ = core.comRelease(di.?);

    const divtbl: *const core.IDirectInput8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(di.?).lpVtbl));
    var mouse: ?*anyopaque = null;
    try std.testing.expectEqual(core.DI_OK, divtbl.CreateDevice(di.?, &core.GUID_SysMouse, &mouse, null));
    defer _ = core.comRelease(mouse.?);

    const mvtbl: *const core.IDirectInputDevice8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(mouse.?).lpVtbl));
    core.dinputInjectMouse(mouse.?, 12, -8, 0x80);
    var ms = std.mem.zeroes(core.DiMouseState2);
    try std.testing.expectEqual(core.DI_OK, mvtbl.GetDeviceState(mouse.?, @sizeOf(core.DiMouseState2), &ms));
    try std.testing.expectEqual(@as(i32, 12), ms.lX);
    try std.testing.expectEqual(@as(i32, -8), ms.lY);
    try std.testing.expectEqual(@as(u8, 0x80), ms.rgbButtons[0]);
}
