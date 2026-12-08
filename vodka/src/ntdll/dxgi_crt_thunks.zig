// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Live DXGI/D3D11-over-Vulkan Adapter Bridge + Live GDI DIB
// Software Rasterizer + Extended C11 CRT Win64 thunks for libvodka_ntdll.so.
// Look at them, they come to this adapter when they know they are not pure... DXGI Prime.

const std = @import("std");
const builtin = @import("builtin");
const vk_thunks = @import("vk_thunks.zig");
const vendor_quirks = @import("vk_vendor_quirks");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn dlclose(handle: ?*anyopaque) c_int;

// ============================================================================
// Part 1: Live DXGI-over-Vulkan Adapter Bridge + D3D11 COM Vtables
// ============================================================================

pub const S_OK: i32 = 0;
pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
pub const DXGI_ERROR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x887A0002));
pub const D3D_FEATURE_LEVEL_11_1: u32 = 0xB100;

const VK_SUCCESS: i32 = 0;
const VK_STRUCTURE_TYPE_APPLICATION_INFO: u32 = 0;
const VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO: u32 = 1;
const VK_MEMORY_HEAP_DEVICE_LOCAL_BIT: u32 = 0x00000001;

const VkApplicationInfo = extern struct {
    sType: u32,
    pNext: ?*const anyopaque,
    pApplicationName: ?[*:0]const u8,
    applicationVersion: u32,
    pEngineName: ?[*:0]const u8,
    engineVersion: u32,
    apiVersion: u32,
};

const VkInstanceCreateInfo = extern struct {
    sType: u32,
    pNext: ?*const anyopaque,
    flags: u32,
    pApplicationInfo: ?*const VkApplicationInfo,
    enabledLayerCount: u32,
    ppEnabledLayerNames: ?[*]const [*:0]const u8,
    enabledExtensionCount: u32,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8,
};

const VkPhysicalDeviceProperties = extern struct {
    apiVersion: u32,
    driverVersion: u32,
    vendorID: u32,
    deviceID: u32,
    deviceType: u32,
    deviceName: [256]u8,
    pipelineCacheUUID: [16]u8,
    _tail_padding: [1024]u8,
};

const VkMemoryType = extern struct {
    propertyFlags: u32,
    heapIndex: u32,
};

const VkMemoryHeap = extern struct {
    size: u64,
    flags: u32,
    _pad: u32,
};

const VkPhysicalDeviceMemoryProperties = extern struct {
    memoryTypeCount: u32,
    memoryTypes: [32]VkMemoryType,
    memoryHeapCount: u32,
    memoryHeaps: [16]VkMemoryHeap,
};

comptime {
    if (@offsetOf(VkPhysicalDeviceMemoryProperties, "memoryHeaps") != 264) {
        @compileError("VkPhysicalDeviceMemoryProperties ABI layout mismatch");
    }
}

const PfnVkCreateInstance = *const fn (*const VkInstanceCreateInfo, ?*const anyopaque, *?*anyopaque) callconv(.c) i32;
const PfnVkDestroyInstance = *const fn (?*anyopaque, ?*const anyopaque) callconv(.c) void;
const PfnVkEnumeratePhysicalDevices = *const fn (?*anyopaque, *u32, ?[*]?*anyopaque) callconv(.c) i32;
const PfnVkGetPhysicalDeviceProperties = *const fn (?*anyopaque, *VkPhysicalDeviceProperties) callconv(.c) void;
const PfnVkGetPhysicalDeviceMemoryProperties = *const fn (?*anyopaque, *VkPhysicalDeviceMemoryProperties) callconv(.c) void;

pub const DxgiAdapterDesc = extern struct {
    Description: [128]u16,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DedicatedVideoMemory: usize,
    DedicatedSystemMemory: usize,
    SharedSystemMemory: usize,
    AdapterLuidLow: u32,
    AdapterLuidHigh: i32,
};

pub const DxgiAdapterDesc1 = extern struct {
    Description: [128]u16,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DedicatedVideoMemory: usize,
    DedicatedSystemMemory: usize,
    SharedSystemMemory: usize,
    AdapterLuidLow: u32,
    AdapterLuidHigh: i32,
    Flags: u32,
};

const MAX_ADAPTERS: usize = 8;

pub const CachedGpuInfo = struct {
    name: [128]u8 = @splat(0),
    name_len: usize = 0,
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    dedicated_vram: u64 = 0,
    shared_mem: u64 = 0,
    luid_low: u32 = 1,
    luid_high: i32 = 0,
    flags: u32 = 0,
    from_vulkan: bool = false,
};

const AdapterComObject = extern struct {
    lpVtbl: *const AdapterVtbl,
    adapter_index: u32,
    ref_count: u32,
};

const FactoryComObject = extern struct {
    lpVtbl: *const FactoryVtbl,
    ref_count: u32,
    assoc_hwnd: usize,
    assoc_flags: u32,
};

const SwapChainComObject = extern struct {
    lpVtbl: *const SwapChainVtbl,
    ref_count: u32,
};

pub const AdapterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    SetPrivateData: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win64_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    GetPrivateData: *const fn (*anyopaque, ?*const anyopaque, ?*u32, ?*anyopaque) callconv(win64_cc) i32,
    GetParent: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    EnumOutputs: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win64_cc) i32,
    GetDesc: *const fn (*anyopaque, ?*DxgiAdapterDesc) callconv(win64_cc) i32,
    CheckInterfaceSupport: *const fn (*anyopaque, ?*const anyopaque, ?*i64) callconv(win64_cc) i32,
    GetDesc1: *const fn (*anyopaque, ?*DxgiAdapterDesc1) callconv(win64_cc) i32,
};

pub const FactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    SetPrivateData: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win64_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    GetPrivateData: *const fn (*anyopaque, ?*const anyopaque, ?*u32, ?*anyopaque) callconv(win64_cc) i32,
    GetParent: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    EnumAdapters: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win64_cc) i32,
    MakeWindowAssociation: *const fn (*anyopaque, usize, u32) callconv(win64_cc) i32,
    GetWindowAssociation: *const fn (*anyopaque, ?*usize) callconv(win64_cc) i32,
    CreateSwapChain: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    CreateSoftwareAdapter: *const fn (*anyopaque, usize, ?*?*anyopaque) callconv(win64_cc) i32,
    EnumAdapters1: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win64_cc) i32,
    IsCurrent: *const fn (*anyopaque) callconv(win64_cc) i32,
};

pub const SwapChainVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    SetPrivateData: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win64_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    GetPrivateData: *const fn (*anyopaque, ?*const anyopaque, ?*u32, ?*anyopaque) callconv(win64_cc) i32,
    GetParent: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    GetDevice: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    Present: *const fn (*anyopaque, u32, u32) callconv(win64_cc) i32,
    GetBuffer: *const fn (*anyopaque, u32, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
};

var g_gpu_queried: bool = false;
var g_gpu_count: usize = 0;
var g_gpus: [MAX_ADAPTERS]CachedGpuInfo = @splat(.{});
var g_adapter_objs: [MAX_ADAPTERS]AdapterComObject = undefined;

fn setFallbackAdapter() void {
    g_gpu_count = 1;
    g_gpus[0] = .{};
    const fallback_name = "Vodka Software Vulkan Adapter";
    @memcpy(g_gpus[0].name[0..fallback_name.len], fallback_name);
    g_gpus[0].name_len = fallback_name.len;
    g_gpus[0].vendor_id = 0x1002;
    g_gpus[0].device_id = 0x744C;
    g_gpus[0].dedicated_vram = 2 * 1024 * 1024 * 1024;
    g_gpus[0].shared_mem = 4 * 1024 * 1024 * 1024;
    g_gpus[0].luid_low = 1;
    g_gpus[0].luid_high = 0;
    g_gpus[0].flags = 0;
    g_gpus[0].from_vulkan = false;
}

pub fn ensureVulkanAdaptersQueried() void {
    if (g_gpu_queried) return;
    g_gpu_queried = true;

    defer {
        if (g_gpu_count == 0) setFallbackAdapter();
        for (0..g_gpu_count) |i| {
            g_adapter_objs[i] = .{
                .lpVtbl = &g_adapter_vtbl,
                .adapter_index = @intCast(i),
                .ref_count = 1,
            };
        }
    }

    const handle = vk_thunks.dlopenMultiarch(&.{ "libvulkan.so.1", "libvulkan.so" }, RTLD_NOW | RTLD_LOCAL) orelse return;
    defer _ = dlclose(handle);

    const p_create: PfnVkCreateInstance = @ptrCast(@alignCast(dlsym(handle, "vkCreateInstance") orelse return));
    const p_destroy: PfnVkDestroyInstance = @ptrCast(@alignCast(dlsym(handle, "vkDestroyInstance") orelse return));
    const p_enum: PfnVkEnumeratePhysicalDevices = @ptrCast(@alignCast(dlsym(handle, "vkEnumeratePhysicalDevices") orelse return));
    const p_props: PfnVkGetPhysicalDeviceProperties = @ptrCast(@alignCast(dlsym(handle, "vkGetPhysicalDeviceProperties") orelse return));
    const p_mem: PfnVkGetPhysicalDeviceMemoryProperties = @ptrCast(@alignCast(dlsym(handle, "vkGetPhysicalDeviceMemoryProperties") orelse return));

    const app_info = VkApplicationInfo{
        .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pNext = null,
        .pApplicationName = "VodkaDXGI",
        .applicationVersion = 1,
        .pEngineName = "Vodka",
        .engineVersion = 1,
        .apiVersion = (1 << 22) | (1 << 12), // Vulkan 1.1
    };
    const inst_info = VkInstanceCreateInfo{
        .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .pApplicationInfo = &app_info,
        .enabledLayerCount = 0,
        .ppEnabledLayerNames = null,
        .enabledExtensionCount = 0,
        .ppEnabledExtensionNames = null,
    };

    var instance: ?*anyopaque = null;
    if (p_create(&inst_info, null, &instance) != VK_SUCCESS or instance == null) return;
    defer p_destroy(instance, null);

    var dev_count: u32 = 0;
    if (p_enum(instance, &dev_count, null) != VK_SUCCESS or dev_count == 0) return;

    var phys_devs: [MAX_ADAPTERS]?*anyopaque = @splat(null);
    var fetch_count: u32 = @min(dev_count, @as(u32, MAX_ADAPTERS));
    const rc = p_enum(instance, &fetch_count, &phys_devs);
    if ((rc != VK_SUCCESS and rc != 5) or fetch_count == 0) return;

    var out_idx: usize = 0;
    var scores: [MAX_ADAPTERS]u32 = @splat(0);
    var pass: u8 = 0;
    while (pass < 2 and out_idx == 0) : (pass += 1) {
        const apply_hide = (pass == 0);
        for (0..fetch_count) |i| {
            const pd = phys_devs[i] orelse continue;
            var props = std.mem.zeroes(VkPhysicalDeviceProperties);
            var mem = std.mem.zeroes(VkPhysicalDeviceMemoryProperties);
            p_props(pd, &props);
            if (apply_hide and vk_thunks.isVendorHiddenByEnv(props.vendorID)) continue;
            p_mem(pd, &mem);

            var vram: u64 = 0;
            var shared: u64 = 0;
            const heap_n = @min(mem.memoryHeapCount, 16);
            for (0..heap_n) |h| {
                if ((mem.memoryHeaps[h].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) != 0) {
                    vram +|= mem.memoryHeaps[h].size;
                } else {
                    shared +|= mem.memoryHeaps[h].size;
                }
            }
            // Unified-memory integrated GPUs (Intel Gen9.5/11/Xe/Arc iGPU, AMD APU): synthesize
            // balanced dedicated/shared split so games never see 0 VRAM or 0 shared RAM.
            if (props.deviceType == 1 and (vram == 0 or shared == 0)) {
                const pool = @max(vram, shared);
                if (pool > 0) {
                    const cap_vram: u64 = 8 * 1024 * 1024 * 1024;
                    vram = @min(pool / 2, cap_vram);
                    if (vram == 0) vram = 256 * 1024 * 1024;
                    shared = pool -| vram;
                }
            }
            if (shared == 0) shared = 4 * 1024 * 1024 * 1024;

            var info = CachedGpuInfo{};
            const raw_name = std.mem.sliceTo(&props.deviceName, 0);
            const copy_len = @min(raw_name.len, info.name.len - 1);
            @memcpy(info.name[0..copy_len], raw_name[0..copy_len]);
            info.name_len = copy_len;
            info.vendor_id = props.vendorID;
            info.device_id = props.deviceID;
            info.dedicated_vram = vram;
            info.shared_mem = shared;
            info.luid_low = @intCast(out_idx + 1);
            info.luid_high = 0;
            // VK_PHYSICAL_DEVICE_TYPE_CPU == 4 -> DXGI_ADAPTER_FLAG_SOFTWARE (2)
            info.flags = if (props.deviceType == 4) 2 else 0;
            info.from_vulkan = true;

            g_gpus[out_idx] = info;
            scores[out_idx] = vendor_quirks.scorePhysicalDevice(
                props.vendorID,
                props.deviceID,
                props.deviceType,
                props.apiVersion,
                vram,
            );
            out_idx += 1;
        }
    }
    // Sort descending so Adapter 0 is always the primary discrete GPU ahead of iGPUs and llvmpipe.
    var si: usize = 1;
    while (si < out_idx) : (si += 1) {
        const key_gpu = g_gpus[si];
        const key_score = scores[si];
        var sj: usize = si;
        while (sj > 0 and scores[sj - 1] < key_score) : (sj -= 1) {
            g_gpus[sj] = g_gpus[sj - 1];
            scores[sj] = scores[sj - 1];
        }
        g_gpus[sj] = key_gpu;
        scores[sj] = key_score;
    }
    g_gpu_count = out_idx;
}

