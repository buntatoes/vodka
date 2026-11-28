// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Multi-monitor Win32 DISPLAYCONFIG_PATH_INFO / DISPLAYCONFIG_MODE_INFO /
// DEVMODEW topology builder with per-output wp_fractional_scale_v1 scaling,
// logical <-> physical coordinate conversion, and primary monitor anchored at (0, 0).

const std = @import("std");
const display = @import("display.zig");

// Win32 DEVMODEW field flags
pub const DM_POSITION: u32 = 0x00000020;
pub const DM_DISPLAYORIENTATION: u32 = 0x00000080;
pub const DM_BITSPERPEL: u32 = 0x00040000;
pub const DM_PELSWIDTH: u32 = 0x00080000;
pub const DM_PELSHEIGHT: u32 = 0x00100000;
pub const DM_DISPLAYFLAGS: u32 = 0x00200000;
pub const DM_DISPLAYFREQUENCY: u32 = 0x00400000;

// Win32 DISPLAYCONFIG constants
pub const DISPLAYCONFIG_PATH_ACTIVE: u32 = 0x00000001;
pub const DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE: u32 = 1;
pub const DISPLAYCONFIG_MODE_INFO_TYPE_TARGET: u32 = 2;
pub const DISPLAYCONFIG_PIXELFORMAT_32BPP: u32 = 4;
pub const DISPLAYCONFIG_ROTATION_IDENTITY: u32 = 1;
pub const DISPLAYCONFIG_SCALING_IDENTITY: u32 = 1;
pub const DISPLAYCONFIG_SCANLINE_ORDERING_PROGRESSIVE: u32 = 1;
pub const DISPLAYCONFIG_OUTPUT_TECHNOLOGY_DISPLAYPORT_EXTERNAL: u32 = 10;

pub const Luid = extern struct {
    low_part: u32,
    high_part: i32 = 0,
};

pub const PointL = extern struct {
    x: i32 = 0,
    y: i32 = 0,
};

pub const Rational = extern struct {
    numerator: u32 = 60000,
    denominator: u32 = 1000,
};

pub const DisplayConfigPathSourceInfo = extern struct {
    adapter_id: Luid,
    id: u32,
    mode_info_idx: u32,
    status_flags: u32 = 1, // DISPLAYCONFIG_SOURCE_IN_USE
};

pub const DisplayConfigPathTargetInfo = extern struct {
    adapter_id: Luid,
    id: u32,
    mode_info_idx: u32,
    output_technology: u32 = DISPLAYCONFIG_OUTPUT_TECHNOLOGY_DISPLAYPORT_EXTERNAL,
    rotation: u32 = DISPLAYCONFIG_ROTATION_IDENTITY,
    scaling: u32 = DISPLAYCONFIG_SCALING_IDENTITY,
    refresh_rate: Rational = .{},
    scanline_ordering: u32 = DISPLAYCONFIG_SCANLINE_ORDERING_PROGRESSIVE,
    target_available: i32 = 1,
    status_flags: u32 = 1,
};

pub const DisplayConfigPathInfo = extern struct {
    source_info: DisplayConfigPathSourceInfo,
    target_info: DisplayConfigPathTargetInfo,
    flags: u32 = DISPLAYCONFIG_PATH_ACTIVE,
};

pub const DisplayConfigSourceMode = extern struct {
    width: u32,
    height: u32,
    pixel_format: u32 = DISPLAYCONFIG_PIXELFORMAT_32BPP,
    position: PointL = .{},
};

pub const DisplayConfigTargetMode = extern struct {
    pixel_rate: u64 = 0,
    h_sync_freq: Rational = .{},
    v_sync_freq: Rational = .{},
    active_width: u32 = 0,
    active_height: u32 = 0,
    total_width: u32 = 0,
    total_height: u32 = 0,
    video_standard: u32 = 255, // D3DKMDT_VSS_OTHER
    scanline_ordering: u32 = DISPLAYCONFIG_SCANLINE_ORDERING_PROGRESSIVE,
};

pub const DisplayConfigModeInfo = extern struct {
    info_type: u32,
    id: u32,
    adapter_id: Luid,
    source_mode: DisplayConfigSourceMode = .{ .width = 0, .height = 0 },
    target_mode: DisplayConfigTargetMode = .{},
};

/// Win32 DEVMODEW-compatible display mode snapshot for an output.
pub const DevModeW = struct {
    device_name: [32]u16 = @splat(0),
    fields: u32 = DM_POSITION | DM_BITSPERPEL | DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY,
    position: PointL = .{},
    bits_per_pel: u32 = 32,
    pels_width: u32 = 0,
    pels_height: u32 = 0,
    display_frequency: u32 = 60,
    dpi: u32 = display.BASE_DPI,
    scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,
    is_primary: bool = false,
};

