// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Host Vulkan ICD detection and Wayland WSI quirk selection for AMD (RADV),
// NVIDIA Pascal GTX 1000+ through Blackwell (proprietary & NVK), and
// Intel Gen9.5 / Gen11 / Gen12 Xe / Arc / Xe2 / Xe3 (ANV).
// Core logic lives in vk_vendor_quirks.hln and is emitted to zero-std Zig
// by `hlc --no-gc --freestanding --emit-zig` during build.

const std = @import("std");
const h = @import("vk_vendor_quirks_h");

pub const PCI_VENDOR_AMD: u32 = h.G_main__pci_vendor_amd;
pub const PCI_VENDOR_NVIDIA: u32 = h.G_main__pci_vendor_nvidia;
pub const PCI_VENDOR_INTEL: u32 = h.G_main__pci_vendor_intel;

/// Minimum NVIDIA PCI device ID for Pascal GP102+ (GTX 1000 series) hardware.
pub const NVIDIA_PASCAL_MIN_DEVICE_ID: u32 = h.G_main__nvidia_pascal_min_device_id;
/// Minimum NVIDIA PCI device ID for Turing (RTX 2000 series) hardware.
pub const NVIDIA_TURING_MIN_DEVICE_ID: u32 = h.G_main__nvidia_turing_min_device_id;

/// Standard Vulkan VkDriverId values from VkPhysicalDeviceDriverProperties.
pub const VkDriverId = struct {
    pub const amd_proprietary: u32 = h.G_main__vk_driver_amd_proprietary;
    pub const amd_open_source: u32 = h.G_main__vk_driver_amd_open_source;
    pub const mesa_radv: u32 = h.G_main__vk_driver_mesa_radv;
    pub const nvidia_proprietary: u32 = h.G_main__vk_driver_nvidia_proprietary;
    pub const intel_proprietary_windows: u32 = h.G_main__vk_driver_intel_proprietary_windows;
    pub const intel_open_source_mesa: u32 = h.G_main__vk_driver_intel_open_source_mesa;
    pub const mesa_llvmpipe: u32 = h.G_main__vk_driver_mesa_llvmpipe;
    pub const mesa_venus: u32 = h.G_main__vk_driver_mesa_venus;
    pub const mesa_nvk: u32 = h.G_main__vk_driver_mesa_nvk;
};

pub const HostGpuVendor = enum(u8) {
    amd,
    nvidia,
    intel,
    other,

    pub fn fromVendorId(vendor_id: u32) HostGpuVendor {
        return @enumFromInt(@intFromEnum(h.vodka_vendor_from_id(vendor_id)));
    }
};

pub const IcdDriver = enum(u8) {
    radv,
    nvidia,
    nvk,
    anv,
    venus,
    lavapipe,
    other,
};

pub const SupportTier = enum(u8) {
    verified,
    experimental,
    unsupported_legacy,
};

pub const PresentMode = enum(u32) {
    immediate = 0,
    mailbox = 1,
    fifo = 2,
    fifo_relaxed = 3,
};

inline fn slicePtr(s: []const u8) [*c]u8 {
    return if (s.len == 0) null else @constCast(s.ptr);
}

/// Wayland WSI and presentation quirks tuned per host Vulkan ICD and GPU family.
pub const WsiQuirks = struct {
    vendor: HostGpuVendor,
    icd: IcdDriver,
    support_tier: SupportTier,
    prefer_fifo_on_wayland: bool,
    use_linux_drm_syncobj: bool,
    clamp_swapchain_count: u32,
    synthesize_vram_for_igpu: bool,
    warn_legacy_gpu: bool,

    pub fn resolvePresentMode(self: WsiQuirks, requested: PresentMode) PresentMode {
        return self.resolvePresentModeForSurface(requested, true, false, false);
    }

    pub fn resolvePresentModeForSurface(
        self: WsiQuirks,
        requested: PresentMode,
        is_wayland: bool,
        explicit_sync_active: bool,
        tearing_allowed: bool,
    ) PresentMode {
        const res = h.vodka_resolve_present_mode_for_surface(
            self.prefer_fifo_on_wayland,
            @enumFromInt(@intFromEnum(requested)),
            is_wayland,
            explicit_sync_active,
            tearing_allowed,
        );
        return @enumFromInt(@intFromEnum(res));
    }

    pub fn resolveSwapchainImageCount(
        self: WsiQuirks,
        requested: u32,
        min_supported: u32,
        max_supported: u32,
    ) u32 {
        return h.vodka_resolve_swapchain_image_count(
            self.clamp_swapchain_count,
            requested,
            min_supported,
            max_supported,
        );
    }

    pub fn synthesizedVramBytes(self: WsiQuirks, system_ram_bytes: u64) u64 {
        return h.vodka_synthesized_vram_bytes(self.synthesize_vram_for_igpu, system_ram_bytes);
    }
};

