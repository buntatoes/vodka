// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vulkan Wayland WSI bridge (VK_KHR_win32_surface <-> VK_KHR_wayland_surface
// and Win32 external memory/semaphore/fence <-> Linux FD extension mapping).

const std = @import("std");
pub const vendor_quirks = @import("vk_vendor_quirks");
const display = @import("display.zig");
const protocol = @import("protocol.zig");
const wire = @import("wire.zig");
const window = @import("window.zig");

pub const VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR: u32 = 1000006000;
pub const VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR: u32 = 1000001000;
pub const VK_SUCCESS: i32 = 0;
pub const VK_ERROR_OUT_OF_HOST_MEMORY: i32 = -1;

pub const WsiQuirks = vendor_quirks.WsiQuirks;
pub const PresentMode = vendor_quirks.PresentMode;
pub const SupportTier = vendor_quirks.SupportTier;
pub const detectWsiQuirks = vendor_quirks.detectWsiQuirks;

pub const VkExtent2D = extern struct {
    width: u32 = 0,
    height: u32 = 0,
};

pub const FractionalSwapchainExtent = struct {
    swapchain_extent: VkExtent2D,
    viewport_dest_width: i32,
    viewport_dest_height: i32,
    buffer_scale: i32,
    scale_120: u32,
    dpi: u32,
    uses_viewporter: bool,
};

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
    is_wayland: bool = true,
    explicit_sync_active: bool = false,
    tearing_allowed: bool = false,
};

pub const ResolvedSwapchainConfig = struct {
    present_mode: PresentMode,
    min_image_count: u32,
    use_linux_drm_syncobj: bool,
    allow_tearing: bool,
    warn_legacy_gpu: bool,
    support_tier: SupportTier,
};

pub const ExplicitSyncFrame = struct {
    syncobj_surface_id: wire.ObjectId,
    acquire_timeline_id: wire.ObjectId,
    acquire_point: u64,
    release_timeline_id: wire.ObjectId,
    release_point: u64,
    tearing_control_id: wire.ObjectId = 0,
    prefer_async_tearing: bool = false,
};

/// Encodes wp_linux_drm_syncobj_surface_v1 acquire/release timeline points (and optional
/// wp_tearing_control_v1 presentation hint) prior to wl_surface.commit.
pub fn encodeExplicitSyncFrame(
    b: *wire.MessageBuilder,
    frame: ExplicitSyncFrame,
) !void {
    if (frame.syncobj_surface_id != 0) {
        if (frame.acquire_timeline_id != 0) {
            try protocol.encodeLinuxDrmSyncobjSetAcquirePoint(
                b,
                frame.syncobj_surface_id,
                frame.acquire_timeline_id,
                frame.acquire_point,
            );
        }
        if (frame.release_timeline_id != 0) {
            try protocol.encodeLinuxDrmSyncobjSetReleasePoint(
                b,
                frame.syncobj_surface_id,
                frame.release_timeline_id,
                frame.release_point,
            );
        }
    }
    if (frame.tearing_control_id != 0) {
        const hint = if (frame.prefer_async_tearing)
            protocol.TearingPresentationHint.@"async"
        else
            protocol.TearingPresentationHint.vsync;
        try protocol.encodeTearingControlSetPresentationHint(b, frame.tearing_control_id, hint);
    }
}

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
    const resolved_mode = quirks.resolvePresentModeForSurface(
        req.present_mode,
        req.is_wayland,
        req.explicit_sync_active,
        req.tearing_allowed,
    );
    return .{
        .present_mode = resolved_mode,
        .min_image_count = quirks.resolveSwapchainImageCount(
            req.min_image_count,
            req.surface_min_images,
            req.surface_max_images,
        ),
        .use_linux_drm_syncobj = quirks.use_linux_drm_syncobj,
        .allow_tearing = req.tearing_allowed and resolved_mode == .immediate,
        .warn_legacy_gpu = quirks.warn_legacy_gpu,
        .support_tier = quirks.support_tier,
    };
}

