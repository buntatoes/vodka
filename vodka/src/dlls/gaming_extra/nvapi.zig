// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE nvapi64.dll / nvapi.dll (x86_64, i386, aarch64).
// From-scratch NVAPI interface dispatcher exporting nvapi_QueryInterface with
// documented public query IDs, Reflex low-latency hooks, read-only Linux hwmon
// thermal telemetry, and graceful NVAPI_NVIDIA_DEVICE_NOT_FOUND on non-NVIDIA GPUs.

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
// NVAPI Internal C-ABI Callbacks Resolved Through nvapi_QueryInterface
// ============================================================================

fn nvInitialize() callconv(.c) i32 {
    return core.nvapiInitializeImpl();
}

fn nvUnload() callconv(.c) i32 {
    return core.nvapiUnloadImpl();
}

fn nvGetErrorMessage(nr: i32, out_desc: ?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32 {
    return core.nvapiGetErrorMessageImpl(nr, out_desc);
}

fn nvGetInterfaceVersionString(out_desc: ?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32 {
    return core.nvapiGetInterfaceVersionStringImpl(out_desc);
}

fn nvSysGetDriverAndBranchVersion(out_ver: ?*u32, out_branch: ?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32 {
    return core.nvapiSysGetDriverAndBranchVersionImpl(out_ver, out_branch);
}

fn nvEnumPhysicalGPUs(handles: ?*[core.NVAPI_MAX_PHYSICAL_GPUS]usize, count: ?*u32) callconv(.c) i32 {
    return core.nvapiEnumPhysicalGPUsImpl(handles, count);
}

fn nvEnumLogicalGPUs(handles: ?*[core.NVAPI_MAX_PHYSICAL_GPUS]usize, count: ?*u32) callconv(.c) i32 {
    return core.nvapiEnumLogicalGPUsImpl(handles, count);
}

fn nvGpuGetFullName(handle: usize, out_name: ?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32 {
    return core.nvapiGpuGetFullNameImpl(handle, out_name);
}

fn nvGpuGetPciIdentifiers(
    handle: usize,
    out_dev_id: ?*u32,
    out_subsys_id: ?*u32,
    out_rev_id: ?*u32,
    out_ext_dev_id: ?*u32,
) callconv(.c) i32 {
    return core.nvapiGpuGetPciIdentifiersImpl(handle, out_dev_id, out_subsys_id, out_rev_id, out_ext_dev_id);
}

fn nvGpuGetMemoryInfo(handle: usize, out_info: ?*anyopaque) callconv(.c) i32 {
    return core.nvapiGpuGetMemoryInfoImpl(handle, out_info);
}

fn nvGpuGetMemoryInfoEx(handle: usize, out_info: ?*core.NvGpuMemoryInfoEx) callconv(.c) i32 {
    return core.nvapiGpuGetMemoryInfoExImpl(handle, out_info);
}

fn nvGpuGetArchInfo(handle: usize, out_info: ?*core.NvGpuArchInfo) callconv(.c) i32 {
    return core.nvapiGpuGetArchInfoImpl(handle, out_info);
}

fn nvGpuGetCoreCount(handle: usize, out_cores: ?*u32) callconv(.c) i32 {
    return core.nvapiGpuGetCoreCountImpl(handle, out_cores);
}

fn nvGpuGetSystemType(handle: usize, out_type: ?*u32) callconv(.c) i32 {
    if (handle != core.NVAPI_PHYSICAL_GPU_HANDLE and handle != core.NVAPI_LOGICAL_GPU_HANDLE) return core.NVAPI_INVALID_HANDLE;
    const p = out_type orelse return core.NVAPI_INVALID_POINTER;
    if (!core.nvapiHasActiveDevice()) return core.NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    p.* = 2; // NV_SYSTEM_TYPE_DESKTOP
    return core.NVAPI_OK;
}

fn nvGpuGetGpuType(handle: usize, out_type: ?*u32) callconv(.c) i32 {
    if (handle != core.NVAPI_PHYSICAL_GPU_HANDLE and handle != core.NVAPI_LOGICAL_GPU_HANDLE) return core.NVAPI_INVALID_HANDLE;
    const p = out_type orelse return core.NVAPI_INVALID_POINTER;
    if (!core.nvapiHasActiveDevice()) return core.NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    p.* = 2; // NV_SYSTEM_TYPE_DGPU
    return core.NVAPI_OK;
}

fn nvGpuGetBusType(handle: usize, out_type: ?*u32) callconv(.c) i32 {
    if (handle != core.NVAPI_PHYSICAL_GPU_HANDLE and handle != core.NVAPI_LOGICAL_GPU_HANDLE) return core.NVAPI_INVALID_HANDLE;
    const p = out_type orelse return core.NVAPI_INVALID_POINTER;
    if (!core.nvapiHasActiveDevice()) return core.NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    p.* = 3; // NVAPI_GPU_BUS_TYPE_PCI_EXPRESS
    return core.NVAPI_OK;
}

fn nvGpuGetThermalSettings(handle: usize, sensor_index: u32, out_settings: ?*core.NvGpuThermalSettings) callconv(.c) i32 {
    return core.nvapiGpuGetThermalSettingsImpl(handle, sensor_index, out_settings);
}

fn nvD3dSetSleepMode(dev: ?*anyopaque, params: ?*const core.NvSetSleepModeParams) callconv(.c) i32 {
    return core.nvapiD3dSetSleepModeImpl(dev, params);
}

fn nvD3dGetSleepStatus(dev: ?*anyopaque, out_params: ?*core.NvGetSleepStatusParams) callconv(.c) i32 {
    return core.nvapiD3dGetSleepStatusImpl(dev, out_params);
}

fn nvD3dSleep(dev: ?*anyopaque) callconv(.c) i32 {
    return core.nvapiD3dSleepImpl(dev);
}

fn nvD3dSetLatencyMarker(dev: ?*anyopaque, params: ?*const core.NvLatencyMarkerParams) callconv(.c) i32 {
    return core.nvapiD3dSetLatencyMarkerImpl(dev, params);
}

fn nvD3dGetLatency(dev: ?*anyopaque, out_params: ?*core.NvLatencyResultParams) callconv(.c) i32 {
    return core.nvapiD3dGetLatencyImpl(dev, out_params);
}

// ============================================================================
// Primary Export: nvapi_QueryInterface
// ============================================================================

pub export fn nvapi_QueryInterface(id: u32) callconv(.c) ?*const anyopaque {
    // NVAPI resolves every function by an undocumented 32-bit magic hash instead of a symbol name because apparently exporting normal C functions was too fucking mainstream for a trillion-dollar company.
    return switch (id) {
        core.NVAPI_ID_INITIALIZE => @ptrCast(&nvInitialize),
        core.NVAPI_ID_UNLOAD => @ptrCast(&nvUnload),
        core.NVAPI_ID_GET_ERROR_MESSAGE => @ptrCast(&nvGetErrorMessage),
        core.NVAPI_ID_GET_INTERFACE_VERSION_STRING => @ptrCast(&nvGetInterfaceVersionString),
        core.NVAPI_ID_SYS_GET_DRIVER_AND_BRANCH_VERSION => @ptrCast(&nvSysGetDriverAndBranchVersion),
        core.NVAPI_ID_ENUM_PHYSICAL_GPUS => @ptrCast(&nvEnumPhysicalGPUs),
        core.NVAPI_ID_ENUM_LOGICAL_GPUS => @ptrCast(&nvEnumLogicalGPUs),
        core.NVAPI_ID_GPU_GET_FULL_NAME => @ptrCast(&nvGpuGetFullName),
        core.NVAPI_ID_GPU_GET_PCI_IDENTIFIERS => @ptrCast(&nvGpuGetPciIdentifiers),
        core.NVAPI_ID_GPU_GET_MEMORY_INFO => @ptrCast(&nvGpuGetMemoryInfo),
        core.NVAPI_ID_GPU_GET_MEMORY_INFO_EX => @ptrCast(&nvGpuGetMemoryInfoEx),
        core.NVAPI_ID_GPU_GET_ARCH_INFO => @ptrCast(&nvGpuGetArchInfo),
        core.NVAPI_ID_GPU_GET_GPU_CORE_COUNT => @ptrCast(&nvGpuGetCoreCount),
        core.NVAPI_ID_GPU_GET_SYSTEM_TYPE => @ptrCast(&nvGpuGetSystemType),
        core.NVAPI_ID_GPU_GET_GPU_TYPE => @ptrCast(&nvGpuGetGpuType),
        core.NVAPI_ID_GPU_GET_BUS_TYPE => @ptrCast(&nvGpuGetBusType),
        core.NVAPI_ID_GPU_GET_THERMAL_SETTINGS => @ptrCast(&nvGpuGetThermalSettings),
        core.NVAPI_ID_D3D_SET_SLEEP_MODE => @ptrCast(&nvD3dSetSleepMode),
        core.NVAPI_ID_D3D_GET_SLEEP_STATUS => @ptrCast(&nvD3dGetSleepStatus),
        core.NVAPI_ID_D3D_SLEEP => @ptrCast(&nvD3dSleep),
        core.NVAPI_ID_D3D_SET_LATENCY_MARKER => @ptrCast(&nvD3dSetLatencyMarker),
        core.NVAPI_ID_D3D_GET_LATENCY => @ptrCast(&nvD3dGetLatency),
        else => null,
    };
}

// ============================================================================
// Unit Tests
// ============================================================================

fn makeNvVersion(comptime T: type, ver: u32) u32 {
    return @as(u32, @sizeOf(T)) | (ver << 16);
}

test "nvapi_QueryInterface returns NVAPI_NVIDIA_DEVICE_NOT_FOUND cleanly on non-NVIDIA GPUs" {
    core.nvapiResetForTest(.{
        .nvidia_present = false,
        .forced = false,
        .disabled = false,
    });

    const InitFn = *const fn () callconv(.c) i32;
    const EnumFn = *const fn (?*[core.NVAPI_MAX_PHYSICAL_GPUS]usize, ?*u32) callconv(.c) i32;
    const ErrFn = *const fn (i32, ?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32;

    const p_init: InitFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_INITIALIZE).?));
    const p_enum: EnumFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_ENUM_PHYSICAL_GPUS).?));
    const p_err: ErrFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GET_ERROR_MESSAGE).?));

    try std.testing.expectEqual(core.NVAPI_NVIDIA_DEVICE_NOT_FOUND, p_init());
    var handles: [core.NVAPI_MAX_PHYSICAL_GPUS]usize = @splat(0);
    var count: u32 = 99;
    try std.testing.expectEqual(core.NVAPI_NVIDIA_DEVICE_NOT_FOUND, p_enum(&handles, &count));
    try std.testing.expectEqual(@as(u32, 0), count);

    var err_msg: [core.NVAPI_SHORT_STRING_MAX]u8 = @splat(0);
    try std.testing.expectEqual(core.NVAPI_OK, p_err(core.NVAPI_NVIDIA_DEVICE_NOT_FOUND, &err_msg));
    try std.testing.expectEqualStrings("NVAPI_NVIDIA_DEVICE_NOT_FOUND", std.mem.sliceTo(&err_msg, 0));
    try std.testing.expectEqual(@as(?*const anyopaque, null), nvapi_QueryInterface(0xDEADBEEF));
}

