// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE atiadlxx.dll (x86_64, i386, aarch64).
// From-scratch AMD Display Library (ADL & ADL2) reporting an active
// AMD Radeon RX 7900 XT (RDNA3, vendor 0x1002) adapter.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

// ============================================================================
// ADL1 API (cdecl)
// ============================================================================

pub export fn ADL_Main_Control_Create(malloc_cb: ?core.AdlMallocFn, enum_connected: i32) callconv(.c) i32 {
    return core.adlMainControlCreate(malloc_cb, enum_connected);
}

pub export fn ADL_Main_Control_Destroy() callconv(.c) i32 {
    return core.adlMainControlDestroy();
}

pub export fn ADL_Adapter_NumberOfAdapters_Get(out_num: ?*i32) callconv(.c) i32 {
    const p = out_num orelse return core.ADL_ERR_NULL_POINTER;
    p.* = 1;
    return core.ADL_OK;
}

pub export fn ADL_Adapter_AdapterInfo_Get(out_info: ?*core.ADLAdapterInfo, input_size: i32) callconv(.c) i32 {
    const p = out_info orelse return core.ADL_ERR_NULL_POINTER;
    if (input_size < @sizeOf(core.ADLAdapterInfo)) return core.ADL_ERR_INVALID_PARAM_SIZE;
    core.adlFillAdapterInfo(p);
    return core.ADL_OK;
}

pub export fn ADL_Adapter_Active_Get(adapter_idx: i32, out_status: ?*i32) callconv(.c) i32 {
    const p = out_status orelse return core.ADL_ERR_NULL_POINTER;
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    p.* = 1;
    return core.ADL_OK;
}

pub export fn ADL_Adapter_ASICFamilyType_Get(adapter_idx: i32, out_type: ?*i32, out_valids: ?*i32) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_type) |p| p.* = 1; // ADL_ASIC_DISCRETE
    if (out_valids) |p| p.* = 1;
    return core.ADL_OK;
}

pub export fn ADL_Adapter_Crossfire_Caps(adapter_idx: i32, out_pref: ?*i32, out_num: ?*i32, out_combos: ?*?*anyopaque) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_pref) |p| p.* = 0;
    if (out_num) |p| p.* = 0;
    if (out_combos) |p| p.* = null;
    return core.ADL_OK;
}

pub export fn ADL_Adapter_Crossfire_Get(adapter_idx: i32, _: ?*const anyopaque, out_info: ?*core.ADLCrossfireInfo) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_info) |p| p.* = .{};
    return core.ADL_OK;
}

pub export fn ADL_Adapter_MemoryInfo_Get(adapter_idx: i32, out_mem: ?*core.ADLMemoryInfo) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    const p = out_mem orelse return core.ADL_ERR_NULL_POINTER;
    core.adlFillMemoryInfo(p);
    return core.ADL_OK;
}

pub export fn ADL_Adapter_ObservedClockInfo_Get(adapter_idx: i32, out_core: ?*i32, out_mem: ?*i32) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_core) |p| p.* = 2400;
    if (out_mem) |p| p.* = 2500;
    return core.ADL_OK;
}

pub export fn ADL_Display_DisplayInfo_Get(adapter_idx: i32, out_num: ?*i32, out_info: ?*?*core.ADLDisplayInfo, _: i32) callconv(.c) i32 {
    if (adapter_idx != 0 and adapter_idx != -1) return core.ADL_ERR_INVALID_ADL_IDX;
    const num = out_num orelse return core.ADL_ERR_NULL_POINTER;
    const info_pp = out_info orelse return core.ADL_ERR_NULL_POINTER;
    num.* = 1;
    if (core.adlGetMalloc(null)) |alloc| {
        if (alloc(@sizeOf(core.ADLDisplayInfo))) |raw| {
            const d: *core.ADLDisplayInfo = @ptrCast(@alignCast(raw));
            core.adlFillDisplayInfo(d);
            info_pp.* = d;
            return core.ADL_OK;
        }
    }
    info_pp.* = null;
    return core.ADL_OK;
}

