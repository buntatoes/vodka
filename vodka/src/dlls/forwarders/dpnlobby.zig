// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE dpnlobby.dll (DirectPlay8 Lobby COM Server).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_DirectPlay8LobbiedApplication = abi.Guid{
    .data1 = 0x667955AD,
    .data2 = 0x6B3B,
    .data3 = 0x43CA,
    .data4 = .{ 0xB9, 0x49, 0xBC, 0x69, 0xB5, 0xBA, 0xFF, 0x7F },
};

pub const IID_IDirectPlay8LobbiedApplication = abi.Guid{
    .data1 = 0x819074A3,
    .data2 = 0x016C,
    .data3 = 0x11D3,
    .data4 = .{ 0xAE, 0x14, 0x00, 0x60, 0x97, 0xB0, 0x14, 0x11 },
};

pub const CLSID_DirectPlay8LobbyClient = abi.Guid{
    .data1 = 0x3B2B6775,
    .data2 = 0x70B6,
    .data3 = 0x45AF,
    .data4 = .{ 0x8D, 0xEA, 0xA2, 0x09, 0xC6, 0x95, 0x59, 0xF3 },
};

pub const IID_IDirectPlay8LobbyClient = abi.Guid{
    .data1 = 0x819074A2,
    .data2 = 0x016C,
    .data3 = 0x11D3,
    .data4 = .{ 0xAE, 0x14, 0x00, 0x60, 0x97, 0xB0, 0x14, 0x11 },
};

const LobbyKind = enum(u8) {
    free = 0,
    lobbied_app = 1,
    lobby_client = 2,
};

const LobbyObj = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    kind: u8,
};

const MAX_LOBBY = 16;
var g_objs: [MAX_LOBBY]LobbyObj = undefined;
var g_used: [MAX_LOBBY]bool = @splat(false);
var g_active: u32 = 0;
var g_locks: u32 = 0;

fn lobbyQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *LobbyObj = @ptrCast(@alignCast(self));
    const k: LobbyKind = @enumFromInt(obj.kind);
    const match = id.eql(abi.IID_IUnknown) or
        (k == .lobbied_app and id.eql(IID_IDirectPlay8LobbiedApplication)) or
        (k == .lobby_client and id.eql(IID_IDirectPlay8LobbyClient));
    if (match) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn lobbyAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *LobbyObj = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn lobbyRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *LobbyObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.kind = 0;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_objs[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(LobbyObj);
        if (idx < MAX_LOBBY and g_used[idx]) {
            g_used[idx] = false;
            if (g_active > 0) g_active -= 1;
        }
    }
    return 0;
}

const g_lobby_vtbl = com.IUnknownVtbl{
    .QueryInterface = lobbyQueryInterface,
    .AddRef = lobbyAddRef,
    .Release = lobbyRelease,
};

fn createLobby(kind: LobbyKind, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const id = riid orelse return abi.E_INVALIDARG;
    const ok = id.eql(abi.IID_IUnknown) or
        (kind == .lobbied_app and id.eql(IID_IDirectPlay8LobbiedApplication)) or
        (kind == .lobby_client and id.eql(IID_IDirectPlay8LobbyClient));
    if (!ok) return abi.E_NOINTERFACE;
    for (&g_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            g_active += 1;
            g_objs[i] = .{ .lpVtbl = &g_lobby_vtbl, .ref_count = 1, .kind = @intFromEnum(kind) };
            ppv.* = @ptrCast(&g_objs[i]);
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn appCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    return createLobby(.lobbied_app, outer, riid, ppv);
}

fn clientCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    return createLobby(.lobby_client, outer, riid, ppv);
}

fn lobbyLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
    if (lock != 0) g_locks += 1 else if (g_locks > 0) g_locks -= 1;
    return abi.S_OK;
}

const g_app_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = appCreateInstance,
    .LockServer = lobbyLockServer,
};

const g_client_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = clientCreateInstance,
    .LockServer = lobbyLockServer,
};

var g_app_factory = com.ComObject{ .lpVtbl = &g_app_factory_vtbl };
var g_client_factory = com.ComObject{ .lpVtbl = &g_client_factory_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const servers = [_]com.SimpleComServer{
        .{
            .clsid = CLSID_DirectPlay8LobbiedApplication,
            .iid = IID_IDirectPlay8LobbiedApplication,
            .instance = &g_app_factory,
        },
        .{
            .clsid = CLSID_DirectPlay8LobbyClient,
            .iid = IID_IDirectPlay8LobbyClient,
            .instance = &g_client_factory,
        },
    };
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return if (g_active == 0 and g_locks == 0) abi.S_OK else abi.S_FALSE;
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "dpnlobby COM factories for LobbiedApplication and LobbyClient" {
    var cf_app: ?*anyopaque = null;
    var cf_cli: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_DirectPlay8LobbiedApplication, &abi.IID_IClassFactory, &cf_app));
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_DirectPlay8LobbyClient, &abi.IID_IClassFactory, &cf_cli));

    const f1: *com.ComObject = @ptrCast(@alignCast(cf_app.?));
    const v1: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(f1.lpVtbl));
    var app_inst: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, v1.CreateInstance(cf_app.?, null, &IID_IDirectPlay8LobbiedApplication, &app_inst));
    try std.testing.expectEqual(abi.S_FALSE, DllCanUnloadNow());

    const obj: *LobbyObj = @ptrCast(@alignCast(app_inst.?));
    try std.testing.expectEqual(@as(u32, 0), obj.lpVtbl.Release(app_inst.?));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
    try std.testing.expectEqual(abi.CLASS_E_CLASSNOTAVAILABLE, DllGetClassObject(&abi.IID_IDispatch, &abi.IID_IClassFactory, &cf_app));
}
