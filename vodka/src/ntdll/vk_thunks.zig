// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka Vulkan 1.4 + Wayland WSI Win64 <-> SysV ABI bridge (vulkan-1.dll -> libvulkan.so.1).
// Supports full DXVK/VKD3D GPU execution: Instance, PhysicalDevice, Device, Queue, CommandPool,
// CommandBuffer, Fence, Timeline Semaphore, Memory, Buffer, Image, Sampler, PipelineCache, QueryPool,
// Dynamic Rendering (Vulkan 1.3/1.4), Sync2, QueueSubmit2, and Win32->Wayland Swapchain WSI.
// Wake up, Tenno — bridging Win64 Vulkan commands straight through the Void to host ICD.

const std = @import("std");
const builtin = @import("builtin");
const gui_thunks = @import("gui_thunks.zig");
const vendor_quirks = @import("vk_vendor_quirks");

var g_host_quirks: ?vendor_quirks.WsiQuirks = null;

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const PROT_EXEC: c_int = 4;
const MAP_PRIVATE: c_int = 2;
const MAP_ANONYMOUS: c_int = if (builtin.os.tag == .freebsd) 0x1000 else 0x20;
const MAP_FAILED: usize = std.math.maxInt(usize);
extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;

pub const VK_SUCCESS: i32 = 0;
pub const VK_NOT_READY: i32 = 1;
pub const VK_TIMEOUT: i32 = 2;
pub const VK_INCOMPLETE: i32 = 5;
pub const VK_ERROR_OUT_OF_HOST_MEMORY: i32 = -1;
pub const VK_ERROR_INITIALIZATION_FAILED: i32 = -3;
pub const VK_ERROR_EXTENSION_NOT_PRESENT: i32 = -7;

pub const VK_API_VERSION_1_4: u32 = (1 << 22) | (4 << 12);

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;

pub const VkInstanceCreateInfo = extern struct {
    sType: u32,
    pNext: ?*const anyopaque,
    flags: u32,
    pApplicationInfo: ?*const anyopaque,
    enabledLayerCount: u32,
    ppEnabledLayerNames: ?[*]const [*:0]const u8,
    enabledExtensionCount: u32,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8,
};

pub const VkExtensionProperties = extern struct {
    extensionName: [256]u8,
    specVersion: u32,
};

pub const VkWin32SurfaceCreateInfoKHR = extern struct {
    sType: u32,
    pNext: ?*const anyopaque,
    flags: u32,
    hinstance: ?*anyopaque,
    hwnd: usize,
};

pub const VkExtent2D = extern struct {
    width: u32,
    height: u32,
};

pub const VkSurfaceCapabilitiesKHR = extern struct {
    minImageCount: u32,
    maxImageCount: u32,
    currentExtent: VkExtent2D,
    minImageExtent: VkExtent2D,
    maxImageExtent: VkExtent2D,
    maxImageArrayLayers: u32,
    supportedTransforms: u32,
    currentTransform: u32,
    supportedCompositeAlpha: u32,
    supportedUsageFlags: u32,
};

pub const VkSurfaceFormatKHR = extern struct {
    format: u32,
    colorSpace: u32,
};

pub const PrimaryGpuInfo = struct {
    name: [256]u8 = @splat(0),
    name_len: usize = 0,
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    vram_bytes: u64 = 0,
    api_version: u32 = 0,

    pub fn nameSlice(self: *const PrimaryGpuInfo) []const u8 {
        return self.name[0..self.name_len];
    }
};

const VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2: u32 = 1000059001;
const VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES: u32 = 1000196000;

const VkPhysicalDevicePropertiesRaw = extern struct {
    apiVersion: u32,
    driverVersion: u32,
    vendorID: u32,
    deviceID: u32,
    deviceType: u32,
    deviceName: [256]u8,
    pipelineCacheUUID: [16]u8,
    _pad_limits: u32 = 0,
    _limits_and_sparse: [128]u64 = @splat(0),
};

const VkPhysicalDeviceProperties2Raw = extern struct {
    sType: u32 = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2,
    pNext: ?*anyopaque = null,
    properties: VkPhysicalDevicePropertiesRaw = std.mem.zeroes(VkPhysicalDevicePropertiesRaw),
};

const VkPhysicalDeviceDriverPropertiesRaw = extern struct {
    sType: u32 = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES,
    pNext: ?*anyopaque = null,
    driverID: u32 = 0,
    driverName: [256]u8 = @splat(0),
    driverInfo: [256]u8 = @splat(0),
    conformanceVersion: [4]u8 = @splat(0),
};

const VkDeviceCreateInfo = extern struct {
    sType: u32,
    pNext: ?*const anyopaque,
    flags: u32,
    queueCreateInfoCount: u32,
    pQueueCreateInfos: ?*const anyopaque,
    enabledLayerCount: u32,
    ppEnabledLayerNames: ?[*]const [*:0]const u8,
    enabledExtensionCount: u32,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8,
    pEnabledFeatures: ?*const anyopaque,
};

comptime {
    if (@sizeOf(VkPhysicalDevicePropertiesRaw) < 824) @compileError("VkPhysicalDevicePropertiesRaw too small");
    if (@offsetOf(VkPhysicalDeviceProperties2Raw, "properties") != 16) @compileError("VkPhysicalDeviceProperties2Raw layout mismatch");
    if (@offsetOf(VkPhysicalDeviceDriverPropertiesRaw, "driverID") != 16) @compileError("VkPhysicalDeviceDriverPropertiesRaw driverID offset mismatch");
    if (@offsetOf(VkPhysicalDeviceDriverPropertiesRaw, "driverName") != 20) @compileError("VkPhysicalDeviceDriverPropertiesRaw driverName offset mismatch");
    if (@sizeOf(VkPhysicalDeviceDriverPropertiesRaw) != 536) @compileError("VkPhysicalDeviceDriverPropertiesRaw size mismatch");
    if (@sizeOf(VkDeviceCreateInfo) != 72) @compileError("VkDeviceCreateInfo size mismatch");
    if (@offsetOf(VkDeviceCreateInfo, "ppEnabledExtensionNames") != 56) @compileError("VkDeviceCreateInfo ppEnabledExtensionNames offset mismatch");
}

const VkMemoryTypeRaw = extern struct {
    propertyFlags: u32,
    heapIndex: u32,
};

const VkMemoryHeapRaw = extern struct {
    size: u64,
    flags: u32,
    _pad: u32 = 0,
};

const VkPhysicalDeviceMemoryPropertiesRaw = extern struct {
    memoryTypeCount: u32,
    memoryTypes: [32]VkMemoryTypeRaw,
    memoryHeapCount: u32,
    memoryHeaps: [16]VkMemoryHeapRaw,
};

const PfnVkGetDeviceProcAddr = *const fn (?*anyopaque, [*:0]const u8) callconv(.c) ?*anyopaque;
const PfnVkCreateXlibSurfaceKHR = *const fn (?*anyopaque, *const VkXlibSurfaceCreateInfoKHR, ?*const anyopaque, *u64) callconv(.c) i32;
const PfnVkCreateWaylandSurfaceKHR = *const fn (?*anyopaque, *const VkWaylandSurfaceCreateInfoKHR, ?*const anyopaque, *u64) callconv(.c) i32;
const PfnVkCreateSwapchainKHR = *const fn (?*anyopaque, *const anyopaque, ?*const anyopaque, *u64) callconv(.c) i32;
const PfnVkDestroySwapchainKHR = *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.c) void;
const PfnVkGetSwapchainImagesKHR = *const fn (?*anyopaque, u64, *u32, ?[*]u64) callconv(.c) i32;
const PfnVkAcquireNextImageKHR = *const fn (?*anyopaque, u64, u64, u64, u64, *u32) callconv(.c) i32;
const PfnVkQueuePresentKHR = *const fn (?*anyopaque, *const anyopaque) callconv(.c) i32;

const VkXlibSurfaceCreateInfoKHR = extern struct {
    sType: u32 = 1000004000,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    dpy: *anyopaque,
    window: u64,
};

comptime {
    if (@sizeOf(VkXlibSurfaceCreateInfoKHR) != 40) @compileError("VkXlibSurfaceCreateInfoKHR must be 40 bytes on LP64");
}

const VkWaylandSurfaceCreateInfoKHR = extern struct {
    sType: u32 = 1000006000,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    display: ?*anyopaque = null,
    surface: ?*anyopaque = null,
};

const VkSwapchainCreateInfoKHR = extern struct {
    sType: u32,
    pNext: ?*const anyopaque,
    flags: u32,
    surface: u64,
    minImageCount: u32,
    imageFormat: u32,
    imageColorSpace: u32,
    imageExtent: VkExtent2D,
    imageArrayLayers: u32,
    imageUsage: u32,
    imageSharingMode: u32,
    queueFamilyIndexCount: u32,
    pQueueFamilyIndices: ?[*]const u32,
    preTransform: u32,
    compositeAlpha: u32,
    presentMode: u32,
    clipped: u32,
    oldSwapchain: u64,
};

const VkExtent3D = extern struct { width: u32, height: u32, depth: u32 };
const VkImageCreateInfoRaw = extern struct {
    sType: u32 = 14,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    imageType: u32 = 1,
    format: u32 = 44,
    extent: VkExtent3D = .{ .width = 1280, .height = 720, .depth = 1 },
    mipLevels: u32 = 1,
    arrayLayers: u32 = 1,
    samples: u32 = 1,
    tiling: u32 = 0,
    usage: u32 = 0x13, // TRANSFER_SRC | TRANSFER_DST | COLOR_ATTACHMENT
    sharingMode: u32 = 0,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?[*]const u32 = null,
    initialLayout: u32 = 0,
};
const VkMemoryReqsRaw = extern struct { size: u64, alignment: u64, memoryTypeBits: u32 };
const VkMemoryAllocRaw = extern struct { sType: u32 = 5, pNext: ?*const anyopaque = null, allocationSize: u64, memoryTypeIndex: u32 };

const OffscreenSwapchain = struct {
    in_use: bool = false,
    id: u64 = 0,
    dev: ?*anyopaque = null,
    image_count: u32 = 2,
    images: [4]u64 = @splat(0),
    memories: [4]u64 = @splat(0),
    next_idx: u32 = 0,
    gpu_backed: bool = false,
};

var g_offscreen_swapchains: [16]OffscreenSwapchain = @splat(.{});

const PfnVkGetInstanceProcAddr = *const fn (?*anyopaque, [*:0]const u8) callconv(.c) ?*anyopaque;
const PfnVkEnumerateInstanceVersion = *const fn (*u32) callconv(.c) i32;
const PfnVkEnumerateInstanceExtensionProperties = *const fn (?[*:0]const u8, *u32, ?[*]VkExtensionProperties) callconv(.c) i32;
const PfnVkCreateInstance = *const fn (*const VkInstanceCreateInfo, ?*const anyopaque, *?*anyopaque) callconv(.c) i32;
const PfnVkDestroyInstance = *const fn (?*anyopaque, ?*const anyopaque) callconv(.c) void;
const PfnVkEnumeratePhysicalDevices = *const fn (?*anyopaque, *u32, ?[*]?*anyopaque) callconv(.c) i32;
const PfnVkGetPhysicalDeviceProperties = *const fn (?*anyopaque, *anyopaque) callconv(.c) void;
const PfnVkGetPhysicalDeviceFeatures = *const fn (?*anyopaque, *anyopaque) callconv(.c) void;
const PfnVkGetPhysicalDeviceMemoryProperties = *const fn (?*anyopaque, *anyopaque) callconv(.c) void;
const PfnVkGetPhysicalDeviceQueueFamilyProperties = *const fn (?*anyopaque, *u32, ?*anyopaque) callconv(.c) void;
const PfnVkGetPhysicalDeviceFormatProperties = *const fn (?*anyopaque, u32, *anyopaque) callconv(.c) void;
const PfnVkGetPhysicalDeviceImageFormatProperties = *const fn (?*anyopaque, u32, u32, u32, u32, u32, *anyopaque) callconv(.c) i32;
const PfnVkEnumerateDeviceExtensionProperties = *const fn (?*anyopaque, ?[*:0]const u8, *u32, ?[*]VkExtensionProperties) callconv(.c) i32;
const PfnVkCreateDevice = *const fn (?*anyopaque, *const anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.c) i32;
const PfnVkDestroyDevice = *const fn (?*anyopaque, ?*const anyopaque) callconv(.c) void;
const PfnVkGetDeviceQueue = *const fn (?*anyopaque, u32, u32, *?*anyopaque) callconv(.c) void;
const PfnVkDeviceWaitIdle = *const fn (?*anyopaque) callconv(.c) i32;
const PfnVkQueueWaitIdle = *const fn (?*anyopaque) callconv(.c) i32;
const PfnVkQueueSubmit = *const fn (?*anyopaque, u32, ?*const anyopaque, u64) callconv(.c) i32;
const PfnVkCreateObj64 = *const fn (?*anyopaque, *const anyopaque, ?*const anyopaque, *u64) callconv(.c) i32;
const PfnVkDestroyObj64 = *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.c) void;
const PfnVkResetCommandPool = *const fn (?*anyopaque, u64, u32) callconv(.c) i32;
const PfnVkResetCommandBuffer = *const fn (?*anyopaque, u32) callconv(.c) i32;
const PfnVkAllocateCommandBuffers = *const fn (?*anyopaque, *const anyopaque, [*]?*anyopaque) callconv(.c) i32;
const PfnVkFreeCommandBuffers = *const fn (?*anyopaque, u64, u32, [*]const ?*anyopaque) callconv(.c) void;
const PfnVkBeginCommandBuffer = *const fn (?*anyopaque, *const anyopaque) callconv(.c) i32;
const PfnVkEndCommandBuffer = *const fn (?*anyopaque) callconv(.c) i32;
const PfnVkWaitForFences = *const fn (?*anyopaque, u32, [*]const u64, u32, u64) callconv(.c) i32;
const PfnVkResetFences = *const fn (?*anyopaque, u32, [*]const u64) callconv(.c) i32;
const PfnVkGetFenceStatus = *const fn (?*anyopaque, u64) callconv(.c) i32;
const PfnVkGetSemaphoreCounterValue = *const fn (?*anyopaque, u64, *u64) callconv(.c) i32;
const PfnVkWaitSemaphores = *const fn (?*anyopaque, *const anyopaque, u64) callconv(.c) i32;
const PfnVkSignalSemaphore = *const fn (?*anyopaque, *const anyopaque) callconv(.c) i32;
const PfnVkGetBufferMemoryRequirements = *const fn (?*anyopaque, u64, *anyopaque) callconv(.c) void;
const PfnVkBindBufferMemory = *const fn (?*anyopaque, u64, u64, u64) callconv(.c) i32;
const PfnVkGetBufferDeviceAddress = *const fn (?*anyopaque, *const anyopaque) callconv(.c) u64;
const PfnVkMapMemory = *const fn (?*anyopaque, u64, u64, u64, u32, *?*anyopaque) callconv(.c) i32;
const PfnVkUnmapMemory = *const fn (?*anyopaque, u64) callconv(.c) void;
const PfnVkFlushMappedMemoryRanges = *const fn (?*anyopaque, u32, *const anyopaque) callconv(.c) i32;
const PfnVkCmdCopyBuffer = *const fn (?*anyopaque, u64, u64, u32, *const anyopaque) callconv(.c) void;
const PfnVkAllocateDescriptorSets = *const fn (?*anyopaque, *const anyopaque, [*]u64) callconv(.c) i32;
const PfnVkUpdateDescriptorSets = *const fn (?*anyopaque, u32, ?*const anyopaque, u32, ?*const anyopaque) callconv(.c) void;
const PfnVkCreateComputePipelines = *const fn (?*anyopaque, u64, u32, *const anyopaque, ?*const anyopaque, [*]u64) callconv(.c) i32;
const PfnVkCmdBindPipeline = *const fn (?*anyopaque, u32, u64) callconv(.c) void;
const PfnVkCmdBindDescriptorSets = *const fn (?*anyopaque, u32, u64, u32, u32, [*]const u64, u32, ?[*]const u32) callconv(.c) void;
const PfnVkCmdDispatch = *const fn (?*anyopaque, u32, u32, u32) callconv(.c) void;
const PfnVkCreateGraphicsPipelines = *const fn (?*anyopaque, u64, u32, *const anyopaque, ?*const anyopaque, [*]u64) callconv(.c) i32;
const PfnVkCmdBeginRenderPass = *const fn (?*anyopaque, *const anyopaque, u32) callconv(.c) void;
const PfnVkCmdEndRenderPass = *const fn (?*anyopaque) callconv(.c) void;
const PfnVkCmdBeginRendering = *const fn (?*anyopaque, *const anyopaque) callconv(.c) void;
const PfnVkCmdEndRendering = *const fn (?*anyopaque) callconv(.c) void;
const PfnVkCmdDraw = *const fn (?*anyopaque, u32, u32, u32, u32) callconv(.c) void;
const PfnVkCmdDrawIndexed = *const fn (?*anyopaque, u32, u32, u32, i32, u32) callconv(.c) void;
const PfnVkCmdBindVertexBuffers = *const fn (?*anyopaque, u32, u32, [*]const u64, [*]const u64) callconv(.c) void;
const PfnVkCmdBindIndexBuffer = *const fn (?*anyopaque, u64, u64, u32) callconv(.c) void;
const PfnVkCmdPushConstants = *const fn (?*anyopaque, u64, u32, u32, u32, *const anyopaque) callconv(.c) void;
const PfnVkCmdSetViewport = *const fn (?*anyopaque, u32, u32, *const anyopaque) callconv(.c) void;
const PfnVkCmdSetScissor = *const fn (?*anyopaque, u32, u32, *const anyopaque) callconv(.c) void;
const PfnVkCmdClearColorImage = *const fn (?*anyopaque, u64, u32, *const anyopaque, u32, *const anyopaque) callconv(.c) void;
const PfnVkCmdBlitImage = *const fn (?*anyopaque, u64, u32, u64, u32, u32, *const anyopaque, u32) callconv(.c) void;
const PfnVkCmdCopyImageToBuffer = *const fn (?*anyopaque, u64, u32, u64, u32, *const anyopaque) callconv(.c) void;
const PfnVkCmdCopyBufferToImage = *const fn (?*anyopaque, u64, u64, u32, u32, *const anyopaque) callconv(.c) void;
const PfnVkCmdPipelineBarrier = *const fn (?*anyopaque, u32, u32, u32, u32, ?*const anyopaque, u32, ?*const anyopaque, u32, ?*const anyopaque) callconv(.c) void;
const PfnVkCmdPipelineBarrier2 = *const fn (?*anyopaque, *const anyopaque) callconv(.c) void;
const PfnVkGetPipelineCacheData = *const fn (?*anyopaque, u64, *usize, ?*anyopaque) callconv(.c) i32;
const PfnVkGetQueryPoolResults = *const fn (?*anyopaque, u64, u32, u32, usize, *anyopaque, u64, u32) callconv(.c) i32;
const PfnVkCmdResetQueryPool = *const fn (?*anyopaque, u64, u32, u32) callconv(.c) void;
const PfnVkCmdBeginQuery = *const fn (?*anyopaque, u64, u32, u32) callconv(.c) void;
const PfnVkCmdEndQuery = *const fn (?*anyopaque, u64, u32) callconv(.c) void;
const PfnVkCmdWriteTimestamp = *const fn (?*anyopaque, u32, u64, u32) callconv(.c) void;
const PfnVkDestroySurfaceKHR = *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.c) void;
const PfnVkGetPhysicalDeviceSurfaceSupportKHR = *const fn (?*anyopaque, u32, u64, *u32) callconv(.c) i32;
const PfnVkGetPhysicalDeviceSurfaceCapabilitiesKHR = *const fn (?*anyopaque, u64, *VkSurfaceCapabilitiesKHR) callconv(.c) i32;
const PfnVkGetPhysicalDeviceSurfaceFormatsKHR = *const fn (?*anyopaque, u64, *u32, ?[*]VkSurfaceFormatKHR) callconv(.c) i32;
const PfnVkGetPhysicalDeviceSurfacePresentModesKHR = *const fn (?*anyopaque, u64, *u32, ?[*]u32) callconv(.c) i32;

