// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE d3dim700.dll (Direct3D 7 Immediate Mode).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const D3D_OK: i32 = 0;

pub const IID_IDirect3D7 = abi.Guid{
    .data1 = 0xF5049E77,
    .data2 = 0x4861,
    .data3 = 0x11D2,
    .data4 = .{ 0xA4, 0x07, 0x00, 0xA0, 0xC9, 0x06, 0x29, 0xA8 },
};

pub const IID_IDirect3DDevice7 = abi.Guid{
    .data1 = 0xF5049E79,
    .data2 = 0x4861,
    .data3 = 0x11D2,
    .data4 = .{ 0xA4, 0x07, 0x00, 0xA0, 0xC9, 0x06, 0x29, 0xA8 },
};

pub const IID_IDirect3DVertexBuffer7 = abi.Guid{
    .data1 = 0xF5049E7D,
    .data2 = 0x4861,
    .data3 = 0x11D2,
    .data4 = .{ 0xA4, 0x07, 0x00, 0xA0, 0xC9, 0x06, 0x29, 0xA8 },
};

pub const D3DVERTEXBUFFERDESC = extern struct {
    dw_size: u32,
    dw_caps: u32,
    dw_fvf: u32,
    dw_num_vertices: u32,
};

const D3d7Kind = enum(u8) {
    free = 0,
    d3d7 = 1,
    device7 = 2,
    vb7 = 3,
};

const D3d7Object = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    kind: u8,
    pad: [3]u8,
    guid: abi.Guid,
    vb_desc: D3DVERTEXBUFFERDESC,
};

const MAX_OBJECTS = 48;
var g_pool: [MAX_OBJECTS]D3d7Object = undefined;
var g_used: [MAX_OBJECTS]bool = @splat(false);

fn iidForKind(k: D3d7Kind) abi.Guid {
    return switch (k) {
        .d3d7 => IID_IDirect3D7,
        .device7 => IID_IDirect3DDevice7,
        .vb7 => IID_IDirect3DVertexBuffer7,
        .free => abi.IID_IUnknown,
    };
}

fn d3d7QueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *D3d7Object = @ptrCast(@alignCast(self));
    const kind: D3d7Kind = @enumFromInt(obj.kind);
    if (id.eql(abi.IID_IUnknown) or id.eql(iidForKind(kind))) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn d3d7AddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *D3d7Object = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn d3d7Release(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *D3d7Object = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.kind = 0;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_pool[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(D3d7Object);
        if (idx < MAX_OBJECTS) g_used[idx] = false;
    }
    return 0;
}

const g_vtbl = com.IUnknownVtbl{
    .QueryInterface = d3d7QueryInterface,
    .AddRef = d3d7AddRef,
    .Release = d3d7Release,
};

fn allocD3d7(kind: D3d7Kind, guid: ?*const abi.Guid, vb_desc: ?*const D3DVERTEXBUFFERDESC) ?*anyopaque {
    for (&g_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            g_pool[i] = .{
                .lpVtbl = &g_vtbl,
                .ref_count = 1,
                .kind = @intFromEnum(kind),
                .pad = .{ 0, 0, 0 },
                .guid = if (guid) |g| g.* else abi.IID_IUnknown,
                .vb_desc = if (vb_desc) |d| d.* else std.mem.zeroes(D3DVERTEXBUFFERDESC),
            };
            return @ptrCast(&g_pool[i]);
        }
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn CreateDirect3D7(
    lp_dd: ?*anyopaque,
    lplp_d3d: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = lp_dd;
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_d3d orelse return abi.E_INVALIDARG;
    const obj = allocD3d7(.d3d7, &IID_IDirect3D7, null) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

pub export fn Direct3DCreate(
    version: u32,
    lplp_d3d: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = version;
    return CreateDirect3D7(null, lplp_d3d, punk_outer);
}

pub export fn CreateDirect3DDevice7(
    rclsid: ?*const abi.Guid,
    lp_dds: ?*anyopaque,
    lplp_dev: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = lp_dds;
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_dev orelse return abi.E_INVALIDARG;
    const guid = rclsid orelse return abi.E_INVALIDARG;
    const obj = allocD3d7(.device7, guid, null) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

pub export fn Direct3DCreateDevice(
    rclsid: ?*const abi.Guid,
    lp_dds: ?*anyopaque,
    lplp_dev: ?*?*anyopaque,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    return CreateDirect3DDevice7(rclsid, lp_dds, lplp_dev, punk_outer);
}

pub export fn CreateDirect3DVertexBuffer7(
    lp_vb_desc: ?*const D3DVERTEXBUFFERDESC,
    lplp_vb: ?*?*anyopaque,
    dw_flags: u32,
    punk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = dw_flags;
    if (punk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const desc = lp_vb_desc orelse return abi.E_INVALIDARG;
    const out = lplp_vb orelse return abi.E_INVALIDARG;
    if (desc.dw_size != @sizeOf(D3DVERTEXBUFFERDESC) or desc.dw_num_vertices == 0) {
        out.* = null;
        return abi.E_INVALIDARG;
    }
    const obj = allocD3d7(.vb7, &IID_IDirect3DVertexBuffer7, desc) orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = obj;
    return D3D_OK;
}

test "d3dim700 Direct3D7, Device7, and VertexBuffer7 lifecycle" {
    var d3d7: ?*anyopaque = null;
    var dev7: ?*anyopaque = null;
    var vb7: ?*anyopaque = null;

    try std.testing.expectEqual(D3D_OK, CreateDirect3D7(null, &d3d7, null));
    try std.testing.expectEqual(D3D_OK, CreateDirect3DDevice7(&IID_IDirect3DDevice7, null, &dev7, null));

    const desc = D3DVERTEXBUFFERDESC{
        .dw_size = @sizeOf(D3DVERTEXBUFFERDESC),
        .dw_caps = 0,
        .dw_fvf = 0x0042,
        .dw_num_vertices = 128,
    };
    try std.testing.expectEqual(D3D_OK, CreateDirect3DVertexBuffer7(&desc, &vb7, 0, null));
    const vb_obj: *D3d7Object = @ptrCast(@alignCast(vb7.?));
    try std.testing.expectEqual(@as(u32, 128), vb_obj.vb_desc.dw_num_vertices);

    var qi: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, vb_obj.lpVtbl.QueryInterface(vb7.?, &IID_IDirect3DVertexBuffer7, &qi));
    try std.testing.expectEqual(@as(u32, 1), vb_obj.lpVtbl.Release(vb7.?));
    try std.testing.expectEqual(@as(u32, 0), vb_obj.lpVtbl.Release(vb7.?));

    _ = d3d7Release(d3d7.?);
    _ = d3d7Release(dev7.?);
}