pub fn getCachedGpuCount() usize {
    ensureVulkanAdaptersQueried();
    return g_gpu_count;
}

pub fn getCachedGpuInfo(index: usize) ?*const CachedGpuInfo {
    ensureVulkanAdaptersQueried();
    if (index >= g_gpu_count) return null;
    return &g_gpus[index];
}

fn comQueryInterface(self: *anyopaque, _: ?*const anyopaque, ppv: *?*anyopaque) callconv(win64_cc) i32 {
    ppv.* = self;
    return S_OK;
}

fn comAddRefStatic(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}

fn comReleaseStatic(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}

fn comSetPrivateData(_: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}

fn comSetPrivateDataInterface(_: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}

fn comGetPrivateData(_: *anyopaque, _: ?*const anyopaque, _: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return DXGI_ERROR_NOT_FOUND;
}

fn comGetParent(_: *anyopaque, _: ?*const anyopaque, pp: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (pp) |out| out.* = &g_factory_obj;
    return S_OK;
}

fn adapterAddRef(self: *anyopaque) callconv(win64_cc) u32 {
    const obj: *AdapterComObject = @ptrCast(@alignCast(self));
    obj.ref_count +|= 1;
    return obj.ref_count;
}

fn adapterRelease(self: *anyopaque) callconv(win64_cc) u32 {
    const obj: *AdapterComObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) obj.ref_count -= 1;
    return obj.ref_count;
}

fn adapterEnumOutputs(_: *anyopaque, _: u32, pp_out: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (pp_out) |o| o.* = null;
    return DXGI_ERROR_NOT_FOUND;
}

fn fillAdapterDescBase(info: *const CachedGpuInfo, desc: *DxgiAdapterDesc) void {
    desc.* = std.mem.zeroes(DxgiAdapterDesc);
    const n = @min(info.name_len, desc.Description.len - 1);
    for (0..n) |i| desc.Description[i] = info.name[i];
    desc.Description[n] = 0;
    desc.VendorId = info.vendor_id;
    desc.DeviceId = info.device_id;
    desc.SubSysId = 0;
    desc.Revision = 0;
    desc.DedicatedVideoMemory = @intCast(@min(info.dedicated_vram, @as(u64, std.math.maxInt(usize))));
    desc.DedicatedSystemMemory = 0;
    desc.SharedSystemMemory = @intCast(@min(info.shared_mem, @as(u64, std.math.maxInt(usize))));
    desc.AdapterLuidLow = info.luid_low;
    desc.AdapterLuidHigh = info.luid_high;
}

fn adapterGetDesc(self: *anyopaque, desc_opt: ?*DxgiAdapterDesc) callconv(win64_cc) i32 {
    const desc = desc_opt orelse return E_INVALIDARG;
    ensureVulkanAdaptersQueried();
    const obj: *AdapterComObject = @ptrCast(@alignCast(self));
    const idx: usize = if (obj.adapter_index < g_gpu_count) obj.adapter_index else 0;
    fillAdapterDescBase(&g_gpus[idx], desc);
    return S_OK;
}

fn adapterGetDesc1(self: *anyopaque, desc_opt: ?*DxgiAdapterDesc1) callconv(win64_cc) i32 {
    const desc = desc_opt orelse return E_INVALIDARG;
    ensureVulkanAdaptersQueried();
    const obj: *AdapterComObject = @ptrCast(@alignCast(self));
    const idx: usize = if (obj.adapter_index < g_gpu_count) obj.adapter_index else 0;
    const base_ptr: *DxgiAdapterDesc = @ptrCast(desc);
    fillAdapterDescBase(&g_gpus[idx], base_ptr);
    desc.Flags = g_gpus[idx].flags;
    return S_OK;
}

fn adapterCheckInterfaceSupport(_: *anyopaque, _: ?*const anyopaque, umd_ver: ?*i64) callconv(win64_cc) i32 {
    if (umd_ver) |v| v.* = (@as(i64, 31) << 48) | (@as(i64, 0) << 32) | 1;
    return S_OK;
}

const g_adapter_vtbl = AdapterVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = adapterAddRef,
    .Release = adapterRelease,
    .SetPrivateData = comSetPrivateData,
    .SetPrivateDataInterface = comSetPrivateDataInterface,
    .GetPrivateData = comGetPrivateData,
    .GetParent = comGetParent,
    .EnumOutputs = adapterEnumOutputs,
    .GetDesc = adapterGetDesc,
    .CheckInterfaceSupport = adapterCheckInterfaceSupport,
    .GetDesc1 = adapterGetDesc1,
};

// Live Vulkan 1.4 backend state for D3D11-over-Vulkan execution
const D3D11VkBackend = struct {
    initialized: bool = false,
    live_gpu: bool = false,
    instance: ?*anyopaque = null,
    phys_dev: ?*anyopaque = null,
    device: ?*anyopaque = null,
    queue: ?*anyopaque = null,
    qfam: u32 = 0,
    cmd_pool: u64 = 0,
    cmd_buf: ?*anyopaque = null,
    fence: u64 = 0,
    surface: u64 = 0,
    swapchain: u64 = 0,
    sc_images: [4]u64 = @splat(0),
    sc_image_count: u32 = 0,
    width: u32 = 640,
    height: u32 = 480,
    hwnd: usize = 0,
    frames_presented: u64 = 0,
};

var g_d3d11_vk = D3D11VkBackend{};

const DxgiSwapChainDescPrefix = extern struct {
    width: u32,
    height: u32,
    refresh_num: u32,
    refresh_den: u32,
    format: u32,
    scanline: u32,
    scaling: u32,
    sample_count: u32,
    sample_quality: u32,
    buffer_usage: u32,
    buffer_count: u32,
    output_window: usize,
};

pub const PhysDevScoreCandidate = struct {
    vendor_id: u32,
    device_id: u32,
    device_type: u32,
    api_version: u32,
    vram_bytes: u64,
};

pub fn selectBestPhysicalDeviceIndex(candidates: []const PhysDevScoreCandidate) ?usize {
    if (candidates.len == 0) return null;
    var best_idx: usize = 0;
    var best_score: u32 = 0;
    for (candidates, 0..) |c, i| {
        const s = vendor_quirks.scorePhysicalDevice(
            c.vendor_id,
            c.device_id,
            c.device_type,
            c.api_version,
            c.vram_bytes,
        );
        if (i == 0 or s > best_score) {
            best_score = s;
            best_idx = i;
        }
    }
    return best_idx;
}

