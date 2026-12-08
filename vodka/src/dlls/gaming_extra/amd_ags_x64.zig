// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE amd_ags_x64.dll (x86_64, i386, aarch64).
// From-scratch AMD GPU Services (AGS 6.2.0) implementation reporting an
// AMD Radeon RX 7900 XT (RDNA3, vendor 0x1002) hardware profile.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn agsGetVersionNumber() callconv(win_cc) i32 {
    return core.AGS_PACKED_VERSION;
}

pub export fn agsInit(out_ctx: ?*?*core.AGSContext, cfg: ?*const anyopaque, out_gpu_info: ?*core.AGSGPUInfo) callconv(win_cc) i32 {
    return core.agsInitializeImpl(core.AGS_PACKED_VERSION, cfg, out_ctx, out_gpu_info);
}

pub export fn agsInitialize(ags_version: i32, cfg: ?*const anyopaque, out_ctx: ?*?*core.AGSContext, out_gpu_info: ?*core.AGSGPUInfo) callconv(win_cc) i32 {
    return core.agsInitializeImpl(ags_version, cfg, out_ctx, out_gpu_info);
}

pub export fn agsDeInit(ctx: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.agsDeInitializeImpl(ctx);
}

pub export fn agsDeInitialize(ctx: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.agsDeInitializeImpl(ctx);
}

pub export fn agsCheckDriverVersion(driver_ver: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    if (driver_ver == null) return core.AGS_SOFTWAREVERSIONCHECK_UNDEFINED;
    return core.AGS_SOFTWAREVERSIONCHECK_OK;
}

pub export fn agsGetDriverVersionInfo(ctx: ?*core.AGSContext, out_info: ?*core.AGSDriverVersionInfo) callconv(win_cc) i32 {
    if (ctx == null or out_info == null) return core.AGS_INVALID_ARGS;
    const info = out_info.?;
    info.* = .{};
    const dv = core.AGS_DRIVER_VER_Z;
    @memcpy(info.strDriverVersion[0..dv.len], dv);
    info.strDriverVersion[dv.len] = 0;
    const sw = core.AGS_RADEON_SW_VER_Z;
    @memcpy(info.strRadeonSoftwareVersion[0..sw.len], sw);
    info.strRadeonSoftwareVersion[sw.len] = 0;
    return core.AGS_SUCCESS;
}

pub export fn agsGetGPUInfo(ctx: ?*core.AGSContext, out_info: ?*core.AGSGPUInfo) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    const info = out_info orelse return core.AGS_INVALID_ARGS;
    core.agsFillGpuInfo(c, info);
    return core.AGS_SUCCESS;
}

pub export fn agsGetTotalGPUCount(ctx: ?*core.AGSContext, out_count: ?*i32) callconv(win_cc) i32 {
    if (ctx == null or out_count == null) return core.AGS_INVALID_ARGS;
    out_count.?.* = 1;
    return core.AGS_SUCCESS;
}

pub export fn agsGetCrossfireGPUCount(ctx: ?*core.AGSContext, out_count: ?*i32) callconv(win_cc) i32 {
    if (ctx == null or out_count == null) return core.AGS_INVALID_ARGS;
    out_count.?.* = 1;
    return core.AGS_SUCCESS;
}

pub export fn agsGetGPUMemorySize(ctx: ?*core.AGSContext, gpu_idx: i32, out_bytes: ?*u64) callconv(win_cc) i32 {
    if (ctx == null or out_bytes == null or gpu_idx != 0) return core.AGS_INVALID_ARGS;
    out_bytes.?.* = core.AMD_RDNA3_VRAM_BYTES;
    return core.AGS_SUCCESS;
}

pub export fn agsGetEyefinityConfigInfo(
    ctx: ?*core.AGSContext,
    _: i32,
    out_info: ?*core.AGSEyefinityConfigInfo,
    _: ?*i32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (ctx == null or out_info == null) return core.AGS_INVALID_ARGS;
    out_info.?.* = .{};
    return core.AGS_SUCCESS;
}

pub export fn agsSetDisplayMode(ctx: ?*core.AGSContext, dev_idx: i32, disp_idx: i32, settings: ?*const anyopaque) callconv(win_cc) i32 {
    if (ctx == null or settings == null or dev_idx != 0 or disp_idx != 0) return core.AGS_INVALID_ARGS;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensions_SetCrossfireMode(ctx: ?*core.AGSContext, mode: i32) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.crossfire_mode = mode;
    return core.AGS_SUCCESS;
}

// DX11 Driver Extensions
pub export fn agsDriverExtensions_Init(ctx: ?*core.AGSContext, _: ?*anyopaque, out_supported: ?*u32) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.dx11_extensions_active = true;
    if (out_supported) |p| p.* = 0x0000_07FF;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_Init(ctx: ?*core.AGSContext, _: ?*anyopaque, _: u32, out_supported: ?*u32) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.dx11_extensions_active = true;
    if (out_supported) |p| p.* = 0x0000_07FF;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensions_DeInit(ctx: ?*core.AGSContext) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.dx11_extensions_active = false;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_DeInit(ctx: ?*core.AGSContext) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.dx11_extensions_active = false;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_CreateDevice(
    ctx: ?*core.AGSContext,
    dx_params: ?*const anyopaque,
    ext_params: ?*const anyopaque,
    out_params: ?*core.AGSDX11ReturnedParams,
) callconv(win_cc) i32 {
    return core.agsCreateDx11DeviceImpl(ctx, dx_params, ext_params, out_params);
}