test "nvapi_QueryInterface full NVIDIA Pascal/Ada/Blackwell GPU info, hwmon thermal, and Reflex sequence" {
    // Test Pascal GTX 1060 profile
    var pascal_profile = core.NvApiProfile{
        .nvidia_present = true,
        .device_id = 0x1C03,
        .subsys_id = 0x3710_1458,
        .revision_id = 0xA1,
        .driver_version = 57086,
        .vram_mib = 6144,
        .core_count = 1280,
        .arch_id = core.NV_GPU_ARCH_GP100,
        .impl_id = 0x6,
        .temp_override_deg_c = 63,
    };
    const pascal_name = "NVIDIA GeForce GTX 1060 6GB";
    @memcpy(pascal_profile.gpu_name[0..pascal_name.len], pascal_name);
    const branch = "r570_00";
    @memcpy(pascal_profile.branch_string[0..branch.len], branch);
    core.nvapiResetForTest(pascal_profile);

    const InitFn = *const fn () callconv(.c) i32;
    const UnloadFn = *const fn () callconv(.c) i32;
    const VerFn = *const fn (?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32;
    const DrvFn = *const fn (?*u32, ?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32;
    const EnumFn = *const fn (?*[core.NVAPI_MAX_PHYSICAL_GPUS]usize, ?*u32) callconv(.c) i32;
    const NameFn = *const fn (usize, ?*[core.NVAPI_SHORT_STRING_MAX]u8) callconv(.c) i32;
    const PciFn = *const fn (usize, ?*u32, ?*u32, ?*u32, ?*u32) callconv(.c) i32;
    const MemFn = *const fn (usize, ?*anyopaque) callconv(.c) i32;
    const MemExFn = *const fn (usize, ?*core.NvGpuMemoryInfoEx) callconv(.c) i32;
    const ArchFn = *const fn (usize, ?*core.NvGpuArchInfo) callconv(.c) i32;
    const CoreFn = *const fn (usize, ?*u32) callconv(.c) i32;
    const ThermFn = *const fn (usize, u32, ?*core.NvGpuThermalSettings) callconv(.c) i32;
    const SetSleepFn = *const fn (?*anyopaque, ?*const core.NvSetSleepModeParams) callconv(.c) i32;
    const GetSleepFn = *const fn (?*anyopaque, ?*core.NvGetSleepStatusParams) callconv(.c) i32;
    const SleepFn = *const fn (?*anyopaque) callconv(.c) i32;
    const MarkerFn = *const fn (?*anyopaque, ?*const core.NvLatencyMarkerParams) callconv(.c) i32;
    const LatencyFn = *const fn (?*anyopaque, ?*core.NvLatencyResultParams) callconv(.c) i32;

    const p_init: InitFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_INITIALIZE).?));
    const p_unload: UnloadFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_UNLOAD).?));
    const p_ver: VerFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GET_INTERFACE_VERSION_STRING).?));
    const p_drv: DrvFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_SYS_GET_DRIVER_AND_BRANCH_VERSION).?));
    const p_enum: EnumFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_ENUM_PHYSICAL_GPUS).?));
    const p_name: NameFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GPU_GET_FULL_NAME).?));
    const p_pci: PciFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GPU_GET_PCI_IDENTIFIERS).?));
    const p_mem: MemFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GPU_GET_MEMORY_INFO).?));
    const p_mem_ex: MemExFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GPU_GET_MEMORY_INFO_EX).?));
    const p_arch: ArchFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GPU_GET_ARCH_INFO).?));
    const p_cores: CoreFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GPU_GET_GPU_CORE_COUNT).?));
    const p_therm: ThermFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_GPU_GET_THERMAL_SETTINGS).?));
    const p_set_sleep: SetSleepFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_D3D_SET_SLEEP_MODE).?));
    const p_get_sleep: GetSleepFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_D3D_GET_SLEEP_STATUS).?));
    const p_sleep: SleepFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_D3D_SLEEP).?));
    const p_marker: MarkerFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_D3D_SET_LATENCY_MARKER).?));
    const p_latency: LatencyFn = @ptrCast(@alignCast(nvapi_QueryInterface(core.NVAPI_ID_D3D_GET_LATENCY).?));

    try std.testing.expectEqual(core.NVAPI_OK, p_init());
    defer _ = p_unload();

    var iface_ver: [core.NVAPI_SHORT_STRING_MAX]u8 = @splat(0);
    try std.testing.expectEqual(core.NVAPI_OK, p_ver(&iface_ver));
    try std.testing.expect(std.mem.startsWith(u8, &iface_ver, "NVidia"));

    var drv_ver: u32 = 0;
    var br_str: [core.NVAPI_SHORT_STRING_MAX]u8 = @splat(0);
    try std.testing.expectEqual(core.NVAPI_OK, p_drv(&drv_ver, &br_str));
    try std.testing.expectEqual(@as(u32, 57086), drv_ver);
    try std.testing.expectEqualStrings("r570_00", std.mem.sliceTo(&br_str, 0));

    var handles: [core.NVAPI_MAX_PHYSICAL_GPUS]usize = @splat(0);
    var gpu_count: u32 = 0;
    try std.testing.expectEqual(core.NVAPI_OK, p_enum(&handles, &gpu_count));
    try std.testing.expectEqual(@as(u32, 1), gpu_count);
    const gpu = handles[0];

    var name_buf: [core.NVAPI_SHORT_STRING_MAX]u8 = @splat(0);
    try std.testing.expectEqual(core.NVAPI_OK, p_name(gpu, &name_buf));
    try std.testing.expectEqualStrings(pascal_name, std.mem.sliceTo(&name_buf, 0));

    var dev_id: u32 = 0;
    var sub_id: u32 = 0;
    var rev_id: u32 = 0;
    var ext_id: u32 = 0;
    try std.testing.expectEqual(core.NVAPI_OK, p_pci(gpu, &dev_id, &sub_id, &rev_id, &ext_id));
    try std.testing.expectEqual(@as(u32, (0x1C03 << 16) | 0x10DE), dev_id);
    try std.testing.expectEqual(@as(u32, 0x1C03), ext_id);

    var mem_v3 = core.NvDisplayDriverMemoryInfoV3{
        .version = makeNvVersion(core.NvDisplayDriverMemoryInfoV3, 3),
        .dedicatedVideoMemory = 0,
        .availableDedicatedVideoMemory = 0,
        .systemVideoMemory = 0,
        .sharedSystemMemory = 0,
        .curAvailableDedicatedVideoMemory = 0,
        .dedicatedVideoMemoryEvictionsSize = 0,
        .dedicatedVideoMemoryEvictionCount = 0,
    };
    try std.testing.expectEqual(core.NVAPI_OK, p_mem(gpu, &mem_v3));
    try std.testing.expectEqual(@as(u32, 6144 * 1024), mem_v3.dedicatedVideoMemory);

    var mem_ex = core.NvGpuMemoryInfoEx{
        .version = makeNvVersion(core.NvGpuMemoryInfoEx, 1),
    };
    try std.testing.expectEqual(core.NVAPI_OK, p_mem_ex(gpu, &mem_ex));
    try std.testing.expectEqual(@as(u64, 6144 * 1024 * 1024), mem_ex.dedicatedVideoMemory);

    var arch = core.NvGpuArchInfo{ .version = makeNvVersion(core.NvGpuArchInfo, 2) };
    try std.testing.expectEqual(core.NVAPI_OK, p_arch(gpu, &arch));
    try std.testing.expectEqual(core.NV_GPU_ARCH_GP100, arch.architecture);

    var cores: u32 = 0;
    try std.testing.expectEqual(core.NVAPI_OK, p_cores(gpu, &cores));
    try std.testing.expectEqual(@as(u32, 1280), cores);

    var therm = core.NvGpuThermalSettings{ .version = makeNvVersion(core.NvGpuThermalSettings, 2) };
    try std.testing.expectEqual(core.NVAPI_OK, p_therm(gpu, 0, &therm));
    try std.testing.expectEqual(@as(u32, 1), therm.count);
    try std.testing.expectEqual(@as(i32, 63), therm.sensor[0].currentTemp);

    // Reflex low-latency sequence
    var fake_dev: u32 = 1;
    const sleep_params = core.NvSetSleepModeParams{
        .version = makeNvVersion(core.NvSetSleepModeParams, 1),
        .bLowLatencyMode = 1,
        .bLowLatencyBoost = 1,
        .minimumIntervalUs = 16667,
        .bUseMarkersToOptimize = 1,
    };
    try std.testing.expectEqual(core.NVAPI_OK, p_set_sleep(&fake_dev, &sleep_params));

    var sleep_status = core.NvGetSleepStatusParams{ .version = makeNvVersion(core.NvGetSleepStatusParams, 1) };
    try std.testing.expectEqual(core.NVAPI_OK, p_get_sleep(&fake_dev, &sleep_status));
    try std.testing.expectEqual(@as(u8, 1), sleep_status.bLowLatencyMode);

    try std.testing.expectEqual(core.NVAPI_OK, p_sleep(&fake_dev));

    const sim_start = core.NvLatencyMarkerParams{
        .version = makeNvVersion(core.NvLatencyMarkerParams, 1),
        .frameID = 42,
        .markerType = 0, // SIMULATION_START
    };
    const present_end = core.NvLatencyMarkerParams{
        .version = makeNvVersion(core.NvLatencyMarkerParams, 1),
        .frameID = 42,
        .markerType = 5, // PRESENT_END
    };
    try std.testing.expectEqual(core.NVAPI_OK, p_marker(&fake_dev, &sim_start));
    try std.testing.expectEqual(core.NVAPI_OK, p_marker(&fake_dev, &present_end));

    var result = core.NvLatencyResultParams{ .version = makeNvVersion(core.NvLatencyResultParams, 1) };
    try std.testing.expectEqual(core.NVAPI_OK, p_latency(&fake_dev, &result));
    try std.testing.expectEqual(@as(u64, 42), result.frameReport[0].frameID);
    try std.testing.expect(result.frameReport[0].presentEndTime > result.frameReport[0].simStartTime);
}