fn initD3D11VulkanBackend(hwnd: usize, width: u32, height: u32) void {
    if (g_d3d11_vk.initialized and g_d3d11_vk.live_gpu) return;
    g_d3d11_vk.initialized = true;
    g_d3d11_vk.hwnd = if (hwnd != 0) hwnd else 0x10000;
    g_d3d11_vk.width = @max(width, 64);
    g_d3d11_vk.height = @max(height, 64);

    if (!vk_thunks.ensureVulkanLoaded()) return;

    const exts = [_][*:0]const u8{ "VK_KHR_surface", "VK_KHR_win32_surface" };
    const inst_ci = vk_thunks.VkInstanceCreateInfo{
        .sType = 1,
        .pNext = null,
        .flags = 0,
        .pApplicationInfo = null,
        .enabledLayerCount = 0,
        .ppEnabledLayerNames = null,
        .enabledExtensionCount = exts.len,
        .ppEnabledExtensionNames = &exts,
    };
    var inst: ?*anyopaque = null;
    if (vk_thunks.thunkVkCreateInstance(&inst_ci, null, &inst) != VK_SUCCESS or inst == null) {
        const inst_ci0 = vk_thunks.VkInstanceCreateInfo{
            .sType = 1,
            .pNext = null,
            .flags = 0,
            .pApplicationInfo = null,
            .enabledLayerCount = 0,
            .ppEnabledLayerNames = null,
            .enabledExtensionCount = 0,
            .ppEnabledExtensionNames = null,
        };
        if (vk_thunks.thunkVkCreateInstance(&inst_ci0, null, &inst) != VK_SUCCESS or inst == null) return;
    }

    var pd_cnt: u32 = 16;
    var pds: [16]?*anyopaque = @splat(null);
    if (vk_thunks.thunkVkEnumeratePhysicalDevices(inst, &pd_cnt, &pds) < 0 or pd_cnt == 0) return;
    const count: usize = @min(@as(usize, pd_cnt), pds.len);
    var candidates: [16]PhysDevScoreCandidate = undefined;
    var valid_pds: [16]*anyopaque = undefined;
    var valid_count: usize = 0;
    for (0..count) |i| {
        const cand_pd = pds[i] orelse continue;
        var props = std.mem.zeroes(VkPhysicalDeviceProperties);
        var mem = std.mem.zeroes(VkPhysicalDeviceMemoryProperties);
        vk_thunks.thunkVkGetPhysicalDeviceProperties(cand_pd, &props);
        vk_thunks.thunkVkGetPhysicalDeviceMemoryProperties(cand_pd, &mem);
        var vram: u64 = 0;
        const heap_n = @min(mem.memoryHeapCount, 16);
        for (0..heap_n) |h| {
            if ((mem.memoryHeaps[h].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) != 0) {
                vram +|= mem.memoryHeaps[h].size;
            }
        }
        valid_pds[valid_count] = cand_pd;
        candidates[valid_count] = .{
            .vendor_id = props.vendorID,
            .device_id = props.deviceID,
            .device_type = props.deviceType,
            .api_version = props.apiVersion,
            .vram_bytes = vram,
        };
        valid_count += 1;
    }
    const best_idx = selectBestPhysicalDeviceIndex(candidates[0..valid_count]) orelse return;
    const pd = valid_pds[best_idx];

    const VkDevQueueCi = extern struct {
        sType: u32 = 2,
        pNext: ?*const anyopaque = null,
        flags: u32 = 0,
        queueFamilyIndex: u32 = 0,
        queueCount: u32 = 1,
        pQueuePriorities: *const f32,
    };
    const VkDevCi = extern struct {
        sType: u32 = 3,
        pNext: ?*const anyopaque = null,
        flags: u32 = 0,
        queueCreateInfoCount: u32 = 1,
        pQueueCreateInfos: *const VkDevQueueCi,
        enabledLayerCount: u32 = 0,
        ppEnabledLayerNames: ?*const anyopaque = null,
        enabledExtensionCount: u32 = 0,
        ppEnabledExtensionNames: ?[*]const [*:0]const u8 = null,
        pEnabledFeatures: ?*const anyopaque = null,
    };
    const prio: f32 = 1.0;
    const qci = VkDevQueueCi{ .pQueuePriorities = &prio };
    const dev_exts = [_][*:0]const u8{"VK_KHR_swapchain"};
    var dci = VkDevCi{
        .pQueueCreateInfos = &qci,
        .enabledExtensionCount = dev_exts.len,
        .ppEnabledExtensionNames = &dev_exts,
    };
    var dev: ?*anyopaque = null;
    if (vk_thunks.thunkVkCreateDevice(pd, &dci, null, &dev) != VK_SUCCESS or dev == null) {
        dci.enabledExtensionCount = 0;
        dci.ppEnabledExtensionNames = null;
        if (vk_thunks.thunkVkCreateDevice(pd, &dci, null, &dev) != VK_SUCCESS or dev == null) return;
    }

    var queue: ?*anyopaque = null;
    vk_thunks.thunkVkGetDeviceQueue(dev, 0, 0, &queue);
    if (queue == null) return;

    const VkCmdPoolCi = extern struct { sType: u32 = 39, pNext: ?*const anyopaque = null, flags: u32 = 2, queueFamilyIndex: u32 = 0 };
    var cp_ci = VkCmdPoolCi{};
    var pool: u64 = 0;
    if (vk_thunks.thunkVkCreateCommandPool(dev, &cp_ci, null, &pool) != VK_SUCCESS) return;

    const VkCmdBufAi = extern struct { sType: u32 = 40, pNext: ?*const anyopaque = null, commandPool: u64, level: u32 = 0, commandBufferCount: u32 = 1 };
    var cb_ai = VkCmdBufAi{ .commandPool = pool };
    var cbs: [1]?*anyopaque = .{null};
    if (vk_thunks.thunkVkAllocateCommandBuffers(dev, &cb_ai, &cbs) != VK_SUCCESS or cbs[0] == null) return;

    const VkFenceCi = extern struct { sType: u32 = 8, pNext: ?*const anyopaque = null, flags: u32 = 0 };
    var fci = VkFenceCi{};
    var fence: u64 = 0;
    if (vk_thunks.thunkVkCreateFence(dev, &fci, null, &fence) != VK_SUCCESS) return;

    const sci = vk_thunks.VkWin32SurfaceCreateInfoKHR{
        .sType = 1000009000,
        .pNext = null,
        .flags = 0,
        .hinstance = null,
        .hwnd = g_d3d11_vk.hwnd,
    };
    var surf: u64 = 0;
    _ = vk_thunks.thunkVkCreateWin32SurfaceKHR(inst, &sci, null, &surf);

    const VkScCi = extern struct {
        sType: u32 = 1000001000,
        pNext: ?*const anyopaque = null,
        flags: u32 = 0,
        surface: u64,
        minImageCount: u32 = 2,
        imageFormat: u32 = 44, // B8G8R8A8_UNORM
        imageColorSpace: u32 = 0,
        extent_w: u32,
        extent_h: u32,
        imageArrayLayers: u32 = 1,
        imageUsage: u32 = 0x13, // TRANSFER_SRC | TRANSFER_DST | COLOR_ATTACHMENT
        imageSharingMode: u32 = 0,
        queueFamilyIndexCount: u32 = 0,
        pQueueFamilyIndices: ?*const anyopaque = null,
        preTransform: u32 = 1,
        compositeAlpha: u32 = 1,
        presentMode: u32 = 2,
        clipped: u32 = 1,
        oldSwapchain: u64 = 0,
    };
    const sc_ci = VkScCi{
        .surface = surf,
        .extent_w = g_d3d11_vk.width,
        .extent_h = g_d3d11_vk.height,
    };
    var sc: u64 = 0;
    if (vk_thunks.thunkVkCreateSwapchainKHR(dev, &sc_ci, null, &sc) != VK_SUCCESS or sc == 0) return;

    var img_cnt: u32 = 4;
    var imgs: [4]u64 = @splat(0);
    _ = vk_thunks.thunkVkGetSwapchainImagesKHR(dev, sc, &img_cnt, &imgs);

    g_d3d11_vk.instance = inst;
    g_d3d11_vk.phys_dev = pd;
    g_d3d11_vk.device = dev;
    g_d3d11_vk.queue = queue;
    g_d3d11_vk.cmd_pool = pool;
    g_d3d11_vk.cmd_buf = cbs[0];
    g_d3d11_vk.fence = fence;
    g_d3d11_vk.surface = surf;
    g_d3d11_vk.swapchain = sc;
    g_d3d11_vk.sc_images = imgs;
    g_d3d11_vk.sc_image_count = @min(img_cnt, 4);
    g_d3d11_vk.live_gpu = true;
}

fn executeVulkanClearAndPresent() void {
    if (!g_d3d11_vk.live_gpu or g_d3d11_vk.sc_image_count == 0) return;
    const dev = g_d3d11_vk.device orelse return;
    const queue = g_d3d11_vk.queue orelse return;
    const cb = g_d3d11_vk.cmd_buf orelse return;

    var img_idx: u32 = 0;
    if (vk_thunks.thunkVkAcquireNextImageKHR(dev, g_d3d11_vk.swapchain, 0xFFFF_FFFF_FFFF_FFFF, 0, 0, &img_idx) != VK_SUCCESS) return;
    if (img_idx >= g_d3d11_vk.sc_image_count) return;
    const img = g_d3d11_vk.sc_images[img_idx];
    if (img == 0) return;

    _ = vk_thunks.thunkVkResetCommandBuffer(cb, 0);
    const VkCbBegin = extern struct { sType: u32 = 42, pNext: ?*const anyopaque = null, flags: u32 = 1, pInheritanceInfo: ?*const anyopaque = null };
    const bi = VkCbBegin{};
    if (vk_thunks.thunkVkBeginCommandBuffer(cb, &bi) != VK_SUCCESS) return;

    const VkSubRange = extern struct { aspectMask: u32 = 1, baseMipLevel: u32 = 0, levelCount: u32 = 1, baseArrayLayer: u32 = 0, layerCount: u32 = 1 };
    const VkImgBarrier = extern struct {
        sType: u32 = 45,
        pNext: ?*const anyopaque = null,
        srcAccessMask: u32,
        dstAccessMask: u32,
        oldLayout: u32,
        newLayout: u32,
        srcQueueFamilyIndex: u32 = 0xFFFFFFFF,
        dstQueueFamilyIndex: u32 = 0xFFFFFFFF,
        image: u64,
        subresourceRange: VkSubRange = .{},
    };

    const to_clear = VkImgBarrier{ .srcAccessMask = 0, .dstAccessMask = 0x1000, .oldLayout = 0, .newLayout = 7, .image = img };
    vk_thunks.thunkVkCmdPipelineBarrier(cb, 1, 0x1000, 0, 0, null, 0, null, 1, &to_clear);

    const range = VkSubRange{};
    vk_thunks.thunkVkCmdClearColorImage(cb, img, 7, &g_ctx_last_clear_rgba, 1, &range);

    const to_present = VkImgBarrier{ .srcAccessMask = 0x1000, .dstAccessMask = 0, .oldLayout = 7, .newLayout = 1000001002, .image = img };
    vk_thunks.thunkVkCmdPipelineBarrier(cb, 0x1000, 0x2000, 0, 0, null, 0, null, 1, &to_present);

    if (vk_thunks.thunkVkEndCommandBuffer(cb) != VK_SUCCESS) return;

    var f_arr = [_]u64{g_d3d11_vk.fence};
    _ = vk_thunks.thunkVkResetFences(dev, 1, &f_arr);
    const VkSubmitInfo = extern struct {
        sType: u32 = 4,
        pNext: ?*const anyopaque = null,
        waitSemaphoreCount: u32 = 0,
        pWaitSemaphores: ?*const anyopaque = null,
        pWaitDstStageMask: ?*const anyopaque = null,
        commandBufferCount: u32 = 1,
        pCommandBuffers: *const ?*anyopaque,
        signalSemaphoreCount: u32 = 0,
        pSignalSemaphores: ?*const anyopaque = null,
    };
    var cb_ptr: ?*anyopaque = cb;
    const si = VkSubmitInfo{ .pCommandBuffers = &cb_ptr };
    if (vk_thunks.thunkVkQueueSubmit(queue, 1, &si, g_d3d11_vk.fence) == VK_SUCCESS) {
        _ = vk_thunks.thunkVkWaitForFences(dev, 1, &f_arr, 1, 5_000_000_000);
        const VkPresentInfo = extern struct {
            sType: u32 = 1000001001,
            pNext: ?*const anyopaque = null,
            waitSemaphoreCount: u32 = 0,
            pWaitSemaphores: ?*const anyopaque = null,
            swapchainCount: u32 = 1,
            pSwapchains: *const u64,
            pImageIndices: *const u32,
            pResults: ?*i32 = null,
        };
        const pi = VkPresentInfo{ .pSwapchains = &g_d3d11_vk.swapchain, .pImageIndices = &img_idx };
        _ = vk_thunks.thunkVkQueuePresentKHR(queue, &pi);
        g_d3d11_vk.frames_presented += 1;
    }
}

fn swapChainGetDevice(_: *anyopaque, _: ?*const anyopaque, pp_dev: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (pp_dev) |d| d.* = &g_d3d11_dev_obj;
    return S_OK;
}

fn swapChainPresent(_: *anyopaque, _: u32, _: u32) callconv(win64_cc) i32 {
    executeVulkanClearAndPresent();
    return S_OK;
}

fn swapChainGetBuffer(_: *anyopaque, _: u32, _: ?*const anyopaque, pp_surf: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (pp_surf) |s| s.* = &g_d3d11_resource_obj;
    return S_OK;
}

const g_swapchain_vtbl = SwapChainVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRefStatic,
    .Release = comReleaseStatic,
    .SetPrivateData = comSetPrivateData,
    .SetPrivateDataInterface = comSetPrivateDataInterface,
    .GetPrivateData = comGetPrivateData,
    .GetParent = comGetParent,
    .GetDevice = swapChainGetDevice,
    .Present = swapChainPresent,
    .GetBuffer = swapChainGetBuffer,
};

var g_swapchain_obj = SwapChainComObject{
    .lpVtbl = &g_swapchain_vtbl,
    .ref_count = 1,
};

fn factoryAddRef(self: *anyopaque) callconv(win64_cc) u32 {
    const obj: *FactoryComObject = @ptrCast(@alignCast(self));
    obj.ref_count +|= 1;
    return obj.ref_count;
}

