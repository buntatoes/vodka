// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3d12.dll (x86_64, i386, aarch64).
// Exposes D3D12CreateDevice, D3D12GetDebugInterface, D3D12SerializeRootSignature,
// D3D12SerializeVersionedRootSignature, D3D12CreateRootSignatureDeserializer,
// D3D12CreateVersionedRootSignatureDeserializer, D3D12GetInterface, and
// D3D12EnableExperimentalFeatures backed by gfx/gfx_core.zig and gfx/dxbc_compiler.zig.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx/gfx_core.zig");
const dxbc = @import("gfx/dxbc_compiler.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

// ID3D12Debug1 COM vtable
pub const ID3D12Debug1Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    EnableDebugLayer: *const fn (*anyopaque) callconv(win_cc) void,
    SetEnableGPUBasedValidation: *const fn (*anyopaque, i32) callconv(win_cc) void,
    SetEnableSynchronizedCommandQueueValidation: *const fn (*anyopaque, i32) callconv(win_cc) void,
};

fn dbgEnable(self: *anyopaque) callconv(win_cc) void {
    gfx.headerFromPtr(self).flags |= 1;
}
fn dbgGpuVal(self: *anyopaque, en: i32) callconv(win_cc) void {
    if (en != 0) gfx.headerFromPtr(self).flags |= 2 else gfx.headerFromPtr(self).flags &= ~@as(u32, 2);
}
fn dbgSyncVal(self: *anyopaque, en: i32) callconv(win_cc) void {
    if (en != 0) gfx.headerFromPtr(self).flags |= 4 else gfx.headerFromPtr(self).flags &= ~@as(u32, 4);
}

const g_d3d12_debug_vtbl = ID3D12Debug1Vtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .EnableDebugLayer = dbgEnable,
    .SetEnableGPUBasedValidation = dbgGpuVal,
    .SetEnableSynchronizedCommandQueueValidation = dbgSyncVal,
};

// ID3D12RootSignatureDeserializer / Versioned deserializer COM vtable
pub const D3D12RootSignatureDesc = extern struct {
    NumParameters: u32,
    pParameters: ?*const anyopaque,
    NumStaticSamplers: u32,
    pStaticSamplers: ?*const anyopaque,
    Flags: u32,
};

pub const D3D12VersionedRootSignatureDesc = extern struct {
    Version: u32,
    Desc_1_0: D3D12RootSignatureDesc,
};

var g_empty_rs_desc = D3D12VersionedRootSignatureDesc{
    .Version = 1,
    .Desc_1_0 = .{ .NumParameters = 0, .pParameters = null, .NumStaticSamplers = 0, .pStaticSamplers = null, .Flags = 0 },
};

pub const ID3D12RootSigDeserializerVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetRootSignatureDesc: *const fn (*anyopaque) callconv(win_cc) *const D3D12RootSignatureDesc,
    GetRootSignatureDescAtVersion: *const fn (*anyopaque, u32, *?*const D3D12VersionedRootSignatureDesc) callconv(win_cc) i32,
    GetUnconvertedRootSignatureDesc: *const fn (*anyopaque) callconv(win_cc) *const D3D12VersionedRootSignatureDesc,
};

fn rsGetDesc(_: *anyopaque) callconv(win_cc) *const D3D12RootSignatureDesc {
    return &g_empty_rs_desc.Desc_1_0;
}
fn rsGetDescAtVer(_: *anyopaque, _: u32, out: *?*const D3D12VersionedRootSignatureDesc) callconv(win_cc) i32 {
    out.* = &g_empty_rs_desc;
    return gfx.S_OK;
}
fn rsGetUnconverted(_: *anyopaque) callconv(win_cc) *const D3D12VersionedRootSignatureDesc {
    return &g_empty_rs_desc;
}

const g_rs_deser_vtbl = ID3D12RootSigDeserializerVtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .GetRootSignatureDesc = rsGetDesc,
    .GetRootSignatureDescAtVersion = rsGetDescAtVer,
    .GetUnconvertedRootSignatureDesc = rsGetUnconverted,
};