const VkLoaderState = struct {
    loaded: bool = false,
    lib_handle: ?*anyopaque = null,
    get_instance_proc_addr: ?PfnVkGetInstanceProcAddr = null,
    enum_instance_version: ?PfnVkEnumerateInstanceVersion = null,
    enum_instance_exts: ?PfnVkEnumerateInstanceExtensionProperties = null,
    create_instance: ?PfnVkCreateInstance = null,
    destroy_instance: ?PfnVkDestroyInstance = null,
    enum_phys_devs: ?PfnVkEnumeratePhysicalDevices = null,
    get_phys_props: ?PfnVkGetPhysicalDeviceProperties = null,
    get_phys_props2: ?PfnVkGetPhysicalDeviceProperties = null,
    get_phys_feats: ?PfnVkGetPhysicalDeviceFeatures = null,
    get_phys_feats2: ?PfnVkGetPhysicalDeviceFeatures = null,
    get_phys_mem_props: ?PfnVkGetPhysicalDeviceMemoryProperties = null,
    get_phys_mem_props2: ?PfnVkGetPhysicalDeviceMemoryProperties = null,
    get_phys_qfam_props: ?PfnVkGetPhysicalDeviceQueueFamilyProperties = null,
    get_phys_fmt_props: ?PfnVkGetPhysicalDeviceFormatProperties = null,
    get_phys_fmt_props2: ?PfnVkGetPhysicalDeviceFormatProperties = null,
    get_phys_img_fmt_props: ?PfnVkGetPhysicalDeviceImageFormatProperties = null,
    enum_dev_exts: ?PfnVkEnumerateDeviceExtensionProperties = null,
    create_device: ?PfnVkCreateDevice = null,
    destroy_device: ?PfnVkDestroyDevice = null,
    get_device_queue: ?PfnVkGetDeviceQueue = null,
    device_wait_idle: ?PfnVkDeviceWaitIdle = null,
    queue_wait_idle: ?PfnVkQueueWaitIdle = null,
    queue_submit: ?PfnVkQueueSubmit = null,
    queue_submit2: ?PfnVkQueueSubmit = null,
    create_cmd_pool: ?PfnVkCreateObj64 = null,
    destroy_cmd_pool: ?PfnVkDestroyObj64 = null,
    reset_cmd_pool: ?PfnVkResetCommandPool = null,
    alloc_cmd_bufs: ?PfnVkAllocateCommandBuffers = null,
    free_cmd_bufs: ?PfnVkFreeCommandBuffers = null,
    begin_cmd_buf: ?PfnVkBeginCommandBuffer = null,
    end_cmd_buf: ?PfnVkEndCommandBuffer = null,
    reset_cmd_buf: ?PfnVkResetCommandBuffer = null,
    create_fence: ?PfnVkCreateObj64 = null,
    destroy_fence: ?PfnVkDestroyObj64 = null,
    wait_for_fences: ?PfnVkWaitForFences = null,
    reset_fences: ?PfnVkResetFences = null,
    get_fence_status: ?PfnVkGetFenceStatus = null,
    create_semaphore: ?PfnVkCreateObj64 = null,
    destroy_semaphore: ?PfnVkDestroyObj64 = null,
    get_sem_counter_val: ?PfnVkGetSemaphoreCounterValue = null,
    wait_semaphores: ?PfnVkWaitSemaphores = null,
    signal_semaphore: ?PfnVkSignalSemaphore = null,
    create_buffer: ?PfnVkCreateObj64 = null,
    destroy_buffer: ?PfnVkDestroyObj64 = null,
    get_buf_mem_reqs: ?PfnVkGetBufferMemoryRequirements = null,
    alloc_memory: ?PfnVkCreateObj64 = null,
    free_memory: ?PfnVkDestroyObj64 = null,
    bind_buf_mem: ?PfnVkBindBufferMemory = null,
    get_buf_dev_addr: ?PfnVkGetBufferDeviceAddress = null,
    map_memory: ?PfnVkMapMemory = null,
    unmap_memory: ?PfnVkUnmapMemory = null,
    flush_mapped_mem: ?PfnVkFlushMappedMemoryRanges = null,
    invalidate_mapped_mem: ?PfnVkFlushMappedMemoryRanges = null,
    cmd_copy_buffer: ?PfnVkCmdCopyBuffer = null,
    create_image: ?PfnVkCreateObj64 = null,
    destroy_image: ?PfnVkDestroyObj64 = null,
    get_img_mem_reqs: ?PfnVkGetBufferMemoryRequirements = null,
    bind_img_mem: ?PfnVkBindBufferMemory = null,
    create_sampler: ?PfnVkCreateObj64 = null,
    destroy_sampler: ?PfnVkDestroyObj64 = null,
    create_shader_mod: ?PfnVkCreateObj64 = null,
    destroy_shader_mod: ?PfnVkDestroyObj64 = null,
    create_pipe_layout: ?PfnVkCreateObj64 = null,
    destroy_pipe_layout: ?PfnVkDestroyObj64 = null,
    create_pipe_cache: ?PfnVkCreateObj64 = null,
    destroy_pipe_cache: ?PfnVkDestroyObj64 = null,
    get_pipe_cache_data: ?PfnVkGetPipelineCacheData = null,
    create_query_pool: ?PfnVkCreateObj64 = null,
    destroy_query_pool: ?PfnVkDestroyObj64 = null,
    get_query_pool_results: ?PfnVkGetQueryPoolResults = null,
    cmd_reset_query_pool: ?PfnVkCmdResetQueryPool = null,
    cmd_begin_query: ?PfnVkCmdBeginQuery = null,
    cmd_end_query: ?PfnVkCmdEndQuery = null,
    cmd_write_timestamp: ?PfnVkCmdWriteTimestamp = null,
    create_render_pass: ?PfnVkCreateObj64 = null,
    destroy_render_pass: ?PfnVkDestroyObj64 = null,
    create_framebuffer: ?PfnVkCreateObj64 = null,
    destroy_framebuffer: ?PfnVkDestroyObj64 = null,
    create_desc_set_layout: ?PfnVkCreateObj64 = null,
    destroy_desc_set_layout: ?PfnVkDestroyObj64 = null,
    create_desc_pool: ?PfnVkCreateObj64 = null,
    destroy_desc_pool: ?PfnVkDestroyObj64 = null,
    reset_desc_pool: ?PfnVkResetCommandPool = null,
    alloc_desc_sets: ?PfnVkAllocateDescriptorSets = null,
    update_desc_sets: ?PfnVkUpdateDescriptorSets = null,
    create_compute_pipes: ?PfnVkCreateComputePipelines = null,
    destroy_pipe: ?PfnVkDestroyObj64 = null,
    cmd_bind_pipe: ?PfnVkCmdBindPipeline = null,
    cmd_bind_desc_sets: ?PfnVkCmdBindDescriptorSets = null,
    cmd_dispatch: ?PfnVkCmdDispatch = null,
    create_image_view: ?PfnVkCreateObj64 = null,
    destroy_image_view: ?PfnVkDestroyObj64 = null,
    create_buffer_view: ?PfnVkCreateObj64 = null,
    destroy_buffer_view: ?PfnVkDestroyObj64 = null,
    create_gfx_pipes: ?PfnVkCreateGraphicsPipelines = null,
    cmd_begin_rp: ?PfnVkCmdBeginRenderPass = null,
    cmd_end_rp: ?PfnVkCmdEndRenderPass = null,
    cmd_begin_rendering: ?PfnVkCmdBeginRendering = null,
    cmd_end_rendering: ?PfnVkCmdEndRendering = null,
    cmd_draw: ?PfnVkCmdDraw = null,
    cmd_draw_indexed: ?PfnVkCmdDrawIndexed = null,
    cmd_bind_vertex_bufs: ?PfnVkCmdBindVertexBuffers = null,
    cmd_bind_index_buf: ?PfnVkCmdBindIndexBuffer = null,
    cmd_push_constants: ?PfnVkCmdPushConstants = null,
    cmd_set_viewport: ?PfnVkCmdSetViewport = null,
    cmd_set_scissor: ?PfnVkCmdSetScissor = null,
    cmd_clear_color_img: ?PfnVkCmdClearColorImage = null,
    cmd_blit_img: ?PfnVkCmdBlitImage = null,
    cmd_copy_img_to_buf: ?PfnVkCmdCopyImageToBuffer = null,
    cmd_copy_buf_to_img: ?PfnVkCmdCopyBufferToImage = null,
    cmd_barrier: ?PfnVkCmdPipelineBarrier = null,
    cmd_barrier2: ?PfnVkCmdPipelineBarrier2 = null,
    get_phys_surf_support: ?PfnVkGetPhysicalDeviceSurfaceSupportKHR = null,
    get_phys_surf_caps: ?PfnVkGetPhysicalDeviceSurfaceCapabilitiesKHR = null,
    get_phys_surf_formats: ?PfnVkGetPhysicalDeviceSurfaceFormatsKHR = null,
    get_phys_surf_present_modes: ?PfnVkGetPhysicalDeviceSurfacePresentModesKHR = null,
    get_device_proc_addr: ?PfnVkGetDeviceProcAddr = null,
    create_swapchain: ?PfnVkCreateSwapchainKHR = null,
    destroy_swapchain: ?PfnVkDestroySwapchainKHR = null,
    get_swapchain_images: ?PfnVkGetSwapchainImagesKHR = null,
    acquire_next_image: ?PfnVkAcquireNextImageKHR = null,
    queue_present: ?PfnVkQueuePresentKHR = null,
};

var g_vk: VkLoaderState = .{};
var g_next_surface_id: u64 = 0x564B_0001;
var g_next_swapchain_id: u64 = 0x5653_0001;

fn isSyntheticSurface(surface: u64) bool {
    return surface >= 0x564B_0000 and surface < 0x564B_FFFF;
}

fn sym(handle: *anyopaque, comptime T: type, name: [*:0]const u8) ?T {
    const p = dlsym(handle, name) orelse return null;
    return @ptrCast(@alignCast(p));
}

const multiarch_lib_dirs = if (builtin.os.tag == .freebsd) switch (builtin.cpu.arch) {
    .aarch64 => [_][]const u8{
        "/usr/local/lib/",
        "/usr/lib/",
        "/usr/local/lib64/",
    },
    else => [_][]const u8{
        "/usr/local/lib/",
        "/usr/lib/",
        "/usr/local/lib/nvidia/",
    },
} else switch (builtin.cpu.arch) {
    .x86 => [_][]const u8{
        "/usr/lib32/",
        "/usr/lib/i386-linux-gnu/",
        "/usr/lib/",
    },
    .aarch64 => [_][]const u8{
        "/usr/lib64/",
        "/usr/lib/aarch64-linux-gnu/",
        "/usr/lib/",
    },
    else => [_][]const u8{
        "/usr/lib64/", // Solus, Fedora, openSUSE
        "/usr/lib/x86_64-linux-gnu/", // Pop!_OS, Ubuntu, Debian
        "/usr/lib/", // Arch, Manjaro
        "/usr/lib64/nvidia/", // Solus NVIDIA
    },
};

pub fn dlopenMultiarch(sonames: []const [*:0]const u8, flags: c_int) ?*anyopaque {
    for (sonames) |name| {
        if (dlopen(name, flags)) |h| return h;
    }
    var path_buf: [256]u8 = undefined;
    for (sonames) |name| {
        const span = std.mem.span(name);
        for (multiarch_lib_dirs) |dir| {
            const full = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}{s}", .{ dir, span }) catch continue;
            path_buf[full.len] = 0;
            if (dlopen(@ptrCast(&path_buf), flags)) |h| return h;
        }
    }
    return null;
}

