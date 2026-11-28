// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Host Vulkan ICD detection and Wayland WSI quirk selection for AMD (RADV),
// NVIDIA RTX 2000+ (proprietary & NVK), and Intel Arc / Xe (ANV).

const std = @import("std");

pub const PCI_VENDOR_AMD: u32 = 0x1002;
pub const PCI_VENDOR_NVIDIA: u32 = 0x10DE;
pub const PCI_VENDOR_INTEL: u32 = 0x8086;

/// Minimum NVIDIA PCI device ID for Turing (RTX 2000 series) hardware.
pub const NVIDIA_TURING_MIN_DEVICE_ID: u32 = 0x1E00;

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

    /// Prefer FIFO presentation on Wayland (NVIDIA proprietary & NVK) to avoid
    /// compositor frame-pacing stalls and tearing artifacts.
    prefer_fifo_on_wayland: bool,

    /// Enable Linux DRM syncobj explicit synchronization
    /// (wp_linux_drm_syncobj_manager_v1) on NVIDIA RTX 2000+ GPUs.
    use_linux_drm_syncobj: bool,

    /// Maximum swapchain image count to clamp to (0 = no clamp).
    clamp_swapchain_count: u32,

    /// Synthesize a non-zero dedicated VRAM budget for Intel integrated GPUs
    /// sharing unified system RAM.
    synthesize_vram_for_igpu: bool,

    /// Emit a user-visible compatibility warning for legacy hardware
    /// (pre-RTX 2000 NVIDIA or pre-Gen12 Intel).
    warn_legacy_gpu: bool,

    /// Resolves the final Wayland present mode after applying vendor quirks.
    pub fn resolvePresentMode(self: WsiQuirks, requested: PresentMode) PresentMode {
        if (self.prefer_fifo_on_wayland and requested != .fifo) {
            return .fifo;
        }
        return requested;
    }

    /// Clamps a requested swapchain image count to vendor limits while honoring
    /// surface min/max capabilities.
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
            count = @min(count, max_supported);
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

/// Returns true if an Intel PCI device ID belongs to Gen12+ Xe / Arc families.
pub fn isIntelGen12OrNewer(device_id: u32) bool {
    return switch (device_id & 0xFF00) {
        0x4600, 0x4900, 0x4C00, 0x5600, 0x6400, 0x7D00, 0x9A00, 0xA700, 0xE200 => true,
        else => false,
    };
}

/// Identifies the host Vulkan ICD from PCI vendor ID and VkPhysicalDeviceDriverProperties
/// driver name / ICD filename.
pub fn detectIcdDriver(vendor_id: u32, driver_name: []const u8) IcdDriver {
    if (containsAsciiIgnoreCase(driver_name, "radv")) return .radv;
    if (containsAsciiIgnoreCase(driver_name, "nvk")) return .nvk;
    if (containsAsciiIgnoreCase(driver_name, "anv") or
        containsAsciiIgnoreCase(driver_name, "intel_icd") or
        containsAsciiIgnoreCase(driver_name, "intel open-source mesa"))
    {
        return .anv;
    }
    if (containsAsciiIgnoreCase(driver_name, "nvidia")) return .nvidia;

    // Fallback to PCI vendor ID when driver_name is empty or generic.
    return switch (HostGpuVendor.fromVendorId(vendor_id)) {
        .amd => .radv,
        .nvidia => .nvidia,
        .intel => .anv,
        .other => .other,
    };
}

