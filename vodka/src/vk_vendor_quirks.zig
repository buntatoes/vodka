// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Host Vulkan ICD detection and Wayland WSI quirk selection for AMD (RADV),
// NVIDIA Pascal GTX 1000+ through Blackwell (proprietary & NVK), and
// Intel Gen9.5 / Gen11 / Gen12 Xe / Arc / Xe2 / Xe3 (ANV).

const std = @import("std");

pub const PCI_VENDOR_AMD: u32 = 0x1002;
pub const PCI_VENDOR_NVIDIA: u32 = 0x10DE;
pub const PCI_VENDOR_INTEL: u32 = 0x8086;

/// Minimum NVIDIA PCI device ID for Pascal GP102+ (GTX 1000 series) hardware.
pub const NVIDIA_PASCAL_MIN_DEVICE_ID: u32 = 0x1B00;
/// Minimum NVIDIA PCI device ID for Turing (RTX 2000 series) hardware.
pub const NVIDIA_TURING_MIN_DEVICE_ID: u32 = 0x1E00;

/// Standard Vulkan VkDriverId values from VkPhysicalDeviceDriverProperties.
pub const VkDriverId = struct {
    pub const amd_proprietary: u32 = 1;
    pub const amd_open_source: u32 = 2;
    pub const mesa_radv: u32 = 3;
    pub const nvidia_proprietary: u32 = 4;
    pub const intel_proprietary_windows: u32 = 5;
    pub const intel_open_source_mesa: u32 = 6;
    pub const mesa_llvmpipe: u32 = 13;
    pub const mesa_venus: u32 = 22;
    pub const mesa_nvk: u32 = 25;
};

pub const HostGpuVendor = enum(u8) {
    amd,
    nvidia,
    intel,
    other,

    pub fn fromVendorId(vendor_id: u32) HostGpuVendor {
        return switch (vendor_id) {
            PCI_VENDOR_AMD => .amd,
            PCI_VENDOR_NVIDIA => .nvidia,
            PCI_VENDOR_INTEL => .intel,
            else => .other,
        };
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

/// Wayland WSI and presentation quirks tuned per host Vulkan ICD and GPU family.
pub const WsiQuirks = struct {
    vendor: HostGpuVendor,
    icd: IcdDriver,
    support_tier: SupportTier,

    /// Prefer FIFO presentation on Wayland when explicit synchronization is
    /// unavailable (NVIDIA proprietary & NVK) to avoid compositor frame-pacing stalls.
    prefer_fifo_on_wayland: bool,

    /// Enable Linux DRM syncobj explicit synchronization
    /// (wp_linux_drm_syncobj_manager_v1) on NVIDIA Pascal GTX 1000+ GPUs.
    use_linux_drm_syncobj: bool,

    /// Maximum swapchain image count to clamp to (0 = no clamp).
    clamp_swapchain_count: u32,

    /// Synthesize a non-zero dedicated VRAM budget for Intel integrated GPUs
    /// sharing unified system RAM.
    synthesize_vram_for_igpu: bool,

    /// Emit a user-visible compatibility warning for legacy hardware
    /// (pre-Pascal NVIDIA or pre-Gen9.5 Intel).
    warn_legacy_gpu: bool,

    /// Resolves the final Wayland present mode after applying vendor quirks
    /// (conservative default assuming Wayland without explicit sync).
    pub fn resolvePresentMode(self: WsiQuirks, requested: PresentMode) PresentMode {
        return self.resolvePresentModeForSurface(requested, true, false, false);
    }

    /// Resolves the final present mode for a specific surface backend and
    /// Wayland explicit sync / tearing state:
    /// - Non-Wayland (X11) surfaces never apply Wayland FIFO fallback.
    /// - Wayland surfaces only force FIFO fallback when `prefer_fifo_on_wayland`
    ///   is set AND explicit sync is unavailable.
    /// - When Wayland explicit sync is active, MAILBOX passes through; IMMEDIATE
    ///   passes through when tearing is allowed, otherwise uses tear-free MAILBOX
    ///   so high-refresh displays (240Hz/360Hz/480Hz) are never artificially locked to FIFO.
    pub fn resolvePresentModeForSurface(
        self: WsiQuirks,
        requested: PresentMode,
        is_wayland: bool,
        explicit_sync_active: bool,
        tearing_allowed: bool,
    ) PresentMode {
        if (!is_wayland) return requested;
        if (!self.prefer_fifo_on_wayland) return requested;
        if (!explicit_sync_active) {
            return if (requested != .fifo) .fifo else requested;
        }
        if (requested == .immediate and !tearing_allowed) {
            return .mailbox;
        }
        return requested;
    }

    /// Clamps a requested swapchain image count to vendor limits while honoring
    /// surface min/max capabilities. Never returns fewer than `min_supported`.
    pub fn resolveSwapchainImageCount(
        self: WsiQuirks,
        requested: u32,
        min_supported: u32,
        max_supported: u32,
    ) u32 {
        var count = @max(requested, min_supported);
        if (self.clamp_swapchain_count > 0) {
            count = @min(count, @max(self.clamp_swapchain_count, min_supported));
        }
        if (max_supported > 0) {
            count = @min(count, @max(max_supported, min_supported));
        }
        return count;
    }

    /// Computes a safe synthesized VRAM size for unified-memory integrated GPUs.
    /// Returns 0 when synthesis is not enabled.
    pub fn synthesizedVramBytes(self: WsiQuirks, system_ram_bytes: u64) u64 {
        if (!self.synthesize_vram_for_igpu or system_ram_bytes == 0) return 0;
        const min_vram: u64 = 256 * 1024 * 1024;
        const max_vram: u64 = 8 * 1024 * 1024 * 1024;
        const half = system_ram_bytes / 2;
        if (system_ram_bytes < min_vram * 2) return @max(@as(u64, 1), half);
        return std.math.clamp(half, min_vram, max_vram);
    }
};

fn containsAsciiIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) {
            return true;
        }
    }
    return false;
}