pub fn ensureVulkanLoaded() bool {
    if (g_vk.loaded) return g_vk.lib_handle != null;
    g_vk.loaded = true;

    const handle = dlopenMultiarch(&.{ "libvulkan.so.1", "libvulkan.so" }, RTLD_NOW | RTLD_LOCAL) orelse return false;
    g_vk.lib_handle = handle;

    g_vk.get_instance_proc_addr = sym(handle, PfnVkGetInstanceProcAddr, "vkGetInstanceProcAddr");
    g_vk.enum_instance_version = sym(handle, PfnVkEnumerateInstanceVersion, "vkEnumerateInstanceVersion");
    g_vk.enum_instance_exts = sym(handle, PfnVkEnumerateInstanceExtensionProperties, "vkEnumerateInstanceExtensionProperties");
    g_vk.create_instance = sym(handle, PfnVkCreateInstance, "vkCreateInstance");
    g_vk.destroy_instance = sym(handle, PfnVkDestroyInstance, "vkDestroyInstance");
    g_vk.enum_phys_devs = sym(handle, PfnVkEnumeratePhysicalDevices, "vkEnumeratePhysicalDevices");
    g_vk.get_phys_props = sym(handle, PfnVkGetPhysicalDeviceProperties, "vkGetPhysicalDeviceProperties");
    g_vk.get_phys_props2 = sym(handle, PfnVkGetPhysicalDeviceProperties, "vkGetPhysicalDeviceProperties2") orelse
        sym(handle, PfnVkGetPhysicalDeviceProperties, "vkGetPhysicalDeviceProperties2KHR");
    g_vk.get_phys_feats = sym(handle, PfnVkGetPhysicalDeviceFeatures, "vkGetPhysicalDeviceFeatures");
    g_vk.get_phys_feats2 = sym(handle, PfnVkGetPhysicalDeviceFeatures, "vkGetPhysicalDeviceFeatures2") orelse
        sym(handle, PfnVkGetPhysicalDeviceFeatures, "vkGetPhysicalDeviceFeatures2KHR");
    g_vk.get_phys_mem_props = sym(handle, PfnVkGetPhysicalDeviceMemoryProperties, "vkGetPhysicalDeviceMemoryProperties");
    g_vk.get_phys_mem_props2 = sym(handle, PfnVkGetPhysicalDeviceMemoryProperties, "vkGetPhysicalDeviceMemoryProperties2") orelse
        sym(handle, PfnVkGetPhysicalDeviceMemoryProperties, "vkGetPhysicalDeviceMemoryProperties2KHR");
    g_vk.get_phys_qfam_props = sym(handle, PfnVkGetPhysicalDeviceQueueFamilyProperties, "vkGetPhysicalDeviceQueueFamilyProperties");
    g_vk.get_phys_fmt_props = sym(handle, PfnVkGetPhysicalDeviceFormatProperties, "vkGetPhysicalDeviceFormatProperties");
    g_vk.get_phys_fmt_props2 = sym(handle, PfnVkGetPhysicalDeviceFormatProperties, "vkGetPhysicalDeviceFormatProperties2") orelse
        sym(handle, PfnVkGetPhysicalDeviceFormatProperties, "vkGetPhysicalDeviceFormatProperties2KHR");
    g_vk.get_phys_img_fmt_props = sym(handle, PfnVkGetPhysicalDeviceImageFormatProperties, "vkGetPhysicalDeviceImageFormatProperties");
    g_vk.enum_dev_exts = sym(handle, PfnVkEnumerateDeviceExtensionProperties, "vkEnumerateDeviceExtensionProperties");
    g_vk.create_device = sym(handle, PfnVkCreateDevice, "vkCreateDevice");
    g_vk.destroy_device = sym(handle, PfnVkDestroyDevice, "vkDestroyDevice");
    g_vk.get_device_queue = sym(handle, PfnVkGetDeviceQueue, "vkGetDeviceQueue");
    g_vk.device_wait_idle = sym(handle, PfnVkDeviceWaitIdle, "vkDeviceWaitIdle");
    g_vk.queue_wait_idle = sym(handle, PfnVkQueueWaitIdle, "vkQueueWaitIdle");
    g_vk.queue_submit = sym(handle, PfnVkQueueSubmit, "vkQueueSubmit");
    g_vk.queue_submit2 = sym(handle, PfnVkQueueSubmit, "vkQueueSubmit2") orelse
        sym(handle, PfnVkQueueSubmit, "vkQueueSubmit2KHR");
    g_vk.create_cmd_pool = sym(handle, PfnVkCreateObj64, "vkCreateCommandPool");
    g_vk.destroy_cmd_pool = sym(handle, PfnVkDestroyObj64, "vkDestroyCommandPool");
    g_vk.reset_cmd_pool = sym(handle, PfnVkResetCommandPool, "vkResetCommandPool");
    g_vk.alloc_cmd_bufs = sym(handle, PfnVkAllocateCommandBuffers, "vkAllocateCommandBuffers");
    g_vk.free_cmd_bufs = sym(handle, PfnVkFreeCommandBuffers, "vkFreeCommandBuffers");
    g_vk.begin_cmd_buf = sym(handle, PfnVkBeginCommandBuffer, "vkBeginCommandBuffer");
    g_vk.end_cmd_buf = sym(handle, PfnVkEndCommandBuffer, "vkEndCommandBuffer");
    g_vk.reset_cmd_buf = sym(handle, PfnVkResetCommandBuffer, "vkResetCommandBuffer");
    g_vk.create_fence = sym(handle, PfnVkCreateObj64, "vkCreateFence");
    g_vk.destroy_fence = sym(handle, PfnVkDestroyObj64, "vkDestroyFence");
    g_vk.wait_for_fences = sym(handle, PfnVkWaitForFences, "vkWaitForFences");
    g_vk.reset_fences = sym(handle, PfnVkResetFences, "vkResetFences");
    g_vk.get_fence_status = sym(handle, PfnVkGetFenceStatus, "vkGetFenceStatus");
    g_vk.create_semaphore = sym(handle, PfnVkCreateObj64, "vkCreateSemaphore");
    g_vk.destroy_semaphore = sym(handle, PfnVkDestroyObj64, "vkDestroySemaphore");
    g_vk.get_sem_counter_val = sym(handle, PfnVkGetSemaphoreCounterValue, "vkGetSemaphoreCounterValue") orelse
        sym(handle, PfnVkGetSemaphoreCounterValue, "vkGetSemaphoreCounterValueKHR");
    g_vk.wait_semaphores = sym(handle, PfnVkWaitSemaphores, "vkWaitSemaphores") orelse
        sym(handle, PfnVkWaitSemaphores, "vkWaitSemaphoresKHR");
    g_vk.signal_semaphore = sym(handle, PfnVkSignalSemaphore, "vkSignalSemaphore") orelse
        sym(handle, PfnVkSignalSemaphore, "vkSignalSemaphoreKHR");
    g_vk.create_buffer = sym(handle, PfnVkCreateObj64, "vkCreateBuffer");
    g_vk.destroy_buffer = sym(handle, PfnVkDestroyObj64, "vkDestroyBuffer");
    g_vk.get_buf_mem_reqs = sym(handle, PfnVkGetBufferMemoryRequirements, "vkGetBufferMemoryRequirements");
    g_vk.alloc_memory = sym(handle, PfnVkCreateObj64, "vkAllocateMemory");
    g_vk.free_memory = sym(handle, PfnVkDestroyObj64, "vkFreeMemory");
    g_vk.bind_buf_mem = sym(handle, PfnVkBindBufferMemory, "vkBindBufferMemory");
    g_vk.get_buf_dev_addr = sym(handle, PfnVkGetBufferDeviceAddress, "vkGetBufferDeviceAddress") orelse
        sym(handle, PfnVkGetBufferDeviceAddress, "vkGetBufferDeviceAddressKHR");
    g_vk.map_memory = sym(handle, PfnVkMapMemory, "vkMapMemory");
    g_vk.unmap_memory = sym(handle, PfnVkUnmapMemory, "vkUnmapMemory");
    g_vk.flush_mapped_mem = sym(handle, PfnVkFlushMappedMemoryRanges, "vkFlushMappedMemoryRanges");
    g_vk.invalidate_mapped_mem = sym(handle, PfnVkFlushMappedMemoryRanges, "vkInvalidateMappedMemoryRanges");
    g_vk.cmd_copy_buffer = sym(handle, PfnVkCmdCopyBuffer, "vkCmdCopyBuffer");
    g_vk.create_image = sym(handle, PfnVkCreateObj64, "vkCreateImage");
    g_vk.destroy_image = sym(handle, PfnVkDestroyObj64, "vkDestroyImage");
    g_vk.get_img_mem_reqs = sym(handle, PfnVkGetBufferMemoryRequirements, "vkGetImageMemoryRequirements");
    g_vk.bind_img_mem = sym(handle, PfnVkBindBufferMemory, "vkBindImageMemory");
    g_vk.create_sampler = sym(handle, PfnVkCreateObj64, "vkCreateSampler");
    g_vk.destroy_sampler = sym(handle, PfnVkDestroyObj64, "vkDestroySampler");
    g_vk.create_shader_mod = sym(handle, PfnVkCreateObj64, "vkCreateShaderModule");
    g_vk.destroy_shader_mod = sym(handle, PfnVkDestroyObj64, "vkDestroyShaderModule");
    g_vk.create_pipe_layout = sym(handle, PfnVkCreateObj64, "vkCreatePipelineLayout");
    g_vk.destroy_pipe_layout = sym(handle, PfnVkDestroyObj64, "vkDestroyPipelineLayout");
    g_vk.create_pipe_cache = sym(handle, PfnVkCreateObj64, "vkCreatePipelineCache");
    g_vk.destroy_pipe_cache = sym(handle, PfnVkDestroyObj64, "vkDestroyPipelineCache");
    g_vk.get_pipe_cache_data = sym(handle, PfnVkGetPipelineCacheData, "vkGetPipelineCacheData");
    g_vk.create_query_pool = sym(handle, PfnVkCreateObj64, "vkCreateQueryPool");
    g_vk.destroy_query_pool = sym(handle, PfnVkDestroyObj64, "vkDestroyQueryPool");
    g_vk.get_query_pool_results = sym(handle, PfnVkGetQueryPoolResults, "vkGetQueryPoolResults");
    g_vk.cmd_reset_query_pool = sym(handle, PfnVkCmdResetQueryPool, "vkCmdResetQueryPool");
    g_vk.cmd_begin_query = sym(handle, PfnVkCmdBeginQuery, "vkCmdBeginQuery");
    g_vk.cmd_end_query = sym(handle, PfnVkCmdEndQuery, "vkCmdEndQuery");
    g_vk.cmd_write_timestamp = sym(handle, PfnVkCmdWriteTimestamp, "vkCmdWriteTimestamp");
    g_vk.create_render_pass = sym(handle, PfnVkCreateObj64, "vkCreateRenderPass");
    g_vk.destroy_render_pass = sym(handle, PfnVkDestroyObj64, "vkDestroyRenderPass");
    g_vk.create_framebuffer = sym(handle, PfnVkCreateObj64, "vkCreateFramebuffer");
    g_vk.destroy_framebuffer = sym(handle, PfnVkDestroyObj64, "vkDestroyFramebuffer");
    g_vk.create_desc_set_layout = sym(handle, PfnVkCreateObj64, "vkCreateDescriptorSetLayout");
    g_vk.destroy_desc_set_layout = sym(handle, PfnVkDestroyObj64, "vkDestroyDescriptorSetLayout");
    g_vk.create_desc_pool = sym(handle, PfnVkCreateObj64, "vkCreateDescriptorPool");
    g_vk.destroy_desc_pool = sym(handle, PfnVkDestroyObj64, "vkDestroyDescriptorPool");
    g_vk.reset_desc_pool = sym(handle, PfnVkResetCommandPool, "vkResetDescriptorPool");
    g_vk.alloc_desc_sets = sym(handle, PfnVkAllocateDescriptorSets, "vkAllocateDescriptorSets");
    g_vk.update_desc_sets = sym(handle, PfnVkUpdateDescriptorSets, "vkUpdateDescriptorSets");
    g_vk.create_compute_pipes = sym(handle, PfnVkCreateComputePipelines, "vkCreateComputePipelines");
    g_vk.destroy_pipe = sym(handle, PfnVkDestroyObj64, "vkDestroyPipeline");
    g_vk.cmd_bind_pipe = sym(handle, PfnVkCmdBindPipeline, "vkCmdBindPipeline");
    g_vk.cmd_bind_desc_sets = sym(handle, PfnVkCmdBindDescriptorSets, "vkCmdBindDescriptorSets");
    g_vk.cmd_dispatch = sym(handle, PfnVkCmdDispatch, "vkCmdDispatch");
    g_vk.create_image_view = sym(handle, PfnVkCreateObj64, "vkCreateImageView");
    g_vk.destroy_image_view = sym(handle, PfnVkDestroyObj64, "vkDestroyImageView");
    g_vk.create_buffer_view = sym(handle, PfnVkCreateObj64, "vkCreateBufferView");
    g_vk.destroy_buffer_view = sym(handle, PfnVkDestroyObj64, "vkDestroyBufferView");
    g_vk.create_gfx_pipes = sym(handle, PfnVkCreateGraphicsPipelines, "vkCreateGraphicsPipelines");
    g_vk.cmd_begin_rp = sym(handle, PfnVkCmdBeginRenderPass, "vkCmdBeginRenderPass");
    g_vk.cmd_end_rp = sym(handle, PfnVkCmdEndRenderPass, "vkCmdEndRenderPass");
    g_vk.cmd_begin_rendering = sym(handle, PfnVkCmdBeginRendering, "vkCmdBeginRendering") orelse
        sym(handle, PfnVkCmdBeginRendering, "vkCmdBeginRenderingKHR");
    g_vk.cmd_end_rendering = sym(handle, PfnVkCmdEndRendering, "vkCmdEndRendering") orelse
        sym(handle, PfnVkCmdEndRendering, "vkCmdEndRenderingKHR");
    g_vk.cmd_draw = sym(handle, PfnVkCmdDraw, "vkCmdDraw");
    g_vk.cmd_draw_indexed = sym(handle, PfnVkCmdDrawIndexed, "vkCmdDrawIndexed");
    g_vk.cmd_bind_vertex_bufs = sym(handle, PfnVkCmdBindVertexBuffers, "vkCmdBindVertexBuffers");
    g_vk.cmd_bind_index_buf = sym(handle, PfnVkCmdBindIndexBuffer, "vkCmdBindIndexBuffer");
    g_vk.cmd_push_constants = sym(handle, PfnVkCmdPushConstants, "vkCmdPushConstants");
    g_vk.cmd_set_viewport = sym(handle, PfnVkCmdSetViewport, "vkCmdSetViewport");
    g_vk.cmd_set_scissor = sym(handle, PfnVkCmdSetScissor, "vkCmdSetScissor");
    g_vk.cmd_clear_color_img = sym(handle, PfnVkCmdClearColorImage, "vkCmdClearColorImage");
    g_vk.cmd_blit_img = sym(handle, PfnVkCmdBlitImage, "vkCmdBlitImage");
    g_vk.cmd_copy_img_to_buf = sym(handle, PfnVkCmdCopyImageToBuffer, "vkCmdCopyImageToBuffer");
    g_vk.cmd_copy_buf_to_img = sym(handle, PfnVkCmdCopyBufferToImage, "vkCmdCopyBufferToImage");
    g_vk.cmd_barrier = sym(handle, PfnVkCmdPipelineBarrier, "vkCmdPipelineBarrier");
    g_vk.cmd_barrier2 = sym(handle, PfnVkCmdPipelineBarrier2, "vkCmdPipelineBarrier2") orelse
        sym(handle, PfnVkCmdPipelineBarrier2, "vkCmdPipelineBarrier2KHR");
    g_vk.get_phys_surf_support = sym(handle, PfnVkGetPhysicalDeviceSurfaceSupportKHR, "vkGetPhysicalDeviceSurfaceSupportKHR");
    g_vk.get_phys_surf_caps = sym(handle, PfnVkGetPhysicalDeviceSurfaceCapabilitiesKHR, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR");
    g_vk.get_phys_surf_formats = sym(handle, PfnVkGetPhysicalDeviceSurfaceFormatsKHR, "vkGetPhysicalDeviceSurfaceFormatsKHR");
    g_vk.get_phys_surf_present_modes = sym(handle, PfnVkGetPhysicalDeviceSurfacePresentModesKHR, "vkGetPhysicalDeviceSurfacePresentModesKHR");
    g_vk.get_device_proc_addr = sym(handle, PfnVkGetDeviceProcAddr, "vkGetDeviceProcAddr");
    g_vk.create_swapchain = sym(handle, PfnVkCreateSwapchainKHR, "vkCreateSwapchainKHR");
    g_vk.destroy_swapchain = sym(handle, PfnVkDestroySwapchainKHR, "vkDestroySwapchainKHR");
    g_vk.get_swapchain_images = sym(handle, PfnVkGetSwapchainImagesKHR, "vkGetSwapchainImagesKHR");
    g_vk.acquire_next_image = sym(handle, PfnVkAcquireNextImageKHR, "vkAcquireNextImageKHR");
    g_vk.queue_present = sym(handle, PfnVkQueuePresentKHR, "vkQueuePresentKHR");
    return true;
}

fn envFlagEnabled(name: [*:0]const u8) bool {
    const raw = std.c.getenv(name) orelse return false;
    return raw[0] != 0 and raw[0] != '0';
}

pub fn isVendorHidden(vendor_id: u32, hide_nvidia: bool, hide_amd: bool) bool {
    if (hide_nvidia and vendor_id == vendor_quirks.PCI_VENDOR_NVIDIA) return true;
    if (hide_amd and vendor_id == vendor_quirks.PCI_VENDOR_AMD) return true;
    return false;
}

pub fn isVendorHiddenByEnv(vendor_id: u32) bool {
    return isVendorHidden(
        vendor_id,
        envFlagEnabled("VODKA_HIDE_NVIDIA_GPU"),
        envFlagEnabled("VODKA_HIDE_AMD_GPU"),
    );
}

fn queryPhysicalDeviceQuirks(
    pd: ?*anyopaque,
    props_out: ?*VkPhysicalDevicePropertiesRaw,
) ?vendor_quirks.WsiQuirks {
    if (pd == null) return null;
    const get_props = g_vk.get_phys_props orelse return null;
    var props: VkPhysicalDevicePropertiesRaw = std.mem.zeroes(VkPhysicalDevicePropertiesRaw);
    get_props(pd, &props);

    var driver_id: u32 = 0;
    var driver_name_buf: [256]u8 = @splat(0);
    var driver_name: []const u8 = "";

    const vk_1_1: u32 = (1 << 22) | (1 << 12);
    if (props.apiVersion >= vk_1_1) {
        if (g_vk.get_phys_props2) |get_props2| {
            var drv = VkPhysicalDeviceDriverPropertiesRaw{};
            var props2 = VkPhysicalDeviceProperties2Raw{
                .pNext = @ptrCast(&drv),
            };
            get_props2(pd, &props2);
            props = props2.properties;
            driver_id = drv.driverID;
            const dn = std.mem.sliceTo(&drv.driverName, 0);
            if (dn.len > 0) {
                @memcpy(driver_name_buf[0..dn.len], dn);
                driver_name = driver_name_buf[0..dn.len];
            }
        }
    }

    if (props_out) |out| out.* = props;
    return vendor_quirks.detectWsiQuirksWithDriverId(
        props.vendorID,
        props.deviceID,
        driver_id,
        driver_name,
        props.deviceType == 1,
    );
}

/// Host-callable live Vulkan GPU discovery helper.
/// Probes host libvulkan.so.1 for physical devices using vendor/tier/API/VRAM scoring
/// (discrete supported > iGPU > virtual > CPU), honors VODKA_HIDE_NVIDIA_GPU /
/// VODKA_HIDE_AMD_GPU, and queries VkPhysicalDeviceDriverProperties for real ICD detection.
pub fn queryPrimaryGpuInfo() ?PrimaryGpuInfo {
    if (!ensureVulkanLoaded()) return null;
    const create_inst = g_vk.create_instance orelse return null;
    const destroy_inst = g_vk.destroy_instance orelse return null;
    const enum_devs = g_vk.enum_phys_devs orelse return null;
    const get_props = g_vk.get_phys_props orelse return null;
    const get_mem = g_vk.get_phys_mem_props orelse return null;

    const ci = VkInstanceCreateInfo{
        .sType = 1,
        .pNext = null,
        .flags = 0,
        .pApplicationInfo = null,
        .enabledLayerCount = 0,
        .ppEnabledLayerNames = null,
        .enabledExtensionCount = 0,
        .ppEnabledExtensionNames = null,
    };
    var inst: ?*anyopaque = null;
    if (create_inst(&ci, null, &inst) != VK_SUCCESS or inst == null) return null;
    defer destroy_inst(inst, null);

    var count: u32 = 0;
    if (enum_devs(inst, &count, null) != VK_SUCCESS or count == 0) return null;

    var devs: [16]?*anyopaque = @splat(null);
    var fetch_count: u32 = @min(count, @as(u32, devs.len));
    const rc = enum_devs(inst, &fetch_count, &devs);
    if ((rc != VK_SUCCESS and rc != VK_INCOMPLETE) or fetch_count == 0) return null;

    var found_visible = false;
    var best_idx: usize = 0;
    var best_score: u32 = 0;
    var best_props: VkPhysicalDevicePropertiesRaw = std.mem.zeroes(VkPhysicalDevicePropertiesRaw);
    var best_vram: u64 = 0;
    var best_total_heap: u64 = 0;

    var pass: u8 = 0;
    while (pass < 2 and !found_visible) : (pass += 1) {
        const apply_hide = (pass == 0);
        for (0..fetch_count) |i| {
            const pd = devs[i] orelse continue;
            var props: VkPhysicalDevicePropertiesRaw = std.mem.zeroes(VkPhysicalDevicePropertiesRaw);
            get_props(pd, &props);
            if (apply_hide and isVendorHiddenByEnv(props.vendorID)) continue;

            var mem_props: VkPhysicalDeviceMemoryPropertiesRaw = std.mem.zeroes(VkPhysicalDeviceMemoryPropertiesRaw);
            get_mem(pd, &mem_props);
            var dev_vram: u64 = 0;
            var dev_total: u64 = 0;
            const heap_count = @min(mem_props.memoryHeapCount, @as(u32, 16));
            for (0..heap_count) |h| {
                dev_total +|= mem_props.memoryHeaps[h].size;
                if ((mem_props.memoryHeaps[h].flags & 0x1) != 0) {
                    dev_vram +|= mem_props.memoryHeaps[h].size;
                }
            }

            const score = vendor_quirks.scorePhysicalDevice(
                props.vendorID,
                props.deviceID,
                props.deviceType,
                props.apiVersion,
                dev_vram,
            );
            if (!found_visible or score > best_score) {
                found_visible = true;
                best_score = score;
                best_idx = i;
                best_props = props;
                best_vram = dev_vram;
                best_total_heap = dev_total;
            }
        }
    }
    if (!found_visible) return null;

    const chosen = devs[best_idx] orelse return null;
    var vram = best_vram;
    const detected_quirks = queryPhysicalDeviceQuirks(chosen, &best_props) orelse
        vendor_quirks.detectWsiQuirksWithDriverId(best_props.vendorID, best_props.deviceID, 0, "", best_props.deviceType == 1);
    g_host_quirks = detected_quirks;
    if (vram == 0 and detected_quirks.synthesize_vram_for_igpu) {
        vram = detected_quirks.synthesizedVramBytes(best_total_heap);
    }

    const name_slice = std.mem.sliceTo(&best_props.deviceName, 0);
    var info = PrimaryGpuInfo{
        .vendor_id = best_props.vendorID,
        .device_id = best_props.deviceID,
        .vram_bytes = vram,
        .api_version = best_props.apiVersion,
    };
    const n = @min(name_slice.len, info.name.len - 1);
    @memcpy(info.name[0..n], name_slice[0..n]);
    info.name_len = n;
    return info;
}

pub fn mapWin32ExtToLinux(name: []const u8) []const u8 {
    if (std.mem.eql(u8, name, "VK_KHR_win32_surface")) {
        return if (gui_thunks.shouldUseX11()) "VK_KHR_xlib_surface" else "VK_KHR_wayland_surface";
    }
    if (std.mem.eql(u8, name, "VK_KHR_external_memory_win32")) return "VK_KHR_external_memory_fd";
    if (std.mem.eql(u8, name, "VK_KHR_external_semaphore_win32")) return "VK_KHR_external_semaphore_fd";
    if (std.mem.eql(u8, name, "VK_KHR_external_fence_win32")) return "VK_KHR_external_fence_fd";
    return name;
}

pub fn mapLinuxExtToWin32(name: []const u8) []const u8 {
    const want_surface = if (gui_thunks.shouldUseX11()) "VK_KHR_xlib_surface" else "VK_KHR_wayland_surface";
    if (std.mem.eql(u8, name, want_surface)) return "VK_KHR_win32_surface";
    if (std.mem.eql(u8, name, "VK_KHR_external_memory_fd")) return "VK_KHR_external_memory_win32";
    if (std.mem.eql(u8, name, "VK_KHR_external_semaphore_fd")) return "VK_KHR_external_semaphore_win32";
    if (std.mem.eql(u8, name, "VK_KHR_external_fence_fd")) return "VK_KHR_external_fence_win32";
    return name;
}

pub fn thunkVkEnumerateInstanceVersion(p_api_version: ?*u32) callconv(win64_cc) i32 {
    const out = p_api_version orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (ensureVulkanLoaded()) {
        if (g_vk.enum_instance_version) |f| return f(out);
    }
    out.* = VK_API_VERSION_1_4;
    return VK_SUCCESS;
}

pub fn thunkVkEnumerateInstanceExtensionProperties(
    p_layer_name: ?[*:0]const u8,
    p_count: ?*u32,
    p_props: ?[*]VkExtensionProperties,
) callconv(win64_cc) i32 {
    const cnt = p_count orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (!ensureVulkanLoaded()) {
        cnt.* = 0;
        return VK_SUCCESS;
    }
    const f = g_vk.enum_instance_exts orelse return VK_ERROR_INITIALIZATION_FAILED;
    const rc = f(p_layer_name, cnt, p_props);
    if ((rc == VK_SUCCESS or rc == VK_INCOMPLETE) and p_props != null) {
        for (p_props.?[0..cnt.*]) |*ep| {
            const cur = std.mem.sliceTo(&ep.extensionName, 0);
            const mapped = mapLinuxExtToWin32(cur);
            if (!std.mem.eql(u8, cur, mapped) and mapped.len < ep.extensionName.len) {
                @memset(&ep.extensionName, 0);
                @memcpy(ep.extensionName[0..mapped.len], mapped);
            }
        }
    }
    return rc;
}

pub fn thunkVkCreateInstance(p_create_info: ?*const VkInstanceCreateInfo, _: ?*const anyopaque, p_instance: ?*?*anyopaque) callconv(win64_cc) i32 {
    const ci = p_create_info orelse return VK_ERROR_INITIALIZATION_FAILED;
    const inst_out = p_instance orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    const f = g_vk.create_instance orelse return VK_ERROR_INITIALIZATION_FAILED;

    var mapped_ci = ci.*;
    var mapped_exts: [64][*:0]const u8 = undefined;
    if (ci.enabledExtensionCount > 0 and ci.ppEnabledExtensionNames != null) {
        const n = @min(@as(usize, ci.enabledExtensionCount), mapped_exts.len);
        const orig = ci.ppEnabledExtensionNames.?;
        const surface_ext: [*:0]const u8 = if (gui_thunks.shouldUseX11()) "VK_KHR_xlib_surface" else "VK_KHR_wayland_surface";
        for (0..n) |i| {
            const ext_name = std.mem.span(orig[i]);
            mapped_exts[i] = if (std.mem.eql(u8, ext_name, "VK_KHR_win32_surface")) surface_ext else orig[i];
        }
        mapped_ci.enabledExtensionCount = @intCast(n);
        mapped_ci.ppEnabledExtensionNames = &mapped_exts;
    }
    return f(&mapped_ci, null, inst_out);
}

pub fn thunkVkDestroyInstance(instance: ?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_instance) |f| f(instance, null);
}