pub fn isNvidiaPascalOrNewer(device_id: u32) bool {
    return h.vodka_is_nvidia_pascal_or_newer(device_id);
}

pub fn isIntelGen12OrNewer(device_id: u32) bool {
    return h.vodka_is_intel_gen12_or_newer(device_id);
}

pub fn isIntelGen9_5OrNewer(device_id: u32) bool {
    return h.vodka_is_intel_gen9_5_or_newer(device_id);
}

pub fn detectIcdDriverWithId(vendor_id: u32, driver_id: u32, driver_name: []const u8) IcdDriver {
    return @enumFromInt(@intFromEnum(h.vodka_detect_icd_driver_with_id(
        vendor_id,
        driver_id,
        slicePtr(driver_name),
        driver_name.len,
    )));
}

pub fn detectIcdDriver(vendor_id: u32, driver_name: []const u8) IcdDriver {
    return detectIcdDriverWithId(vendor_id, 0, driver_name);
}

pub fn detectWsiQuirksWithDriverId(
    vendor_id: u32,
    device_id: u32,
    driver_id: u32,
    driver_name: []const u8,
    is_integrated_gpu: bool,
) WsiQuirks {
    const q = h.vodka_detect_wsi_quirks_with_driver_id(
        vendor_id,
        device_id,
        driver_id,
        slicePtr(driver_name),
        driver_name.len,
        is_integrated_gpu,
    );
    return .{
        .vendor = @enumFromInt(@intFromEnum(q.vendor)),
        .icd = @enumFromInt(@intFromEnum(q.icd)),
        .support_tier = @enumFromInt(@intFromEnum(q.support_tier)),
        .prefer_fifo_on_wayland = q.prefer_fifo_on_wayland,
        .use_linux_drm_syncobj = q.use_linux_drm_syncobj,
        .clamp_swapchain_count = q.clamp_swapchain_count,
        .synthesize_vram_for_igpu = q.synthesize_vram_for_igpu,
        .warn_legacy_gpu = q.warn_legacy_gpu,
    };
}

pub fn detectWsiQuirks(
    vendor_id: u32,
    device_id: u32,
    driver_name: []const u8,
    is_integrated_gpu: bool,
) WsiQuirks {
    return detectWsiQuirksWithDriverId(vendor_id, device_id, 0, driver_name, is_integrated_gpu);
}

pub fn scorePhysicalDevice(
    vendor_id: u32,
    device_id: u32,
    device_type: u32,
    api_version: u32,
    vram_bytes: u64,
) u32 {
    return h.vodka_score_physical_device(vendor_id, device_id, device_type, api_version, vram_bytes);
}

// -----------------------------------------------------------------------------
// Unit tests
// -----------------------------------------------------------------------------

test "detectIcdDriver recognizes radv, nvidia, nvk, anv, venus, and lavapipe by driverID and name" {
    try std.testing.expectEqual(IcdDriver.radv, detectIcdDriver(PCI_VENDOR_AMD, "radv"));
    try std.testing.expectEqual(IcdDriver.radv, detectIcdDriver(PCI_VENDOR_AMD, "Mesa RADV"));
    try std.testing.expectEqual(IcdDriver.nvidia, detectIcdDriver(PCI_VENDOR_NVIDIA, "NVIDIA"));
    try std.testing.expectEqual(IcdDriver.nvk, detectIcdDriver(PCI_VENDOR_NVIDIA, "NVK (Mesa)"));
    try std.testing.expectEqual(IcdDriver.anv, detectIcdDriver(PCI_VENDOR_INTEL, "anv"));
    try std.testing.expectEqual(IcdDriver.anv, detectIcdDriver(PCI_VENDOR_INTEL, "Intel open-source Mesa driver"));
    try std.testing.expectEqual(IcdDriver.nvk, detectIcdDriverWithId(PCI_VENDOR_NVIDIA, VkDriverId.mesa_nvk, "NVIDIA GeForce GTX 1080"));
    try std.testing.expectEqual(IcdDriver.nvidia, detectIcdDriverWithId(PCI_VENDOR_NVIDIA, VkDriverId.nvidia_proprietary, "NVIDIA"));
    try std.testing.expectEqual(IcdDriver.radv, detectIcdDriverWithId(PCI_VENDOR_AMD, VkDriverId.mesa_radv, ""));
    try std.testing.expectEqual(IcdDriver.anv, detectIcdDriverWithId(PCI_VENDOR_INTEL, VkDriverId.intel_open_source_mesa, ""));
    try std.testing.expectEqual(IcdDriver.venus, detectIcdDriverWithId(0x1AF4, VkDriverId.mesa_venus, ""));
    try std.testing.expectEqual(IcdDriver.lavapipe, detectIcdDriverWithId(0x10005, VkDriverId.mesa_llvmpipe, ""));
    try std.testing.expectEqual(IcdDriver.radv, detectIcdDriver(PCI_VENDOR_AMD, ""));
    try std.testing.expectEqual(IcdDriver.nvidia, detectIcdDriver(PCI_VENDOR_NVIDIA, ""));
    try std.testing.expectEqual(IcdDriver.anv, detectIcdDriver(PCI_VENDOR_INTEL, ""));
}

