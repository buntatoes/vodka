// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE audioses.dll (WASAPI Audio Session COM Server).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_AudioSessionManager = abi.Guid{
    .data1 = 0xBFA971F1,
    .data2 = 0x4D5E,
    .data3 = 0x40BB,
    .data4 = .{ 0x93, 0x5E, 0x96, 0x70, 0x39, 0xBF, 0xBE, 0xE4 },
};

pub const IID_IAudioSessionManager = abi.Guid{
    .data1 = 0xBFA971F1,
    .data2 = 0x4D5E,
    .data3 = 0x40BB,
    .data4 = .{ 0x93, 0x5E, 0x96, 0x70, 0x39, 0xBF, 0xBE, 0xE4 },
};

pub const IID_IAudioSessionManager2 = abi.Guid{
    .data1 = 0x77AA99A0,
    .data2 = 0x1BD6,
    .data3 = 0x484F,
    .data4 = .{ 0x8B, 0xC7, 0x2C, 0x65, 0x4C, 0x9A, 0x9B, 0x6F },
};

pub const IID_ISimpleAudioVolume = abi.Guid{
    .data1 = 0x87CE5498,
    .data2 = 0x68D6,
    .data3 = 0x44E5,
    .data4 = .{ 0x92, 0x15, 0x6D, 0xA4, 0x7E, 0xF8, 0x83, 0xD8 },
};

const ISimpleAudioVolumeVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    SetMasterVolume: *const fn (*anyopaque, f32, ?*const abi.Guid) callconv(abi.win_cc) i32,
    GetMasterVolume: *const fn (*anyopaque, ?*f32) callconv(abi.win_cc) i32,
    SetMute: *const fn (*anyopaque, abi.DllBool, ?*const abi.Guid) callconv(abi.win_cc) i32,
    GetMute: *const fn (*anyopaque, ?*abi.DllBool) callconv(abi.win_cc) i32,
};

const SessionObject = extern struct {
    lpVtbl: *const ISimpleAudioVolumeVtbl,
    ref_count: u32,
    master_volume: f32,
    muted: abi.DllBool,
    in_use: bool,
};

const MAX_SESSIONS = 16;
var g_sessions: [MAX_SESSIONS]SessionObject = undefined;
var g_session_used: [MAX_SESSIONS]bool = @splat(false);
var g_active_objects: u32 = 0;
var g_server_locks: u32 = 0;

fn sessionQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *SessionObject = @ptrCast(@alignCast(self));
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IAudioSessionManager) or id.eql(IID_IAudioSessionManager2) or id.eql(IID_ISimpleAudioVolume)) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn sessionAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *SessionObject = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn sessionRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *SessionObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.in_use = false;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_sessions[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(SessionObject);
        if (idx < MAX_SESSIONS and g_session_used[idx]) {
            g_session_used[idx] = false;
            if (g_active_objects > 0) g_active_objects -= 1;
        }
    }
    return 0;
}

fn sessionSetVolume(self: *anyopaque, level: f32, _: ?*const abi.Guid) callconv(abi.win_cc) i32 {
    if (level < 0.0 or level > 1.0) return abi.E_INVALIDARG;
    const obj: *SessionObject = @ptrCast(@alignCast(self));
    obj.master_volume = level;
    return abi.S_OK;
}

fn sessionGetVolume(self: *anyopaque, out_level: ?*f32) callconv(abi.win_cc) i32 {
    const dst = out_level orelse return abi.E_POINTER;
    const obj: *SessionObject = @ptrCast(@alignCast(self));
    dst.* = obj.master_volume;
    return abi.S_OK;
}

fn sessionSetMute(self: *anyopaque, mute: abi.DllBool, _: ?*const abi.Guid) callconv(abi.win_cc) i32 {
    const obj: *SessionObject = @ptrCast(@alignCast(self));
    obj.muted = mute;
    return abi.S_OK;
}

fn sessionGetMute(self: *anyopaque, out_mute: ?*abi.DllBool) callconv(abi.win_cc) i32 {
    const dst = out_mute orelse return abi.E_POINTER;
    const obj: *SessionObject = @ptrCast(@alignCast(self));
    dst.* = obj.muted;
    return abi.S_OK;
}

const g_session_vtbl = ISimpleAudioVolumeVtbl{
    .QueryInterface = sessionQueryInterface,
    .AddRef = sessionAddRef,
    .Release = sessionRelease,
    .SetMasterVolume = sessionSetVolume,
    .GetMasterVolume = sessionGetVolume,
    .SetMute = sessionSetMute,
    .GetMute = sessionGetMute,
};

fn factoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const id = riid orelse return abi.E_INVALIDARG;
    if (!id.eql(abi.IID_IUnknown) and !id.eql(IID_IAudioSessionManager) and !id.eql(IID_IAudioSessionManager2) and !id.eql(IID_ISimpleAudioVolume)) {
        return abi.E_NOINTERFACE;
    }
    for (&g_session_used, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            g_active_objects += 1;
            g_sessions[i] = .{
                .lpVtbl = &g_session_vtbl,
                .ref_count = 1,
                .master_volume = 1.0,
                .muted = abi.dllFalse(),
                .in_use = true,
            };
            ppv.* = @ptrCast(&g_sessions[i]);
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn factoryLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
    if (lock != 0) {
        g_server_locks += 1;
    } else if (g_server_locks > 0) {
        g_server_locks -= 1;
    }
    return abi.S_OK;
}

const g_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = factoryCreateInstance,
    .LockServer = factoryLockServer,
};

var g_factory = com.ComObject{ .lpVtbl = &g_factory_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const servers = [_]com.SimpleComServer{.{
        .clsid = CLSID_AudioSessionManager,
        .iid = IID_IAudioSessionManager,
        .instance = &g_factory,
    }};
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return if (g_active_objects == 0 and g_server_locks == 0) abi.S_OK else abi.S_FALSE;
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "audioses COM server, volume state, and DllCanUnloadNow" {
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());

    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_AudioSessionManager, &abi.IID_IClassFactory, &cf_raw));
    const cf: *com.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var vol_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &IID_ISimpleAudioVolume, &vol_raw));
    try std.testing.expectEqual(abi.S_FALSE, DllCanUnloadNow());

    const vol: *SessionObject = @ptrCast(@alignCast(vol_raw.?));
    try std.testing.expectEqual(abi.S_OK, vol.lpVtbl.SetMasterVolume(vol_raw.?, 0.75, null));
    var got: f32 = 0.0;
    try std.testing.expectEqual(abi.S_OK, vol.lpVtbl.GetMasterVolume(vol_raw.?, &got));
    try std.testing.expectEqual(@as(f32, 0.75), got);

    try std.testing.expectEqual(@as(u32, 0), vol.lpVtbl.Release(vol_raw.?));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
}
