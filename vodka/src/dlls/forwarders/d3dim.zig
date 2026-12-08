// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE d3dim.dll (Direct3D Immediate Mode 1-6).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const D3D_OK: i32 = 0;

pub const IID_IDirect3D = abi.Guid{
    .data1 = 0x3BBA0080,
    .data2 = 0x2421,
    .data3 = 0x11CF,
    .data4 = .{ 0xA3, 0x1A, 0x00, 0xAA, 0x00, 0xB9, 0x33, 0x56 },
};

pub const IID_IDirect3DDevice = abi.Guid{
    .data1 = 0x64108800,
    .data2 = 0x957D,
    .data3 = 0x11D0,
    .data4 = .{ 0x89, 0xAB, 0x00, 0xA0, 0xC9, 0x05, 0x41, 0x29 },
};

pub const IID_IDirect3DLight = abi.Guid{
    .data1 = 0x4417C142,
    .data2 = 0x33AD,
    .data3 = 0x11CF,
    .data4 = .{ 0x81, 0x6F, 0x00, 0x00, 0xC0, 0x20, 0x15, 0x6E },
};

pub const IID_IDirect3DMaterial = abi.Guid{
    .data1 = 0x4417C144,
    .data2 = 0x33AD,
    .data3 = 0x11CF,
    .data4 = .{ 0x81, 0x6F, 0x00, 0x00, 0xC0, 0x20, 0x15, 0x6E },
};

pub const IID_IDirect3DViewport = abi.Guid{
    .data1 = 0x4417C146,
    .data2 = 0x33AD,
    .data3 = 0x11CF,
    .data4 = .{ 0x81, 0x6F, 0x00, 0x00, 0xC0, 0x20, 0x15, 0x6E },
};

const ObjectKind = enum(u8) {
    free = 0,
    d3d = 1,
    device = 2,
    light = 3,
    material = 4,
    viewport = 5,
};

const PooledD3dObject = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    kind: u8,
    reserved: [3]u8,
    device_guid: abi.Guid,
    parent: ?*anyopaque,
};

const MAX_OBJECTS = 64;
var g_pool: [MAX_OBJECTS]PooledD3dObject = undefined;
var g_pool_used: [MAX_OBJECTS]bool = @splat(false);

fn kindIid(kind: ObjectKind) abi.Guid {
    return switch (kind) {
        .d3d => IID_IDirect3D,
        .device => IID_IDirect3DDevice,
        .light => IID_IDirect3DLight,
        .material => IID_IDirect3DMaterial,
        .viewport => IID_IDirect3DViewport,
        .free => abi.IID_IUnknown,
    };
}

fn objQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *PooledD3dObject = @ptrCast(@alignCast(self));
    const kind: ObjectKind = @enumFromInt(obj.kind);
    if (id.eql(abi.IID_IUnknown) or id.eql(kindIid(kind))) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn objAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *PooledD3dObject = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn objRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *PooledD3dObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.kind = @intFromEnum(ObjectKind.free);
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_pool[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(PooledD3dObject);
        if (idx < MAX_OBJECTS) g_pool_used[idx] = false;
    }
    return 0;
}

const g_vtbl = com.IUnknownVtbl{
    .QueryInterface = objQueryInterface,
    .AddRef = objAddRef,
    .Release = objRelease,
};

fn allocObject(kind: ObjectKind, parent: ?*anyopaque, guid: ?*const abi.Guid) ?*anyopaque {
    for (&g_pool_used, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            g_pool[i] = .{
                .lpVtbl = &g_vtbl,
                .ref_count = 1,
                .kind = @intFromEnum(kind),
                .reserved = .{ 0, 0, 0 },
                .device_guid = if (guid) |g| g.* else abi.IID_IUnknown,
                .parent = parent,
            };
            return @ptrCast(&g_pool[i]);
        }
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn Direct3DCreate(
    version: u32,
    lplp_d3d: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = version;
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_d3d orelse return abi.E_INVALIDARG;
    const obj = allocObject(.d3d, null, null) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

pub export fn Direct3DCreateDevice(
    rclsid: ?*const abi.Guid,
    lp_dd_surface: ?*anyopaque,
    lplp_d3d_device: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_d3d_device orelse return abi.E_INVALIDARG;
    const guid = rclsid orelse return abi.E_INVALIDARG;
    const obj = allocObject(.device, lp_dd_surface, guid) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

pub export fn Direct3DCreateLight(
    lplp_light: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_light orelse return abi.E_INVALIDARG;
    const obj = allocObject(.light, null, null) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

pub export fn Direct3DCreateMaterial(
    lplp_material: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_material orelse return abi.E_INVALIDARG;
    const obj = allocObject(.material, null, null) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

pub export fn Direct3DCreateViewport(
    lplp_viewport: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_viewport orelse return abi.E_INVALIDARG;
    const obj = allocObject(.viewport, null, null) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

test "d3dim object creation and COM refcounting" {
    var d3d: ?*anyopaque = null;
    var dev: ?*anyopaque = null;
    var light: ?*anyopaque = null;
    var mat: ?*anyopaque = null;
    var vp: ?*anyopaque = null;

    try std.testing.expectEqual(D3D_OK, Direct3DCreate(0x0600, &d3d, null));
    try std.testing.expectEqual(D3D_OK, Direct3DCreateDevice(&IID_IDirect3DDevice, null, &dev, null));
    try std.testing.expectEqual(D3D_OK, Direct3DCreateLight(&light, null));
    try std.testing.expectEqual(D3D_OK, Direct3DCreateMaterial(&mat, null));
    try std.testing.expectEqual(D3D_OK, Direct3DCreateViewport(&vp, null));

    const obj: *PooledD3dObject = @ptrCast(@alignCast(light.?));
    var qi: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, obj.lpVtbl.QueryInterface(light.?, &IID_IDirect3DLight, &qi));
    try std.testing.expectEqual(@as(u32, 2), obj.ref_count);
    try std.testing.expectEqual(@as(u32, 1), obj.lpVtbl.Release(light.?));
    try std.testing.expectEqual(@as(u32, 0), obj.lpVtbl.Release(light.?));

    _ = objRelease(d3d.?);
    _ = objRelease(dev.?);
    _ = objRelease(mat.?);
    _ = objRelease(vp.?);
}