/// Returns true if an NVIDIA PCI device ID belongs to Pascal (GTX 1000 series /
/// GP100 / GT 1030 / MX150-350), Volta, or newer (Turing/Ampere/Ada/Blackwell).
pub fn isNvidiaPascalOrNewer(device_id: u32) bool {
    if (device_id == 0) return true;
    if (device_id >= 0x15F0 and device_id <= 0x15FF) return true; // GP100
    return device_id >= NVIDIA_PASCAL_MIN_DEVICE_ID; // 0x1B00..0x1DFF Pascal/Volta, >= 0x1E00 Turing+
}

/// Returns true if an Intel PCI device ID belongs to Gen12+ Xe / Arc / Xe2 / Xe3 families.
pub fn isIntelGen12OrNewer(device_id: u32) bool {
    return switch (device_id & 0xFF00) {
        0x4600, 0x4900, 0x4C00, 0x5600, 0x6400, 0x7D00, 0x9A00, 0xA700, 0xB000, 0xE200 => true,
        else => false,
    };
}

/// Returns true if an Intel PCI device ID belongs to Gen9.5 (Kaby/Coffee/Comet Lake),
/// Gen11 (Ice Lake), or Gen12+ Xe / Arc / Xe2 / Xe3 families.
pub fn isIntelGen9_5OrNewer(device_id: u32) bool {
    if (isIntelGen12OrNewer(device_id)) return true;
    return switch (device_id & 0xFF00) {
        0x5900, 0x3E00, 0x9B00, 0x8A00 => true,
        else => false,
    };
}

/// Identifies the host Vulkan ICD from PCI vendor ID, VkPhysicalDeviceDriverProperties
/// driverID, and driverName / ICD filename.
pub fn detectIcdDriverWithId(vendor_id: u32, driver_id: u32, driver_name: []const u8) IcdDriver {
    switch (driver_id) {
        VkDriverId.mesa_radv, VkDriverId.amd_open_source, VkDriverId.amd_proprietary => return .radv,
        VkDriverId.nvidia_proprietary => return .nvidia,
        VkDriverId.mesa_nvk => return .nvk,
        VkDriverId.intel_open_source_mesa, VkDriverId.intel_proprietary_windows => return .anv,
        VkDriverId.mesa_venus => return .venus,
        VkDriverId.mesa_llvmpipe => return .lavapipe,
        else => {},
    }

    if (containsAsciiIgnoreCase(driver_name, "radv")) return .radv;
    if (containsAsciiIgnoreCase(driver_name, "nvk")) return .nvk;
    if (containsAsciiIgnoreCase(driver_name, "venus")) return .venus;
    if (containsAsciiIgnoreCase(driver_name, "llvmpipe") or containsAsciiIgnoreCase(driver_name, "lavapipe")) return .lavapipe;
    if (containsAsciiIgnoreCase(driver_name, "anv") or
        containsAsciiIgnoreCase(driver_name, "intel_icd") or
        containsAsciiIgnoreCase(driver_name, "intel open-source mesa"))
    {
        return .anv;
    }
    if (containsAsciiIgnoreCase(driver_name, "nvidia")) return .nvidia;

    // Fallback to PCI vendor ID when driver_id and driver_name are empty or generic.
    return switch (HostGpuVendor.fromVendorId(vendor_id)) {
        .amd => .radv,
        .nvidia => .nvidia,
        .intel => .anv,
        .other => .other,
    };
}