pub export fn agsDriverExtensionsDX11_CreateFromDevice(
    ctx: ?*core.AGSContext,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    out_params: ?*core.AGSDX11ReturnedParams,
) callconv(win_cc) i32 {
    return core.agsCreateDx11DeviceImpl(ctx, null, null, out_params);
}

pub export fn agsDriverExtensionsDX11_DestroyDevice(
    ctx: ?*core.AGSContext,
    dev: ?*anyopaque,
    dev_refs: ?*u32,
    imm_ctx: ?*anyopaque,
    ctx_refs: ?*u32,
) callconv(win_cc) i32 {
    if (ctx) |c| c.dx11_extensions_active = false;
    if (dev) |d| {
        const r = core.comRelease(d);
        if (dev_refs) |p| p.* = r;
    }
    if (imm_ctx) |ic| {
        const r = core.comRelease(ic);
        if (ctx_refs) |p| p.* = r;
    }
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_Destroy(ctx: ?*core.AGSContext, _: ?*anyopaque, out_refs: ?*u32) callconv(win_cc) i32 {
    if (ctx) |c| c.dx11_extensions_active = false;
    if (out_refs) |p| p.* = 0;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensions_BeginUAVOverlap(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.uav_overlap_depth += 1;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_BeginUAVOverlap(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.uav_overlap_depth += 1;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensions_EndUAVOverlap(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    if (c.uav_overlap_depth > 0) c.uav_overlap_depth -= 1;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_EndUAVOverlap(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    if (c.uav_overlap_depth > 0) c.uav_overlap_depth -= 1;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensions_SetDepthBounds(ctx: ?*core.AGSContext, _: ?*anyopaque, _: i32, _: f32, _: f32) callconv(win_cc) i32 {
    if (ctx == null) return core.AGS_INVALID_ARGS;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_SetDepthBounds(ctx: ?*core.AGSContext, _: ?*anyopaque, _: i32, _: f32, _: f32) callconv(win_cc) i32 {
    if (ctx == null) return core.AGS_INVALID_ARGS;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_SetDiskShaderCacheEnabled(ctx: ?*core.AGSContext, enable: i32) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.disk_shader_cache_enabled = if (enable != 0) 1 else 0;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_SetMaxAsyncCompileThreadCount(ctx: ?*core.AGSContext, num_threads: u32) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.max_async_compile_threads = num_threads;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_NumPendingAsyncCompileJobs(ctx: ?*core.AGSContext, out_jobs: ?*u32) callconv(win_cc) i32 {
    if (ctx == null or out_jobs == null) return core.AGS_INVALID_ARGS;
    out_jobs.?.* = 0;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_GetMaxClipRects(ctx: ?*core.AGSContext, out_max: ?*u32) callconv(win_cc) i32 {
    if (ctx == null or out_max == null) return core.AGS_INVALID_ARGS;
    out_max.?.* = 4;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX11_SetClipRects(ctx: ?*core.AGSContext, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensions_IASetPrimitiveTopology(ctx: ?*core.AGSContext, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensionsDX11_IASetPrimitiveTopology(ctx: ?*core.AGSContext, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensions_MultiDrawInstancedIndirect(ctx: ?*core.AGSContext, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensionsDX11_MultiDrawInstancedIndirect(ctx: ?*core.AGSContext, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensionsDX11_MultiDrawInstancedIndirectCountIndirect(ctx: ?*core.AGSContext, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensions_MultiDrawIndexedInstancedIndirect(ctx: ?*core.AGSContext, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensionsDX11_MultiDrawIndexedInstancedIndirect(ctx: ?*core.AGSContext, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensionsDX11_MultiDrawIndexedInstancedIndirectCountIndirect(ctx: ?*core.AGSContext, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

pub export fn agsDriverExtensions_CreateBuffer(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensionsDX11_CreateBuffer(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensions_CreateTexture1D(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensionsDX11_CreateTexture1D(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensions_CreateTexture2D(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensionsDX11_CreateTexture2D(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensions_CreateTexture3D(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensionsDX11_CreateTexture3D(_: ?*core.AGSContext) callconv(win_cc) i32 {
    return core.AGS_EXTENSION_NOT_SUPPORTED;
}
pub export fn agsDriverExtensions_NotifyResourceBeginAllAccess(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}
pub export fn agsDriverExtensionsDX11_NotifyResourceBeginAllAccess(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}
pub export fn agsDriverExtensions_NotifyResourceEndAllAccess(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}
pub export fn agsDriverExtensionsDX11_NotifyResourceEndAllAccess(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}
pub export fn agsDriverExtensions_NotifyResourceEndWrites(ctx: ?*core.AGSContext, _: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}
pub export fn agsDriverExtensionsDX11_NotifyResourceEndWrites(ctx: ?*core.AGSContext, _: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}
pub export fn agsDriverExtensionsDX11_SetViewBroadcastMasks(ctx: ?*core.AGSContext, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}
pub export fn agsDriverExtensionsDX11_WriteBreadcrumb(ctx: ?*core.AGSContext, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

// DX12 Driver Extensions
pub export fn agsDriverExtensionsDX12_Init(ctx: ?*core.AGSContext, _: ?*anyopaque, out_supported: ?*u32) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.dx12_extensions_active = true;
    if (out_supported) |p| p.* = 0x0000_0FFF;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX12_DeInit(ctx: ?*core.AGSContext) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.dx12_extensions_active = false;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX12_CreateDevice(
    ctx: ?*core.AGSContext,
    dx_params: ?*const anyopaque,
    ext_params: ?*const anyopaque,
    out_params: ?*core.AGSDX12ReturnedParams,
) callconv(win_cc) i32 {
    return core.agsCreateDx12DeviceImpl(ctx, dx_params, ext_params, out_params);
}

pub export fn agsDriverExtensionsDX12_CreateFromDevice(
    ctx: ?*core.AGSContext,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    out_params: ?*core.AGSDX12ReturnedParams,
) callconv(win_cc) i32 {
    return core.agsCreateDx12DeviceImpl(ctx, null, null, out_params);
}

pub export fn agsDriverExtensionsDX12_DestroyDevice(ctx: ?*core.AGSContext, dev: ?*anyopaque, out_refs: ?*u32) callconv(win_cc) i32 {
    if (ctx) |c| c.dx12_extensions_active = false;
    if (dev) |d| {
        const r = core.comRelease(d);
        if (out_refs) |p| p.* = r;
    }
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX12_Destroy(ctx: ?*core.AGSContext, _: ?*anyopaque, out_refs: ?*u32) callconv(win_cc) i32 {
    if (ctx) |c| c.dx12_extensions_active = false;
    if (out_refs) |p| p.* = 0;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX12_PushMarker(ctx: ?*core.AGSContext, _: ?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    c.marker_depth += 1;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX12_PopMarker(ctx: ?*core.AGSContext, _: ?*anyopaque) callconv(win_cc) i32 {
    const c = ctx orelse return core.AGS_INVALID_ARGS;
    if (c.marker_depth > 0) c.marker_depth -= 1;
    return core.AGS_SUCCESS;
}

pub export fn agsDriverExtensionsDX12_SetMarker(ctx: ?*core.AGSContext, _: ?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return if (ctx != null) core.AGS_SUCCESS else core.AGS_INVALID_ARGS;
}

test "amd_ags_x64 init, GPU profile, DX11 and DX12 device creation" {
    try std.testing.expectEqual(core.AGS_PACKED_VERSION, agsGetVersionNumber());

    var ctx: ?*core.AGSContext = null;
    var gpu_info: core.AGSGPUInfo = .{};
    try std.testing.expectEqual(core.AGS_SUCCESS, agsInit(&ctx, null, &gpu_info));
    try std.testing.expect(ctx != null);
    try std.testing.expectEqual(@as(i32, 1), gpu_info.numDevices);
    try std.testing.expectEqual(@as(i32, 0x1002), gpu_info.devices.?[0].vendorId);

    var mem_bytes: u64 = 0;
    try std.testing.expectEqual(core.AGS_SUCCESS, agsGetGPUMemorySize(ctx, 0, &mem_bytes));
    try std.testing.expectEqual(core.AMD_RDNA3_VRAM_BYTES, mem_bytes);

    var dx11_ret: core.AGSDX11ReturnedParams = .{};
    try std.testing.expectEqual(core.AGS_SUCCESS, agsDriverExtensionsDX11_CreateDevice(ctx, null, null, &dx11_ret));
    try std.testing.expect(dx11_ret.pDevice != null);
    try std.testing.expectEqual(core.AGS_SUCCESS, agsDriverExtensionsDX11_DestroyDevice(ctx, dx11_ret.pDevice, null, dx11_ret.pImmediateContext, null));

    var dx12_ret: core.AGSDX12ReturnedParams = .{};
    try std.testing.expectEqual(core.AGS_SUCCESS, agsDriverExtensionsDX12_CreateDevice(ctx, null, null, &dx12_ret));
    try std.testing.expect(dx12_ret.pDevice != null);
    try std.testing.expectEqual(core.AGS_SUCCESS, agsDriverExtensionsDX12_PushMarker(ctx, null, "Frame"));
    try std.testing.expectEqual(core.AGS_SUCCESS, agsDriverExtensionsDX12_PopMarker(ctx, null));
    try std.testing.expectEqual(core.AGS_SUCCESS, agsDriverExtensionsDX12_DestroyDevice(ctx, dx12_ret.pDevice, null));

    try std.testing.expectEqual(core.AGS_SUCCESS, agsDeInit(ctx));
}