test "AMD RADV keeps verified unclamped Wayland fast path" {
    const q = detectWsiQuirks(PCI_VENDOR_AMD, 0x744C, "radv", false);
    try std.testing.expectEqual(HostGpuVendor.amd, q.vendor);
    try std.testing.expectEqual(IcdDriver.radv, q.icd);
    try std.testing.expectEqual(SupportTier.verified, q.support_tier);
    try std.testing.expect(!q.prefer_fifo_on_wayland);
    try std.testing.expect(!q.use_linux_drm_syncobj);
    try std.testing.expectEqual(@as(u32, 0), q.clamp_swapchain_count);
    try std.testing.expect(!q.synthesize_vram_for_igpu);
    try std.testing.expect(!q.warn_legacy_gpu);
    try std.testing.expectEqual(PresentMode.mailbox, q.resolvePresentMode(.mailbox));
    try std.testing.expectEqual(@as(u32, 4), q.resolveSwapchainImageCount(4, 2, 8));
}

test "NVIDIA Pascal GTX 1000+ through Blackwell proprietary and NVK support experimental tier and surface-gated FIFO" {
    for ([_]u32{ 0x15F8, 0x1B80, 0x1C03, 0x1D01 }) |dev_id| {
        const pascal = detectWsiQuirksWithDriverId(PCI_VENDOR_NVIDIA, dev_id, VkDriverId.nvidia_proprietary, "NVIDIA", false);
        try std.testing.expectEqual(HostGpuVendor.nvidia, pascal.vendor);
        try std.testing.expectEqual(IcdDriver.nvidia, pascal.icd);
        try std.testing.expectEqual(SupportTier.experimental, pascal.support_tier);
        try std.testing.expect(pascal.prefer_fifo_on_wayland);
        try std.testing.expect(pascal.use_linux_drm_syncobj);
        try std.testing.expect(!pascal.warn_legacy_gpu);
    }

    const prop = detectWsiQuirksWithDriverId(PCI_VENDOR_NVIDIA, 0x2684, VkDriverId.nvidia_proprietary, "NVIDIA", false);
    try std.testing.expectEqual(HostGpuVendor.nvidia, prop.vendor);
    try std.testing.expectEqual(IcdDriver.nvidia, prop.icd);
    try std.testing.expectEqual(SupportTier.experimental, prop.support_tier);
    try std.testing.expect(prop.prefer_fifo_on_wayland);
    try std.testing.expect(prop.use_linux_drm_syncobj);
    try std.testing.expectEqual(@as(u32, 3), prop.clamp_swapchain_count);
    try std.testing.expect(!prop.warn_legacy_gpu);

    try std.testing.expectEqual(PresentMode.fifo, prop.resolvePresentModeForSurface(.mailbox, true, false, false));
    try std.testing.expectEqual(PresentMode.fifo, prop.resolvePresentModeForSurface(.immediate, true, false, false));
    try std.testing.expectEqual(PresentMode.mailbox, prop.resolvePresentModeForSurface(.mailbox, true, true, false));
    try std.testing.expectEqual(PresentMode.mailbox, prop.resolvePresentModeForSurface(.immediate, true, true, false));
    try std.testing.expectEqual(PresentMode.immediate, prop.resolvePresentModeForSurface(.immediate, true, true, true));
    try std.testing.expectEqual(PresentMode.mailbox, prop.resolvePresentModeForSurface(.mailbox, false, false, false));
    try std.testing.expectEqual(PresentMode.immediate, prop.resolvePresentModeForSurface(.immediate, false, false, false));

    try std.testing.expectEqual(@as(u32, 3), prop.resolveSwapchainImageCount(5, 2, 8));
    try std.testing.expectEqual(@as(u32, 4), prop.resolveSwapchainImageCount(2, 4, 8));

    const nvk = detectWsiQuirksWithDriverId(PCI_VENDOR_NVIDIA, 0x1E87, VkDriverId.mesa_nvk, "NVK", false);
    try std.testing.expectEqual(IcdDriver.nvk, nvk.icd);
    try std.testing.expectEqual(SupportTier.experimental, nvk.support_tier);
    try std.testing.expect(nvk.prefer_fifo_on_wayland);
    try std.testing.expect(nvk.use_linux_drm_syncobj);
    try std.testing.expect(!nvk.warn_legacy_gpu);
}