/// Identifies the host Vulkan ICD from PCI vendor ID and VkPhysicalDeviceDriverProperties
/// driver name / ICD filename.
pub fn detectIcdDriver(vendor_id: u32, driver_name: []const u8) IcdDriver {
    return detectIcdDriverWithId(vendor_id, 0, driver_name);
}

/// Computes Wayland WSI and presentation quirks from PCI identity, host ICD driverID/name,
/// and whether the physical device is an integrated GPU.
pub fn detectWsiQuirksWithDriverId(
    vendor_id: u32,
    device_id: u32,
    driver_id: u32,
    driver_name: []const u8,
    is_integrated_gpu: bool,
) WsiQuirks {
    const icd = detectIcdDriverWithId(vendor_id, driver_id, driver_name);
    var vendor = HostGpuVendor.fromVendorId(vendor_id);
    if (vendor == .other) {
        vendor = switch (icd) {
            .radv => .amd,
            .nvidia, .nvk => .nvidia,
            .anv => .intel,
            .venus, .lavapipe, .other => .other,
        };
    }

    switch (vendor) {
        .amd => return .{
            .vendor = .amd,
            .icd = icd,
            .support_tier = .verified,
            .prefer_fifo_on_wayland = false,
            .use_linux_drm_syncobj = false,
            .clamp_swapchain_count = 0,
            .synthesize_vram_for_igpu = false,
            .warn_legacy_gpu = false,
        },
        .nvidia => {
            const is_legacy = device_id != 0 and !isNvidiaPascalOrNewer(device_id);
            return .{
                .vendor = .nvidia,
                .icd = icd,
                .support_tier = if (is_legacy) .unsupported_legacy else .experimental,
                .prefer_fifo_on_wayland = true,
                .use_linux_drm_syncobj = !is_legacy,
                .clamp_swapchain_count = 3,
                .synthesize_vram_for_igpu = false,
                .warn_legacy_gpu = is_legacy,
            };
        },
        .intel => {
            const is_legacy = device_id != 0 and !isIntelGen9_5OrNewer(device_id);
            return .{
                .vendor = .intel,
                .icd = icd,
                .support_tier = if (is_legacy) .unsupported_legacy else .experimental,
                .prefer_fifo_on_wayland = false,
                .use_linux_drm_syncobj = false,
                .clamp_swapchain_count = 3,
                .synthesize_vram_for_igpu = is_integrated_gpu,
                .warn_legacy_gpu = is_legacy,
            };
        },
        .other => return .{
            .vendor = .other,
            .icd = icd,
            .support_tier = .experimental,
            .prefer_fifo_on_wayland = false,
            .use_linux_drm_syncobj = false,
            .clamp_swapchain_count = 0,
            .synthesize_vram_for_igpu = false,
            .warn_legacy_gpu = false,
        },
    }
}

/// Computes Wayland WSI and presentation quirks from PCI identity, host ICD name,
/// and whether the physical device is an integrated GPU.
pub fn detectWsiQuirks(
    vendor_id: u32,
    device_id: u32,
    driver_name: []const u8,
    is_integrated_gpu: bool,
) WsiQuirks {
    return detectWsiQuirksWithDriverId(vendor_id, device_id, 0, driver_name, is_integrated_gpu);
}

