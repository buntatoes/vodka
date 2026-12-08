// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dinput8.dll (x86_64, i386, aarch64).
// From-scratch DirectInput 8 COM server exposing IDirectInput8A/W and
// IDirectInputDevice8A/W with keyboard, mouse, and gamepad state polling.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input/audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const IID_IDirectInput8W = core.Guid{
    .data1 = 0xBF798031,
    .data2 = 0x483A,
    .data3 = 0x4DA2,
    .data4 = .{ 0xAA, 0x99, 0x5D, 0x64, 0xED, 0x36, 0x97, 0x00 },
};

fn di8FactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return core.CLASS_E_NOAGGREGATION;
    }
    const is_w = if (riid) |p| blk: {
        const g: *const core.Guid = @ptrCast(@alignCast(p));
        break :blk g.eql(IID_IDirectInput8W);
    } else false;
    const obj = core.createDirectInput8(is_w) orelse {
        ppv.* = null;
        return core.E_OUTOFMEMORY;
    };
    ppv.* = obj;
    return core.S_OK;
}

const g_di8_factory_vtbl = core.makeClassFactory(di8FactoryCreateInstance);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    const fac = core.allocComObject(.class_factory, &g_di8_factory_vtbl) orelse {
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

pub export fn DirectInput8Create(_: usize, _: u32, riid: ?*const anyopaque, pp_out: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = pp_out orelse return core.DIERR_INVALIDPARAM;
    const is_w = if (riid) |p| blk: {
        const g: *const core.Guid = @ptrCast(@alignCast(p));
        break :blk g.eql(IID_IDirectInput8W);
    } else false;
    const di = core.createDirectInput8(is_w) orelse return core.E_OUTOFMEMORY;
    out.* = di;
    return core.DI_OK;
}

fn testEnumCbA(_: *const core.DiDeviceInstanceA, ctx: ?*anyopaque) callconv(win_cc) i32 {
    if (ctx) |c| {
        const cnt: *u32 = @ptrCast(@alignCast(c));
        cnt.* += 1;
    }
    return 1;
}

test "Vodka PE dinput8 DirectInput8Create" {
    var di: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), DirectInput8Create(0, 0x0800, null, &di, null));
    try std.testing.expect(di != null);
    defer _ = core.comRelease(di.?);

    const divtbl: *const core.IDirectInput8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(di.?).lpVtbl));
    var dev_count: u32 = 0;
    try std.testing.expectEqual(core.DI_OK, divtbl.EnumDevices(di.?, 0, &testEnumCbA, &dev_count, 0));
    try std.testing.expectEqual(@as(u32, 3), dev_count);

    var kb: ?*anyopaque = null;
    try std.testing.expectEqual(core.DI_OK, divtbl.CreateDevice(di.?, &core.GUID_SysKeyboard, &kb, null));
    defer _ = core.comRelease(kb.?);
    const kbvtbl: *const core.IDirectInputDevice8Vtbl = @ptrCast(@alignCast(core.headerFromPtr(kb.?).lpVtbl));
    try std.testing.expectEqual(core.DI_OK, kbvtbl.SetDataFormat(kb.?, null));
    try std.testing.expectEqual(core.DI_OK, kbvtbl.SetCooperativeLevel(kb.?, 0, 6));
    try std.testing.expectEqual(core.DI_OK, kbvtbl.Acquire(kb.?));
    core.dinputInjectKey(kb.?, 0x1E, true); // 'A'
    var keys: [256]u8 = @splat(0);
    try std.testing.expectEqual(core.DI_OK, kbvtbl.GetDeviceState(kb.?, 256, &keys));
    try std.testing.expectEqual(@as(u8, 0x80), keys[0x1E]);
}