/// Compute native physical Vulkan swapchain extent and Wayland surface presentation metadata
/// for a logical surface size and 120ths fractional scale:
/// - With wp_viewporter: keeps wl_surface.set_buffer_scale(1), renders swapchain at crisp native
///   physical pixels (ceil(logical * scale_120 / 120)), and sets wp_viewport destination to logical size.
/// - Without wp_viewporter: falls back to integer buffer scale ceil(scale_120 / 120).
pub fn resolveSwapchainExtent(
    logical_width: i32,
    logical_height: i32,
    scale_120: u32,
    has_viewporter: bool,
    min_extent: VkExtent2D,
    max_extent: VkExtent2D,
) FractionalSwapchainExtent {
    const lw = @max(@as(i32, 1), logical_width);
    const lh = @max(@as(i32, 1), logical_height);
    const s: u32 = if (scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else scale_120;
    const int_scale: u32 = @max(@as(u32, 1), (s + display.FRACTIONAL_SCALE_DENOM - 1) / display.FRACTIONAL_SCALE_DENOM);
    const backing_scale: u32 = if (has_viewporter) s else int_scale * display.FRACTIONAL_SCALE_DENOM;

    const raw_w = display.logicalSizeToPhysicalCeil(lw, backing_scale);
    const raw_h = display.logicalSizeToPhysicalCeil(lh, backing_scale);

    const clamp_min_w: u32 = @max(@as(u32, 1), min_extent.width);
    const clamp_min_h: u32 = @max(@as(u32, 1), min_extent.height);
    const clamp_max_w: u32 = if (max_extent.width >= clamp_min_w) max_extent.width else raw_w;
    const clamp_max_h: u32 = if (max_extent.height >= clamp_min_h) max_extent.height else raw_h;

    return .{
        .swapchain_extent = .{
            .width = std.math.clamp(raw_w, clamp_min_w, clamp_max_w),
            .height = std.math.clamp(raw_h, clamp_min_h, clamp_max_h),
        },
        .viewport_dest_width = lw,
        .viewport_dest_height = lh,
        .buffer_scale = if (has_viewporter) 1 else @intCast(int_scale),
        .scale_120 = s,
        .dpi = display.scale120ToDpi(s),
        .uses_viewporter = has_viewporter,
    };
}

pub fn resolveWindowSwapchainExtent(
    win: *const window.WindowSurface,
    min_extent: VkExtent2D,
    max_extent: VkExtent2D,
) FractionalSwapchainExtent {
    const has_vp = win.wp_viewport_id != 0 or !win.use_integer_scale_fallback;
    const scale = if (win.dpi_awareness == .unaware) display.FRACTIONAL_SCALE_DENOM else win.scale_120;
    return resolveSwapchainExtent(
        win.window_rect.width,
        win.window_rect.height,
        scale,
        has_vp,
        min_extent,
        max_extent,
    );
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

test "Vulkan Wayland WSI fractional-scale swapchain extent renders native 4K and 1080p cleanly" {
    const min_e = VkExtent2D{ .width = 1, .height = 1 };
    const max_e = VkExtent2D{ .width = 16384, .height = 16384 };

    // 4K @ 150% (2560x1440 logical, scale_120 = 180) with wp_viewporter -> native 3840x2160 swapchain, buffer_scale = 1
    const sc_4k = resolveSwapchainExtent(2560, 1440, 180, true, min_e, max_e);
    try std.testing.expectEqual(@as(u32, 3840), sc_4k.swapchain_extent.width);
    try std.testing.expectEqual(@as(u32, 2160), sc_4k.swapchain_extent.height);
    try std.testing.expectEqual(@as(i32, 2560), sc_4k.viewport_dest_width);
    try std.testing.expectEqual(@as(i32, 1440), sc_4k.viewport_dest_height);
    try std.testing.expectEqual(@as(i32, 1), sc_4k.buffer_scale);
    try std.testing.expectEqual(@as(u32, 144), sc_4k.dpi);

    // 1080p @ 100% (1920x1080 logical, scale_120 = 120) -> 1920x1080 swapchain
    const sc_1080p = resolveSwapchainExtent(1920, 1080, 120, true, min_e, max_e);
    try std.testing.expectEqual(@as(u32, 1920), sc_1080p.swapchain_extent.width);
    try std.testing.expectEqual(@as(u32, 1080), sc_1080p.swapchain_extent.height);
    try std.testing.expectEqual(@as(i32, 1), sc_1080p.buffer_scale);
    try std.testing.expectEqual(@as(u32, 96), sc_1080p.dpi);

    // 125% fractional (1280x720 logical, scale_120 = 150) -> crisp 1600x900 physical swapchain
    const sc_125 = resolveSwapchainExtent(1280, 720, 150, true, min_e, max_e);
    try std.testing.expectEqual(@as(u32, 1600), sc_125.swapchain_extent.width);
    try std.testing.expectEqual(@as(u32, 900), sc_125.swapchain_extent.height);
    try std.testing.expectEqual(@as(i32, 1), sc_125.buffer_scale);

    // Without wp_viewporter: falls back to integer buffer_scale = 2 for 150%
    const sc_fb = resolveSwapchainExtent(1280, 720, 180, false, min_e, max_e);
    try std.testing.expectEqual(@as(u32, 2560), sc_fb.swapchain_extent.width);
    try std.testing.expectEqual(@as(u32, 1440), sc_fb.swapchain_extent.height);
    try std.testing.expectEqual(@as(i32, 2), sc_fb.buffer_scale);
    try std.testing.expect(!sc_fb.uses_viewporter);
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

    // Wayland explicit sync + tearing allows MAILBOX/IMMEDIATE on NVIDIA Pascal/RTX
    const rtx_sync = resolveSwapchainConfig(detectWsiQuirks(vendor_quirks.PCI_VENDOR_NVIDIA, 0x1B80, "nvidia", false), .{
        .present_mode = .immediate,
        .min_image_count = 2,
        .surface_min_images = 4,
        .surface_max_images = 8,
        .is_wayland = true,
        .explicit_sync_active = true,
        .tearing_allowed = true,
    });
    try std.testing.expectEqual(PresentMode.immediate, rtx_sync.present_mode);
    try std.testing.expect(rtx_sync.allow_tearing);
    try std.testing.expectEqual(@as(u32, 4), rtx_sync.min_image_count);

    // Explicit sync frame encoder emits acquire/release points + tearing hint cleanly
    var b = wire.MessageBuilder.init(std.testing.allocator);
    defer b.deinit();
    try encodeExplicitSyncFrame(&b, .{
        .syncobj_surface_id = 31,
        .acquire_timeline_id = 32,
        .acquire_point = 100,
        .release_timeline_id = 33,
        .release_point = 101,
        .tearing_control_id = 34,
        .prefer_async_tearing = true,
    });
    try std.testing.expect(b.buf.items.len >= 3 * 8);
}
