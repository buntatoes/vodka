// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE d3d12core.dll (Direct3D 12 Agility SDK Core).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export const D3D12SDKVersion: u32 = 614;

pub const CLSID_D3D12Debug = abi.Guid{
    .data1 = 0xF2352AEB,
    .data2 = 0xDD84,
    .data3 = 0x49FE,
    .data4 = .{ 0xB9, 0x7B, 0xA9, 0xDC, 0xFD, 0xCC, 0x1B, 0x4F },
};

pub const IID_ID3D12Debug = abi.Guid{
    .data1 = 0x344488B7,
    .data2 = 0x6846,
    .data3 = 0x474B,
    .data4 = .{ 0xB9, 0x89, 0xF0, 0x27, 0x44, 0x82, 0x45, 0xE0 },
};

pub const CLSID_D3D12SDKConfiguration = abi.Guid{
    .data1 = 0x7CDA6ACA,
    .data2 = 0xA03E,
    .data3 = 0x49C8,
    .data4 = .{ 0x94, 0x58, 0x03, 0x34, 0xD2, 0x0E, 0x07, 0xCE },
};

pub const IID_ID3D12SDKConfiguration = abi.Guid{
    .data1 = 0xE9EB5314,
    .data2 = 0x33AA,
    .data3 = 0x42B2,
    .data4 = .{ 0xA7, 0x18, 0xD7, 0x7F, 0x58, 0xB1, 0xF1, 0xC7 },
};

pub const CLSID_D3D12DeviceFactory = abi.Guid{
    .data1 = 0x114863BF,
    .data2 = 0xC386,
    .data3 = 0x4AEE,
    .data4 = .{ 0xB3, 0x9D, 0x8F, 0x0B, 0xBF, 0x06, 0x74, 0x63 },
};

pub const IID_ID3D12DeviceFactory = abi.Guid{
    .data1 = 0x61F307D3,
    .data2 = 0xD34E,
    .data3 = 0x4E7C,
    .data4 = .{ 0x83, 0x74, 0x3B, 0xA9, 0x20, 0x31, 0xD6, 0xB5 },
};

const ID3D12DebugVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    EnableDebugLayer: *const fn (*anyopaque) callconv(abi.win_cc) void,
};

const ID3D12SDKConfigurationVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    SetSDKVersion: *const fn (*anyopaque, u32, ?[*:0]const u8) callconv(abi.win_cc) i32,
};

const ID3D12DeviceFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    InitializeFromGlobalState: *const fn (*anyopaque) callconv(abi.win_cc) i32,
    ApplyToGlobalState: *const fn (*anyopaque) callconv(abi.win_cc) i32,
    SetFlags: *const fn (*anyopaque, u32) callconv(abi.win_cc) i32,
    GetFlags: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    GetConfigurationInterface: *const fn (*anyopaque, ?*const abi.Guid, ?*const abi.Guid, ?*?*anyopaque) callconv(abi.win_cc) i32,
    EnableExperimentalFeatures: *const fn (*anyopaque, u32, ?*const abi.Guid, ?*anyopaque, ?*u32) callconv(abi.win_cc) i32,
    CreateDevice: *const fn (*anyopaque, ?*anyopaque, u32, ?*const abi.Guid, ?*?*anyopaque) callconv(abi.win_cc) i32,
};

var g_debug_enabled: bool = false;
var g_configured_sdk_version: u32 = D3D12SDKVersion;
var g_factory_flags: u32 = 0;

fn debugQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID3D12Debug)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn debugEnableLayer(_: *anyopaque) callconv(abi.win_cc) void {
    g_debug_enabled = true;
}

fn sdkCfgQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID3D12SDKConfiguration)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn sdkCfgSetVersion(_: *anyopaque, sdk_version: u32, _: ?[*:0]const u8) callconv(abi.win_cc) i32 {
    if (sdk_version == 0) return abi.E_INVALIDARG;
    g_configured_sdk_version = sdk_version;
    return abi.S_OK;
}

fn devFactoryQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID3D12DeviceFactory)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn devFactoryOk(_: *anyopaque) callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