/// Computes Wayland WSI and presentation quirks from PCI identity, host ICD name,
/// and whether the physical device is an integrated GPU.
pub fn detectWsiQuirks(
    vendor_id: u32,
    device_id: u32,
    driver_name: []const u8,
    is_integrated_gpu: bool,
) WsiQuirks {
    const icd = detectIcdDriver(vendor_id, driver_name);
    var vendor = HostGpuVendor.fromVendorId(vendor_id);
    if (vendor == .other) {
        vendor = switch (icd) {
            .radv => .amd,
            .nvidia, .nvk => .nvidia,
            .anv => .intel,
            .other => .other,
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
            const is_legacy = device_id != 0 and device_id < NVIDIA_TURING_MIN_DEVICE_ID;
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
            const is_legacy = device_id != 0 and !isIntelGen12OrNewer(device_id);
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

// -----------------------------------------------------------------------------
// Unit tests
// -----------------------------------------------------------------------------

test "detectIcdDriver recognizes radv, nvidia, nvk, and anv" {
    try std.testing.expectEqual(IcdDriver.radv, detectIcdDriver(PCI_VENDOR_AMD, "radv"));
    try std.testing.expectEqual(IcdDriver.radv, detectIcdDriver(PCI_VENDOR_AMD, "Mesa RADV"));
    try std.testing.expectEqual(IcdDriver.nvidia, detectIcdDriver(PCI_VENDOR_NVIDIA, "NVIDIA"));
    try std.testing.expectEqual(IcdDriver.nvk, detectIcdDriver(PCI_VENDOR_NVIDIA, "NVK (Mesa)"));
    try std.testing.expectEqual(IcdDriver.anv, detectIcdDriver(PCI_VENDOR_INTEL, "anv"));
    try std.testing.expectEqual(IcdDriver.anv, detectIcdDriver(PCI_VENDOR_INTEL, "Intel open-source Mesa driver"));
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

test "NVIDIA RTX 2000+ proprietary and NVK enable FIFO, drm_syncobj, and swapchain clamp" {
    const prop = detectWsiQuirks(PCI_VENDOR_NVIDIA, 0x2684, "nvidia", false);
    try std.testing.expectEqual(HostGpuVendor.nvidia, prop.vendor);
    try std.testing.expectEqual(IcdDriver.nvidia, prop.icd);
    try std.testing.expectEqual(SupportTier.experimental, prop.support_tier);
    try std.testing.expect(prop.prefer_fifo_on_wayland);
    try std.testing.expect(prop.use_linux_drm_syncobj);
    try std.testing.expectEqual(@as(u32, 3), prop.clamp_swapchain_count);
    try std.testing.expect(!prop.warn_legacy_gpu);
    try std.testing.expectEqual(PresentMode.fifo, prop.resolvePresentMode(.mailbox));
    try std.testing.expectEqual(@as(u32, 3), prop.resolveSwapchainImageCount(5, 2, 8));

    const nvk = detectWsiQuirks(PCI_VENDOR_NVIDIA, 0x1E87, "nvk", false);
    try std.testing.expectEqual(IcdDriver.nvk, nvk.icd);
    try std.testing.expectEqual(SupportTier.experimental, nvk.support_tier);
    try std.testing.expect(nvk.prefer_fifo_on_wayland);
    try std.testing.expect(nvk.use_linux_drm_syncobj);
    try std.testing.expect(!nvk.warn_legacy_gpu);
}

test "Pre-RTX 2000 NVIDIA sets warn_legacy_gpu and disables RTX explicit sync" {
    const gtx1080 = detectWsiQuirks(PCI_VENDOR_NVIDIA, 0x1B80, "nvidia", false);
    try std.testing.expectEqual(SupportTier.unsupported_legacy, gtx1080.support_tier);
    try std.testing.expect(gtx1080.warn_legacy_gpu);
    try std.testing.expect(!gtx1080.use_linux_drm_syncobj);
    try std.testing.expect(gtx1080.prefer_fifo_on_wayland);
}

test "Intel Arc discrete and Xe integrated GPUs configure ANV quirks and iGPU VRAM synthesis" {
    const arc = detectWsiQuirks(PCI_VENDOR_INTEL, 0x56A0, "anv", false);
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

    const old_intel = detectWsiQuirks(PCI_VENDOR_INTEL, 0x3E92, "anv", true);
    try std.testing.expectEqual(SupportTier.unsupported_legacy, old_intel.support_tier);
    try std.testing.expect(old_intel.warn_legacy_gpu);
}