fn factoryRelease(self: *anyopaque) callconv(win64_cc) u32 {
    const obj: *FactoryComObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) obj.ref_count -= 1;
    return obj.ref_count;
}

fn factoryEnumAdapters(_: *anyopaque, idx: u32, pp_adapter: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = pp_adapter orelse return E_INVALIDARG;
    ensureVulkanAdaptersQueried();
    if (idx >= g_gpu_count) {
        out.* = null;
        return DXGI_ERROR_NOT_FOUND;
    }
    out.* = &g_adapter_objs[idx];
    return S_OK;
}

fn factoryMakeWindowAssociation(self: *anyopaque, hwnd: usize, flags: u32) callconv(win64_cc) i32 {
    const obj: *FactoryComObject = @ptrCast(@alignCast(self));
    obj.assoc_hwnd = hwnd;
    obj.assoc_flags = flags;
    return S_OK;
}

fn factoryGetWindowAssociation(self: *anyopaque, p_hwnd: ?*usize) callconv(win64_cc) i32 {
    const out = p_hwnd orelse return E_INVALIDARG;
    const obj: *FactoryComObject = @ptrCast(@alignCast(self));
    out.* = obj.assoc_hwnd;
    return S_OK;
}

fn factoryCreateSwapChain(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, pp_sc: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = pp_sc orelse return E_INVALIDARG;
    out.* = &g_swapchain_obj;
    return S_OK;
}

fn factoryCreateSoftwareAdapter(_: *anyopaque, _: usize, pp_adapter: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = pp_adapter orelse return E_INVALIDARG;
    ensureVulkanAdaptersQueried();
    out.* = &g_adapter_objs[0];
    return S_OK;
}

fn factoryIsCurrent(_: *anyopaque) callconv(win64_cc) i32 {
    return 1;
}

const g_factory_vtbl = FactoryVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = factoryAddRef,
    .Release = factoryRelease,
    .SetPrivateData = comSetPrivateData,
    .SetPrivateDataInterface = comSetPrivateDataInterface,
    .GetPrivateData = comGetPrivateData,
    .GetParent = comGetParent,
    .EnumAdapters = factoryEnumAdapters,
    .MakeWindowAssociation = factoryMakeWindowAssociation,
    .GetWindowAssociation = factoryGetWindowAssociation,
    .CreateSwapChain = factoryCreateSwapChain,
    .CreateSoftwareAdapter = factoryCreateSoftwareAdapter,
    .EnumAdapters1 = factoryEnumAdapters,
    .IsCurrent = factoryIsCurrent,
};

var g_factory_obj = FactoryComObject{
    .lpVtbl = &g_factory_vtbl,
    .ref_count = 1,
    .assoc_hwnd = 0,
    .assoc_flags = 0,
};

// ---- D3D11 COM Objects (ID3D11Device, ID3D11DeviceContext, Resource/RTV) ----

pub const D3D11ResourceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetDevice: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) void,
};

const D3D11ResourceObj = extern struct {
    lpVtbl: *const D3D11ResourceVtbl,
    kind: u32, // 1=Buffer, 2=Texture2D, 3=RTV
    byte_width: u32,
    width: u32,
    height: u32,
};

fn d3d11ChildGetDevice(_: *anyopaque, pp_dev: ?*?*anyopaque) callconv(win64_cc) void {
    if (pp_dev) |d| d.* = &g_d3d11_dev_obj;
}

const g_d3d11_res_vtbl = D3D11ResourceVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRefStatic,
    .Release = comReleaseStatic,
    .GetDevice = d3d11ChildGetDevice,
};

var g_d3d11_resource_obj = D3D11ResourceObj{
    .lpVtbl = &g_d3d11_res_vtbl,
    .kind = 2,
    .byte_width = 0,
    .width = 640,
    .height = 480,
};

var g_d3d11_resources: [64]D3D11ResourceObj = @splat(.{
    .lpVtbl = &g_d3d11_res_vtbl,
    .kind = 0,
    .byte_width = 0,
    .width = 0,
    .height = 0,
});
var g_d3d11_res_cursor: usize = 0;

fn allocD3D11Resource(kind: u32, byte_width: u32, w: u32, h: u32) *D3D11ResourceObj {
    const idx = g_d3d11_res_cursor % g_d3d11_resources.len;
    g_d3d11_res_cursor +%= 1;
    g_d3d11_resources[idx] = .{
        .lpVtbl = &g_d3d11_res_vtbl,
        .kind = kind,
        .byte_width = byte_width,
        .width = w,
        .height = h,
    };
    return &g_d3d11_resources[idx];
}

pub const D3D11BufferDesc = extern struct {
    ByteWidth: u32,
    Usage: u32,
    BindFlags: u32,
    CPUAccessFlags: u32,
    MiscFlags: u32,
    StructureByteStride: u32,
};

pub const D3D11Texture2DDesc = extern struct {
    Width: u32,
    Height: u32,
    MipLevels: u32,
    ArraySize: u32,
    Format: u32,
    SampleCount: u32,
    SampleQuality: u32,
    Usage: u32,
    BindFlags: u32,
    CPUAccessFlags: u32,
    MiscFlags: u32,
};

fn d3d11StubHr(_: *anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}

fn d3d11StubVoid(_: *anyopaque) callconv(win64_cc) void {}

fn d3d11CreateBuffer(
    _: *anyopaque,
    p_desc: ?*const D3D11BufferDesc,
    _: ?*const anyopaque,
    pp_buf: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    const desc = p_desc orelse return E_INVALIDARG;
    const obj = allocD3D11Resource(1, desc.ByteWidth, 0, 0);
    if (pp_buf) |out| out.* = obj;
    return S_OK;
}

fn d3d11CreateTexture2D(
    _: *anyopaque,
    p_desc: ?*const D3D11Texture2DDesc,
    _: ?*const anyopaque,
    pp_tex: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    const desc = p_desc orelse return E_INVALIDARG;
    const obj = allocD3D11Resource(2, desc.Width * desc.Height * 4, desc.Width, desc.Height);
    if (pp_tex) |out| out.* = obj;
    return S_OK;
}

fn d3d11CreateRenderTargetView(
    _: *anyopaque,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    pp_rtv: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    const obj = allocD3D11Resource(3, 0, 0, 0);
    if (pp_rtv) |out| out.* = obj;
    return S_OK;
}

fn d3d11GetFeatureLevel(_: *anyopaque) callconv(win64_cc) u32 {
    return D3D_FEATURE_LEVEL_11_1;
}

fn d3d11GetCreationFlags(_: *anyopaque) callconv(win64_cc) u32 {
    return 0;
}

fn d3d11GetDeviceRemovedReason(_: *anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}

fn d3d11GetImmediateContext(_: *anyopaque, pp_ctx: ?*?*anyopaque) callconv(win64_cc) void {
    if (pp_ctx) |out| out.* = &g_d3d11_ctx_obj;
}

// Standard Windows ID3D11Device COM vtable layout (slots 0..40)
pub const D3D11DeviceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    CreateBuffer: *const fn (*anyopaque, ?*const D3D11BufferDesc, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    CreateTexture1D: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateTexture2D: *const fn (*anyopaque, ?*const D3D11Texture2DDesc, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    CreateTexture3D: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateShaderResourceView: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateUnorderedAccessView: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    CreateDepthStencilView: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateInputLayout: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateVertexShader: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateGeometryShader: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateGeometryShaderWithStreamOutput: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreatePixelShader: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateHullShader: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateDomainShader: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateComputeShader: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateClassLinkage: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateBlendState: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateDepthStencilState: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateRasterizerState: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateSamplerState: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateQuery: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreatePredicate: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateCounter: *const fn (*anyopaque) callconv(win64_cc) i32,
    CreateDeferredContext: *const fn (*anyopaque) callconv(win64_cc) i32,
    OpenSharedResource: *const fn (*anyopaque) callconv(win64_cc) i32,
    CheckFormatSupport: *const fn (*anyopaque) callconv(win64_cc) i32,
    CheckMultisampleQualityLevels: *const fn (*anyopaque) callconv(win64_cc) i32,
    CheckCounterInfo: *const fn (*anyopaque) callconv(win64_cc) i32,
    CheckCounter: *const fn (*anyopaque) callconv(win64_cc) i32,
    CheckFeatureSupport: *const fn (*anyopaque) callconv(win64_cc) i32,
    GetPrivateData: *const fn (*anyopaque, ?*const anyopaque, ?*u32, ?*anyopaque) callconv(win64_cc) i32,
    SetPrivateData: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win64_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    GetFeatureLevel: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetCreationFlags: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win64_cc) i32,
    GetImmediateContext: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) void,
};

pub const D3D11DeviceObj = extern struct {
    lpVtbl: *const D3D11DeviceVtbl,
    feature_level: u32,
    ref_count: u32,
};

var g_ctx_draw_calls: u64 = 0;
var g_ctx_clear_calls: u64 = 0;
var g_ctx_flush_calls: u64 = 0;
var g_ctx_last_clear_rgba: [4]f32 = .{ 0, 0, 0, 0 };

fn d3d11CtxDraw(_: *anyopaque, _: u32, _: u32) callconv(win64_cc) void {
    g_ctx_draw_calls +%= 1;
}

fn d3d11CtxClearRtv(_: *anyopaque, _: ?*anyopaque, color_rgba: ?*const [4]f32) callconv(win64_cc) void {
    g_ctx_clear_calls +%= 1;
    if (color_rgba) |c| g_ctx_last_clear_rgba = c.*;
}

fn d3d11CtxFlush(_: *anyopaque) callconv(win64_cc) void {
    g_ctx_flush_calls +%= 1;
}

// Standard Windows ID3D11DeviceContext COM vtable layout (slots 0..111)
pub const D3D11DeviceContextVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win64_cc) i32, // 0
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32, // 1
    Release: *const fn (*anyopaque) callconv(win64_cc) u32, // 2
    GetDevice: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) void, // 3
    GetPrivateData: *const fn (*anyopaque, ?*const anyopaque, ?*u32, ?*anyopaque) callconv(win64_cc) i32, // 4
    SetPrivateData: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win64_cc) i32, // 5
    SetPrivateDataInterface: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque) callconv(win64_cc) i32, // 6
    _slots_7_to_12: [6]*const fn (*anyopaque) callconv(win64_cc) void, // 7..12
    Draw: *const fn (*anyopaque, u32, u32) callconv(win64_cc) void, // 13
    _slots_14_to_49: [36]*const fn (*anyopaque) callconv(win64_cc) void, // 14..49
    ClearRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const [4]f32) callconv(win64_cc) void, // 50
    _slots_51_to_110: [60]*const fn (*anyopaque) callconv(win64_cc) void, // 51..110
    Flush: *const fn (*anyopaque) callconv(win64_cc) void, // 111
};

pub const D3D11DeviceContextObj = extern struct {
    lpVtbl: *const D3D11DeviceContextVtbl,
    ref_count: u32,
};