pub fn thunkVkEnumeratePhysicalDevices(instance: ?*anyopaque, p_count: ?*u32, p_devs: ?[*]?*anyopaque) callconv(win64_cc) i32 {
    const cnt = p_count orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (!ensureVulkanLoaded()) {
        cnt.* = 0;
        return VK_SUCCESS;
    }
    const enum_devs = g_vk.enum_phys_devs orelse return VK_ERROR_INITIALIZATION_FAILED;
    const hide_nv = envFlagEnabled("VODKA_HIDE_NVIDIA_GPU");
    const hide_amd = envFlagEnabled("VODKA_HIDE_AMD_GPU");
    if (!hide_nv and !hide_amd) {
        return enum_devs(instance, cnt, p_devs);
    }

    var total: u32 = 0;
    const rc_cnt = enum_devs(instance, &total, null);
    if (rc_cnt != VK_SUCCESS or total == 0) {
        cnt.* = 0;
        return rc_cnt;
    }

    var raw_devs: [32]?*anyopaque = @splat(null);
    var fetch: u32 = @min(total, @as(u32, raw_devs.len));
    const rc_all = enum_devs(instance, &fetch, &raw_devs);
    if (rc_all != VK_SUCCESS and rc_all != VK_INCOMPLETE) return rc_all;

    var filtered: [32]?*anyopaque = @splat(null);
    var filtered_cnt: u32 = 0;
    if (g_vk.get_phys_props) |get_props| {
        for (0..fetch) |i| {
            const pd = raw_devs[i] orelse continue;
            var props: VkPhysicalDevicePropertiesRaw = std.mem.zeroes(VkPhysicalDevicePropertiesRaw);
            get_props(pd, &props);
            if (isVendorHidden(props.vendorID, hide_nv, hide_amd)) continue;
            filtered[filtered_cnt] = pd;
            filtered_cnt += 1;
        }
    }
    // Safety fallback: never hide all GPUs if the filter would leave zero devices.
    if (filtered_cnt == 0) {
        for (0..fetch) |i| filtered[i] = raw_devs[i];
        filtered_cnt = fetch;
    }

    if (p_devs == null) {
        cnt.* = filtered_cnt;
        return VK_SUCCESS;
    }
    const avail = cnt.*;
    const n = @min(avail, filtered_cnt);
    for (0..n) |i| p_devs.?[i] = filtered[i];
    cnt.* = n;
    return if (avail < filtered_cnt) VK_INCOMPLETE else VK_SUCCESS;
}

pub fn thunkVkGetPhysicalDeviceProperties(phys_dev: ?*anyopaque, p_props: ?*anyopaque) callconv(win64_cc) void {
    const out = p_props orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_props) |f| f(phys_dev, out);
}

pub fn thunkVkGetPhysicalDeviceProperties2(phys_dev: ?*anyopaque, p_props: ?*anyopaque) callconv(win64_cc) void {
    const out = p_props orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_props2) |f| f(phys_dev, out);
}

pub fn thunkVkGetPhysicalDeviceFeatures(phys_dev: ?*anyopaque, p_feats: ?*anyopaque) callconv(win64_cc) void {
    const out = p_feats orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_feats) |f| f(phys_dev, out);
}

pub fn thunkVkGetPhysicalDeviceFeatures2(phys_dev: ?*anyopaque, p_feats: ?*anyopaque) callconv(win64_cc) void {
    const out = p_feats orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_feats2) |f| f(phys_dev, out);
}

pub fn thunkVkGetPhysicalDeviceMemoryProperties(phys_dev: ?*anyopaque, p_mem: ?*anyopaque) callconv(win64_cc) void {
    const out = p_mem orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_mem_props) |f| f(phys_dev, out);
}

pub fn thunkVkGetPhysicalDeviceMemoryProperties2(phys_dev: ?*anyopaque, p_mem: ?*anyopaque) callconv(win64_cc) void {
    const out = p_mem orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_mem_props2) |f| f(phys_dev, out);
}

pub fn thunkVkGetPhysicalDeviceQueueFamilyProperties(phys_dev: ?*anyopaque, p_count: ?*u32, p_props: ?*anyopaque) callconv(win64_cc) void {
    const cnt = p_count orelse return;
    if (!ensureVulkanLoaded()) {
        cnt.* = 0;
        return;
    }
    if (g_vk.get_phys_qfam_props) |f| f(phys_dev, cnt, p_props);
}

pub fn thunkVkGetPhysicalDeviceFormatProperties(phys_dev: ?*anyopaque, format: u32, p_props: ?*anyopaque) callconv(win64_cc) void {
    const out = p_props orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_fmt_props) |f| f(phys_dev, format, out);
}

pub fn thunkVkGetPhysicalDeviceFormatProperties2(phys_dev: ?*anyopaque, format: u32, p_props: ?*anyopaque) callconv(win64_cc) void {
    const out = p_props orelse return;
    if (ensureVulkanLoaded()) if (g_vk.get_phys_fmt_props2) |f| f(phys_dev, format, out);
}

pub fn thunkVkGetPhysicalDeviceImageFormatProperties(
    phys_dev: ?*anyopaque,
    format: u32,
    img_type: u32,
    tiling: u32,
    usage: u32,
    flags: u32,
    p_props: ?*anyopaque,
) callconv(win64_cc) i32 {
    const out = p_props orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_phys_img_fmt_props orelse return VK_ERROR_INITIALIZATION_FAILED)(phys_dev, format, img_type, tiling, usage, flags, out);
}

pub fn thunkVkEnumerateDeviceExtensionProperties(phys_dev: ?*anyopaque, p_layer: ?[*:0]const u8, p_count: ?*u32, p_props: ?[*]VkExtensionProperties) callconv(win64_cc) i32 {
    const cnt = p_count orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (!ensureVulkanLoaded()) {
        cnt.* = 0;
        return VK_SUCCESS;
    }
    const rc = (g_vk.enum_dev_exts orelse return VK_ERROR_INITIALIZATION_FAILED)(phys_dev, p_layer, cnt, p_props);
    if ((rc == VK_SUCCESS or rc == VK_INCOMPLETE) and p_props != null) {
        for (p_props.?[0..cnt.*]) |*ep| {
            const cur = std.mem.sliceTo(&ep.extensionName, 0);
            const mapped = mapLinuxExtToWin32(cur);
            if (!std.mem.eql(u8, cur, mapped) and mapped.len < ep.extensionName.len) {
                @memset(&ep.extensionName, 0);
                @memcpy(ep.extensionName[0..mapped.len], mapped);
            }
        }
    }
    return rc;
}

fn isUnsupportedWin32OnlyDeviceExt(name: []const u8) bool {
    return std.mem.eql(u8, name, "VK_KHR_win32_keyed_mutex") or
        std.mem.eql(u8, name, "VK_NV_external_memory_win32") or
        std.mem.eql(u8, name, "VK_NV_win32_keyed_mutex") or
        std.mem.eql(u8, name, "VK_EXT_full_screen_exclusive");
}

fn mapWin32DeviceExtZ(orig: [*:0]const u8) ?[*:0]const u8 {
    const name = std.mem.span(orig);
    if (std.mem.eql(u8, name, "VK_KHR_external_memory_win32")) return "VK_KHR_external_memory_fd";
    if (std.mem.eql(u8, name, "VK_KHR_external_semaphore_win32")) return "VK_KHR_external_semaphore_fd";
    if (std.mem.eql(u8, name, "VK_KHR_external_fence_win32")) return "VK_KHR_external_fence_fd";
    if (isUnsupportedWin32OnlyDeviceExt(name)) return null;
    return orig;
}

/// Translates Win32 external memory/semaphore/fence device extensions to their
/// Linux `_fd` equivalents, drops non-translatable Windows-only device extensions,
/// and deduplicates the resulting list.
pub fn mapDeviceExtensionsForLinux(
    in_exts: []const [*:0]const u8,
    out_exts: [][*:0]const u8,
) usize {
    var out_cnt: usize = 0;
    for (in_exts) |raw_ext| {
        if (out_cnt >= out_exts.len) break;
        const mapped = mapWin32DeviceExtZ(raw_ext) orelse continue;
        const mapped_span = std.mem.span(mapped);
        var dup = false;
        for (out_exts[0..out_cnt]) |prev| {
            if (std.mem.eql(u8, std.mem.span(prev), mapped_span)) {
                dup = true;
                break;
            }
        }
        if (dup) continue;
        out_exts[out_cnt] = mapped;
        out_cnt += 1;
    }
    return out_cnt;
}

const DevicePhysEntry = struct {
    device: ?*anyopaque = null,
    phys_dev: ?*anyopaque = null,
};

var g_device_phys: [16]DevicePhysEntry = @splat(.{});

fn recordDevicePhysDev(dev: ?*anyopaque, phys_dev: ?*anyopaque) void {
    const d = dev orelse return;
    const pd = phys_dev orelse return;
    for (&g_device_phys) |*entry| {
        if (entry.device == d) {
            entry.phys_dev = pd;
            return;
        }
    }
    for (&g_device_phys) |*entry| {
        if (entry.device == null) {
            entry.* = .{ .device = d, .phys_dev = pd };
            return;
        }
    }
    g_device_phys[0] = .{ .device = d, .phys_dev = pd };
}

fn findPhysDevForDevice(dev: ?*anyopaque) ?*anyopaque {
    const d = dev orelse return null;
    for (g_device_phys) |entry| {
        if (entry.device == d) return entry.phys_dev;
    }
    return null;
}

pub fn thunkVkCreateDevice(phys_dev: ?*anyopaque, p_ci: ?*const anyopaque, _: ?*const anyopaque, p_dev: ?*?*anyopaque) callconv(win64_cc) i32 {
    const ci_raw = p_ci orelse return VK_ERROR_INITIALIZATION_FAILED;
    const dev = p_dev orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    const create_dev = g_vk.create_device orelse return VK_ERROR_INITIALIZATION_FAILED;

    if (queryPhysicalDeviceQuirks(phys_dev, null)) |q| {
        g_host_quirks = q;
    }

    const ci: *const VkDeviceCreateInfo = @ptrCast(@alignCast(ci_raw));
    var mapped_ci = ci.*;
    var stack_exts: [256][*:0]const u8 = undefined;
    var heap_exts: ?[][*:0]const u8 = null;
    defer if (heap_exts) |buf| std.heap.c_allocator.free(buf);

    if (ci.enabledExtensionCount > 0 and ci.ppEnabledExtensionNames != null) {
        const in_len: usize = ci.enabledExtensionCount;
        const in_slice = ci.ppEnabledExtensionNames.?[0..in_len];
        const dst_slice: [][*:0]const u8 = if (in_len <= stack_exts.len)
            stack_exts[0..in_len]
        else blk: {
            const alloc_buf = std.heap.c_allocator.alloc([*:0]const u8, in_len) catch
                return VK_ERROR_OUT_OF_HOST_MEMORY;
            heap_exts = alloc_buf;
            break :blk alloc_buf;
        };
        const out_len = mapDeviceExtensionsForLinux(in_slice, dst_slice);
        mapped_ci.enabledExtensionCount = @intCast(out_len);
        mapped_ci.ppEnabledExtensionNames = if (out_len > 0) dst_slice.ptr else null;
    }

    const rc = create_dev(phys_dev, &mapped_ci, null, dev);
    if (rc == VK_SUCCESS and dev.* != null and phys_dev != null) {
        recordDevicePhysDev(dev.*, phys_dev);
    }
    return rc;
}

const QueueDeviceEntry = struct {
    queue: ?*anyopaque = null,
    device: ?*anyopaque = null,
};

var g_queue_devices: [8]QueueDeviceEntry = @splat(.{});

fn recordQueueDevice(queue: ?*anyopaque, dev: ?*anyopaque) void {
    const q = queue orelse return;
    const d = dev orelse return;
    for (&g_queue_devices) |*entry| {
        if (entry.queue == q) {
            entry.device = d;
            return;
        }
    }
    for (&g_queue_devices) |*entry| {
        if (entry.queue == null) {
            entry.* = .{ .queue = q, .device = d };
            return;
        }
    }
    g_queue_devices[0] = .{ .queue = q, .device = d };
}

fn findDeviceForQueue(queue: ?*anyopaque) ?*anyopaque {
    const q = queue orelse return null;
    for (g_queue_devices) |entry| {
        if (entry.queue == q) return entry.device;
    }
    return null;
}

pub fn thunkVkDestroyDevice(dev: ?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) void {
    if (dev) |d| {
        for (&g_queue_devices) |*entry| {
            if (entry.device == d) entry.* = .{};
        }
        for (&g_device_phys) |*entry| {
            if (entry.device == d) entry.* = .{};
        }
    }
    if (ensureVulkanLoaded()) if (g_vk.destroy_device) |f| f(dev, null);
}

pub fn thunkVkGetDeviceQueue(dev: ?*anyopaque, qfam: u32, qidx: u32, p_queue: ?*?*anyopaque) callconv(win64_cc) void {
    const q = p_queue orelse return;
    if (ensureVulkanLoaded()) {
        if (g_vk.get_device_queue) |f| {
            f(dev, qfam, qidx, q);
            recordQueueDevice(q.*, dev);
        }
    }
}

pub fn thunkVkDeviceWaitIdle(dev: ?*anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.device_wait_idle orelse return VK_ERROR_INITIALIZATION_FAILED)(dev);
}

pub fn thunkVkQueueWaitIdle(queue: ?*anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.queue_wait_idle orelse return VK_ERROR_INITIALIZATION_FAILED)(queue);
}

pub fn thunkVkQueueSubmit(queue: ?*anyopaque, count: u32, submits: ?*const anyopaque, fence: u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.queue_submit orelse return VK_ERROR_INITIALIZATION_FAILED)(queue, count, submits, fence);
}

pub fn thunkVkQueueSubmit2(queue: ?*anyopaque, count: u32, submits: ?*const anyopaque, fence: u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.queue_submit2 orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(queue, count, submits, fence);
}

pub fn thunkVkCreateCommandPool(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_cmd_pool orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyCommandPool(dev: ?*anyopaque, pool: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_cmd_pool) |f| f(dev, pool, null);
}