pub const MonitorTopology = struct {
    allocator: std.mem.Allocator,
    primary_index: usize = 0,
    anchor_offset_x: i32 = 0,
    anchor_offset_y: i32 = 0,
    paths: std.ArrayList(DisplayConfigPathInfo) = .empty,
    modes: std.ArrayList(DisplayConfigModeInfo) = .empty,
    devmodes: std.ArrayList(DevModeW) = .empty,
    logical_rects: std.ArrayList(display.Rect) = .empty,
    physical_rects: std.ArrayList(display.Rect) = .empty,
    scales_120: std.ArrayList(u32) = .empty,

    pub fn deinit(self: *MonitorTopology) void {
        self.paths.deinit(self.allocator);
        self.modes.deinit(self.allocator);
        self.devmodes.deinit(self.allocator);
        self.logical_rects.deinit(self.allocator);
        self.physical_rects.deinit(self.allocator);
        self.scales_120.deinit(self.allocator);
    }

    /// Build a Win32 multi-monitor topology from Wayland outputs, anchoring the chosen primary
    /// output at (0, 0) in Win32 virtual screen coordinates and applying per-output fractional scaling.
    pub fn buildFromOutputs(
        allocator: std.mem.Allocator,
        outputs: []const display.OutputState,
        refresh_mhz: []const u32,
        primary_index: usize,
    ) !MonitorTopology {
        var topo = MonitorTopology{
            .allocator = allocator,
            .primary_index = if (outputs.len > 0) @min(primary_index, outputs.len - 1) else 0,
        };
        errdefer topo.deinit();

        if (outputs.len == 0) return topo;

        const primary = outputs[topo.primary_index];
        topo.anchor_offset_x = -primary.logical_x;
        topo.anchor_offset_y = -primary.logical_y;

        const adapter = Luid{ .low_part = 0x00010000, .high_part = 0 };

        for (outputs, 0..) |out, idx| {
            const scale = out.effectiveScale120();
            const log_x = out.logical_x + topo.anchor_offset_x;
            const log_y = out.logical_y + topo.anchor_offset_y;
            const log_w = if (out.logical_w > 0) out.logical_w else display.physicalToLogical(out.physical_w, scale);
            const log_h = if (out.logical_h > 0) out.logical_h else display.physicalToLogical(out.physical_h, scale);

            const phys_w: u32 = @intCast(@max(1, if (out.physical_w > 0) out.physical_w else display.logicalToPhysical(log_w, scale)));
            const phys_h: u32 = @intCast(@max(1, if (out.physical_h > 0) out.physical_h else display.logicalToPhysical(log_h, scale)));
            const phys_x = display.logicalToPhysical(log_x, scale);
            const phys_y = display.logicalToPhysical(log_y, scale);

            const mhz: u32 = if (idx < refresh_mhz.len and refresh_mhz[idx] > 0) refresh_mhz[idx] else 60000;
            const hz: u32 = @max(1, (mhz + 500) / 1000);

            const source_mode_idx: u32 = @intCast(topo.modes.items.len);
            try topo.modes.append(allocator, .{
                .info_type = DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE,
                .id = @intCast(idx),
                .adapter_id = adapter,
                .source_mode = .{
                    .width = @intCast(@max(1, log_w)),
                    .height = @intCast(@max(1, log_h)),
                    .position = .{ .x = log_x, .y = log_y },
                },
            });

            const target_mode_idx: u32 = @intCast(topo.modes.items.len);
            try topo.modes.append(allocator, .{
                .info_type = DISPLAYCONFIG_MODE_INFO_TYPE_TARGET,
                .id = out.global_id,
                .adapter_id = adapter,
                .target_mode = .{
                    .v_sync_freq = .{ .numerator = mhz, .denominator = 1000 },
                    .active_width = phys_w,
                    .active_height = phys_h,
                    .total_width = phys_w,
                    .total_height = phys_h,
                },
            });

            try topo.paths.append(allocator, .{
                .source_info = .{
                    .adapter_id = adapter,
                    .id = @intCast(idx),
                    .mode_info_idx = source_mode_idx,
                },
                .target_info = .{
                    .adapter_id = adapter,
                    .id = out.global_id,
                    .mode_info_idx = target_mode_idx,
                    .refresh_rate = .{ .numerator = mhz, .denominator = 1000 },
                },
            });

            var dm = DevModeW{
                .position = .{ .x = log_x, .y = log_y },
                .pels_width = @intCast(@max(1, log_w)),
                .pels_height = @intCast(@max(1, log_h)),
                .display_frequency = hz,
                .dpi = out.dpi(),
                .scale_120 = scale,
                .is_primary = idx == topo.primary_index,
            };
            var dev_ascii: [32]u8 = undefined;
            const dev_str = std.fmt.bufPrint(&dev_ascii, "\\\\.\\DISPLAY{d}", .{idx + 1}) catch "\\\\.\\DISPLAY1";
            for (dev_str, 0..) |ch, ci| dm.device_name[ci] = ch;
            try topo.devmodes.append(allocator, dm);

            try topo.logical_rects.append(allocator, .{ .x = log_x, .y = log_y, .width = log_w, .height = log_h });
            try topo.physical_rects.append(allocator, .{ .x = phys_x, .y = phys_y, .width = @intCast(phys_w), .height = @intCast(phys_h) });
            try topo.scales_120.append(allocator, scale);
        }

        return topo;
    }

    pub fn monitorIndexAtLogical(self: *const MonitorTopology, x: i32, y: i32) ?usize {
        for (self.logical_rects.items, 0..) |r, idx| {
            if (x >= r.x and x < r.x + r.width and y >= r.y and y < r.y + r.height) {
                return idx;
            }
        }
        return null;
    }

    /// Convert a Win32 virtual logical point to physical framebuffer coordinates on the containing monitor.
    pub fn logicalPointToPhysical(self: *const MonitorTopology, x: i32, y: i32) PointL {
        const idx = self.monitorIndexAtLogical(x, y) orelse self.primary_index;
        if (idx >= self.logical_rects.items.len) return .{ .x = x, .y = y };
        const lr = self.logical_rects.items[idx];
        const pr = self.physical_rects.items[idx];
        const scale = self.scales_120.items[idx];
        return .{
            .x = pr.x + display.logicalToPhysical(x - lr.x, scale),
            .y = pr.y + display.logicalToPhysical(y - lr.y, scale),
        };
    }

    /// Convert a physical coordinate on monitor `idx` back to anchored Win32 logical coordinates.
    pub fn physicalPointToLogical(self: *const MonitorTopology, monitor_idx: usize, phys_x: i32, phys_y: i32) PointL {
        if (monitor_idx >= self.logical_rects.items.len) return .{ .x = phys_x, .y = phys_y };
        const lr = self.logical_rects.items[monitor_idx];
        const pr = self.physical_rects.items[monitor_idx];
        const scale = self.scales_120.items[monitor_idx];
        return .{
            .x = lr.x + display.physicalToLogical(phys_x - pr.x, scale),
            .y = lr.y + display.physicalToLogical(phys_y - pr.y, scale),
        };
    }
};