/// Scores a Vulkan physical device for primary GPU selection:
/// discrete supported > iGPU supported > legacy discrete > virtual GPU > CPU/llvmpipe.
pub fn scorePhysicalDevice(
    vendor_id: u32,
    device_id: u32,
    device_type: u32,
    api_version: u32,
    vram_bytes: u64,
) u32 {
    if (device_type == 4) return 10; // VK_PHYSICAL_DEVICE_TYPE_CPU (llvmpipe/lavapipe)

    const base: i32 = switch (device_type) {
        2 => 1000, // VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU
        1 => 500, // VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU
        3 => 200, // VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU
        else => 100,
    };

    const quirks = detectWsiQuirks(vendor_id, device_id, "", device_type == 1);
    const tier_bonus: i32 = switch (quirks.support_tier) {
        .verified => 120,
        .experimental => 100,
        .unsupported_legacy => -500,
    };

    const vk_1_3: u32 = (1 << 22) | (3 << 12);
    const vk_1_2: u32 = (1 << 22) | (2 << 12);
    const vk_1_1: u32 = (1 << 22) | (1 << 12);
    const api_bonus: i32 = if (api_version >= vk_1_3)
        40
    else if (api_version >= vk_1_2)
        20
    else if (api_version >= vk_1_1)
        10
    else
        0;

    const vram_units: u64 = vram_bytes / (256 * 1024 * 1024);
    const vram_bonus: i32 = @intCast(@min(vram_units, 64));

    const total = base + tier_bonus + api_bonus + vram_bonus;
    return if (total > 20) @intCast(total) else 20;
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
    // driverID distinguishes NVK from proprietary NVIDIA even if driverName is generic
    try std.testing.expectEqual(IcdDriver.nvk, detectIcdDriverWithId(PCI_VENDOR_NVIDIA, VkDriverId.mesa_nvk, "NVIDIA GeForce GTX 1080"));
    try std.testing.expectEqual(IcdDriver.nvidia, detectIcdDriverWithId(PCI_VENDOR_NVIDIA, VkDriverId.nvidia_proprietary, "NVIDIA"));
    try std.testing.expectEqual(IcdDriver.radv, detectIcdDriverWithId(PCI_VENDOR_AMD, VkDriverId.mesa_radv, ""));
    try std.testing.expectEqual(IcdDriver.anv, detectIcdDriverWithId(PCI_VENDOR_INTEL, VkDriverId.intel_open_source_mesa, ""));
    try std.testing.expectEqual(IcdDriver.venus, detectIcdDriverWithId(0x1AF4, VkDriverId.mesa_venus, ""));
    try std.testing.expectEqual(IcdDriver.lavapipe, detectIcdDriverWithId(0x10005, VkDriverId.mesa_llvmpipe, ""));
    // Vendor ID fallback when driver name is blank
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
    // Pascal GTX 1080 (0x1B80), GTX 1060 (0x1C03), GT 1030 (0x1D01), GP100 (0x15F8)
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

    // Wayland without explicit sync falls back to FIFO
    try std.testing.expectEqual(PresentMode.fifo, prop.resolvePresentModeForSurface(.mailbox, true, false, false));
    try std.testing.expectEqual(PresentMode.fifo, prop.resolvePresentModeForSurface(.immediate, true, false, false));
    // Wayland WITH explicit sync allows MAILBOX, upgrades non-tearing IMMEDIATE to MAILBOX (no FIFO lock), and allows IMMEDIATE when tearing is enabled
    try std.testing.expectEqual(PresentMode.mailbox, prop.resolvePresentModeForSurface(.mailbox, true, true, false));
    try std.testing.expectEqual(PresentMode.mailbox, prop.resolvePresentModeForSurface(.immediate, true, true, false));
    try std.testing.expectEqual(PresentMode.immediate, prop.resolvePresentModeForSurface(.immediate, true, true, true));
    // X11 surfaces never apply Wayland FIFO fallback
    try std.testing.expectEqual(PresentMode.mailbox, prop.resolvePresentModeForSurface(.mailbox, false, false, false));
    try std.testing.expectEqual(PresentMode.immediate, prop.resolvePresentModeForSurface(.immediate, false, false, false));

    // Swapchain clamp never goes below surface minImageCount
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

    // Gen9.5 (Kaby 0x5912, Coffee 0x3E92, Comet 0x9BC5), Gen11 (Ice 0x8A52), Xe3 (Panther 0xB080)
    for ([_]u32{ 0x5912, 0x3E92, 0x9BC5, 0x8A52, 0xB080 }) |dev_id| {
        const intel_gpu = detectWsiQuirks(PCI_VENDOR_INTEL, dev_id, "anv", true);
        try std.testing.expectEqual(SupportTier.experimental, intel_gpu.support_tier);
        try std.testing.expect(!intel_gpu.warn_legacy_gpu);
        try std.testing.expect(intel_gpu.synthesize_vram_for_igpu);
    }

    // Pre-Gen9.5 legacy Intel (e.g. Skylake 0x1912 / Haswell 0x0412) remains legacy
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