pub fn thunkVkResetCommandPool(dev: ?*anyopaque, pool: u64, flags: u32) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.reset_cmd_pool orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, pool, flags);
}

pub fn thunkVkAllocateCommandBuffers(dev: ?*anyopaque, ai: ?*const anyopaque, out: ?[*]?*anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.alloc_cmd_bufs orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ai orelse return VK_ERROR_INITIALIZATION_FAILED, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkFreeCommandBuffers(dev: ?*anyopaque, pool: u64, count: u32, bufs: ?[*]const ?*anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.free_cmd_bufs) |f| f(dev, pool, count, bufs orelse return);
}

pub fn thunkVkBeginCommandBuffer(cb: ?*anyopaque, bi: ?*const anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.begin_cmd_buf orelse return VK_ERROR_INITIALIZATION_FAILED)(cb, bi orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkEndCommandBuffer(cb: ?*anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.end_cmd_buf orelse return VK_ERROR_INITIALIZATION_FAILED)(cb);
}

pub fn thunkVkResetCommandBuffer(cb: ?*anyopaque, flags: u32) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.reset_cmd_buf orelse return VK_ERROR_INITIALIZATION_FAILED)(cb, flags);
}

pub fn thunkVkCreateFence(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_fence orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyFence(dev: ?*anyopaque, fence: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_fence) |f| f(dev, fence, null);
}

pub fn thunkVkWaitForFences(dev: ?*anyopaque, count: u32, fences: ?[*]const u64, wait_all: u32, timeout: u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.wait_for_fences orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, count, fences orelse return VK_ERROR_INITIALIZATION_FAILED, wait_all, timeout);
}

pub fn thunkVkResetFences(dev: ?*anyopaque, count: u32, fences: ?[*]const u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.reset_fences orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, count, fences orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkGetFenceStatus(dev: ?*anyopaque, fence: u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_fence_status orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, fence);
}

pub fn thunkVkCreateSemaphore(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_semaphore orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroySemaphore(dev: ?*anyopaque, sem: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_semaphore) |f| f(dev, sem, null);
}

pub fn thunkVkGetSemaphoreCounterValue(dev: ?*anyopaque, sem: u64, p_val: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_sem_counter_val orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(dev, sem, p_val orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkWaitSemaphores(dev: ?*anyopaque, p_wait: ?*const anyopaque, timeout: u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.wait_semaphores orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(dev, p_wait orelse return VK_ERROR_INITIALIZATION_FAILED, timeout);
}

pub fn thunkVkSignalSemaphore(dev: ?*anyopaque, p_sig: ?*const anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.signal_semaphore orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(dev, p_sig orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkCreateBuffer(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_buffer orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyBuffer(dev: ?*anyopaque, buf: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_buffer) |f| f(dev, buf, null);
}

pub fn thunkVkGetBufferMemoryRequirements(dev: ?*anyopaque, buf: u64, reqs: ?*anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.get_buf_mem_reqs) |f| f(dev, buf, reqs orelse return);
}

pub fn thunkVkAllocateMemory(dev: ?*anyopaque, ai: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.alloc_memory orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ai orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkFreeMemory(dev: ?*anyopaque, mem: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.free_memory) |f| f(dev, mem, null);
}

pub fn thunkVkBindBufferMemory(dev: ?*anyopaque, buf: u64, mem: u64, off: u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.bind_buf_mem orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, buf, mem, off);
}

pub fn thunkVkGetBufferDeviceAddress(dev: ?*anyopaque, p_info: ?*const anyopaque) callconv(win64_cc) u64 {
    if (!ensureVulkanLoaded()) return 0;
    const f = g_vk.get_buf_dev_addr orelse return 0;
    return f(dev, p_info orelse return 0);
}

pub fn thunkVkMapMemory(dev: ?*anyopaque, mem: u64, off: u64, size: u64, flags: u32, pp_data: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.map_memory orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, mem, off, size, flags, pp_data orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkUnmapMemory(dev: ?*anyopaque, mem: u64) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.unmap_memory) |f| f(dev, mem);
}

pub fn thunkVkFlushMappedMemoryRanges(dev: ?*anyopaque, count: u32, ranges: ?*const anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.flush_mapped_mem orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, count, ranges orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkInvalidateMappedMemoryRanges(dev: ?*anyopaque, count: u32, ranges: ?*const anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.invalidate_mapped_mem orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, count, ranges orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkCmdCopyBuffer(cb: ?*anyopaque, src: u64, dst: u64, count: u32, regions: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_copy_buffer) |f| f(cb, src, dst, count, regions orelse return);
}

pub fn thunkVkCreateImage(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_image orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyImage(dev: ?*anyopaque, img: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_image) |f| f(dev, img, null);
}

pub fn thunkVkGetImageMemoryRequirements(dev: ?*anyopaque, img: u64, reqs: ?*anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.get_img_mem_reqs) |f| f(dev, img, reqs orelse return);
}

pub fn thunkVkBindImageMemory(dev: ?*anyopaque, img: u64, mem: u64, off: u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.bind_img_mem orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, img, mem, off);
}

pub fn thunkVkCreateSampler(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_sampler orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroySampler(dev: ?*anyopaque, sampler: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_sampler) |f| f(dev, sampler, null);
}

pub fn thunkVkCreateShaderModule(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_shader_mod orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyShaderModule(dev: ?*anyopaque, sm: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_shader_mod) |f| f(dev, sm, null);
}

pub fn thunkVkCreatePipelineLayout(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_pipe_layout orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyPipelineLayout(dev: ?*anyopaque, pl: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_pipe_layout) |f| f(dev, pl, null);
}

pub fn thunkVkCreatePipelineCache(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_pipe_cache orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyPipelineCache(dev: ?*anyopaque, cache: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_pipe_cache) |f| f(dev, cache, null);
}

pub fn thunkVkGetPipelineCacheData(dev: ?*anyopaque, cache: u64, p_size: ?*usize, p_data: ?*anyopaque) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_pipe_cache_data orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, cache, p_size orelse return VK_ERROR_INITIALIZATION_FAILED, p_data);
}

pub fn thunkVkCreateQueryPool(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_query_pool orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyQueryPool(dev: ?*anyopaque, qp: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_query_pool) |f| f(dev, qp, null);
}

pub fn thunkVkGetQueryPoolResults(
    dev: ?*anyopaque,
    qp: u64,
    first_query: u32,
    query_count: u32,
    data_size: usize,
    p_data: ?*anyopaque,
    stride: u64,
    flags: u32,
) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_query_pool_results orelse return VK_ERROR_INITIALIZATION_FAILED)(
        dev,
        qp,
        first_query,
        query_count,
        data_size,
        p_data orelse return VK_ERROR_INITIALIZATION_FAILED,
        stride,
        flags,
    );
}

pub fn thunkVkCmdResetQueryPool(cb: ?*anyopaque, qp: u64, first_query: u32, query_count: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_reset_query_pool) |f| f(cb, qp, first_query, query_count);
}

pub fn thunkVkCmdBeginQuery(cb: ?*anyopaque, qp: u64, query: u32, flags: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_begin_query) |f| f(cb, qp, query, flags);
}

pub fn thunkVkCmdEndQuery(cb: ?*anyopaque, qp: u64, query: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_end_query) |f| f(cb, qp, query);
}

pub fn thunkVkCmdWriteTimestamp(cb: ?*anyopaque, stage: u32, qp: u64, query: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_write_timestamp) |f| f(cb, stage, qp, query);
}

pub fn thunkVkCreateRenderPass(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_render_pass orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyRenderPass(dev: ?*anyopaque, rp: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_render_pass) |f| f(dev, rp, null);
}

pub fn thunkVkCreateFramebuffer(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_framebuffer orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyFramebuffer(dev: ?*anyopaque, fb: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_framebuffer) |f| f(dev, fb, null);
}

pub fn thunkVkCreateDescriptorSetLayout(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_desc_set_layout orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyDescriptorSetLayout(dev: ?*anyopaque, dsl: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_desc_set_layout) |f| f(dev, dsl, null);
}

pub fn thunkVkCreateDescriptorPool(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_desc_pool orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyDescriptorPool(dev: ?*anyopaque, dp: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_desc_pool) |f| f(dev, dp, null);
}

pub fn thunkVkResetDescriptorPool(dev: ?*anyopaque, dp: u64, flags: u32) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.reset_desc_pool orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, dp, flags);
}

pub fn thunkVkAllocateDescriptorSets(dev: ?*anyopaque, ai: ?*const anyopaque, out: ?[*]u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.alloc_desc_sets orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ai orelse return VK_ERROR_INITIALIZATION_FAILED, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkUpdateDescriptorSets(dev: ?*anyopaque, w_cnt: u32, writes: ?*const anyopaque, c_cnt: u32, copies: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.update_desc_sets) |f| f(dev, w_cnt, writes, c_cnt, copies);
}

pub fn thunkVkCreateComputePipelines(dev: ?*anyopaque, cache: u64, count: u32, cis: ?*const anyopaque, _: ?*const anyopaque, out: ?[*]u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_compute_pipes orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, cache, count, cis orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyPipeline(dev: ?*anyopaque, pipe: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_pipe) |f| f(dev, pipe, null);
}

pub fn thunkVkCmdBindPipeline(cb: ?*anyopaque, bind_point: u32, pipe: u64) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_bind_pipe) |f| f(cb, bind_point, pipe);
}

pub fn thunkVkCmdBindDescriptorSets(cb: ?*anyopaque, bp: u32, layout: u64, first: u32, cnt: u32, sets: ?[*]const u64, dyn_cnt: u32, dyn_offs: ?[*]const u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_bind_desc_sets) |f| f(cb, bp, layout, first, cnt, sets orelse return, dyn_cnt, dyn_offs);
}

pub fn thunkVkCmdDispatch(cb: ?*anyopaque, gx: u32, gy: u32, gz: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_dispatch) |f| f(cb, gx, gy, gz);
}

pub fn thunkVkCreateImageView(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_image_view orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyImageView(dev: ?*anyopaque, iv: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_image_view) |f| f(dev, iv, null);
}

pub fn thunkVkCreateBufferView(dev: ?*anyopaque, ci: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_buffer_view orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, ci orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkDestroyBufferView(dev: ?*anyopaque, bv: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.destroy_buffer_view) |f| f(dev, bv, null);
}

pub fn thunkVkCreateGraphicsPipelines(dev: ?*anyopaque, cache: u64, count: u32, cis: ?*const anyopaque, _: ?*const anyopaque, out: ?[*]u64) callconv(win64_cc) i32 {
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.create_gfx_pipes orelse return VK_ERROR_INITIALIZATION_FAILED)(dev, cache, count, cis orelse return VK_ERROR_INITIALIZATION_FAILED, null, out orelse return VK_ERROR_INITIALIZATION_FAILED);
}

pub fn thunkVkCmdBeginRenderPass(cb: ?*anyopaque, rpbi: ?*const anyopaque, contents: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_begin_rp) |f| f(cb, rpbi orelse return, contents);
}

pub fn thunkVkCmdEndRenderPass(cb: ?*anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_end_rp) |f| f(cb);
}

pub fn thunkVkCmdBeginRendering(cb: ?*anyopaque, p_info: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_begin_rendering) |f| f(cb, p_info orelse return);
}

pub fn thunkVkCmdEndRendering(cb: ?*anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_end_rendering) |f| f(cb);
}

pub fn thunkVkCmdDraw(cb: ?*anyopaque, vcnt: u32, icnt: u32, first_v: u32, first_i: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_draw) |f| f(cb, vcnt, icnt, first_v, first_i);
}

pub fn thunkVkCmdDrawIndexed(cb: ?*anyopaque, idx_cnt: u32, inst_cnt: u32, first_idx: u32, vtx_off: i32, first_inst: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_draw_indexed) |f| f(cb, idx_cnt, inst_cnt, first_idx, vtx_off, first_inst);
}

pub fn thunkVkCmdBindVertexBuffers(cb: ?*anyopaque, first_binding: u32, binding_count: u32, bufs: ?[*]const u64, offs: ?[*]const u64) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_bind_vertex_bufs) |f| f(cb, first_binding, binding_count, bufs orelse return, offs orelse return);
}

pub fn thunkVkCmdBindIndexBuffer(cb: ?*anyopaque, buf: u64, off: u64, idx_type: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_bind_index_buf) |f| f(cb, buf, off, idx_type);
}

pub fn thunkVkCmdPushConstants(cb: ?*anyopaque, layout: u64, stage_flags: u32, off: u32, size: u32, p_vals: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_push_constants) |f| f(cb, layout, stage_flags, off, size, p_vals orelse return);
}

pub fn thunkVkCmdSetViewport(cb: ?*anyopaque, first_vp: u32, vp_cnt: u32, p_vps: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_set_viewport) |f| f(cb, first_vp, vp_cnt, p_vps orelse return);
}

pub fn thunkVkCmdSetScissor(cb: ?*anyopaque, first_sc: u32, sc_cnt: u32, p_scs: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_set_scissor) |f| f(cb, first_sc, sc_cnt, p_scs orelse return);
}

pub fn thunkVkCmdClearColorImage(cb: ?*anyopaque, img: u64, layout: u32, p_color: ?*const anyopaque, range_cnt: u32, p_ranges: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_clear_color_img) |f| f(cb, img, layout, p_color orelse return, range_cnt, p_ranges orelse return);
}

pub fn thunkVkCmdBlitImage(cb: ?*anyopaque, src_img: u64, src_layout: u32, dst_img: u64, dst_layout: u32, region_cnt: u32, p_regions: ?*const anyopaque, filter: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_blit_img) |f| f(cb, src_img, src_layout, dst_img, dst_layout, region_cnt, p_regions orelse return, filter);
}

pub fn thunkVkCmdCopyImageToBuffer(cb: ?*anyopaque, img: u64, layout: u32, buf: u64, count: u32, regions: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_copy_img_to_buf) |f| f(cb, img, layout, buf, count, regions orelse return);
}

pub fn thunkVkCmdCopyBufferToImage(cb: ?*anyopaque, buf: u64, img: u64, layout: u32, count: u32, regions: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_copy_buf_to_img) |f| f(cb, buf, img, layout, count, regions orelse return);
}

pub fn thunkVkCmdPipelineBarrier(cb: ?*anyopaque, src_stage: u32, dst_stage: u32, dep_flags: u32, mc: u32, mb: ?*const anyopaque, bc: u32, bb: ?*const anyopaque, ic: u32, ib: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_barrier) |f| f(cb, src_stage, dst_stage, dep_flags, mc, mb, bc, bb, ic, ib);
}

pub fn thunkVkCmdPipelineBarrier2(cb: ?*anyopaque, p_dep_info: ?*const anyopaque) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) if (g_vk.cmd_barrier2) |f| f(cb, p_dep_info orelse return);
}

const SyntheticSurface = struct {
    id: u64 = 0,
    hwnd: usize = 0,
    width: u32 = 1280,
    height: u32 = 720,
};

const MAX_DYN_VK_THUNKS: usize = 512;
const DYN_VK_SLOT_SIZE: usize = 128;

const DynVkEntry = struct {
    host_fn: usize = 0,
    stub_addr: usize = 0,
};

var g_synthetic_surfaces: [32]SyntheticSurface = @splat(.{});
var g_dyn_pool: usize = 0;
var g_dyn_entries: [MAX_DYN_VK_THUNKS]DynVkEntry = @splat(.{});
var g_dyn_count: usize = 0;

fn findSyntheticSurface(surface: u64) ?*SyntheticSurface {
    for (&g_synthetic_surfaces) |*s| {
        if (s.id != 0 and s.id == surface) return s;
    }
    return null;
}