const g_d3d11_dev_vtbl = D3D11DeviceVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRefStatic,
    .Release = comReleaseStatic,
    .CreateBuffer = d3d11CreateBuffer,
    .CreateTexture1D = d3d11StubHr,
    .CreateTexture2D = d3d11CreateTexture2D,
    .CreateTexture3D = d3d11StubHr,
    .CreateShaderResourceView = d3d11StubHr,
    .CreateUnorderedAccessView = d3d11StubHr,
    .CreateRenderTargetView = d3d11CreateRenderTargetView,
    .CreateDepthStencilView = d3d11StubHr,
    .CreateInputLayout = d3d11StubHr,
    .CreateVertexShader = d3d11StubHr,
    .CreateGeometryShader = d3d11StubHr,
    .CreateGeometryShaderWithStreamOutput = d3d11StubHr,
    .CreatePixelShader = d3d11StubHr,
    .CreateHullShader = d3d11StubHr,
    .CreateDomainShader = d3d11StubHr,
    .CreateComputeShader = d3d11StubHr,
    .CreateClassLinkage = d3d11StubHr,
    .CreateBlendState = d3d11StubHr,
    .CreateDepthStencilState = d3d11StubHr,
    .CreateRasterizerState = d3d11StubHr,
    .CreateSamplerState = d3d11StubHr,
    .CreateQuery = d3d11StubHr,
    .CreatePredicate = d3d11StubHr,
    .CreateCounter = d3d11StubHr,
    .CreateDeferredContext = d3d11StubHr,
    .OpenSharedResource = d3d11StubHr,
    .CheckFormatSupport = d3d11StubHr,
    .CheckMultisampleQualityLevels = d3d11StubHr,
    .CheckCounterInfo = d3d11StubHr,
    .CheckCounter = d3d11StubHr,
    .CheckFeatureSupport = d3d11StubHr,
    .GetPrivateData = comGetPrivateData,
    .SetPrivateData = comSetPrivateData,
    .SetPrivateDataInterface = comSetPrivateDataInterface,
    .GetFeatureLevel = d3d11GetFeatureLevel,
    .GetCreationFlags = d3d11GetCreationFlags,
    .GetDeviceRemovedReason = d3d11GetDeviceRemovedReason,
    .GetImmediateContext = d3d11GetImmediateContext,
};

var g_d3d11_dev_obj = D3D11DeviceObj{
    .lpVtbl = &g_d3d11_dev_vtbl,
    .feature_level = D3D_FEATURE_LEVEL_11_1,
    .ref_count = 1,
};

const g_d3d11_ctx_vtbl = D3D11DeviceContextVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRefStatic,
    .Release = comReleaseStatic,
    .GetDevice = d3d11ChildGetDevice,
    .GetPrivateData = comGetPrivateData,
    .SetPrivateData = comSetPrivateData,
    .SetPrivateDataInterface = comSetPrivateDataInterface,
    ._slots_7_to_12 = @splat(d3d11StubVoid),
    .Draw = d3d11CtxDraw,
    ._slots_14_to_49 = @splat(d3d11StubVoid),
    .ClearRenderTargetView = d3d11CtxClearRtv,
    ._slots_51_to_110 = @splat(d3d11StubVoid),
    .Flush = d3d11CtxFlush,
};

var g_d3d11_ctx_obj = D3D11DeviceContextObj{
    .lpVtbl = &g_d3d11_ctx_vtbl,
    .ref_count = 1,
};

// ---- Exported DXGI & D3D11 Win64 Thunks ----

pub fn thunkCreateDXGIFactory(_: ?*const anyopaque, pp_factory: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = pp_factory orelse return E_INVALIDARG;
    ensureVulkanAdaptersQueried();
    out.* = &g_factory_obj;
    return S_OK;
}

pub fn thunkCreateDXGIFactory1(riid: ?*const anyopaque, pp_factory: ?*?*anyopaque) callconv(win64_cc) i32 {
    return thunkCreateDXGIFactory(riid, pp_factory);
}

pub fn thunkCreateDXGIFactory2(_: u32, riid: ?*const anyopaque, pp_factory: ?*?*anyopaque) callconv(win64_cc) i32 {
    return thunkCreateDXGIFactory(riid, pp_factory);
}

pub fn thunkD3D11CreateDevice(
    _: ?*anyopaque,
    _: u32,
    _: usize,
    _: u32,
    _: ?[*]const u32,
    _: u32,
    _: u32,
    pp_dev: ?*?*anyopaque,
    p_fl: ?*u32,
    pp_ctx: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    ensureVulkanAdaptersQueried();
    if (pp_dev) |d| d.* = &g_d3d11_dev_obj;
    if (p_fl) |fl| fl.* = D3D_FEATURE_LEVEL_11_1;
    if (pp_ctx) |c| c.* = &g_d3d11_ctx_obj;
    return S_OK;
}

pub fn thunkD3D11CreateDeviceAndSwapChain(
    adp: ?*anyopaque,
    drv: u32,
    sw: usize,
    flags: u32,
    fls: ?[*]const u32,
    nfls: u32,
    sdk: u32,
    sc_desc_raw: ?*const anyopaque,
    pp_sc: ?*?*anyopaque,
    pp_dev: ?*?*anyopaque,
    p_fl: ?*u32,
    pp_ctx: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    if (sc_desc_raw) |raw| {
        const desc: *const DxgiSwapChainDescPrefix = @ptrCast(@alignCast(raw));
        initD3D11VulkanBackend(desc.output_window, desc.width, desc.height);
    } else {
        initD3D11VulkanBackend(0, 640, 480);
    }
    if (pp_sc) |s| s.* = &g_swapchain_obj;
    return thunkD3D11CreateDevice(adp, drv, sw, flags, fls, nfls, sdk, pp_dev, p_fl, pp_ctx);
}

// ============================================================================
// Part 2: Live GDI DIB Raster Win64 Thunks
// ============================================================================

pub const CLR_INVALID: u32 = 0xFFFFFFFF;
pub const SRCCOPY: u32 = 0x00CC0020;
pub const NOTSRCCOPY: u32 = 0x00330008;
pub const SRCINVERT: u32 = 0x00660046;
pub const BLACKNESS: u32 = 0x00000042;
pub const WHITENESS: u32 = 0x00FF0062;

pub const Rect = extern struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
};

pub const Point = extern struct {
    x: i32,
    y: i32,
};

pub const BitmapInfoHeader = extern struct {
    biSize: u32,
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16,
    biBitCount: u16,
    biCompression: u32,
    biSizeImage: u32,
    biXPelsPerMeter: i32,
    biYPelsPerMeter: i32,
    biClrUsed: u32,
    biClrImportant: u32,
};

pub const BitmapInfo = extern struct {
    bmiHeader: BitmapInfoHeader,
    bmiColors: [1]u32,
};

const DC_HANDLE_BASE: usize = 0x50000;
const BMP_HANDLE_BASE: usize = 0x51000;
const BRUSH_HANDLE_BASE: usize = 0x52000;

const GdiBitmap = struct {
    in_use: bool = false,
    width: u32 = 0,
    height: u32 = 0,
    top_down: bool = true,
    pixels: ?[]u32 = null,
};

const GdiBrush = struct {
    in_use: bool = false,
    colorref: u32 = 0,
};

const GdiDc = struct {
    in_use: bool = false,
    bitmap_handle: usize = 0,
    brush_handle: usize = 0,
    pen_colorref: u32 = 0x00000000,
    cur_x: i32 = 0,
    cur_y: i32 = 0,
};

var g_dcs: [64]GdiDc = @splat(.{});
var g_bitmaps: [64]GdiBitmap = @splat(.{});
var g_brushes: [64]GdiBrush = @splat(.{});

fn colorrefToBgra(cr: u32) u32 {
    const r = cr & 0xFF;
    const g = (cr >> 8) & 0xFF;
    const b = (cr >> 16) & 0xFF;
    return 0xFF000000 | (r << 16) | (g << 8) | b;
}

fn bgraToColorref(bgra: u32) u32 {
    const b = bgra & 0xFF;
    const g = (bgra >> 8) & 0xFF;
    const r = (bgra >> 16) & 0xFF;
    return (b << 16) | (g << 8) | r;
}

fn lookupDc(hdc: usize) ?*GdiDc {
    if (hdc < DC_HANDLE_BASE or hdc >= DC_HANDLE_BASE + g_dcs.len) return null;
    const dc = &g_dcs[hdc - DC_HANDLE_BASE];
    return if (dc.in_use) dc else null;
}

fn lookupBitmap(hbmp: usize) ?*GdiBitmap {
    if (hbmp < BMP_HANDLE_BASE or hbmp >= BMP_HANDLE_BASE + g_bitmaps.len) return null;
    const bmp = &g_bitmaps[hbmp - BMP_HANDLE_BASE];
    return if (bmp.in_use) bmp else null;
}

fn lookupBrush(hbr: usize) ?*GdiBrush {
    if (hbr < BRUSH_HANDLE_BASE or hbr >= BRUSH_HANDLE_BASE + g_brushes.len) return null;
    const br = &g_brushes[hbr - BRUSH_HANDLE_BASE];
    return if (br.in_use) br else null;
}

fn dcBitmap(hdc: usize) ?*GdiBitmap {
    const dc = lookupDc(hdc) orelse return null;
    return lookupBitmap(dc.bitmap_handle);
}

fn bmpRowIndex(bmp: *const GdiBitmap, y: u32) usize {
    return if (bmp.top_down) @as(usize, y) else @as(usize, bmp.height - 1 - y);
}

fn bmpPutRaw(bmp: *GdiBitmap, x: i32, y: i32, bgra: u32) bool {
    if (x < 0 or y < 0) return false;
    const ux: u32 = @intCast(x);
    const uy: u32 = @intCast(y);
    if (ux >= bmp.width or uy >= bmp.height) return false;
    const px = bmp.pixels orelse return false;
    px[bmpRowIndex(bmp, uy) * bmp.width + ux] = bgra;
    return true;
}

fn bmpGetRaw(bmp: *const GdiBitmap, x: i32, y: i32) ?u32 {
    if (x < 0 or y < 0) return null;
    const ux: u32 = @intCast(x);
    const uy: u32 = @intCast(y);
    if (ux >= bmp.width or uy >= bmp.height) return null;
    const px = bmp.pixels orelse return null;
    return px[bmpRowIndex(bmp, uy) * bmp.width + ux];
}

pub fn thunkCreateCompatibleDC(_: usize) callconv(win64_cc) usize {
    for (&g_dcs, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            return DC_HANDLE_BASE + i;
        }
    }
    return 0;
}

pub fn thunkDeleteDC(hdc: usize) callconv(win64_cc) i32 {
    const dc = lookupDc(hdc) orelse return 0;
    dc.* = .{};
    return 1;
}

pub fn thunkCreateDIBSection(
    _: usize,
    pbmi: ?*const BitmapInfo,
    _: u32,
    ppv_bits: ?*?*anyopaque,
    _: usize,
    _: u32,
) callconv(win64_cc) usize {
    const bmi = pbmi orelse return 0;
    const w_raw = bmi.bmiHeader.biWidth;
    const h_raw = bmi.bmiHeader.biHeight;
    if (w_raw <= 0 or h_raw == 0) return 0;
    const w: u32 = @intCast(w_raw);
    const top_down = h_raw < 0;
    const h: u32 = @intCast(if (h_raw < 0) -h_raw else h_raw);
    if (w > 16384 or h > 16384) return 0;

    const count: usize = @as(usize, w) * @as(usize, h);
    for (&g_bitmaps, 0..) |*slot, i| {
        if (!slot.in_use) {
            const pixels = std.heap.c_allocator.alloc(u32, count) catch return 0;
            @memset(pixels, 0);
            slot.* = .{
                .in_use = true,
                .width = w,
                .height = h,
                .top_down = top_down,
                .pixels = pixels,
            };
            if (ppv_bits) |out| out.* = pixels.ptr;
            return BMP_HANDLE_BASE + i;
        }
    }
    return 0;
}