fn devFactorySetFlags(_: *anyopaque, flags: u32) callconv(abi.win_cc) i32 {
    g_factory_flags = flags;
    return abi.S_OK;
}

fn devFactoryGetFlags(_: *anyopaque) callconv(abi.win_cc) u32 {
    return g_factory_flags;
}

fn devFactoryGetConfigInterface(
    _: *anyopaque,
    clsid: ?*const abi.Guid,
    iid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    return D3D12GetInterface(clsid, iid, ppv);
}

fn devFactoryEnableExperimental(
    _: *anyopaque,
    _: u32,
    _: ?*const abi.Guid,
    _: ?*anyopaque,
    _: ?*u32,
) callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

fn devFactoryCreateDevice(
    _: *anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (ppv) |out| out.* = null;
    return abi.E_NOINTERFACE;
}

const g_debug_vtbl = ID3D12DebugVtbl{
    .QueryInterface = debugQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .EnableDebugLayer = debugEnableLayer,
};

const g_sdk_cfg_vtbl = ID3D12SDKConfigurationVtbl{
    .QueryInterface = sdkCfgQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .SetSDKVersion = sdkCfgSetVersion,
};

const g_dev_factory_vtbl = ID3D12DeviceFactoryVtbl{
    .QueryInterface = devFactoryQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .InitializeFromGlobalState = devFactoryOk,
    .ApplyToGlobalState = devFactoryOk,
    .SetFlags = devFactorySetFlags,
    .GetFlags = devFactoryGetFlags,
    .GetConfigurationInterface = devFactoryGetConfigInterface,
    .EnableExperimentalFeatures = devFactoryEnableExperimental,
    .CreateDevice = devFactoryCreateDevice,
};

var g_debug_obj = com.ComObject{ .lpVtbl = &g_debug_vtbl };
var g_sdk_cfg_obj = com.ComObject{ .lpVtbl = &g_sdk_cfg_vtbl };
var g_dev_factory_obj = com.ComObject{ .lpVtbl = &g_dev_factory_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn D3D12GetInterface(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv_debug: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const out = ppv_debug orelse return abi.E_POINTER;
    out.* = null;
    const clsid = rclsid orelse return abi.E_INVALIDARG;
    const iid = riid orelse return abi.E_INVALIDARG;

    if (clsid.eql(CLSID_D3D12Debug)) {
        return debugQueryInterface(&g_debug_obj, iid, out);
    }
    if (clsid.eql(CLSID_D3D12SDKConfiguration)) {
        return sdkCfgQueryInterface(&g_sdk_cfg_obj, iid, out);
    }
    if (clsid.eql(CLSID_D3D12DeviceFactory)) {
        return devFactoryQueryInterface(&g_dev_factory_obj, iid, out);
    }
    return abi.E_NOINTERFACE;
}

test "d3d12core SDK version export and D3D12GetInterface" {
    try std.testing.expectEqual(@as(u32, 614), D3D12SDKVersion);

    var obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, D3D12GetInterface(&CLSID_D3D12SDKConfiguration, &IID_ID3D12SDKConfiguration, &obj));
    try std.testing.expect(obj != null);

    const cfg: *com.ComObject = @ptrCast(@alignCast(obj.?));
    const vtbl: *const ID3D12SDKConfigurationVtbl = @ptrCast(@alignCast(cfg.lpVtbl));
    try std.testing.expectEqual(abi.S_OK, vtbl.SetSDKVersion(obj.?, 614, ".\\D3D12\\"));
    try std.testing.expectEqual(@as(u32, 614), g_configured_sdk_version);

    var dbg: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, D3D12GetInterface(&CLSID_D3D12Debug, &IID_ID3D12Debug, &dbg));
    const dbg_obj: *com.ComObject = @ptrCast(@alignCast(dbg.?));
    const dbg_vtbl: *const ID3D12DebugVtbl = @ptrCast(@alignCast(dbg_obj.lpVtbl));
    dbg_vtbl.EnableDebugLayer(dbg.?);
    try std.testing.expect(g_debug_enabled);

    try std.testing.expectEqual(abi.E_NOINTERFACE, D3D12GetInterface(&abi.IID_IDispatch, &abi.IID_IUnknown, &obj));
    try std.testing.expect(obj == null);
}