fn getOrCreateDynamicVkThunk(host_fn_ptr: *anyopaque) usize {
    if (builtin.cpu.arch != .x86_64) return @intFromPtr(host_fn_ptr);
    const target = @intFromPtr(host_fn_ptr);
    for (g_dyn_entries[0..g_dyn_count]) |e| {
        if (e.host_fn == target) return e.stub_addr;
    }
    if (g_dyn_count >= MAX_DYN_VK_THUNKS) return 0;
    if (g_dyn_pool == 0) {
        const mem = mmap(null, MAX_DYN_VK_THUNKS * DYN_VK_SLOT_SIZE, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (mem == MAP_FAILED or mem == 0) return 0;
        g_dyn_pool = mem;
    }

    const slot_addr = g_dyn_pool + g_dyn_count * DYN_VK_SLOT_SIZE;
    const buf: [*]u8 = @ptrFromInt(slot_addr);
    var p: usize = 0;
    const emit = struct {
        fn b(dst: [*]u8, pos: *usize, bytes: []const u8) void {
            @memcpy(dst[pos.* .. pos.* + bytes.len], bytes);
            pos.* += bytes.len;
        }
    };

    // Win64 -> SysV ABI bridge (up to 10 integer/pointer args, preserves RSI/RDI & 16-byte stack alignment)
    emit.b(buf, &p, &.{ 0x57, 0x56 }); // push rdi; push rsi
    emit.b(buf, &p, &.{ 0x48, 0x83, 0xEC, 0x28 }); // sub rsp, 40
    emit.b(buf, &p, &.{ 0x48, 0x8B, 0x44, 0x24, 0x70, 0x48, 0x89, 0x04, 0x24 }); // arg6 -> [rsp+0]
    emit.b(buf, &p, &.{ 0x48, 0x8B, 0x44, 0x24, 0x78, 0x48, 0x89, 0x44, 0x24, 0x08 }); // arg7 -> [rsp+8]
    emit.b(buf, &p, &.{ 0x48, 0x8B, 0x84, 0x24, 0x80, 0x00, 0x00, 0x00, 0x48, 0x89, 0x44, 0x24, 0x10 }); // arg8 -> [rsp+16]
    emit.b(buf, &p, &.{ 0x48, 0x8B, 0x84, 0x24, 0x88, 0x00, 0x00, 0x00, 0x48, 0x89, 0x44, 0x24, 0x18 }); // arg9 -> [rsp+24]
    emit.b(buf, &p, &.{ 0x48, 0x89, 0xCF }); // mov rdi, rcx
    emit.b(buf, &p, &.{ 0x48, 0x89, 0xD6 }); // mov rsi, rdx
    emit.b(buf, &p, &.{ 0x4C, 0x89, 0xC2 }); // mov rdx, r8
    emit.b(buf, &p, &.{ 0x4C, 0x89, 0xC9 }); // mov rcx, r9
    emit.b(buf, &p, &.{ 0x4C, 0x8B, 0x44, 0x24, 0x60 }); // mov r8, [rsp+0x60]
    emit.b(buf, &p, &.{ 0x4C, 0x8B, 0x4C, 0x24, 0x68 }); // mov r9, [rsp+0x68]
    emit.b(buf, &p, &.{ 0x48, 0xB8 }); // mov rax, imm64
    std.mem.writeInt(u64, buf[p..][0..8], target, .little);
    p += 8;
    emit.b(buf, &p, &.{ 0xFF, 0xD0 }); // call rax
    emit.b(buf, &p, &.{ 0x48, 0x83, 0xC4, 0x28 }); // add rsp, 40
    emit.b(buf, &p, &.{ 0x5E, 0x5F, 0xC3 }); // pop rsi; pop rdi; ret

    g_dyn_entries[g_dyn_count] = .{ .host_fn = target, .stub_addr = slot_addr };
    g_dyn_count += 1;
    return slot_addr;
}

const PfnVkCmdSetLineWidth = *const fn (?*anyopaque, f32) callconv(.c) void;
const PfnVkCmdSetDepthBias = *const fn (?*anyopaque, f32, f32, f32) callconv(.c) void;
const PfnVkCmdSetDepthBounds = *const fn (?*anyopaque, f32, f32) callconv(.c) void;
const PfnVkCmdSetBlendConstants = *const fn (?*anyopaque, *const [4]f32) callconv(.c) void;
const PfnVkCmdSetStencilReference = *const fn (?*anyopaque, u32, u32) callconv(.c) void;

pub fn thunkVkCmdSetLineWidth(cb: ?*anyopaque, width: f32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) {
        if (dlsym(g_vk.lib_handle, "vkCmdSetLineWidth")) |p| {
            const f: PfnVkCmdSetLineWidth = @ptrCast(@alignCast(p));
            f(cb, width);
        }
    }
}
pub fn thunkVkCmdSetDepthBias(cb: ?*anyopaque, const_factor: f32, clamp: f32, slope_factor: f32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) {
        if (dlsym(g_vk.lib_handle, "vkCmdSetDepthBias")) |p| {
            const f: PfnVkCmdSetDepthBias = @ptrCast(@alignCast(p));
            f(cb, const_factor, clamp, slope_factor);
        }
    }
}
pub fn thunkVkCmdSetDepthBounds(cb: ?*anyopaque, min_b: f32, max_b: f32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) {
        if (dlsym(g_vk.lib_handle, "vkCmdSetDepthBounds")) |p| {
            const f: PfnVkCmdSetDepthBounds = @ptrCast(@alignCast(p));
            f(cb, min_b, max_b);
        }
    }
}
pub fn thunkVkCmdSetBlendConstants(cb: ?*anyopaque, blend: ?*const [4]f32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) {
        if (dlsym(g_vk.lib_handle, "vkCmdSetBlendConstants")) |p| {
            const f: PfnVkCmdSetBlendConstants = @ptrCast(@alignCast(p));
            f(cb, blend orelse return);
        }
    }
}
pub fn thunkVkCmdSetStencilReference(cb: ?*anyopaque, face_mask: u32, reference: u32) callconv(win64_cc) void {
    if (ensureVulkanLoaded()) {
        if (dlsym(g_vk.lib_handle, "vkCmdSetStencilReference")) |p| {
            const f: PfnVkCmdSetStencilReference = @ptrCast(@alignCast(p));
            f(cb, face_mask, reference);
        }
    }
}

const SurfaceBackend = enum(u8) {
    none = 0,
    x11 = 1,
    wayland = 2,
};

const SurfaceBackendEntry = struct {
    surface: u64 = 0,
    backend: SurfaceBackend = .none,
};

var g_surface_backends: [32]SurfaceBackendEntry = @splat(.{});

fn recordSurfaceBackend(surface: u64, backend: SurfaceBackend) void {
    if (surface == 0) return;
    for (&g_surface_backends) |*e| {
        if (e.surface == surface) {
            e.backend = backend;
            return;
        }
    }
    for (&g_surface_backends) |*e| {
        if (e.surface == 0) {
            e.* = .{ .surface = surface, .backend = backend };
            return;
        }
    }
    g_surface_backends[0] = .{ .surface = surface, .backend = backend };
}

fn clearSurfaceBackend(surface: u64) void {
    for (&g_surface_backends) |*e| {
        if (e.surface == surface) e.* = .{};
    }
}

fn isWaylandSurface(surface: u64) bool {
    for (g_surface_backends) |e| {
        if (e.surface == surface and e.surface != 0) {
            return e.backend == .wayland;
        }
    }
    return !gui_thunks.shouldUseX11();
}

// ---- Win32 <-> Wayland WSI & Swapchain Bridge ----
pub fn thunkVkCreateWin32SurfaceKHR(instance: ?*anyopaque, p_ci: ?*const VkWin32SurfaceCreateInfoKHR, _: ?*const anyopaque, p_surface: ?*u64) callconv(win64_cc) i32 {
    const ci = p_ci orelse return VK_ERROR_INITIALIZATION_FAILED;
    const out = p_surface orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (ci.hwnd == 0) return VK_ERROR_INITIALIZATION_FAILED;

    // 1. Live X11 / XWayland path: create real host VkSurfaceKHR via VK_KHR_xlib_surface!
    if (instance != null and ensureVulkanLoaded()) {
        if (gui_thunks.getWindowX11Handles(ci.hwnd)) |xh| {
            if (g_vk.get_instance_proc_addr) |gipa| {
                if (gipa(instance, "vkCreateXlibSurfaceKHR")) |p| {
                    const create_xlib: PfnVkCreateXlibSurfaceKHR = @ptrCast(@alignCast(p));
                    const xlib_ci = VkXlibSurfaceCreateInfoKHR{
                        .dpy = xh.display,
                        .window = xh.window,
                    };
                    var real_surf: u64 = 0;
                    if (create_xlib(instance, &xlib_ci, null, &real_surf) == VK_SUCCESS and real_surf != 0) {
                        recordSurfaceBackend(real_surf, .x11);
                        gui_thunks.noteWindowPresented(ci.hwnd, .swapchain_scaled);
                        gui_thunks.flushWaylandDisplay();
                        if (std.c.getenv("VODKA_TRACE_PRESENT") != null) {
                            std.debug.print("vodka-vk: live VK_KHR_xlib_surface created! hwnd=0x{x} win=0x{x} surf=0x{x}\n", .{ ci.hwnd, xh.window, real_surf });
                        }
                        out.* = real_surf;
                        return VK_SUCCESS;
                    }
                }
            }
        }
        // 2. Live Wayland compositor path: create real host VkSurfaceKHR via VK_KHR_wayland_surface!
        if (gui_thunks.getWindowWaylandHandles(ci.hwnd)) |wlh| {
            if (g_vk.get_instance_proc_addr) |gipa| {
                if (gipa(instance, "vkCreateWaylandSurfaceKHR")) |p| {
                    const create_wl: PfnVkCreateWaylandSurfaceKHR = @ptrCast(@alignCast(p));
                    const wl_ci = VkWaylandSurfaceCreateInfoKHR{
                        .display = wlh.wl_display,
                        .surface = wlh.wl_surface,
                    };
                    var real_surf: u64 = 0;
                    if (create_wl(instance, &wl_ci, null, &real_surf) == VK_SUCCESS and real_surf != 0) {
                        recordSurfaceBackend(real_surf, .wayland);
                        gui_thunks.noteWindowPresented(ci.hwnd, .swapchain_scaled);
                        gui_thunks.flushWaylandDisplay();
                        if (std.c.getenv("VODKA_TRACE_PRESENT") != null) {
                            std.debug.print("vodka-vk: live VK_KHR_wayland_surface created! hwnd=0x{x} surf=0x{x}\n", .{ ci.hwnd, real_surf });
                        }
                        out.* = real_surf;
                        return VK_SUCCESS;
                    }
                }
            }
        }
    }

    // 3. Headless / offscreen path: track exact HWND dimensions for GPU-backed swapchain
    const sid = g_next_surface_id;
    g_next_surface_id += 1;
    const ext = gui_thunks.getWindowExtent(ci.hwnd);
    gui_thunks.noteWindowPresented(ci.hwnd, .swapchain_scaled);
    for (&g_synthetic_surfaces) |*slot| {
        if (slot.id == 0) {
            slot.* = .{ .id = sid, .hwnd = ci.hwnd, .width = ext.width, .height = ext.height };
            break;
        }
    }
    if (std.c.getenv("VODKA_TRACE_PRESENT") != null) {
        std.debug.print("vodka-vk: fallback synthetic surface hwnd=0x{x} {d}x{d} sid=0x{x}\n", .{ ci.hwnd, ext.width, ext.height, sid });
    }
    out.* = sid;
    return VK_SUCCESS;
}

pub fn thunkVkDestroySurfaceKHR(instance: ?*anyopaque, surface: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    clearSurfaceBackend(surface);
    if (isSyntheticSurface(surface)) {
        if (findSyntheticSurface(surface)) |s| s.id = 0;
        return;
    }
    if (!ensureVulkanLoaded()) return;
    if (g_vk.get_instance_proc_addr) |gipa| {
        if (gipa(instance, "vkDestroySurfaceKHR")) |p| {
            const f: PfnVkDestroySurfaceKHR = @ptrCast(@alignCast(p));
            f(instance, surface, null);
        }
    }
}

pub fn thunkVkGetPhysicalDeviceSurfaceSupportKHR(phys_dev: ?*anyopaque, qfam: u32, surface: u64, p_supported: ?*u32) callconv(win64_cc) i32 {
    const out = p_supported orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (isSyntheticSurface(surface)) {
        out.* = 1;
        return VK_SUCCESS;
    }
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_phys_surf_support orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(phys_dev, qfam, surface, out);
}

pub fn thunkVkGetPhysicalDeviceSurfaceCapabilitiesKHR(phys_dev: ?*anyopaque, surface: u64, p_caps: ?*VkSurfaceCapabilitiesKHR) callconv(win64_cc) i32 {
    const caps = p_caps orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (isSyntheticSurface(surface)) {
        const s = findSyntheticSurface(surface);
        const w: u32 = if (s) |ss| ss.width else 1280;
        const h: u32 = if (s) |ss| ss.height else 720;
        caps.* = .{
            .minImageCount = 2,
            .maxImageCount = 8,
            .currentExtent = .{ .width = w, .height = h },
            .minImageExtent = .{ .width = 1, .height = 1 },
            .maxImageExtent = .{ .width = 16384, .height = 16384 },
            .maxImageArrayLayers = 1,
            .supportedTransforms = 1, // VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR
            .currentTransform = 1,
            .supportedCompositeAlpha = 1, // VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
            .supportedUsageFlags = 0x1F, // TRANSFER_SRC | TRANSFER_DST | SAMPLED | STORAGE | COLOR_ATTACHMENT
        };
        return VK_SUCCESS;
    }
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_phys_surf_caps orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(phys_dev, surface, caps);
}

pub fn thunkVkGetPhysicalDeviceSurfaceFormatsKHR(phys_dev: ?*anyopaque, surface: u64, p_count: ?*u32, p_formats: ?[*]VkSurfaceFormatKHR) callconv(win64_cc) i32 {
    const cnt = p_count orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (isSyntheticSurface(surface)) {
        const synthetic = [2]VkSurfaceFormatKHR{
            .{ .format = 44, .colorSpace = 0 }, // VK_FORMAT_B8G8R8A8_UNORM + SRGB_NONLINEAR
            .{ .format = 37, .colorSpace = 0 }, // VK_FORMAT_R8G8B8A8_UNORM + SRGB_NONLINEAR
        };
        if (p_formats == null) {
            cnt.* = synthetic.len;
            return VK_SUCCESS;
        }
        const avail = cnt.*;
        const n = @min(avail, @as(u32, synthetic.len));
        for (0..n) |i| p_formats.?[i] = synthetic[i];
        cnt.* = n;
        return if (avail < synthetic.len) VK_INCOMPLETE else VK_SUCCESS;
    }
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_phys_surf_formats orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(phys_dev, surface, cnt, p_formats);
}

pub fn thunkVkGetPhysicalDeviceSurfacePresentModesKHR(phys_dev: ?*anyopaque, surface: u64, p_count: ?*u32, p_modes: ?[*]u32) callconv(win64_cc) i32 {
    const cnt = p_count orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (isSyntheticSurface(surface)) {
        const synthetic = [3]u32{ 1, 0, 2 }; // MAILBOX_KHR, IMMEDIATE_KHR, FIFO_KHR
        if (p_modes == null) {
            cnt.* = synthetic.len;
            return VK_SUCCESS;
        }
        const avail = cnt.*;
        const n = @min(avail, @as(u32, synthetic.len));
        for (0..n) |i| p_modes.?[i] = synthetic[i];
        cnt.* = n;
        return if (avail < synthetic.len) VK_INCOMPLETE else VK_SUCCESS;
    }
    if (!ensureVulkanLoaded()) return VK_ERROR_INITIALIZATION_FAILED;
    return (g_vk.get_phys_surf_present_modes orelse return VK_ERROR_EXTENSION_NOT_PRESENT)(phys_dev, surface, cnt, p_modes);
}

fn findOffscreenSwapchain(sc: u64) ?*OffscreenSwapchain {
    for (&g_offscreen_swapchains) |*slot| {
        if (slot.in_use and slot.id == sc) return slot;
    }
    return null;
}

fn presentModeSupported(supported_modes: ?[]const u32, mode: vendor_quirks.PresentMode) bool {
    const modes = supported_modes orelse return true;
    const raw: u32 = @intFromEnum(mode);
    for (modes) |m| {
        if (m == raw) return true;
    }
    return false;
}

pub fn applySwapchainQuirks(
    adjusted_ci: *VkSwapchainCreateInfoKHR,
    quirks: vendor_quirks.WsiQuirks,
    caps_opt: ?VkSurfaceCapabilitiesKHR,
    is_wayland: bool,
    explicit_sync_active: bool,
    tearing_allowed: bool,
) void {
    applySwapchainQuirksWithModes(
        adjusted_ci,
        quirks,
        caps_opt,
        null,
        is_wayland,
        explicit_sync_active,
        tearing_allowed,
    );
}

pub fn applySwapchainQuirksWithModes(
    adjusted_ci: *VkSwapchainCreateInfoKHR,
    quirks: vendor_quirks.WsiQuirks,
    caps_opt: ?VkSurfaceCapabilitiesKHR,
    supported_modes: ?[]const u32,
    is_wayland: bool,
    explicit_sync_active: bool,
    tearing_allowed: bool,
) void {
    if (std.enums.fromInt(vendor_quirks.PresentMode, adjusted_ci.presentMode)) |req_mode| {
        var resolved = quirks.resolvePresentModeForSurface(
            req_mode,
            is_wayland,
            explicit_sync_active,
            tearing_allowed,
        );
        if (resolved != req_mode and !presentModeSupported(supported_modes, resolved)) {
            resolved = if (presentModeSupported(supported_modes, req_mode)) req_mode else .fifo;
        }
        adjusted_ci.presentMode = @intFromEnum(resolved);
    }
    // Never clamp swapchain images below the surface's own minImageCount; NVIDIA Wayland will hold a multi-generational blood feud, freeze the frame, and leave you staring at a dead compositor like an asshole.
    if (caps_opt) |caps| {
        const surf_min: u32 = @max(caps.minImageCount, 1);
        adjusted_ci.minImageCount = quirks.resolveSwapchainImageCount(
            adjusted_ci.minImageCount,
            surf_min,
            caps.maxImageCount,
        );
    } else if (adjusted_ci.minImageCount > 0) {
        adjusted_ci.minImageCount = quirks.resolveSwapchainImageCount(
            adjusted_ci.minImageCount,
            adjusted_ci.minImageCount,
            0,
        );
    }
}

pub fn thunkVkCreateSwapchainKHR(dev: ?*anyopaque, p_ci: ?*const anyopaque, _: ?*const anyopaque, out_sc: ?*u64) callconv(win64_cc) i32 {
    const out = out_sc orelse return VK_ERROR_INITIALIZATION_FAILED;

    // 1. If creating against a real host Wayland/X11 VkSurfaceKHR, forward directly to host Vulkan ICD!
    if (dev != null and p_ci != null and ensureVulkanLoaded()) {
        const ci: *const VkSwapchainCreateInfoKHR = @ptrCast(@alignCast(p_ci.?));
        if (ci.surface != 0 and !isSyntheticSurface(ci.surface)) {
            var adjusted_ci = ci.*;
            if (g_host_quirks) |q| {
                var caps_opt: ?VkSurfaceCapabilitiesKHR = null;
                var modes_buf: [16]u32 = undefined;
                var modes_slice: ?[]const u32 = null;
                if (findPhysDevForDevice(dev)) |pd| {
                    if (g_vk.get_phys_surf_caps) |get_caps| {
                        var caps: VkSurfaceCapabilitiesKHR = std.mem.zeroes(VkSurfaceCapabilitiesKHR);
                        if (get_caps(pd, ci.surface, &caps) == VK_SUCCESS and caps.minImageCount > 0) {
                            caps_opt = caps;
                        }
                    }
                    if (g_vk.get_phys_surf_present_modes) |get_modes| {
                        var mcnt: u32 = @intCast(modes_buf.len);
                        const mrc = get_modes(pd, ci.surface, &mcnt, &modes_buf);
                        if ((mrc == VK_SUCCESS or mrc == VK_INCOMPLETE) and mcnt > 0) {
                            modes_slice = modes_buf[0..@min(@as(usize, mcnt), modes_buf.len)];
                        }
                    }
                }
                const on_wayland = isWaylandSurface(ci.surface);
                applySwapchainQuirksWithModes(
                    &adjusted_ci,
                    q,
                    caps_opt,
                    modes_slice,
                    on_wayland,
                    gui_thunks.isWaylandExplicitSyncActive(),
                    gui_thunks.isWaylandTearingAllowed(),
                );
            }
            const create_fn: ?PfnVkCreateSwapchainKHR = if (g_vk.get_device_proc_addr) |gdpa|
                (if (gdpa(dev, "vkCreateSwapchainKHR")) |p| @ptrCast(@alignCast(p)) else g_vk.create_swapchain)
            else
                g_vk.create_swapchain;
            if (create_fn) |f| {
                const rc = f(dev, &adjusted_ci, null, out);
                if (std.c.getenv("VODKA_TRACE_PRESENT") != null) {
                    std.debug.print("vodka-vk: live vkCreateSwapchainKHR {d}x{d} rc={d} sc=0x{x}\n", .{ adjusted_ci.imageExtent.width, adjusted_ci.imageExtent.height, rc, out.* });
                }
                return rc;
            }
        }
    }

    // 2. Headless/synthetic surface: allocate real GPU-backed VkImages when a live VkDevice is present!
    const id = g_next_swapchain_id;
    g_next_swapchain_id += 1;

    for (&g_offscreen_swapchains) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .id = id, .dev = dev, .image_count = 2 };
            if (dev != null and p_ci != null and ensureVulkanLoaded() and g_vk.create_image != null and g_vk.get_img_mem_reqs != null and g_vk.alloc_memory != null and g_vk.bind_img_mem != null) {
                const ci: *const VkSwapchainCreateInfoKHR = @ptrCast(@alignCast(p_ci.?));
                const cnt: u32 = @min(@max(ci.minImageCount, 2), 4);
                var img_ci = VkImageCreateInfoRaw{
                    .format = if (ci.imageFormat != 0) ci.imageFormat else 44,
                    .extent = .{
                        .width = @max(ci.imageExtent.width, 1),
                        .height = @max(ci.imageExtent.height, 1),
                        .depth = 1,
                    },
                    .usage = if (ci.imageUsage != 0) (ci.imageUsage | 0x01) else 0x13,
                };
                var all_ok = true;
                for (0..cnt) |i| {
                    var img: u64 = 0;
                    if (g_vk.create_image.?(dev, &img_ci, null, &img) != VK_SUCCESS or img == 0) {
                        all_ok = false;
                        break;
                    }
                    var reqs: VkMemoryReqsRaw = std.mem.zeroes(VkMemoryReqsRaw);
                    g_vk.get_img_mem_reqs.?(dev, img, &reqs);
                    var mem_idx: u32 = 0;
                    while (mem_idx < 32 and (reqs.memoryTypeBits & (@as(u32, 1) << @intCast(mem_idx))) == 0) : (mem_idx += 1) {}
                    var mai = VkMemoryAllocRaw{ .allocationSize = @max(reqs.size, 4096), .memoryTypeIndex = if (mem_idx < 32) mem_idx else 0 };
                    var mem: u64 = 0;
                    if (g_vk.alloc_memory.?(dev, &mai, null, &mem) == VK_SUCCESS and mem != 0) {
                        _ = g_vk.bind_img_mem.?(dev, img, mem, 0);
                        slot.images[i] = img;
                        slot.memories[i] = mem;
                    } else {
                        slot.images[i] = img;
                    }
                }
                if (all_ok) {
                    slot.image_count = cnt;
                    slot.gpu_backed = true;
                }
            }
            if (!slot.gpu_backed) {
                for (0..slot.image_count) |i| slot.images[i] = (id << 8) | @as(u64, i + 1);
            }
            break;
        }
    }

    out.* = id;
    return VK_SUCCESS;
}