pub fn thunkCreateSolidBrush(color: u32) callconv(win64_cc) usize {
    for (&g_brushes, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .colorref = color & 0x00FFFFFF };
            return BRUSH_HANDLE_BASE + i;
        }
    }
    return 0;
}

pub fn thunkSelectObject(hdc: usize, hobj: usize) callconv(win64_cc) usize {
    const dc = lookupDc(hdc) orelse return 0;
    if (lookupBitmap(hobj) != null) {
        const prev = dc.bitmap_handle;
        dc.bitmap_handle = hobj;
        return prev;
    }
    if (lookupBrush(hobj) != null) {
        const prev = dc.brush_handle;
        dc.brush_handle = hobj;
        return prev;
    }
    return 0;
}

pub fn thunkDeleteObject(hobj: usize) callconv(win64_cc) i32 {
    if (lookupBitmap(hobj)) |bmp| {
        if (bmp.pixels) |px| std.heap.c_allocator.free(px);
        bmp.* = .{};
        return 1;
    }
    if (lookupBrush(hobj)) |br| {
        br.* = .{};
        return 1;
    }
    return 0;
}

pub fn thunkSetPixel(hdc: usize, x: i32, y: i32, color: u32) callconv(win64_cc) u32 {
    const bmp = dcBitmap(hdc) orelse return CLR_INVALID;
    const clean = color & 0x00FFFFFF;
    if (!bmpPutRaw(bmp, x, y, colorrefToBgra(clean))) return CLR_INVALID;
    return clean;
}

pub fn thunkGetPixel(hdc: usize, x: i32, y: i32) callconv(win64_cc) u32 {
    const bmp = dcBitmap(hdc) orelse return CLR_INVALID;
    const raw = bmpGetRaw(bmp, x, y) orelse return CLR_INVALID;
    return bgraToColorref(raw);
}

pub fn thunkFillRect(hdc: usize, lprc: ?*const Rect, hbr: usize) callconv(win64_cc) i32 {
    const bmp = dcBitmap(hdc) orelse return 0;
    const r = lprc orelse return 0;
    const bgra: u32 = if (lookupBrush(hbr)) |br| colorrefToBgra(br.colorref) else 0xFFFFFFFF;
    const x0 = @max(0, r.left);
    const y0 = @max(0, r.top);
    const x1 = @min(@as(i32, @intCast(bmp.width)), r.right);
    const y1 = @min(@as(i32, @intCast(bmp.height)), r.bottom);
    if (x1 <= x0 or y1 <= y0) return 1;
    var py = y0;
    while (py < y1) : (py += 1) {
        var px = x0;
        while (px < x1) : (px += 1) {
            _ = bmpPutRaw(bmp, px, py, bgra);
        }
    }
    return 1;
}

pub fn thunkBitBlt(
    hdc_dst: usize,
    dx: i32,
    dy: i32,
    w: i32,
    h: i32,
    hdc_src: usize,
    sx: i32,
    sy: i32,
    rop: u32,
) callconv(win64_cc) i32 {
    const dst = dcBitmap(hdc_dst) orelse return 0;
    if (w <= 0 or h <= 0) return 1;

    if (rop == BLACKNESS or rop == WHITENESS) {
        const fill: u32 = if (rop == BLACKNESS) 0xFF000000 else 0xFFFFFFFF;
        var row: i32 = 0;
        while (row < h) : (row += 1) {
            var col: i32 = 0;
            while (col < w) : (col += 1) {
                _ = bmpPutRaw(dst, dx + col, dy + row, fill);
            }
        }
        return 1;
    }

    const src = dcBitmap(hdc_src) orelse return 0;
    const same_bmp = (dst == src);
    const y_rev = same_bmp and dy > sy;
    const x_rev = same_bmp and dx > sx;

    var r_idx: i32 = 0;
    while (r_idx < h) : (r_idx += 1) {
        const row = if (y_rev) (h - 1 - r_idx) else r_idx;
        var c_idx: i32 = 0;
        while (c_idx < w) : (c_idx += 1) {
            const col = if (x_rev) (w - 1 - c_idx) else c_idx;
            const sp = bmpGetRaw(src, sx + col, sy + row) orelse continue;
            const dp = bmpGetRaw(dst, dx + col, dy + row) orelse continue;
            const out: u32 = switch (rop) {
                SRCCOPY => sp,
                NOTSRCCOPY => 0xFF000000 | (~sp & 0x00FFFFFF),
                SRCINVERT => 0xFF000000 | ((sp ^ dp) & 0x00FFFFFF),
                else => sp,
            };
            _ = bmpPutRaw(dst, dx + col, dy + row, out);
        }
    }
    return 1;
}

fn drawBresenham(bmp: *GdiBitmap, x0_in: i32, y0_in: i32, x1: i32, y1: i32, bgra: u32) void {
    var x0 = x0_in;
    var y0 = y0_in;
    const dx: i32 = @intCast(@abs(x1 - x0));
    const sx: i32 = if (x0 < x1) 1 else -1;
    const dy: i32 = -@as(i32, @intCast(@abs(y1 - y0)));
    const sy: i32 = if (y0 < y1) 1 else -1;
    var err = dx + dy;
    while (true) {
        _ = bmpPutRaw(bmp, x0, y0, bgra);
        if (x0 == x1 and y0 == y1) break;
        const e2 = 2 * err;
        if (e2 >= dy) {
            err += dy;
            x0 += sx;
        }
        if (e2 <= dx) {
            err += dx;
            y0 += sy;
        }
    }
}

pub fn thunkRectangle(hdc: usize, left: i32, top: i32, right: i32, bottom: i32) callconv(win64_cc) i32 {
    const dc = lookupDc(hdc) orelse return 0;
    const bmp = lookupBitmap(dc.bitmap_handle) orelse return 0;
    if (right <= left or bottom <= top) return 1;

    const fill_bgra: u32 = if (lookupBrush(dc.brush_handle)) |br| colorrefToBgra(br.colorref) else 0xFFFFFFFF;
    var py = top;
    while (py < bottom) : (py += 1) {
        var px = left;
        while (px < right) : (px += 1) {
            _ = bmpPutRaw(bmp, px, py, fill_bgra);
        }
    }
    const border_bgra = colorrefToBgra(dc.pen_colorref);
    drawBresenham(bmp, left, top, right - 1, top, border_bgra);
    drawBresenham(bmp, left, bottom - 1, right - 1, bottom - 1, border_bgra);
    drawBresenham(bmp, left, top, left, bottom - 1, border_bgra);
    drawBresenham(bmp, right - 1, top, right - 1, bottom - 1, border_bgra);
    return 1;
}

pub fn thunkMoveToEx(hdc: usize, x: i32, y: i32, lppt: ?*Point) callconv(win64_cc) i32 {
    const dc = lookupDc(hdc) orelse return 0;
    if (lppt) |pt| pt.* = .{ .x = dc.cur_x, .y = dc.cur_y };
    dc.cur_x = x;
    dc.cur_y = y;
    return 1;
}

pub fn thunkLineTo(hdc: usize, x: i32, y: i32) callconv(win64_cc) i32 {
    const dc = lookupDc(hdc) orelse return 0;
    const bmp = lookupBitmap(dc.bitmap_handle) orelse return 0;
    drawBresenham(bmp, dc.cur_x, dc.cur_y, x, y, colorrefToBgra(dc.pen_colorref));
    dc.cur_x = x;
    dc.cur_y = y;
    return 1;
}

// ============================================================================
// Part 3: Live CRT Extended Win64 Thunks
// ============================================================================

pub const Win64CmpFn = *const fn (*const anyopaque, *const anyopaque) callconv(win64_cc) i32;

fn swapBytes(a: [*]u8, b: [*]u8, size: usize) void {
    for (0..size) |i| {
        const tmp = a[i];
        a[i] = b[i];
        b[i] = tmp;
    }
}

fn siftDown(base: [*]u8, root_in: usize, end: usize, size: usize, cmp: Win64CmpFn) void {
    var root = root_in;
    while (root * 2 + 1 < end) {
        const left = root * 2 + 1;
        var swap_idx = root;
        if (cmp(base + swap_idx * size, base + left * size) < 0) swap_idx = left;
        if (left + 1 < end and cmp(base + swap_idx * size, base + (left + 1) * size) < 0) swap_idx = left + 1;
        if (swap_idx == root) return;
        swapBytes(base + root * size, base + swap_idx * size, size);
        root = swap_idx;
    }
}

pub fn thunkQsort(base_opt: ?*anyopaque, count: usize, size: usize, cmp_opt: ?Win64CmpFn) callconv(win64_cc) void {
    if (count < 2 or size == 0) return;
    const base: [*]u8 = @ptrCast(base_opt orelse return);
    const cmp = cmp_opt orelse return;

    var start: usize = count / 2;
    while (start > 0) {
        start -= 1;
        siftDown(base, start, count, size, cmp);
    }
    var end: usize = count;
    while (end > 1) {
        end -= 1;
        swapBytes(base, base + end * size, size);
        siftDown(base, 0, end, size, cmp);
    }
}

pub fn thunkBsearch(
    key_opt: ?*const anyopaque,
    base_opt: ?*const anyopaque,
    count: usize,
    size: usize,
    cmp_opt: ?Win64CmpFn,
) callconv(win64_cc) ?*anyopaque {
    const key = key_opt orelse return null;
    const base: [*]const u8 = @ptrCast(base_opt orelse return null);
    const cmp = cmp_opt orelse return null;
    if (count == 0 or size == 0) return null;

    var lo: usize = 0;
    var hi: usize = count;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const elem: *const anyopaque = @ptrCast(base + mid * size);
        const c = cmp(key, elem);
        if (c == 0) return @constCast(elem);
        if (c < 0) hi = mid else lo = mid + 1;
    }
    return null;
}

fn digitValue(c: u8) ?u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'z') return 10 + (c - 'a');
    if (c >= 'A' and c <= 'Z') return 10 + (c - 'A');
    return null;
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0B or c == 0x0C;
}

pub fn thunkStrtod(nptr: ?[*:0]const u8, endptr: ?*?[*:0]const u8) callconv(win64_cc) f64 {
    const s = nptr orelse {
        if (endptr) |ep| ep.* = null;
        return 0.0;
    };
    var i: usize = 0;
    while (isSpace(s[i])) : (i += 1) {}

    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    var val: f64 = 0.0;
    var any = false;
    while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
        val = val * 10.0 + @as(f64, @floatFromInt(s[i] - '0'));
        any = true;
    }
    if (s[i] == '.') {
        i += 1;
        var scale: f64 = 0.1;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            val += @as(f64, @floatFromInt(s[i] - '0')) * scale;
            scale *= 0.1;
            any = true;
        }
    }
    if (any and (s[i] == 'e' or s[i] == 'E')) {
        const exp_mark = i;
        i += 1;
        var eneg = false;
        if (s[i] == '-') {
            eneg = true;
            i += 1;
        } else if (s[i] == '+') {
            i += 1;
        }
        var exp_digits = false;
        var exp: i32 = 0;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            exp = exp * 10 + @as(i32, s[i] - '0');
            exp_digits = true;
        }
        if (exp_digits) {
            if (eneg) exp = -exp;
            val *= std.math.pow(f64, 10.0, @floatFromInt(exp));
        } else {
            i = exp_mark;
        }
    }
    if (endptr) |ep| ep.* = if (!any) s else @ptrCast(s + i);
    return if (neg) -val else val;
}