fn serializeRootSigBlob(version: u32, num_params: u32, num_samplers: u32, flags: u32, pp_blob: ?*?*anyopaque) i32 {
    const out = pp_blob orelse return gfx.E_INVALIDARG;
    var rts0: [24]u8 = undefined;
    std.mem.writeInt(u32, rts0[0..4], if (version != 0) version else 1, .little);
    std.mem.writeInt(u32, rts0[4..8], num_params, .little);
    std.mem.writeInt(u32, rts0[8..12], 24, .little);
    std.mem.writeInt(u32, rts0[12..16], num_samplers, .little);
    std.mem.writeInt(u32, rts0[16..20], 24, .little);
    std.mem.writeInt(u32, rts0[20..24], flags, .little);

    const chunks = [_]dxbc.DxbcChunkRef{
        .{ .fourcc = dxbc.fourcc('R', 'T', 'S', '0'), .data = &rts0 },
    };
    var container: [256]u8 = undefined;
    const total = dxbc.buildDxbcContainer(&chunks, &container) orelse return gfx.E_OUTOFMEMORY;
    const blob = dxbc.createBlobFromSlice(container[0..total]) orelse return gfx.E_OUTOFMEMORY;
    out.* = blob;
    return gfx.S_OK;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn D3D12CreateDevice(
    _: ?*anyopaque,
    min_feature_level: u32,
    _: ?*const anyopaque,
    pp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const dev = gfx.createD3D12DeviceObject(min_feature_level) orelse return gfx.E_OUTOFMEMORY;
    if (pp_dev) |d| {
        d.* = dev;
    } else {
        _ = gfx.comRelease(dev);
    }
    return gfx.S_OK;
}

pub export fn D3D12GetDebugInterface(_: ?*const anyopaque, pp_dbg: ?*?*anyopaque) callconv(win_cc) i32 {
    const dbg = gfx.allocComObject(.d3d12_device, &g_d3d12_debug_vtbl) orelse return gfx.E_OUTOFMEMORY;
    if (pp_dbg) |d| {
        d.* = dbg;
    } else {
        _ = gfx.comRelease(dbg);
    }
    return gfx.S_OK;
}

pub export fn D3D12SerializeRootSignature(
    p_desc: ?*const D3D12RootSignatureDesc,
    version: u32,
    pp_blob: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (pp_err) |e| e.* = null;
    const np = if (p_desc) |d| d.NumParameters else 0;
    const ns = if (p_desc) |d| d.NumStaticSamplers else 0;
    const fl = if (p_desc) |d| d.Flags else 0;
    return serializeRootSigBlob(version, np, ns, fl, pp_blob);
}

pub export fn D3D12SerializeVersionedRootSignature(
    p_desc: ?*const D3D12VersionedRootSignatureDesc,
    pp_blob: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (pp_err) |e| e.* = null;
    const ver = if (p_desc) |d| d.Version else 1;
    const np = if (p_desc) |d| d.Desc_1_0.NumParameters else 0;
    const ns = if (p_desc) |d| d.Desc_1_0.NumStaticSamplers else 0;
    const fl = if (p_desc) |d| d.Desc_1_0.Flags else 0;
    return serializeRootSigBlob(ver, np, ns, fl, pp_blob);
}

pub export fn D3D12CreateRootSignatureDeserializer(
    src_data: ?*const anyopaque,
    src_len: usize,
    _: ?*const anyopaque,
    pp_deser: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (src_data == null or src_len == 0) return gfx.E_INVALIDARG;
    const out = pp_deser orelse return gfx.E_INVALIDARG;
    const obj = gfx.allocComObject(.d3d12_root_signature, &g_rs_deser_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn D3D12CreateVersionedRootSignatureDeserializer(
    src_data: ?*const anyopaque,
    src_len: usize,
    riid: ?*const anyopaque,
    pp_deser: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return D3D12CreateRootSignatureDeserializer(src_data, src_len, riid, pp_deser);
}

pub export fn D3D12GetInterface(_: ?*const anyopaque, _: ?*const anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return D3D12GetDebugInterface(null, ppv);
}

pub export fn D3D12EnableExperimentalFeatures(_: u32, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const u32) callconv(win_cc) i32 {
    return gfx.S_OK;
}

test "Vodka PE d3d12 D3D12CreateDevice" {
    var dev: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), D3D12CreateDevice(null, 0xC000, null, &dev));
    try std.testing.expect(dev != null);
    defer _ = gfx.comRelease(dev.?);

    const dvtbl: *const gfx.ID3D12DeviceVtbl = @ptrCast(@alignCast(gfx.headerFromPtr(dev.?).lpVtbl));
    var q_desc = gfx.D3D12CommandQueueDesc{ .Type = 0, .Priority = 0, .Flags = 0, .NodeMask = 0 };
    var queue: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, dvtbl.CreateCommandQueue(dev.?, &q_desc, null, &queue));
    defer _ = gfx.comRelease(queue.?);

    var rs_blob: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, D3D12SerializeRootSignature(null, 1, &rs_blob, null));
    defer _ = dxbc.g_blob_vtbl.Release(rs_blob.?);
    const bytes = dxbc.blobSlice(rs_blob.?);
    try std.testing.expect(dxbc.dxbcVerifyHash(bytes));

    var deser: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, D3D12CreateVersionedRootSignatureDeserializer(bytes.ptr, bytes.len, null, &deser));
    defer _ = gfx.comRelease(deser.?);
}