pub export fn ADL_Display_DisplayMapConfig_Get(
    adapter_idx: i32,
    out_num_maps: ?*i32,
    out_maps: ?*?*anyopaque,
    out_num_targets: ?*i32,
    out_targets: ?*?*anyopaque,
    _: i32,
) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_num_maps) |p| p.* = 0;
    if (out_maps) |p| p.* = null;
    if (out_num_targets) |p| p.* = 0;
    if (out_targets) |p| p.* = null;
    return core.ADL_OK;
}

pub export fn ADL_Display_MVPUStatus_Get(adapter_idx: i32, out_status: ?*i32) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_status) |p| p.* = 0;
    return core.ADL_OK;
}

pub export fn ADL_Display_ODClockInfo_Get(adapter_idx: i32, out_clk: ?*core.ADLODClockInfo) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    const p = out_clk orelse return core.ADL_ERR_NULL_POINTER;
    p.* = .{};
    return core.ADL_OK;
}

pub export fn ADL_Graphics_Platform_Get(out_platform: ?*i32) callconv(.c) i32 {
    const p = out_platform orelse return core.ADL_ERR_NULL_POINTER;
    p.* = 0; // GRAPHICS_PLATFORM_DESKTOP
    return core.ADL_OK;
}

pub export fn ADL_Graphics_Versions_Get(out_ver: ?*core.ADLVersionsInfo) callconv(.c) i32 {
    const p = out_ver orelse return core.ADL_ERR_NULL_POINTER;
    core.adlFillVersionsInfo(p);
    return core.ADL_OK;
}

// ============================================================================
// ADL2 API (cdecl)
// ============================================================================

pub export fn ADL2_Main_Control_Create(malloc_cb: ?core.AdlMallocFn, enum_connected: i32, out_ctx: ?*?*anyopaque) callconv(.c) i32 {
    const p = out_ctx orelse return core.ADL_ERR_NULL_POINTER;
    return core.adlCreateContext(malloc_cb, enum_connected, p);
}

pub export fn ADL2_Main_Control_Destroy(ctx: ?*anyopaque) callconv(.c) i32 {
    return core.adlDestroyContext(ctx);
}

pub export fn ADL2_Adapter_NumberOfAdapters_Get(_: ?*anyopaque, out_num: ?*i32) callconv(.c) i32 {
    return ADL_Adapter_NumberOfAdapters_Get(out_num);
}

pub export fn ADL2_Adapter_AdapterInfo_Get(_: ?*anyopaque, out_info: ?*core.ADLAdapterInfo, input_size: i32) callconv(.c) i32 {
    return ADL_Adapter_AdapterInfo_Get(out_info, input_size);
}

pub export fn ADL2_Adapter_AdapterInfoX2_Get(ctx: ?*anyopaque, out_info: ?*?*core.ADLAdapterInfo) callconv(.c) i32 {
    const pp = out_info orelse return core.ADL_ERR_NULL_POINTER;
    const alloc = core.adlGetMalloc(ctx) orelse return core.ADL_ERR_NOT_INIT;
    const raw = alloc(@sizeOf(core.ADLAdapterInfo)) orelse return core.ADL_ERR;
    const info: *core.ADLAdapterInfo = @ptrCast(@alignCast(raw));
    core.adlFillAdapterInfo(info);
    pp.* = info;
    return core.ADL_OK;
}

pub export fn ADL2_Adapter_Active_Get(_: ?*anyopaque, adapter_idx: i32, out_status: ?*i32) callconv(.c) i32 {
    return ADL_Adapter_Active_Get(adapter_idx, out_status);
}

pub export fn ADL2_Adapter_ASICFamilyType_Get(_: ?*anyopaque, adapter_idx: i32, out_type: ?*i32, out_valids: ?*i32) callconv(.c) i32 {
    return ADL_Adapter_ASICFamilyType_Get(adapter_idx, out_type, out_valids);
}