fn parseUintBase(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base_in: i32, out_neg: *bool) u64 {
    var i: usize = 0;
    while (isSpace(s[i])) : (i += 1) {}
    out_neg.* = false;
    if (s[i] == '-') {
        out_neg.* = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    var base: u32 = if (base_in == 0) blk: {
        if (s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
            i += 2;
            break :blk 16;
        }
        if (s[i] == '0') break :blk 8;
        break :blk 10;
    } else @intCast(@max(2, @min(36, base_in)));

    if (base == 16 and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) i += 2;
    if (base < 2 or base > 36) base = 10;

    var acc: u64 = 0;
    const start_digits = i;
    while (s[i] != 0) : (i += 1) {
        const dv = digitValue(s[i]) orelse break;
        if (dv >= base) break;
        acc = acc *| base +| dv;
    }
    if (endptr) |ep| ep.* = if (i == start_digits) s else @ptrCast(s + i);
    return acc;
}

pub fn thunkStrtoll(nptr: ?[*:0]const u8, endptr: ?*?[*:0]const u8, base: i32) callconv(win64_cc) i64 {
    const s = nptr orelse return 0;
    var neg = false;
    const acc = parseUintBase(s, endptr, base, &neg);
    if (neg) {
        if (acc >= @as(u64, 1) << 63) return std.math.minInt(i64);
        return -@as(i64, @intCast(acc));
    }
    if (acc >= @as(u64, 1) << 63) return std.math.maxInt(i64);
    return @intCast(acc);
}

pub fn thunkStrtoull(nptr: ?[*:0]const u8, endptr: ?*?[*:0]const u8, base: i32) callconv(win64_cc) u64 {
    const s = nptr orelse return 0;
    var neg = false;
    const acc = parseUintBase(s, endptr, base, &neg);
    return if (neg) 0 -% acc else acc;
}

pub fn thunkAtoi(nptr: ?[*:0]const u8) callconv(win64_cc) i32 {
    const v = thunkStrtoll(nptr, null, 10);
    return @truncate(v);
}

pub fn thunkWcslen(s_opt: ?[*:0]const u16) callconv(win64_cc) usize {
    const s = s_opt orelse return 0;
    var n: usize = 0;
    while (s[n] != 0) : (n += 1) {}
    return n;
}

pub fn thunkWcscmp(a_opt: ?[*:0]const u16, b_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const a = a_opt orelse return if (b_opt == null) 0 else -1;
    const b = b_opt orelse return 1;
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(i32, a[i]) - @as(i32, b[i]);
}

pub fn thunkWcsncpy(dst_opt: ?[*]u16, src_opt: ?[*:0]const u16, n: usize) callconv(win64_cc) ?[*]u16 {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return dst;
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) dst[i] = src[i];
    while (i < n) : (i += 1) dst[i] = 0;
    return dst;
}

pub fn thunkMemcpy(dst_opt: ?[*]u8, src_opt: ?[*]const u8, n: usize) callconv(win64_cc) ?[*]u8 {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return dst;
    for (0..n) |i| dst[i] = src[i];
    return dst;
}

pub fn thunkMemmove(dst_opt: ?[*]u8, src_opt: ?[*]const u8, n: usize) callconv(win64_cc) ?[*]u8 {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return dst;
    if (@intFromPtr(dst) == @intFromPtr(src) or n == 0) return dst;
    if (@intFromPtr(dst) < @intFromPtr(src)) {
        for (0..n) |i| dst[i] = src[i];
    } else {
        var i = n;
        while (i > 0) {
            i -= 1;
            dst[i] = src[i];
        }
    }
    return dst;
}

pub fn thunkMemset(dst_opt: ?[*]u8, c: i32, n: usize) callconv(win64_cc) ?[*]u8 {
    const dst = dst_opt orelse return null;
    const byte: u8 = @truncate(@as(u32, @bitCast(c)));
    for (0..n) |i| dst[i] = byte;
    return dst;
}

pub fn thunkMemcmp(a_opt: ?[*]const u8, b_opt: ?[*]const u8, n: usize) callconv(win64_cc) i32 {
    const a = a_opt orelse return if (b_opt == null) 0 else -1;
    const b = b_opt orelse return 1;
    for (0..n) |i| {
        if (a[i] != b[i]) return @as(i32, a[i]) - @as(i32, b[i]);
    }
    return 0;
}

pub fn thunkStrlen(s_opt: ?[*:0]const u8) callconv(win64_cc) usize {
    const s = s_opt orelse return 0;
    var n: usize = 0;
    while (s[n] != 0) : (n += 1) {}
    return n;
}

pub fn thunkStrcmp(a_opt: ?[*:0]const u8, b_opt: ?[*:0]const u8) callconv(win64_cc) i32 {
    const a = a_opt orelse return if (b_opt == null) 0 else -1;
    const b = b_opt orelse return 1;
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(i32, a[i]) - @as(i32, b[i]);
}

pub fn thunkStrncmp(a_opt: ?[*:0]const u8, b_opt: ?[*:0]const u8, n: usize) callconv(win64_cc) i32 {
    const a = a_opt orelse return if (b_opt == null) 0 else -1;
    const b = b_opt orelse return 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (a[i] != b[i] or a[i] == 0) return @as(i32, a[i]) - @as(i32, b[i]);
    }
    return 0;
}

pub fn thunkStrchr(s_opt: ?[*:0]const u8, c: i32) callconv(win64_cc) ?[*:0]const u8 {
    const s = s_opt orelse return null;
    const target: u8 = @truncate(@as(u32, @bitCast(c)));
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == target) return @ptrCast(s + i);
        if (s[i] == 0) return null;
    }
}

pub fn thunkStrstr(hay_opt: ?[*:0]const u8, needle_opt: ?[*:0]const u8) callconv(win64_cc) ?[*:0]const u8 {
    const hay = hay_opt orelse return null;
    const needle = needle_opt orelse return hay;
    if (needle[0] == 0) return hay;
    var i: usize = 0;
    while (hay[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (needle[j] != 0 and hay[i + j] == needle[j]) : (j += 1) {}
        if (needle[j] == 0) return @ptrCast(hay + i);
    }
    return null;
}

// ============================================================================
// Part 4: Unified Thunk Resolver
// ============================================================================

pub const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    switch (domain) {
        .dxgi_d3d => {
            const map = .{
                .{ "CreateDXGIFactory", @intFromPtr(&thunkCreateDXGIFactory) },
                .{ "CreateDXGIFactory1", @intFromPtr(&thunkCreateDXGIFactory1) },
                .{ "CreateDXGIFactory2", @intFromPtr(&thunkCreateDXGIFactory2) },
                .{ "D3D11CreateDevice", @intFromPtr(&thunkD3D11CreateDevice) },
                .{ "D3D11CreateDeviceAndSwapChain", @intFromPtr(&thunkD3D11CreateDeviceAndSwapChain) },
            };
            inline for (map) |entry| {
                if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
            }
            return null;
        },
        .gdi_dwm => {
            const map = .{
                .{ "CreateCompatibleDC", @intFromPtr(&thunkCreateCompatibleDC) },
                .{ "DeleteDC", @intFromPtr(&thunkDeleteDC) },
                .{ "CreateDIBSection", @intFromPtr(&thunkCreateDIBSection) },
                .{ "SelectObject", @intFromPtr(&thunkSelectObject) },
                .{ "SetPixel", @intFromPtr(&thunkSetPixel) },
                .{ "GetPixel", @intFromPtr(&thunkGetPixel) },
                .{ "BitBlt", @intFromPtr(&thunkBitBlt) },
                .{ "Rectangle", @intFromPtr(&thunkRectangle) },
                .{ "MoveToEx", @intFromPtr(&thunkMoveToEx) },
                .{ "LineTo", @intFromPtr(&thunkLineTo) },
            };
            inline for (map) |entry| {
                if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
            }
            return null;
        },
        .crt, .ntdll => {
            const map = .{
                .{ "qsort", @intFromPtr(&thunkQsort) },
                .{ "bsearch", @intFromPtr(&thunkBsearch) },
                .{ "strtod", @intFromPtr(&thunkStrtod) },
                .{ "strtoll", @intFromPtr(&thunkStrtoll) },
                .{ "strtoull", @intFromPtr(&thunkStrtoull) },
                .{ "atoi", @intFromPtr(&thunkAtoi) },
                .{ "wcslen", @intFromPtr(&thunkWcslen) },
                .{ "wcscmp", @intFromPtr(&thunkWcscmp) },
                .{ "wcsncpy", @intFromPtr(&thunkWcsncpy) },
                .{ "memcpy", @intFromPtr(&thunkMemcpy) },
                .{ "memmove", @intFromPtr(&thunkMemmove) },
                .{ "memset", @intFromPtr(&thunkMemset) },
                .{ "memcmp", @intFromPtr(&thunkMemcmp) },
                .{ "strlen", @intFromPtr(&thunkStrlen) },
                .{ "strcmp", @intFromPtr(&thunkStrcmp) },
                .{ "strncmp", @intFromPtr(&thunkStrncmp) },
                .{ "strchr", @intFromPtr(&thunkStrchr) },
                .{ "strstr", @intFromPtr(&thunkStrstr) },
            };
            inline for (map) |entry| {
                if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
            }
            return null;
        },
        else => return null,
    }
}