test "Pre-Pascal legacy NVIDIA sets warn_legacy_gpu and disables explicit sync" {
    const gtx970 = detectWsiQuirks(PCI_VENDOR_NVIDIA, 0x13C2, "nvidia", false);
    try std.testing.expectEqual(SupportTier.unsupported_legacy, gtx970.support_tier);
    try std.testing.expect(gtx970.warn_legacy_gpu);
    try std.testing.expect(!gtx970.use_linux_drm_syncobj);
    try std.testing.expect(gtx970.prefer_fifo_on_wayland);
}

test "Intel Gen9.5, Gen11, Gen12, Arc, and Xe3 configure ANV quirks and iGPU VRAM synthesis" {
    const arc = detectWsiQuirksWithDriverId(PCI_VENDOR_INTEL, 0x56A0, VkDriverId.intel_open_source_mesa, "Intel open-source Mesa driver", false);
    try std.testing.expectEqual(HostGpuVendor.intel, arc.vendor);
    try std.testing.expectEqual(IcdDriver.anv, arc.icd);
    try std.testing.expectEqual(SupportTier.experimental, arc.support_tier);
    try std.testing.expect(!arc.synthesize_vram_for_igpu);
    try std.testing.expect(!arc.warn_legacy_gpu);
    try std.testing.expectEqual(@as(u32, 3), arc.clamp_swapchain_count);
    try std.testing.expectEqual(@as(u64, 0), arc.synthesizedVramBytes(16 * 1024 * 1024 * 1024));

    const xe_igpu = detectWsiQuirks(PCI_VENDOR_INTEL, 0x7D55, "anv", true);
    try std.testing.expectEqual(SupportTier.experimental, xe_igpu.support_tier);
    try std.testing.expect(xe_igpu.synthesize_vram_for_igpu);
    try std.testing.expect(!xe_igpu.warn_legacy_gpu);
    try std.testing.expectEqual(@as(u64, 8 * 1024 * 1024 * 1024), xe_igpu.synthesizedVramBytes(32 * 1024 * 1024 * 1024));
    try std.testing.expectEqual(@as(u64, 4 * 1024 * 1024 * 1024), xe_igpu.synthesizedVramBytes(8 * 1024 * 1024 * 1024));

    for ([_]u32{ 0x5912, 0x3E92, 0x9BC5, 0x8A52, 0xB080 }) |dev_id| {
        const intel_gpu = detectWsiQuirks(PCI_VENDOR_INTEL, dev_id, "anv", true);
        try std.testing.expectEqual(SupportTier.experimental, intel_gpu.support_tier);
        try std.testing.expect(!intel_gpu.warn_legacy_gpu);
        try std.testing.expect(intel_gpu.synthesize_vram_for_igpu);
    }

    const old_intel = detectWsiQuirks(PCI_VENDOR_INTEL, 0x1912, "anv", true);
    try std.testing.expectEqual(SupportTier.unsupported_legacy, old_intel.support_tier);
    try std.testing.expect(old_intel.warn_legacy_gpu);
}

test "scorePhysicalDevice ranks discrete supported > iGPU > virtual > CPU" {
    const vk13: u32 = (1 << 22) | (3 << 12);
    const discrete_nvidia = scorePhysicalDevice(PCI_VENDOR_NVIDIA, 0x1C03, 2, vk13, 6 * 1024 * 1024 * 1024);
    const discrete_amd = scorePhysicalDevice(PCI_VENDOR_AMD, 0x744C, 2, vk13, 16 * 1024 * 1024 * 1024);
    const igpu_intel = scorePhysicalDevice(PCI_VENDOR_INTEL, 0x3E92, 1, vk13, 0);
    const legacy_discrete = scorePhysicalDevice(PCI_VENDOR_NVIDIA, 0x13C2, 2, vk13, 4 * 1024 * 1024 * 1024);
    const virt = scorePhysicalDevice(0x1AF4, 0x1050, 3, vk13, 0);
    const cpu = scorePhysicalDevice(0x10005, 0x0, 4, vk13, 0);

    try std.testing.expect(discrete_amd > igpu_intel);
    try std.testing.expect(discrete_nvidia > igpu_intel);
    try std.testing.expect(igpu_intel > legacy_discrete);
    try std.testing.expect(igpu_intel > virt);
    try std.testing.expect(virt > cpu);
}