pub fn thunkVkDestroySwapchainKHR(dev: ?*anyopaque, sc: u64, _: ?*const anyopaque) callconv(win64_cc) void {
    if (findOffscreenSwapchain(sc)) |slot| {
        if (slot.gpu_backed and dev != null) {
            for (0..slot.image_count) |i| {
                if (slot.images[i] != 0) if (g_vk.destroy_image) |f| f(dev, slot.images[i], null);
                if (slot.memories[i] != 0) if (g_vk.free_memory) |f| f(dev, slot.memories[i], null);
            }
        }
        slot.in_use = false;
        return;
    }
    if (dev != null and ensureVulkanLoaded()) {
        const destroy_fn: ?PfnVkDestroySwapchainKHR = if (g_vk.get_device_proc_addr) |gdpa|
            (if (gdpa(dev, "vkDestroySwapchainKHR")) |p| @ptrCast(@alignCast(p)) else g_vk.destroy_swapchain)
        else
            g_vk.destroy_swapchain;
        if (destroy_fn) |f| f(dev, sc, null);
    }
}

pub fn thunkVkGetSwapchainImagesKHR(dev: ?*anyopaque, sc: u64, p_count: ?*u32, p_images: ?[*]u64) callconv(win64_cc) i32 {
    const cnt = p_count orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (findOffscreenSwapchain(sc)) |slot| {
        if (p_images == null) {
            cnt.* = slot.image_count;
            return VK_SUCCESS;
        }
        const avail = cnt.*;
        const n = @min(avail, slot.image_count);
        for (0..n) |i| p_images.?[i] = slot.images[i];
        cnt.* = n;
        return if (avail < slot.image_count) VK_INCOMPLETE else VK_SUCCESS;
    }
    if (dev != null and ensureVulkanLoaded()) {
        const get_fn: ?PfnVkGetSwapchainImagesKHR = if (g_vk.get_device_proc_addr) |gdpa|
            (if (gdpa(dev, "vkGetSwapchainImagesKHR")) |p| @ptrCast(@alignCast(p)) else g_vk.get_swapchain_images)
        else
            g_vk.get_swapchain_images;
        if (get_fn) |f| return f(dev, sc, cnt, p_images);
    }
    if (p_images == null) {
        cnt.* = 2;
        return VK_SUCCESS;
    }
    const n = @min(cnt.*, 2);
    for (0..n) |i| p_images.?[i] = (sc << 8) | @as(u64, i + 1);
    cnt.* = n;
    return VK_SUCCESS;
}

pub fn thunkVkAcquireNextImageKHR(dev: ?*anyopaque, sc: u64, timeout: u64, sem: u64, fence: u64, p_idx: ?*u32) callconv(win64_cc) i32 {
    const idx = p_idx orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (findOffscreenSwapchain(sc)) |slot| {
        idx.* = slot.next_idx;
        slot.next_idx = (slot.next_idx + 1) % @max(slot.image_count, 1);
        return VK_SUCCESS;
    }
    if (dev != null and ensureVulkanLoaded()) {
        const acq_fn: ?PfnVkAcquireNextImageKHR = if (g_vk.get_device_proc_addr) |gdpa|
            (if (gdpa(dev, "vkAcquireNextImageKHR")) |p| @ptrCast(@alignCast(p)) else g_vk.acquire_next_image)
        else
            g_vk.acquire_next_image;
        if (acq_fn) |f| return f(dev, sc, timeout, sem, fence, idx);
    }
    idx.* = 0;
    return VK_SUCCESS;
}

var g_present_trace_count = std.atomic.Value(u32).init(0);

pub fn thunkVkQueuePresentKHR(queue: ?*anyopaque, p_info: ?*const anyopaque) callconv(win64_cc) i32 {
    if (queue != null and p_info != null) {
        // Check if presenting an offscreen/synthetic swapchain
        const PresentInfoPrefix = extern struct {
            sType: u32,
            pNext: ?*const anyopaque,
            waitSemaphoreCount: u32,
            pWaitSemaphores: ?[*]const u64,
            swapchainCount: u32,
            pSwapchains: ?[*]const u64,
        };
        const pi: *const PresentInfoPrefix = @ptrCast(@alignCast(p_info.?));
        if (pi.swapchainCount > 0 and pi.pSwapchains != null) {
            if (findOffscreenSwapchain(pi.pSwapchains.?[0]) != null) {
                if (g_vk.queue_wait_idle) |qwi| _ = qwi(queue);
                return VK_SUCCESS;
            }
        }
        if (ensureVulkanLoaded()) {
            const present_fn: ?PfnVkQueuePresentKHR = blk: {
                if (findDeviceForQueue(queue)) |dev| {
                    if (g_vk.get_device_proc_addr) |gdpa| {
                        if (gdpa(dev, "vkQueuePresentKHR")) |p| {
                            break :blk @ptrCast(@alignCast(p));
                        }
                    }
                }
                break :blk g_vk.queue_present;
            };
            if (present_fn) |f| {
                const rc = f(queue, p_info.?);
                gui_thunks.flushWaylandDisplay();
                if (std.c.getenv("VODKA_TRACE_PRESENT") != null) {
                    const n = g_present_trace_count.fetchAdd(1, .monotonic) + 1;
                    if (n <= 5 or n == 10 or (n % 30) == 0) {
                        std.debug.print("vodka-vk: live vkQueuePresentKHR frame #{d} rc={d}\n", .{ n, rc });
                    }
                }
                return rc;
            }
        }
    }
    return VK_SUCCESS;
}

pub fn thunkVkGetInstanceProcAddr(inst: ?*anyopaque, name_c: ?[*:0]const u8) callconv(win64_cc) usize {
    const n = name_c orelse return 0;
    const span = std.mem.span(n);
    if (resolveVkThunk(span)) |addr| return addr;
    if (ensureVulkanLoaded()) {
        if (g_vk.get_instance_proc_addr) |gipa| {
            if (gipa(inst, n)) |host_p| return getOrCreateDynamicVkThunk(host_p);
        }
    }
    return 0;
}

pub fn thunkVkGetDeviceProcAddr(dev: ?*anyopaque, name_c: ?[*:0]const u8) callconv(win64_cc) usize {
    const n = name_c orelse return 0;
    const span = std.mem.span(n);
    if (resolveVkThunk(span)) |addr| return addr;
    if (ensureVulkanLoaded()) {
        if (g_vk.get_device_proc_addr) |gdpa| {
            if (gdpa(dev, n)) |host_p| return getOrCreateDynamicVkThunk(host_p);
        }
    }
    return 0;
}