pub fn resolveDxgiCrtThunk(func_name: []const u8) ?usize {
    const map = .{
        // DXGI + D3D11
        .{ "CreateDXGIFactory", @intFromPtr(&thunkCreateDXGIFactory) },
        .{ "CreateDXGIFactory1", @intFromPtr(&thunkCreateDXGIFactory1) },
        .{ "CreateDXGIFactory2", @intFromPtr(&thunkCreateDXGIFactory2) },
        .{ "D3D11CreateDevice", @intFromPtr(&thunkD3D11CreateDevice) },
        .{ "D3D11CreateDeviceAndSwapChain", @intFromPtr(&thunkD3D11CreateDeviceAndSwapChain) },
        // GDI DIB Raster
        .{ "CreateCompatibleDC", @intFromPtr(&thunkCreateCompatibleDC) },
        .{ "DeleteDC", @intFromPtr(&thunkDeleteDC) },
        .{ "CreateDIBSection", @intFromPtr(&thunkCreateDIBSection) },
        .{ "SelectObject", @intFromPtr(&thunkSelectObject) },
        .{ "SetPixel", @intFromPtr(&thunkSetPixel) },
        .{ "GetPixel", @intFromPtr(&thunkGetPixel) },
        .{ "BitBlt", @intFromPtr(&thunkBitBlt) },
        .{ "Rectangle", @intFromPtr(&thunkRectangle) },
        .{ "MoveToEx", @intFromPtr(&thunkMoveToEx) },
        .{ "LineTo", @intFromPtr(&thunkLineTo) },
        // CRT Extended
        .{ "qsort", @intFromPtr(&thunkQsort) },
        .{ "bsearch", @intFromPtr(&thunkBsearch) },
        .{ "strtod", @intFromPtr(&thunkStrtod) },
        .{ "strtoll", @intFromPtr(&thunkStrtoll) },
        .{ "strtoull", @intFromPtr(&thunkStrtoull) },
        .{ "atoi", @intFromPtr(&thunkAtoi) },
        .{ "wcslen", @intFromPtr(&thunkWcslen) },
        .{ "wcscmp", @intFromPtr(&thunkWcscmp) },
        .{ "wcsncpy", @intFromPtr(&thunkWcsncpy) },
        .{ "memcpy", @intFromPtr(&thunkMemcpy) },
        .{ "memmove", @intFromPtr(&thunkMemmove) },
        .{ "memset", @intFromPtr(&thunkMemset) },
        .{ "memcmp", @intFromPtr(&thunkMemcmp) },
        .{ "strlen", @intFromPtr(&thunkStrlen) },
        .{ "strcmp", @intFromPtr(&thunkStrcmp) },
        .{ "strncmp", @intFromPtr(&thunkStrncmp) },
        .{ "strchr", @intFromPtr(&thunkStrchr) },
        .{ "strstr", @intFromPtr(&thunkStrstr) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

// ============================================================================
// Unit Tests
// ============================================================================

fn testCmpI32(a: *const anyopaque, b: *const anyopaque) callconv(win64_cc) i32 {
    const pa: *const i32 = @ptrCast(@alignCast(a));
    const pb: *const i32 = @ptrCast(@alignCast(b));
    if (pa.* < pb.*) return -1;
    if (pa.* > pb.*) return 1;
    return 0;
}

test "DXGI-over-Vulkan adapter query and COM GetDesc1" {
    ensureVulkanAdaptersQueried();
    try std.testing.expect(getCachedGpuCount() >= 1);

    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, thunkCreateDXGIFactory1(null, &fac_ptr));
    const fac: *FactoryComObject = @ptrCast(@alignCast(fac_ptr.?));

    var adp_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, fac.lpVtbl.EnumAdapters1(fac_ptr.?, 0, &adp_ptr));
    const adp: *AdapterComObject = @ptrCast(@alignCast(adp_ptr.?));

    var desc1: DxgiAdapterDesc1 = undefined;
    try std.testing.expectEqual(S_OK, adp.lpVtbl.GetDesc1(adp_ptr.?, &desc1));
    try std.testing.expect(desc1.VendorId != 0);
    try std.testing.expect(desc1.Description[0] != 0);
    try std.testing.expect(desc1.DedicatedVideoMemory > 0 or desc1.SharedSystemMemory > 0);

    var desc0: DxgiAdapterDesc = undefined;
    try std.testing.expectEqual(S_OK, adp.lpVtbl.GetDesc(adp_ptr.?, &desc0));
    try std.testing.expectEqual(desc1.VendorId, desc0.VendorId);

    var missing: ?*anyopaque = null;
    try std.testing.expectEqual(DXGI_ERROR_NOT_FOUND, fac.lpVtbl.EnumAdapters1(fac_ptr.?, 99, &missing));
}

test "DXGI physical device scorer selects discrete supported GPU over iGPU and llvmpipe" {
    const vk13: u32 = (1 << 22) | (3 << 12);
    const hybrid_list = [_]PhysDevScoreCandidate{
        .{ .vendor_id = 0x10005, .device_id = 0, .device_type = 4, .api_version = vk13, .vram_bytes = 0 }, // llvmpipe at index 0
        .{ .vendor_id = 0x8086, .device_id = 0x3E92, .device_type = 1, .api_version = vk13, .vram_bytes = 0 }, // Intel Gen9.5 iGPU at index 1
        .{ .vendor_id = 0x10DE, .device_id = 0x1C03, .device_type = 2, .api_version = vk13, .vram_bytes = 6 * 1024 * 1024 * 1024 }, // GTX 1060 discrete at index 2
    };
    try std.testing.expectEqual(@as(?usize, 2), selectBestPhysicalDeviceIndex(&hybrid_list));

    const igpu_vs_cpu = [_]PhysDevScoreCandidate{
        .{ .vendor_id = 0x10005, .device_id = 0, .device_type = 4, .api_version = vk13, .vram_bytes = 0 },
        .{ .vendor_id = 0x8086, .device_id = 0x8A52, .device_type = 1, .api_version = vk13, .vram_bytes = 0 }, // Intel Gen11 iGPU
    };
    try std.testing.expectEqual(@as(?usize, 1), selectBestPhysicalDeviceIndex(&igpu_vs_cpu));
    try std.testing.expectEqual(@as(?usize, null), selectBestPhysicalDeviceIndex(&.{}));
}

test "D3D11CreateDevice and COM ID3D11Device/Context vtables" {
    var dev_ptr: ?*anyopaque = null;
    var ctx_ptr: ?*anyopaque = null;
    var fl: u32 = 0;
    try std.testing.expectEqual(S_OK, thunkD3D11CreateDevice(null, 1, 0, 0, null, 0, 7, &dev_ptr, &fl, &ctx_ptr));
    try std.testing.expectEqual(D3D_FEATURE_LEVEL_11_1, fl);

    const dev: *D3D11DeviceObj = @ptrCast(@alignCast(dev_ptr.?));
    try std.testing.expectEqual(D3D_FEATURE_LEVEL_11_1, dev.lpVtbl.GetFeatureLevel(dev_ptr.?));

    var buf_obj: ?*anyopaque = null;
    const bdesc = D3D11BufferDesc{ .ByteWidth = 256, .Usage = 0, .BindFlags = 1, .CPUAccessFlags = 0, .MiscFlags = 0, .StructureByteStride = 0 };
    try std.testing.expectEqual(S_OK, dev.lpVtbl.CreateBuffer(dev_ptr.?, &bdesc, null, &buf_obj));
    try std.testing.expect(buf_obj != null);

    var tex_obj: ?*anyopaque = null;
    const tdesc = D3D11Texture2DDesc{ .Width = 64, .Height = 64, .MipLevels = 1, .ArraySize = 1, .Format = 28, .SampleCount = 1, .SampleQuality = 0, .Usage = 0, .BindFlags = 0x20, .CPUAccessFlags = 0, .MiscFlags = 0 };
    try std.testing.expectEqual(S_OK, dev.lpVtbl.CreateTexture2D(dev_ptr.?, &tdesc, null, &tex_obj));
    try std.testing.expect(tex_obj != null);

    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, dev.lpVtbl.CreateRenderTargetView(dev_ptr.?, tex_obj, null, &rtv_obj));
    try std.testing.expect(rtv_obj != null);

    var imm_ctx: ?*anyopaque = null;
    dev.lpVtbl.GetImmediateContext(dev_ptr.?, &imm_ctx);
    try std.testing.expectEqual(ctx_ptr, imm_ctx);

    const ctx: *D3D11DeviceContextObj = @ptrCast(@alignCast(ctx_ptr.?));
    const clear_col = [4]f32{ 0.1, 0.2, 0.3, 1.0 };
    const clears_before = g_ctx_clear_calls;
    const draws_before = g_ctx_draw_calls;
    const flushes_before = g_ctx_flush_calls;
    ctx.lpVtbl.ClearRenderTargetView(ctx_ptr.?, rtv_obj, &clear_col);
    ctx.lpVtbl.Draw(ctx_ptr.?, 3, 0);
    ctx.lpVtbl.Flush(ctx_ptr.?);
    try std.testing.expectEqual(clears_before + 1, g_ctx_clear_calls);
    try std.testing.expectEqual(draws_before + 1, g_ctx_draw_calls);
    try std.testing.expectEqual(flushes_before + 1, g_ctx_flush_calls);
}

test "GDI DIB CreateCompatibleDC, CreateDIBSection, SetPixel, GetPixel, BitBlt, FillRect, LineTo" {
    const dc1 = thunkCreateCompatibleDC(0);
    const dc2 = thunkCreateCompatibleDC(0);
    try std.testing.expect(dc1 != 0 and dc2 != 0);

    var bmi = std.mem.zeroes(BitmapInfo);
    bmi.bmiHeader.biSize = @sizeOf(BitmapInfoHeader);
    bmi.bmiHeader.biWidth = 16;
    bmi.bmiHeader.biHeight = -16;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;

    var bits1: ?*anyopaque = null;
    var bits2: ?*anyopaque = null;
    const bmp1 = thunkCreateDIBSection(dc1, &bmi, 0, &bits1, 0, 0);
    const bmp2 = thunkCreateDIBSection(dc2, &bmi, 0, &bits2, 0, 0);
    try std.testing.expect(bmp1 != 0 and bmp2 != 0);
    try std.testing.expect(bits1 != null and bits2 != null);

    _ = thunkSelectObject(dc1, bmp1);
    _ = thunkSelectObject(dc2, bmp2);

    const brush = thunkCreateSolidBrush(0x00445566);
    const rc = Rect{ .left = 0, .top = 0, .right = 16, .bottom = 16 };
    try std.testing.expectEqual(@as(i32, 1), thunkFillRect(dc1, &rc, brush));
    try std.testing.expectEqual(@as(u32, 0x00445566), thunkGetPixel(dc1, 1, 1));

    try std.testing.expectEqual(@as(u32, 0x00112233), thunkSetPixel(dc1, 4, 4, 0x00112233));
    try std.testing.expectEqual(@as(i32, 1), thunkBitBlt(dc2, 0, 0, 16, 16, dc1, 0, 0, SRCCOPY));
    try std.testing.expectEqual(@as(u32, 0x00112233), thunkGetPixel(dc2, 4, 4));
    try std.testing.expectEqual(@as(u32, 0x00445566), thunkGetPixel(dc2, 1, 1));

    var prev_pt: Point = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkMoveToEx(dc2, 0, 0, &prev_pt));
    try std.testing.expectEqual(@as(i32, 1), thunkLineTo(dc2, 5, 5));
    try std.testing.expectEqual(@as(u32, 0x00000000), thunkGetPixel(dc2, 3, 3));

    try std.testing.expectEqual(@as(i32, 1), thunkDeleteObject(brush));
    try std.testing.expectEqual(@as(i32, 1), thunkDeleteObject(bmp1));
    try std.testing.expectEqual(@as(i32, 1), thunkDeleteObject(bmp2));
    try std.testing.expectEqual(@as(i32, 1), thunkDeleteDC(dc1));
    try std.testing.expectEqual(@as(i32, 1), thunkDeleteDC(dc2));
}

test "CRT extended Win64 qsort, bsearch, strtod, strtoll, string & mem routines" {
    var nums = [_]i32{ 42, -5, 19, 0, 7 };
    thunkQsort(&nums, nums.len, @sizeOf(i32), testCmpI32);
    try std.testing.expectEqualSlices(i32, &.{ -5, 0, 7, 19, 42 }, &nums);

    const key: i32 = 19;
    const found = thunkBsearch(&key, &nums, nums.len, @sizeOf(i32), testCmpI32);
    try std.testing.expect(found != null);
    const found_val: *const i32 = @ptrCast(@alignCast(found.?));
    try std.testing.expectEqual(@as(i32, 19), found_val.*);

    try std.testing.expectApproxEqAbs(@as(f64, 42.5), thunkStrtod("  42.5", null), 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, -1.25e3), thunkStrtod("-1.25e3", null), 1e-9);
    try std.testing.expectEqual(@as(i64, 0x1A2B), thunkStrtoll("0x1A2B", null, 0));
    try std.testing.expectEqual(@as(u64, 18446744073709551615), thunkStrtoull("18446744073709551615", null, 10));
    try std.testing.expectEqual(@as(i32, -1234), thunkAtoi(" -1234 "));

    const w1 = [_:0]u16{ 'V', 'o', 'd', 'k', 'a' };
    try std.testing.expectEqual(@as(usize, 5), thunkWcslen(&w1));
    var w2: [8]u16 = @splat(0);
    _ = thunkWcsncpy(&w2, &w1, 8);
    try std.testing.expectEqual(@as(i32, 0), thunkWcscmp(&w1, @ptrCast(&w2)));

    try std.testing.expect(thunkStrstr("hello vodka world", "vodka") != null);
    try std.testing.expect(thunkStrchr("abcde", 'c') != null);
    try std.testing.expect(resolveDxgiCrtThunk("CreateDXGIFactory1") != null);
    try std.testing.expect(resolveDxgiCrtThunk("BitBlt") != null);
    try std.testing.expect(resolveDxgiCrtThunk("qsort") != null);
}
