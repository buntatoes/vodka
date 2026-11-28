// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Vulkan Wayland WSI bridge (VK_KHR_win32_surface <-> VK_KHR_wayland_surface
// and Win32 external memory/semaphore/fence <-> Linux FD extension mapping).

const std = @import("std");
pub const vendor_quirks = @import("vk_vendor_quirks");

pub const VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR: u32 = 1000006000;
pub const VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR: u32 = 1000001000;
pub const VK_SUCCESS: i32 = 0;
pub const VK_ERROR_OUT_OF_HOST_MEMORY: i32 = -1;

pub const WsiQuirks = vendor_quirks.WsiQuirks;
pub const PresentMode = vendor_quirks.PresentMode;
pub const SupportTier = vendor_quirks.SupportTier;
pub const detectWsiQuirks = vendor_quirks.detectWsiQuirks;

pub const VkWaylandSurfaceCreateInfoKHR = extern struct {
    sType: u32 = VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    display: ?*anyopaque = null,
    surface: ?*anyopaque = null,
};

pub const SwapchainRequest = struct {
    present_mode: PresentMode = .fifo,
    min_image_count: u32 = 2,
    surface_min_images: u32 = 2,
    surface_max_images: u32 = 8,
};

pub const ResolvedSwapchainConfig = struct {
    present_mode: PresentMode,
    min_image_count: u32,
    use_linux_drm_syncobj: bool,
    warn_legacy_gpu: bool,
    support_tier: SupportTier,
};

pub const InstanceExtensions = struct {
    has_win32_surface: bool = false,
    has_wayland_surface: bool = false,
};

pub const DeviceExtensions = struct {
    has_external_memory_win32: bool = false,
    has_external_memory_fd: bool = false,
    has_external_semaphore_win32: bool = false,
    has_external_semaphore_fd: bool = false,
    has_external_fence_win32: bool = false,
    has_external_fence_fd: bool = false,
};

pub fn mapInstanceExtensions(ext: *InstanceExtensions) void {
    if (ext.has_win32_surface) ext.has_wayland_surface = true;
    if (ext.has_wayland_surface) ext.has_win32_surface = true;
}

pub fn mapDeviceExtensions(ext: *DeviceExtensions) void {
    if (ext.has_external_memory_win32) ext.has_external_memory_fd = true;
    if (ext.has_external_memory_fd) ext.has_external_memory_win32 = true;
    if (ext.has_external_semaphore_win32) ext.has_external_semaphore_fd = true;
    if (ext.has_external_semaphore_fd) ext.has_external_semaphore_win32 = true;
    if (ext.has_external_fence_win32) ext.has_external_fence_fd = true;
    if (ext.has_external_fence_fd) ext.has_external_fence_win32 = true;
}

pub fn makeSurfaceCreateInfo(wl_display: ?*anyopaque, wl_surface: ?*anyopaque) VkWaylandSurfaceCreateInfoKHR {
    return .{
        .display = wl_display,
        .surface = wl_surface,
    };
}

/// Applies detected host Vulkan ICD quirks to Wayland swapchain creation parameters
/// (present mode selection, swapchain image count clamping, and explicit sync flags).
pub fn resolveSwapchainConfig(quirks: WsiQuirks, req: SwapchainRequest) ResolvedSwapchainConfig {
    return .{
        .present_mode = quirks.resolvePresentMode(req.present_mode),
        .min_image_count = quirks.resolveSwapchainImageCount(
            req.min_image_count,
            req.surface_min_images,
            req.surface_max_images,
        ),
        .use_linux_drm_syncobj = quirks.use_linux_drm_syncobj,
        .warn_legacy_gpu = quirks.warn_legacy_gpu,
        .support_tier = quirks.support_tier,
    };
}

test "Vulkan Wayland WSI extension mapping and create info layout" {
    var inst = InstanceExtensions{ .has_win32_surface = true };
    mapInstanceExtensions(&inst);
    try std.testing.expect(inst.has_wayland_surface);

    var dev = DeviceExtensions{
        .has_external_memory_fd = true,
        .has_external_semaphore_win32 = true,
        .has_external_fence_fd = true,
    };
    mapDeviceExtensions(&dev);
    try std.testing.expect(dev.has_external_memory_win32);
    try std.testing.expect(dev.has_external_semaphore_fd);
    try std.testing.expect(dev.has_external_fence_win32);

    const ci = makeSurfaceCreateInfo(null, null);
    try std.testing.expectEqual(VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR, ci.sType);
}

test "Vulkan Wayland WSI swapchain config applies AMD, NVIDIA, and Intel vendor quirks" {
    const req = SwapchainRequest{
        .present_mode = .mailbox,
        .min_image_count = 5,
        .surface_min_images = 2,
        .surface_max_images = 8,
    };

    const radv = resolveSwapchainConfig(detectWsiQuirks(vendor_quirks.PCI_VENDOR_AMD, 0x744C, "radv", false), req);
    try std.testing.expectEqual(PresentMode.mailbox, radv.present_mode);
    try std.testing.expectEqual(@as(u32, 5), radv.min_image_count);
    try std.testing.expect(!radv.use_linux_drm_syncobj);
    try std.testing.expectEqual(SupportTier.verified, radv.support_tier);

    const rtx = resolveSwapchainConfig(detectWsiQuirks(vendor_quirks.PCI_VENDOR_NVIDIA, 0x2684, "nvidia", false), req);
    try std.testing.expectEqual(PresentMode.fifo, rtx.present_mode);
    try std.testing.expectEqual(@as(u32, 3), rtx.min_image_count);
    try std.testing.expect(rtx.use_linux_drm_syncobj);
    try std.testing.expect(!rtx.warn_legacy_gpu);
    try std.testing.expectEqual(SupportTier.experimental, rtx.support_tier);

    const intel_arc = resolveSwapchainConfig(detectWsiQuirks(vendor_quirks.PCI_VENDOR_INTEL, 0x56A0, "anv", false), req);
    try std.testing.expectEqual(PresentMode.mailbox, intel_arc.present_mode);
    try std.testing.expectEqual(@as(u32, 3), intel_arc.min_image_count);
    try std.testing.expect(!intel_arc.use_linux_drm_syncobj);
    try std.testing.expectEqual(SupportTier.experimental, intel_arc.support_tier);
}