pub fn resolveVkThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "vkGetInstanceProcAddr", @intFromPtr(&thunkVkGetInstanceProcAddr) },
        .{ "vkGetDeviceProcAddr", @intFromPtr(&thunkVkGetDeviceProcAddr) },
        .{ "vkEnumerateInstanceVersion", @intFromPtr(&thunkVkEnumerateInstanceVersion) },
        .{ "vkEnumerateInstanceExtensionProperties", @intFromPtr(&thunkVkEnumerateInstanceExtensionProperties) },
        .{ "vkCreateInstance", @intFromPtr(&thunkVkCreateInstance) },
        .{ "vkDestroyInstance", @intFromPtr(&thunkVkDestroyInstance) },
        .{ "vkEnumeratePhysicalDevices", @intFromPtr(&thunkVkEnumeratePhysicalDevices) },
        .{ "vkGetPhysicalDeviceProperties", @intFromPtr(&thunkVkGetPhysicalDeviceProperties) },
        .{ "vkGetPhysicalDeviceProperties2", @intFromPtr(&thunkVkGetPhysicalDeviceProperties2) },
        .{ "vkGetPhysicalDeviceProperties2KHR", @intFromPtr(&thunkVkGetPhysicalDeviceProperties2) },
        .{ "vkGetPhysicalDeviceFeatures", @intFromPtr(&thunkVkGetPhysicalDeviceFeatures) },
        .{ "vkGetPhysicalDeviceFeatures2", @intFromPtr(&thunkVkGetPhysicalDeviceFeatures2) },
        .{ "vkGetPhysicalDeviceFeatures2KHR", @intFromPtr(&thunkVkGetPhysicalDeviceFeatures2) },
        .{ "vkGetPhysicalDeviceMemoryProperties", @intFromPtr(&thunkVkGetPhysicalDeviceMemoryProperties) },
        .{ "vkGetPhysicalDeviceMemoryProperties2", @intFromPtr(&thunkVkGetPhysicalDeviceMemoryProperties2) },
        .{ "vkGetPhysicalDeviceMemoryProperties2KHR", @intFromPtr(&thunkVkGetPhysicalDeviceMemoryProperties2) },
        .{ "vkGetPhysicalDeviceQueueFamilyProperties", @intFromPtr(&thunkVkGetPhysicalDeviceQueueFamilyProperties) },
        .{ "vkGetPhysicalDeviceFormatProperties", @intFromPtr(&thunkVkGetPhysicalDeviceFormatProperties) },
        .{ "vkGetPhysicalDeviceFormatProperties2", @intFromPtr(&thunkVkGetPhysicalDeviceFormatProperties2) },
        .{ "vkGetPhysicalDeviceFormatProperties2KHR", @intFromPtr(&thunkVkGetPhysicalDeviceFormatProperties2) },
        .{ "vkGetPhysicalDeviceImageFormatProperties", @intFromPtr(&thunkVkGetPhysicalDeviceImageFormatProperties) },
        .{ "vkEnumerateDeviceExtensionProperties", @intFromPtr(&thunkVkEnumerateDeviceExtensionProperties) },
        .{ "vkCreateDevice", @intFromPtr(&thunkVkCreateDevice) },
        .{ "vkDestroyDevice", @intFromPtr(&thunkVkDestroyDevice) },
        .{ "vkGetDeviceQueue", @intFromPtr(&thunkVkGetDeviceQueue) },
        .{ "vkDeviceWaitIdle", @intFromPtr(&thunkVkDeviceWaitIdle) },
        .{ "vkQueueWaitIdle", @intFromPtr(&thunkVkQueueWaitIdle) },
        .{ "vkQueueSubmit", @intFromPtr(&thunkVkQueueSubmit) },
        .{ "vkQueueSubmit2", @intFromPtr(&thunkVkQueueSubmit2) },
        .{ "vkQueueSubmit2KHR", @intFromPtr(&thunkVkQueueSubmit2) },
        .{ "vkCreateCommandPool", @intFromPtr(&thunkVkCreateCommandPool) },
        .{ "vkDestroyCommandPool", @intFromPtr(&thunkVkDestroyCommandPool) },
        .{ "vkResetCommandPool", @intFromPtr(&thunkVkResetCommandPool) },
        .{ "vkAllocateCommandBuffers", @intFromPtr(&thunkVkAllocateCommandBuffers) },
        .{ "vkFreeCommandBuffers", @intFromPtr(&thunkVkFreeCommandBuffers) },
        .{ "vkBeginCommandBuffer", @intFromPtr(&thunkVkBeginCommandBuffer) },
        .{ "vkEndCommandBuffer", @intFromPtr(&thunkVkEndCommandBuffer) },
        .{ "vkResetCommandBuffer", @intFromPtr(&thunkVkResetCommandBuffer) },
        .{ "vkCreateFence", @intFromPtr(&thunkVkCreateFence) },
        .{ "vkDestroyFence", @intFromPtr(&thunkVkDestroyFence) },
        .{ "vkWaitForFences", @intFromPtr(&thunkVkWaitForFences) },
        .{ "vkResetFences", @intFromPtr(&thunkVkResetFences) },
        .{ "vkGetFenceStatus", @intFromPtr(&thunkVkGetFenceStatus) },
        .{ "vkCreateSemaphore", @intFromPtr(&thunkVkCreateSemaphore) },
        .{ "vkDestroySemaphore", @intFromPtr(&thunkVkDestroySemaphore) },
        .{ "vkGetSemaphoreCounterValue", @intFromPtr(&thunkVkGetSemaphoreCounterValue) },
        .{ "vkGetSemaphoreCounterValueKHR", @intFromPtr(&thunkVkGetSemaphoreCounterValue) },
        .{ "vkWaitSemaphores", @intFromPtr(&thunkVkWaitSemaphores) },
        .{ "vkWaitSemaphoresKHR", @intFromPtr(&thunkVkWaitSemaphores) },
        .{ "vkSignalSemaphore", @intFromPtr(&thunkVkSignalSemaphore) },
        .{ "vkSignalSemaphoreKHR", @intFromPtr(&thunkVkSignalSemaphore) },
        .{ "vkCreateBuffer", @intFromPtr(&thunkVkCreateBuffer) },
        .{ "vkDestroyBuffer", @intFromPtr(&thunkVkDestroyBuffer) },
        .{ "vkGetBufferMemoryRequirements", @intFromPtr(&thunkVkGetBufferMemoryRequirements) },
        .{ "vkAllocateMemory", @intFromPtr(&thunkVkAllocateMemory) },
        .{ "vkFreeMemory", @intFromPtr(&thunkVkFreeMemory) },
        .{ "vkBindBufferMemory", @intFromPtr(&thunkVkBindBufferMemory) },
        .{ "vkGetBufferDeviceAddress", @intFromPtr(&thunkVkGetBufferDeviceAddress) },
        .{ "vkGetBufferDeviceAddressKHR", @intFromPtr(&thunkVkGetBufferDeviceAddress) },
        .{ "vkMapMemory", @intFromPtr(&thunkVkMapMemory) },
        .{ "vkUnmapMemory", @intFromPtr(&thunkVkUnmapMemory) },
        .{ "vkFlushMappedMemoryRanges", @intFromPtr(&thunkVkFlushMappedMemoryRanges) },
        .{ "vkInvalidateMappedMemoryRanges", @intFromPtr(&thunkVkInvalidateMappedMemoryRanges) },
        .{ "vkCmdCopyBuffer", @intFromPtr(&thunkVkCmdCopyBuffer) },
        .{ "vkCreateImage", @intFromPtr(&thunkVkCreateImage) },
        .{ "vkDestroyImage", @intFromPtr(&thunkVkDestroyImage) },
        .{ "vkGetImageMemoryRequirements", @intFromPtr(&thunkVkGetImageMemoryRequirements) },
        .{ "vkBindImageMemory", @intFromPtr(&thunkVkBindImageMemory) },
        .{ "vkCreateSampler", @intFromPtr(&thunkVkCreateSampler) },
        .{ "vkDestroySampler", @intFromPtr(&thunkVkDestroySampler) },
        .{ "vkCreateShaderModule", @intFromPtr(&thunkVkCreateShaderModule) },
        .{ "vkDestroyShaderModule", @intFromPtr(&thunkVkDestroyShaderModule) },
        .{ "vkCreatePipelineLayout", @intFromPtr(&thunkVkCreatePipelineLayout) },
        .{ "vkDestroyPipelineLayout", @intFromPtr(&thunkVkDestroyPipelineLayout) },
        .{ "vkCreatePipelineCache", @intFromPtr(&thunkVkCreatePipelineCache) },
        .{ "vkDestroyPipelineCache", @intFromPtr(&thunkVkDestroyPipelineCache) },
        .{ "vkGetPipelineCacheData", @intFromPtr(&thunkVkGetPipelineCacheData) },
        .{ "vkCreateQueryPool", @intFromPtr(&thunkVkCreateQueryPool) },
        .{ "vkDestroyQueryPool", @intFromPtr(&thunkVkDestroyQueryPool) },
        .{ "vkGetQueryPoolResults", @intFromPtr(&thunkVkGetQueryPoolResults) },
        .{ "vkCmdResetQueryPool", @intFromPtr(&thunkVkCmdResetQueryPool) },
        .{ "vkCmdBeginQuery", @intFromPtr(&thunkVkCmdBeginQuery) },
        .{ "vkCmdEndQuery", @intFromPtr(&thunkVkCmdEndQuery) },
        .{ "vkCmdWriteTimestamp", @intFromPtr(&thunkVkCmdWriteTimestamp) },
        .{ "vkCreateRenderPass", @intFromPtr(&thunkVkCreateRenderPass) },
        .{ "vkDestroyRenderPass", @intFromPtr(&thunkVkDestroyRenderPass) },
        .{ "vkCreateFramebuffer", @intFromPtr(&thunkVkCreateFramebuffer) },
        .{ "vkDestroyFramebuffer", @intFromPtr(&thunkVkDestroyFramebuffer) },
        .{ "vkCreateDescriptorSetLayout", @intFromPtr(&thunkVkCreateDescriptorSetLayout) },
        .{ "vkDestroyDescriptorSetLayout", @intFromPtr(&thunkVkDestroyDescriptorSetLayout) },
        .{ "vkCreateDescriptorPool", @intFromPtr(&thunkVkCreateDescriptorPool) },
        .{ "vkDestroyDescriptorPool", @intFromPtr(&thunkVkDestroyDescriptorPool) },
        .{ "vkResetDescriptorPool", @intFromPtr(&thunkVkResetDescriptorPool) },
        .{ "vkAllocateDescriptorSets", @intFromPtr(&thunkVkAllocateDescriptorSets) },
        .{ "vkUpdateDescriptorSets", @intFromPtr(&thunkVkUpdateDescriptorSets) },
        .{ "vkCreateComputePipelines", @intFromPtr(&thunkVkCreateComputePipelines) },
        .{ "vkDestroyPipeline", @intFromPtr(&thunkVkDestroyPipeline) },
        .{ "vkCmdBindPipeline", @intFromPtr(&thunkVkCmdBindPipeline) },
        .{ "vkCmdBindDescriptorSets", @intFromPtr(&thunkVkCmdBindDescriptorSets) },
        .{ "vkCmdDispatch", @intFromPtr(&thunkVkCmdDispatch) },
        .{ "vkCreateImageView", @intFromPtr(&thunkVkCreateImageView) },
        .{ "vkDestroyImageView", @intFromPtr(&thunkVkDestroyImageView) },
        .{ "vkCreateBufferView", @intFromPtr(&thunkVkCreateBufferView) },
        .{ "vkDestroyBufferView", @intFromPtr(&thunkVkDestroyBufferView) },
        .{ "vkCreateGraphicsPipelines", @intFromPtr(&thunkVkCreateGraphicsPipelines) },
        .{ "vkCmdBeginRenderPass", @intFromPtr(&thunkVkCmdBeginRenderPass) },
        .{ "vkCmdEndRenderPass", @intFromPtr(&thunkVkCmdEndRenderPass) },
        .{ "vkCmdBeginRendering", @intFromPtr(&thunkVkCmdBeginRendering) },
        .{ "vkCmdBeginRenderingKHR", @intFromPtr(&thunkVkCmdBeginRendering) },
        .{ "vkCmdEndRendering", @intFromPtr(&thunkVkCmdEndRendering) },
        .{ "vkCmdEndRenderingKHR", @intFromPtr(&thunkVkCmdEndRendering) },
        .{ "vkCmdDraw", @intFromPtr(&thunkVkCmdDraw) },
        .{ "vkCmdDrawIndexed", @intFromPtr(&thunkVkCmdDrawIndexed) },
        .{ "vkCmdBindVertexBuffers", @intFromPtr(&thunkVkCmdBindVertexBuffers) },
        .{ "vkCmdBindIndexBuffer", @intFromPtr(&thunkVkCmdBindIndexBuffer) },
        .{ "vkCmdPushConstants", @intFromPtr(&thunkVkCmdPushConstants) },
        .{ "vkCmdSetViewport", @intFromPtr(&thunkVkCmdSetViewport) },
        .{ "vkCmdSetScissor", @intFromPtr(&thunkVkCmdSetScissor) },
        .{ "vkCmdSetLineWidth", @intFromPtr(&thunkVkCmdSetLineWidth) },
        .{ "vkCmdSetDepthBias", @intFromPtr(&thunkVkCmdSetDepthBias) },
        .{ "vkCmdSetDepthBounds", @intFromPtr(&thunkVkCmdSetDepthBounds) },
        .{ "vkCmdSetBlendConstants", @intFromPtr(&thunkVkCmdSetBlendConstants) },
        .{ "vkCmdSetStencilReference", @intFromPtr(&thunkVkCmdSetStencilReference) },
        .{ "vkCmdClearColorImage", @intFromPtr(&thunkVkCmdClearColorImage) },
        .{ "vkCmdBlitImage", @intFromPtr(&thunkVkCmdBlitImage) },
        .{ "vkCmdCopyImageToBuffer", @intFromPtr(&thunkVkCmdCopyImageToBuffer) },
        .{ "vkCmdCopyBufferToImage", @intFromPtr(&thunkVkCmdCopyBufferToImage) },
        .{ "vkCmdPipelineBarrier", @intFromPtr(&thunkVkCmdPipelineBarrier) },
        .{ "vkCmdPipelineBarrier2", @intFromPtr(&thunkVkCmdPipelineBarrier2) },
        .{ "vkCmdPipelineBarrier2KHR", @intFromPtr(&thunkVkCmdPipelineBarrier2) },
        .{ "vkCreateWin32SurfaceKHR", @intFromPtr(&thunkVkCreateWin32SurfaceKHR) },
        .{ "vkDestroySurfaceKHR", @intFromPtr(&thunkVkDestroySurfaceKHR) },
        .{ "vkGetPhysicalDeviceSurfaceSupportKHR", @intFromPtr(&thunkVkGetPhysicalDeviceSurfaceSupportKHR) },
        .{ "vkGetPhysicalDeviceSurfaceCapabilitiesKHR", @intFromPtr(&thunkVkGetPhysicalDeviceSurfaceCapabilitiesKHR) },
        .{ "vkGetPhysicalDeviceSurfaceFormatsKHR", @intFromPtr(&thunkVkGetPhysicalDeviceSurfaceFormatsKHR) },
        .{ "vkGetPhysicalDeviceSurfacePresentModesKHR", @intFromPtr(&thunkVkGetPhysicalDeviceSurfacePresentModesKHR) },
        .{ "vkCreateSwapchainKHR", @intFromPtr(&thunkVkCreateSwapchainKHR) },
        .{ "vkDestroySwapchainKHR", @intFromPtr(&thunkVkDestroySwapchainKHR) },
        .{ "vkGetSwapchainImagesKHR", @intFromPtr(&thunkVkGetSwapchainImagesKHR) },
        .{ "vkAcquireNextImageKHR", @intFromPtr(&thunkVkAcquireNextImageKHR) },
        .{ "vkQueuePresentKHR", @intFromPtr(&thunkVkQueuePresentKHR) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "vk_thunks Vulkan 1.4 dispatch, WSI surface queries, and live GPU info" {
    try std.testing.expectEqualStrings("VK_KHR_wayland_surface", mapWin32ExtToLinux("VK_KHR_win32_surface"));
    try std.testing.expectEqualStrings("VK_KHR_win32_surface", mapLinuxExtToWin32("VK_KHR_wayland_surface"));

    const required = [_][]const u8{
        "vkCreateDevice",
        "vkQueueSubmit",
        "vkQueueSubmit2",
        "vkCreateSwapchainKHR",
        "vkCmdBindVertexBuffers",
        "vkCmdBindIndexBuffer",
        "vkCmdDrawIndexed",
        "vkCmdPushConstants",
        "vkCmdSetViewport",
        "vkCmdSetScissor",
        "vkCmdClearColorImage",
        "vkCmdBlitImage",
        "vkCmdCopyBufferToImage",
        "vkResetCommandPool",
        "vkResetCommandBuffer",
        "vkResetDescriptorPool",
        "vkCreateSampler",
        "vkDestroySampler",
        "vkCreatePipelineCache",
        "vkDestroyPipelineCache",
        "vkGetPipelineCacheData",
        "vkCreateQueryPool",
        "vkDestroyQueryPool",
        "vkGetQueryPoolResults",
        "vkCmdResetQueryPool",
        "vkCmdBeginQuery",
        "vkCmdEndQuery",
        "vkCmdWriteTimestamp",
        "vkGetPhysicalDeviceProperties2",
        "vkGetPhysicalDeviceFeatures2",
        "vkGetPhysicalDeviceMemoryProperties2",
        "vkGetPhysicalDeviceFormatProperties",
        "vkGetPhysicalDeviceFormatProperties2",
        "vkGetPhysicalDeviceImageFormatProperties",
        "vkFlushMappedMemoryRanges",
        "vkInvalidateMappedMemoryRanges",
        "vkGetFenceStatus",
        "vkCmdBeginRendering",
        "vkCmdEndRendering",
        "vkCmdPipelineBarrier2",
        "vkGetSemaphoreCounterValue",
        "vkWaitSemaphores",
        "vkSignalSemaphore",
        "vkGetBufferDeviceAddress",
        "vkGetPhysicalDeviceSurfaceSupportKHR",
        "vkGetPhysicalDeviceSurfaceCapabilitiesKHR",
        "vkGetPhysicalDeviceSurfaceFormatsKHR",
        "vkGetPhysicalDeviceSurfacePresentModesKHR",
    };
    for (required) |name| {
        try std.testing.expect(resolveVkThunk(name) != null);
    }

    // Synthetic Win32 surface -> WSI capability queries
    var surface: u64 = 0;
    const sci = VkWin32SurfaceCreateInfoKHR{
        .sType = 1000009000,
        .pNext = null,
        .flags = 0,
        .hinstance = null,
        .hwnd = 0x10001,
    };
    try std.testing.expectEqual(VK_SUCCESS, thunkVkCreateWin32SurfaceKHR(null, &sci, null, &surface));
    try std.testing.expect(isSyntheticSurface(surface));

    var supported: u32 = 0;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkGetPhysicalDeviceSurfaceSupportKHR(null, 0, surface, &supported));
    try std.testing.expectEqual(@as(u32, 1), supported);

    var caps: VkSurfaceCapabilitiesKHR = undefined;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkGetPhysicalDeviceSurfaceCapabilitiesKHR(null, surface, &caps));
    try std.testing.expectEqual(@as(u32, 2), caps.minImageCount);
    try std.testing.expectEqual(@as(u32, 1280), caps.currentExtent.width);

    var fmt_cnt: u32 = 0;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkGetPhysicalDeviceSurfaceFormatsKHR(null, surface, &fmt_cnt, null));
    try std.testing.expectEqual(@as(u32, 2), fmt_cnt);
    var fmts: [2]VkSurfaceFormatKHR = undefined;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkGetPhysicalDeviceSurfaceFormatsKHR(null, surface, &fmt_cnt, &fmts));
    try std.testing.expectEqual(@as(u32, 44), fmts[0].format);

    var mode_cnt: u32 = 0;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkGetPhysicalDeviceSurfacePresentModesKHR(null, surface, &mode_cnt, null));
    try std.testing.expectEqual(@as(u32, 3), mode_cnt);
    var modes: [3]u32 = undefined;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkGetPhysicalDeviceSurfacePresentModesKHR(null, surface, &mode_cnt, &modes));
    try std.testing.expectEqual(@as(u32, 1), modes[0]); // VK_PRESENT_MODE_MAILBOX_KHR
    try std.testing.expectEqual(@as(u32, 0), modes[1]); // VK_PRESENT_MODE_IMMEDIATE_KHR
    try std.testing.expectEqual(@as(u32, 2), modes[2]); // VK_PRESENT_MODE_FIFO_KHR

    var sc: u64 = 0;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkCreateSwapchainKHR(null, null, null, &sc));
    var img_cnt: u32 = 0;
    try std.testing.expectEqual(VK_SUCCESS, thunkVkGetSwapchainImagesKHR(null, sc, &img_cnt, null));
    try std.testing.expectEqual(@as(u32, 2), img_cnt);
    thunkVkDestroySurfaceKHR(null, surface, null);

    // Live hardware GPU query (graceful if no Vulkan ICD present, strict check when present)
    if (queryPrimaryGpuInfo()) |gpu| {
        try std.testing.expect(gpu.name_len > 0);
        try std.testing.expect(gpu.vendor_id != 0);
        try std.testing.expect(gpu.api_version >= ((1 << 22) | (0 << 12)));
    }

    // Verify queue -> device tracking for device-layer vkQueuePresentKHR dispatch
    var dummy_dev: u8 = 0;
    var dummy_queue: u8 = 0;
    recordQueueDevice(&dummy_queue, &dummy_dev);
    try std.testing.expectEqual(@as(?*anyopaque, &dummy_dev), findDeviceForQueue(&dummy_queue));
    g_queue_devices = @splat(.{});

    // Verify dynamic x86_64 Win64 -> SysV 10-argument trampoline generator
    if (builtin.cpu.arch == .x86_64 and (builtin.os.tag == .linux or builtin.os.tag == .freebsd)) {
        const hostSum10 = struct {
            fn f(a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64, a6: u64, a7: u64, a8: u64, a9: u64) callconv(.c) u64 {
                return a0 + a1 * 2 + a2 * 3 + a3 * 4 + a4 * 5 + a5 * 6 + a6 * 7 + a7 * 8 + a8 * 9 + a9 * 10;
            }
        }.f;
        const stub = getOrCreateDynamicVkThunk(@ptrCast(@constCast(&hostSum10)));
        try std.testing.expect(stub != 0);
        const Win64Fn10 = *const fn (u64, u64, u64, u64, u64, u64, u64, u64, u64, u64) callconv(win64_cc) u64;
        const callable: Win64Fn10 = @ptrFromInt(stub);
        const res = callable(1, 2, 3, 4, 5, 6, 7, 8, 9, 10);
        try std.testing.expectEqual(@as(u64, 385), res);
    }
}

test "vk_thunks maps Win32 device extensions to _fd, honors vendor hide flags, and clamps swapchain safely" {
    const in_exts = [_][*:0]const u8{
        "VK_KHR_swapchain",
        "VK_KHR_external_memory_win32",
        "VK_KHR_external_semaphore_win32",
        "VK_KHR_external_fence_win32",
        "VK_KHR_win32_keyed_mutex",
        "VK_EXT_full_screen_exclusive",
        "VK_KHR_external_memory_fd", // duplicate after translation
    };
    var out_exts: [16][*:0]const u8 = undefined;
    const out_len = mapDeviceExtensionsForLinux(&in_exts, &out_exts);
    try std.testing.expectEqual(@as(usize, 4), out_len);
    try std.testing.expectEqualStrings("VK_KHR_swapchain", std.mem.span(out_exts[0]));
    try std.testing.expectEqualStrings("VK_KHR_external_memory_fd", std.mem.span(out_exts[1]));
    try std.testing.expectEqualStrings("VK_KHR_external_semaphore_fd", std.mem.span(out_exts[2]));
    try std.testing.expectEqualStrings("VK_KHR_external_fence_fd", std.mem.span(out_exts[3]));

    // Vendor hide filter helper
    try std.testing.expect(isVendorHidden(vendor_quirks.PCI_VENDOR_NVIDIA, true, false));
    try std.testing.expect(!isVendorHidden(vendor_quirks.PCI_VENDOR_AMD, true, false));
    try std.testing.expect(isVendorHidden(vendor_quirks.PCI_VENDOR_AMD, false, true));
    try std.testing.expect(!isVendorHidden(vendor_quirks.PCI_VENDOR_INTEL, true, true));

    // Swapchain quirks: NEVER clamp below caps.minImageCount (e.g., 4 > clamp 3)
    const nv_quirks = vendor_quirks.detectWsiQuirksWithDriverId(
        vendor_quirks.PCI_VENDOR_NVIDIA,
        0x1B80, // GTX 1080 Pascal
        vendor_quirks.VkDriverId.nvidia_proprietary,
        "NVIDIA",
        false,
    );
    const strict_caps = VkSurfaceCapabilitiesKHR{
        .minImageCount = 4,
        .maxImageCount = 6,
        .currentExtent = .{ .width = 1920, .height = 1080 },
        .minImageExtent = .{ .width = 1, .height = 1 },
        .maxImageExtent = .{ .width = 16384, .height = 16384 },
        .maxImageArrayLayers = 1,
        .supportedTransforms = 1,
        .currentTransform = 1,
        .supportedCompositeAlpha = 1,
        .supportedUsageFlags = 0x10,
    };

    var sc_wl_no_sync = std.mem.zeroes(VkSwapchainCreateInfoKHR);
    sc_wl_no_sync.minImageCount = 2;
    sc_wl_no_sync.presentMode = @intFromEnum(vendor_quirks.PresentMode.mailbox);
    applySwapchainQuirks(&sc_wl_no_sync, nv_quirks, strict_caps, true, false, false);
    try std.testing.expectEqual(@as(u32, 4), sc_wl_no_sync.minImageCount);
    try std.testing.expectEqual(@intFromEnum(vendor_quirks.PresentMode.fifo), sc_wl_no_sync.presentMode);

    // Wayland WITH explicit sync keeps MAILBOX; tearing allows IMMEDIATE
    var sc_wl_sync = std.mem.zeroes(VkSwapchainCreateInfoKHR);
    sc_wl_sync.minImageCount = 5;
    sc_wl_sync.presentMode = @intFromEnum(vendor_quirks.PresentMode.mailbox);
    applySwapchainQuirks(&sc_wl_sync, nv_quirks, strict_caps, true, true, false);
    try std.testing.expectEqual(@as(u32, 4), sc_wl_sync.minImageCount);
    try std.testing.expectEqual(@intFromEnum(vendor_quirks.PresentMode.mailbox), sc_wl_sync.presentMode);

    var sc_wl_tear = std.mem.zeroes(VkSwapchainCreateInfoKHR);
    sc_wl_tear.minImageCount = 4;
    sc_wl_tear.presentMode = @intFromEnum(vendor_quirks.PresentMode.immediate);
    applySwapchainQuirks(&sc_wl_tear, nv_quirks, strict_caps, true, true, true);
    try std.testing.expectEqual(@intFromEnum(vendor_quirks.PresentMode.immediate), sc_wl_tear.presentMode);

    // X11 surface never applies Wayland FIFO fallback
    var sc_x11 = std.mem.zeroes(VkSwapchainCreateInfoKHR);
    sc_x11.minImageCount = 4;
    sc_x11.presentMode = @intFromEnum(vendor_quirks.PresentMode.mailbox);
    applySwapchainQuirks(&sc_x11, nv_quirks, strict_caps, false, false, false);
    try std.testing.expectEqual(@intFromEnum(vendor_quirks.PresentMode.mailbox), sc_x11.presentMode);
}
