// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3d10.dll (x86_64, i386, aarch64).
// From-scratch Direct3D 10 device, swapchain, shader compilation, reflection, and stateblock APIs.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");
const dxbc = @import("dxbc_compiler.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn D3D10CreateDevice(
    _: ?*anyopaque,
    _: u32,
    _: usize,
    flags: u32,
    _: u32,
    pp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const dev = gfx.createD3D10DeviceObject(flags, gfx.D3D_FEATURE_LEVEL_10_0) orelse return gfx.E_OUTOFMEMORY;
    if (pp_dev) |d| {
        d.* = dev;
    } else {
        _ = gfx.comRelease(dev);
    }
    return gfx.S_OK;
}

pub export fn D3D10CreateDeviceAndSwapChain(
    adp: ?*anyopaque,
    drv: u32,
    sw: usize,
    flags: u32,
    sdk: u32,
    p_sc_desc: ?*const gfx.DxgiSwapChainDesc,
    pp_sc: ?*?*anyopaque,
    pp_dev: ?*?*anyopaque,
) callconv(win_cc) i32 {
    var dev_ptr: ?*anyopaque = null;
    const hr = D3D10CreateDevice(adp, drv, sw, flags, sdk, &dev_ptr);
    if (hr != gfx.S_OK) return hr;
    if (pp_sc) |s| {
        const w = if (p_sc_desc) |d| d.BufferDesc.Width else 1280;
        const h = if (p_sc_desc) |d| d.BufferDesc.Height else 720;
        const fmt = if (p_sc_desc) |d| d.BufferDesc.Format else gfx.DXGI_FORMAT_R8G8B8A8_UNORM;
        const cnt = if (p_sc_desc) |d| d.BufferCount else 2;
        const hwnd = if (p_sc_desc) |d| d.OutputWindow else 0;
        s.* = gfx.createSwapChainObject(dev_ptr, w, h, fmt, cnt, hwnd) orelse return gfx.E_OUTOFMEMORY;
    }
    if (pp_dev) |d| {
        d.* = dev_ptr;
    } else if (dev_ptr) |d| {
        _ = gfx.comRelease(d);
    }
    return gfx.S_OK;
}

pub export fn D3D10CreateBlob(num_bytes: usize, pp_blob: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dCreateBlob(num_bytes, pp_blob);
}

pub export fn D3D10CompileShader(
    src_data: ?*const anyopaque,
    src_len: usize,
    file_name: ?[*:0]const u8,
    defines: ?*const anyopaque,
    include: ?*anyopaque,
    func_name: ?[*:0]const u8,
    profile: ?[*:0]const u8,
    flags: u32,
    pp_shader: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dCompile(src_data, src_len, file_name, defines, include, func_name, profile, flags, 0, pp_shader, pp_err);
}

pub export fn D3D10PreprocessShader(
    src_data: ?*const anyopaque,
    src_len: usize,
    file_name: ?[*:0]const u8,
    defines: ?*const anyopaque,
    include: ?*anyopaque,
    pp_text: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dPreprocess(src_data, src_len, file_name, defines, include, pp_text, pp_err);
}

pub export fn D3D10ReflectShader(
    bytecode: ?*const anyopaque,
    len: usize,
    pp_refl: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dReflect(bytecode, len, null, pp_refl);
}

pub export fn D3D10DisassembleShader(
    bytecode: ?*const anyopaque,
    len: usize,
    _: i32,
    comments: ?[*:0]const u8,
    pp_disasm: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dDisassemble(bytecode, len, 0, comments, pp_disasm);
}

pub export fn D3D10CreateStateBlock(dev: ?*anyopaque, _: ?*const anyopaque, pp_sb: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_sb orelse return gfx.E_INVALIDARG;
    const sb = gfx.allocComObject(.d3d11_state, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    sb.extra_ptr = dev;
    out.* = sb;
    return gfx.S_OK;
}

pub export fn D3D10CreateEffectFromMemory(
    data: ?*const anyopaque,
    data_len: usize,
    _: u32,
    dev: ?*anyopaque,
    _: ?*anyopaque,
    pp_effect: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (data == null or data_len == 0) return gfx.E_INVALIDARG;
    const out = pp_effect orelse return gfx.E_INVALIDARG;
    const fx = gfx.allocComObject(.d3d11_state, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    fx.width = @intCast(@min(data_len, std.math.maxInt(u32)));
    fx.extra_ptr = dev;
    out.* = fx;
    return gfx.S_OK;
}

pub export fn D3D10GetInputSignatureBlob(bytecode: ?*const anyopaque, len: usize, pp_blob: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(bytecode, len, dxbc.D3D_BLOB_INPUT_SIGNATURE_BLOB, 0, pp_blob);
}

pub export fn D3D10GetOutputSignatureBlob(bytecode: ?*const anyopaque, len: usize, pp_blob: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(bytecode, len, dxbc.D3D_BLOB_OUTPUT_SIGNATURE_BLOB, 0, pp_blob);
}

pub export fn D3D10GetVersion() callconv(win_cc) u32 {
    return 0x000A0000;
}

pub export fn D3D10RegisterLayers(_: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return gfx.S_OK;
}

test "Vodka PE d3d10 device, swapchain, and shader compile" {
    var dev: ?*anyopaque = null;
    var sc: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, D3D10CreateDeviceAndSwapChain(null, 0, 0, 0, 29, null, &sc, &dev));
    defer _ = gfx.comRelease(sc.?);
    defer _ = gfx.comRelease(dev.?);

    const vtbl: *const gfx.ID3D10Device1Vtbl = @ptrCast(@alignCast(gfx.headerFromPtr(dev.?).lpVtbl));
    try std.testing.expectEqual(gfx.D3D_FEATURE_LEVEL_10_0, vtbl.GetFeatureLevel(dev.?));

    const src = "float4 main(float4 p : POSITION) : SV_POSITION { return p; }";
    var blob: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, D3D10CompileShader(src.ptr, src.len, "t.hlsl", null, null, "main", "vs_4_0", 0, &blob, null));
    defer _ = dxbc.g_blob_vtbl.Release(blob.?);
    try std.testing.expect(dxbc.dxbcVerifyHash(dxbc.blobSlice(blob.?)));
}