pub export fn ADL2_Adapter_Crossfire_Caps(_: ?*anyopaque, adapter_idx: i32, out_pref: ?*i32, out_num: ?*i32, out_combos: ?*?*anyopaque) callconv(.c) i32 {
    return ADL_Adapter_Crossfire_Caps(adapter_idx, out_pref, out_num, out_combos);
}

pub export fn ADL2_Adapter_Graphic_Core_Info_Get(_: ?*anyopaque, adapter_idx: i32, out_core: ?*core.ADLGraphicCoreInfo) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    const p = out_core orelse return core.ADL_ERR_NULL_POINTER;
    p.* = .{};
    return core.ADL_OK;
}

pub export fn ADL2_Adapter_MemoryInfo_Get(_: ?*anyopaque, adapter_idx: i32, out_mem: ?*core.ADLMemoryInfo) callconv(.c) i32 {
    return ADL_Adapter_MemoryInfo_Get(adapter_idx, out_mem);
}

pub export fn ADL2_Adapter_ObservedClockInfo_Get(_: ?*anyopaque, adapter_idx: i32, out_core: ?*i32, out_mem: ?*i32) callconv(.c) i32 {
    return ADL_Adapter_ObservedClockInfo_Get(adapter_idx, out_core, out_mem);
}

pub export fn ADL2_Device_PMLog_Device_Create(_: ?*anyopaque, adapter_idx: i32, out_handle: ?*u32) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    const p = out_handle orelse return core.ADL_ERR_NULL_POINTER;
    p.* = 1;
    return core.ADL_OK;
}

pub export fn ADL2_Display_DDCInfo2_Get(_: ?*anyopaque, adapter_idx: i32, _: i32, out_ddc: ?*anyopaque) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_ddc == null) return core.ADL_ERR_NULL_POINTER;
    return core.ADL_OK;
}

pub export fn ADL2_Display_DisplayInfo_Get(ctx: ?*anyopaque, adapter_idx: i32, out_num: ?*i32, out_info: ?*?*core.ADLDisplayInfo, _: i32) callconv(.c) i32 {
    if (adapter_idx != 0 and adapter_idx != -1) return core.ADL_ERR_INVALID_ADL_IDX;
    const num = out_num orelse return core.ADL_ERR_NULL_POINTER;
    const info_pp = out_info orelse return core.ADL_ERR_NULL_POINTER;
    num.* = 1;
    if (core.adlGetMalloc(ctx)) |alloc| {
        if (alloc(@sizeOf(core.ADLDisplayInfo))) |raw| {
            const d: *core.ADLDisplayInfo = @ptrCast(@alignCast(raw));
            core.adlFillDisplayInfo(d);
            info_pp.* = d;
            return core.ADL_OK;
        }
    }
    info_pp.* = null;
    return core.ADL_OK;
}

pub export fn ADL2_Display_DisplayMapConfig_Get(
    _: ?*anyopaque,
    adapter_idx: i32,
    out_num_maps: ?*i32,
    out_maps: ?*?*anyopaque,
    out_num_targets: ?*i32,
    out_targets: ?*?*anyopaque,
    options: i32,
) callconv(.c) i32 {
    return ADL_Display_DisplayMapConfig_Get(adapter_idx, out_num_maps, out_maps, out_num_targets, out_targets, options);
}

pub export fn ADL2_Graphics_Platform_Get(_: ?*anyopaque, out_platform: ?*i32) callconv(.c) i32 {
    return ADL_Graphics_Platform_Get(out_platform);
}

pub export fn ADL2_Graphics_Versions_Get(_: ?*anyopaque, out_ver: ?*core.ADLVersionsInfo) callconv(.c) i32 {
    return ADL_Graphics_Versions_Get(out_ver);
}

pub export fn ADL2_Graphics_VersionsX2_Get(_: ?*anyopaque, out_ver: ?*core.ADLVersionsInfoX2) callconv(.c) i32 {
    const p = out_ver orelse return core.ADL_ERR_NULL_POINTER;
    core.adlFillVersionsInfoX2(p);
    return core.ADL_OK;
}