test "MonitorTopology anchors primary at (0,0), builds DISPLAYCONFIG & DEVMODEW, and converts coordinates" {
    const allocator = std.testing.allocator;
    const outputs = [_]display.OutputState{
        // Secondary left monitor (1080p @ 100%)
        .{
            .global_id = 10,
            .logical_x = 0,
            .logical_y = 180,
            .logical_w = 1920,
            .logical_h = 1080,
            .physical_w = 1920,
            .physical_h = 1080,
            .fractional_scale_120 = 120,
        },
        // Primary right 4K monitor @ 150% fractional scaling (2560x1440 logical, 3840x2160 physical)
        .{
            .global_id = 20,
            .logical_x = 1920,
            .logical_y = 0,
            .logical_w = 2560,
            .logical_h = 1440,
            .physical_w = 3840,
            .physical_h = 2160,
            .fractional_scale_120 = 180,
        },
    };
    const refreshes = [_]u32{ 60000, 144000 };

    var topo = try MonitorTopology.buildFromOutputs(allocator, &outputs, &refreshes, 1);
    defer topo.deinit();

    try std.testing.expectEqual(@as(usize, 2), topo.paths.items.len);
    try std.testing.expectEqual(@as(usize, 4), topo.modes.items.len);

    // Primary monitor is anchored at (0, 0)
    try std.testing.expect(topo.devmodes.items[1].is_primary);
    try std.testing.expectEqual(@as(i32, 0), topo.devmodes.items[1].position.x);
    try std.testing.expectEqual(@as(i32, 0), topo.devmodes.items[1].position.y);
    try std.testing.expectEqual(@as(u32, 144), topo.devmodes.items[1].display_frequency);
    try std.testing.expectEqual(@as(u32, 144), topo.devmodes.items[1].dpi);

    // Secondary left monitor shifted to (-1920, 180)
    try std.testing.expectEqual(@as(i32, -1920), topo.devmodes.items[0].position.x);
    try std.testing.expectEqual(@as(i32, 180), topo.devmodes.items[0].position.y);

    // Target mode carries physical 3840x2160 resolution
    const tgt_idx = topo.paths.items[1].target_info.mode_info_idx;
    try std.testing.expectEqual(@as(u32, 3840), topo.modes.items[tgt_idx].target_mode.active_width);
    try std.testing.expectEqual(@as(u32, 2160), topo.modes.items[tgt_idx].target_mode.active_height);

    // Logical <-> physical point roundtrip on primary 150% monitor
    const phys = topo.logicalPointToPhysical(1000, 500);
    try std.testing.expectEqual(@as(i32, 1500), phys.x);
    try std.testing.expectEqual(@as(i32, 750), phys.y);
    const back = topo.physicalPointToLogical(1, phys.x, phys.y);
    try std.testing.expectEqual(@as(i32, 1000), back.x);
    try std.testing.expectEqual(@as(i32, 500), back.y);
}