pub export fn ADL2_Overdrive_Caps(_: ?*anyopaque, adapter_idx: i32, out_sup: ?*i32, out_en: ?*i32, out_ver: ?*i32) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    if (out_sup) |p| p.* = 1;
    if (out_en) |p| p.* = 1;
    if (out_ver) |p| p.* = 8;
    return core.ADL_OK;
}

pub export fn ADL_Overdrive5_Temperature_Get(adapter_idx: i32, thermal_ctrl_idx: i32, out_temp: ?*core.ADLTemperature) callconv(.c) i32 {
    if (adapter_idx != 0 or thermal_ctrl_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    const p = out_temp orelse return core.ADL_ERR_NULL_POINTER;
    p.iSize = @sizeOf(core.ADLTemperature);
    p.iTemperature = core.readGpuTempMillidegC();
    return core.ADL_OK;
}

pub export fn ADL2_Overdrive5_Temperature_Get(_: ?*anyopaque, adapter_idx: i32, thermal_ctrl_idx: i32, out_temp: ?*core.ADLTemperature) callconv(.c) i32 {
    return ADL_Overdrive5_Temperature_Get(adapter_idx, thermal_ctrl_idx, out_temp);
}

pub export fn ADL2_OverdriveN_Temperature_Get(_: ?*anyopaque, adapter_idx: i32, _: i32, out_temp: ?*i32) callconv(.c) i32 {
    if (adapter_idx != 0) return core.ADL_ERR_INVALID_ADL_IDX;
    const p = out_temp orelse return core.ADL_ERR_NULL_POINTER;
    p.* = core.readGpuTempMillidegC();
    return core.ADL_OK;
}

test "atiadlxx ADL1 and ADL2 adapter enumeration and info" {
    const testMalloc = struct {
        var scratch: [4096]u8 align(16) = undefined;
        fn f(sz: i32) callconv(.c) ?*anyopaque {
            if (sz <= 0 or @as(usize, @intCast(sz)) > scratch.len) return null;
            return &scratch[0];
        }
    }.f;

    try std.testing.expectEqual(core.ADL_OK, ADL_Main_Control_Create(testMalloc, 1));
    defer _ = ADL_Main_Control_Destroy();

    var num: i32 = 0;
    try std.testing.expectEqual(core.ADL_OK, ADL_Adapter_NumberOfAdapters_Get(&num));
    try std.testing.expectEqual(@as(i32, 1), num);

    var info: core.ADLAdapterInfo = .{};
    try std.testing.expectEqual(core.ADL_OK, ADL_Adapter_AdapterInfo_Get(&info, @sizeOf(core.ADLAdapterInfo)));
    try std.testing.expectEqual(@as(i32, 0x1002), info.iVendorID);

    var active: i32 = 0;
    try std.testing.expectEqual(core.ADL_OK, ADL_Adapter_Active_Get(0, &active));
    try std.testing.expectEqual(@as(i32, 1), active);

    var ctx2: ?*anyopaque = null;
    try std.testing.expectEqual(core.ADL_OK, ADL2_Main_Control_Create(testMalloc, 1, &ctx2));
    try std.testing.expect(ctx2 != null);
    var temp: i32 = 0;
    try std.testing.expectEqual(core.ADL_OK, ADL2_OverdriveN_Temperature_Get(ctx2, 0, 1, &temp));
    try std.testing.expect(temp >= -40_000 and temp <= 150_000);
    var od5_temp: core.ADLTemperature = .{};
    try std.testing.expectEqual(core.ADL_OK, ADL_Overdrive5_Temperature_Get(0, 0, &od5_temp));
    try std.testing.expectEqual(@as(i32, @sizeOf(core.ADLTemperature)), od5_temp.iSize);
    try std.testing.expect(od5_temp.iTemperature >= -40_000 and od5_temp.iTemperature <= 150_000);
    try std.testing.expectEqual(core.ADL_OK, ADL2_Main_Control_Destroy(ctx2));
}
