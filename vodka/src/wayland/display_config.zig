// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Multi-monitor Win32 DISPLAYCONFIG_PATH_INFO / DISPLAYCONFIG_MODE_INFO /
// DEVMODEW topology builder with per-output wp_fractional_scale_v1 scaling,
// logical <-> physical coordinate conversion, and primary monitor anchored at (0, 0).

const std = @import("std");
const display = @import("display.zig");
const dc_h = @import("display_config_core_h");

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

// Win32 MONITORINFO flags
pub const MONITORINFOF_PRIMARY: u32 = 0x00000001;

pub const Win32Rect = extern struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    pub inline fn fromRect(r: display.Rect) Win32Rect {
        return .{
            .left = r.x,
            .top = r.y,
            .right = r.x + r.width,
            .bottom = r.y + r.height,
        };
    }

    pub inline fn width(self: Win32Rect) i32 {
        return self.right - self.left;
    }

    pub inline fn height(self: Win32Rect) i32 {
        return self.bottom - self.top;
    }
};

/// Win32 MONITORINFOEXW-compatible monitor geometry and per-monitor DPI descriptor
/// in the unified physical-pixel virtual screen coordinate space.
pub const MonitorInfo = struct {
    cb_size: u32 = 104, // sizeof(MONITORINFOEXW)
    rc_monitor: Win32Rect = .{},
    rc_work: Win32Rect = .{},
    flags: u32 = 0,
    device_name: [32]u16 = @splat(0),
    dpi_x: u32 = display.BASE_DPI,
    dpi_y: u32 = display.BASE_DPI,
    scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,

    pub inline fn isPrimary(self: MonitorInfo) bool {
        return (self.flags & MONITORINFOF_PRIMARY) != 0;
    }
};

/// Win32 DEVMODEW-compatible display mode snapshot for an output.
/// Reports native physical pixel dimensions & unified physical position so games and
/// per-monitor DPI-aware apps can enumerate and select native display resolutions
/// (e.g. 3840x2160 on a 4K display at 150%, 1920x1080 on a 1080p display at 100%).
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
    logical_position: PointL = .{},
    logical_width: u32 = 0,
    logical_height: u32 = 0,
};

comptime {
    std.debug.assert(@sizeOf(display.Rect) == @sizeOf(dc_h.HRect));
    std.debug.assert(@sizeOf(PointL) == @sizeOf(dc_h.HPointL));
}

pub const MonitorTopology = struct {
    allocator: std.mem.Allocator,
    primary_index: usize = 0,
    anchor_offset_x: i32 = 0,
    anchor_offset_y: i32 = 0,
    paths: std.ArrayList(DisplayConfigPathInfo) = .empty,
    modes: std.ArrayList(DisplayConfigModeInfo) = .empty,
    devmodes: std.ArrayList(DevModeW) = .empty,
    monitor_infos: std.ArrayList(MonitorInfo) = .empty,
    logical_rects: std.ArrayList(display.Rect) = .empty,
    physical_rects: std.ArrayList(display.Rect) = .empty,
    scales_120: std.ArrayList(u32) = .empty,

    pub fn deinit(self: *MonitorTopology) void {
        self.paths.deinit(self.allocator);
        self.modes.deinit(self.allocator);
        self.devmodes.deinit(self.allocator);
        self.monitor_infos.deinit(self.allocator);
        self.logical_rects.deinit(self.allocator);
        self.physical_rects.deinit(self.allocator);
        self.scales_120.deinit(self.allocator);
    }

    /// Build a unified multi-monitor topology from Wayland outputs, anchoring the chosen primary
    /// output at (0, 0) in both logical and physical Win32 virtual screen coordinates with zero
    /// overlap and zero gaps between monitors of differing resolutions and fractional scales.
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

        // Pass 1: collect anchored logical rects, native physical dimensions, and per-output scales.
        try topo.logical_rects.ensureTotalCapacity(allocator, outputs.len);
        try topo.physical_rects.ensureTotalCapacity(allocator, outputs.len);
        try topo.scales_120.ensureTotalCapacity(allocator, outputs.len);

        for (outputs) |out| {
            const scale = out.effectiveScale120();
            const log_x = out.logical_x + topo.anchor_offset_x;
            const log_y = out.logical_y + topo.anchor_offset_y;
            const log_w = @max(@as(i32, 1), out.effectiveLogicalWidth());
            const log_h = @max(@as(i32, 1), out.effectiveLogicalHeight());
            const phys_w = @max(@as(i32, 1), out.orientedPhysicalWidth());
            const phys_h = @max(@as(i32, 1), out.orientedPhysicalHeight());

            topo.logical_rects.appendAssumeCapacity(.{ .x = log_x, .y = log_y, .width = log_w, .height = log_h });
            topo.physical_rects.appendAssumeCapacity(.{ .x = 0, .y = 0, .width = phys_w, .height = phys_h });
            topo.scales_120.appendAssumeCapacity(scale);
        }

        // Pass 2: place all monitors in unified physical-pixel space anchored at primary (0, 0),
        // preserving logical adjacency without overlaps or gaps across heterogeneous DPIs.
        dc_h.display_config_core_h__dc_solve_physical_layout(
            @ptrCast(topo.logical_rects.items.ptr),
            @ptrCast(topo.physical_rects.items.ptr),
            topo.scales_120.items.ptr,
            outputs.len,
            topo.primary_index,
        );

        // Pass 3: emit DISPLAYCONFIG paths/modes, DEVMODEW physical modes, and MONITORINFO descriptors.
        const adapter = Luid{ .low_part = 0x00010000, .high_part = 0 };

        for (outputs, 0..) |out, idx| {
            const scale = topo.scales_120.items[idx];
            const lr = topo.logical_rects.items[idx];
            const pr = topo.physical_rects.items[idx];
            const phys_w: u32 = @intCast(pr.width);
            const phys_h: u32 = @intCast(pr.height);
            const log_w: u32 = @intCast(lr.width);
            const log_h: u32 = @intCast(lr.height);

            const mhz: u32 = if (idx < refresh_mhz.len and refresh_mhz[idx] > 0)
                refresh_mhz[idx]
            else if (out.refresh_mhz > 0)
                out.refresh_mhz
            else
                60000;
            const hz: u32 = @max(1, (mhz + 500) / 1000);
            const dpi_val = display.scale120ToDpi(scale);

            const source_mode_idx: u32 = @intCast(topo.modes.items.len);
            try topo.modes.append(allocator, .{
                .info_type = DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE,
                .id = @intCast(idx),
                .adapter_id = adapter,
                .source_mode = .{
                    .width = phys_w,
                    .height = phys_h,
                    .position = .{ .x = pr.x, .y = pr.y },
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

            var dev_name: [32]u16 = @splat(0);
            var dev_ascii: [32]u8 = undefined;
            const dev_str = std.fmt.bufPrint(&dev_ascii, "\\\\.\\DISPLAY{d}", .{idx + 1}) catch "\\\\.\\DISPLAY1";
            for (dev_str, 0..) |ch, ci| dev_name[ci] = ch;

            const is_primary = idx == topo.primary_index;
            try topo.devmodes.append(allocator, .{
                .device_name = dev_name,
                .position = .{ .x = pr.x, .y = pr.y },
                .pels_width = phys_w,
                .pels_height = phys_h,
                .display_frequency = hz,
                .dpi = dpi_val,
                .scale_120 = scale,
                .is_primary = is_primary,
                .logical_position = .{ .x = lr.x, .y = lr.y },
                .logical_width = log_w,
                .logical_height = log_h,
            });

            const rc_phys = Win32Rect.fromRect(pr);
            try topo.monitor_infos.append(allocator, .{
                .rc_monitor = rc_phys,
                .rc_work = rc_phys,
                .flags = if (is_primary) MONITORINFOF_PRIMARY else 0,
                .device_name = dev_name,
                .dpi_x = dpi_val,
                .dpi_y = dpi_val,
                .scale_120 = scale,
            });
        }

        return topo;
    }

    pub fn monitorAtLogicalPoint(self: *const MonitorTopology, x: i32, y: i32) ?usize {
        if (self.logical_rects.items.len == 0) return null;
        const idx = dc_h.display_config_core_h__dc_monitor_at_point(@constCast(@ptrCast(self.logical_rects.items.ptr)), self.logical_rects.items.len, x, y);
        return if (idx < 0) null else @intCast(idx);
    }

    pub fn monitorIndexAtLogical(self: *const MonitorTopology, x: i32, y: i32) ?usize {
        return self.monitorAtLogicalPoint(x, y);
    }

    pub fn monitorAtPhysicalPoint(self: *const MonitorTopology, x: i32, y: i32) ?usize {
        if (self.physical_rects.items.len == 0) return null;
        const idx = dc_h.display_config_core_h__dc_monitor_at_point(@constCast(@ptrCast(self.physical_rects.items.ptr)), self.physical_rects.items.len, x, y);
        return if (idx < 0) null else @intCast(idx);
    }

    pub fn monitorInfo(self: *const MonitorTopology, idx: usize) ?MonitorInfo {
        if (idx >= self.monitor_infos.items.len) return null;
        return self.monitor_infos.items[idx];
    }

    pub fn physicalVirtualDesktop(self: *const MonitorTopology) display.Rect {
        return boundingRect(self.physical_rects.items);
    }

    pub fn logicalVirtualDesktop(self: *const MonitorTopology) display.Rect {
        return boundingRect(self.logical_rects.items);
    }

    pub fn hasOverlappingPhysicalMonitors(self: *const MonitorTopology) bool {
        if (self.physical_rects.items.len < 2) return false;
        return dc_h.display_config_core_h__dc_has_overlapping_rects(@constCast(@ptrCast(self.physical_rects.items.ptr)), self.physical_rects.items.len);
    }

    /// Convert an anchored Wayland logical point to unified Win32 physical virtual screen coordinates.
    pub fn logicalToPhysical(self: *const MonitorTopology, x: i32, y: i32) PointL {
        if (self.logical_rects.items.len == 0) return .{ .x = x, .y = y };
        const p = dc_h.display_config_core_h__dc_logical_point_to_physical(
            @constCast(@ptrCast(self.logical_rects.items.ptr)),
            @constCast(@ptrCast(self.physical_rects.items.ptr)),
            @constCast(self.scales_120.items.ptr),
            self.logical_rects.items.len,
            self.primary_index,
            x,
            y,
        );
        return .{ .x = p.x, .y = p.y };
    }

    pub fn logicalPointToPhysical(self: *const MonitorTopology, x: i32, y: i32) PointL {
        return self.logicalToPhysical(x, y);
    }

    /// Convert a unified Win32 physical virtual screen point back to anchored Wayland logical coordinates.
    pub fn physicalToLogical(self: *const MonitorTopology, phys_x: i32, phys_y: i32) PointL {
        if (self.logical_rects.items.len == 0) return .{ .x = phys_x, .y = phys_y };
        const p = dc_h.display_config_core_h__dc_physical_point_to_logical(
            @constCast(@ptrCast(self.logical_rects.items.ptr)),
            @constCast(@ptrCast(self.physical_rects.items.ptr)),
            @constCast(self.scales_120.items.ptr),
            self.logical_rects.items.len,
            self.primary_index,
            phys_x,
            phys_y,
        );
        return .{ .x = p.x, .y = p.y };
    }

    /// Convert a physical coordinate on monitor `monitor_idx` back to anchored Win32 logical coordinates.
    pub fn physicalPointToLogical(self: *const MonitorTopology, monitor_idx: usize, phys_x: i32, phys_y: i32) PointL {
        if (monitor_idx >= self.logical_rects.items.len) return .{ .x = phys_x, .y = phys_y };
        const lr = self.logical_rects.items[monitor_idx];
        const pr = self.physical_rects.items[monitor_idx];
        const scale = self.scales_120.items[monitor_idx];
        return .{
            .x = lr.x + dc_h.display_config_core_h__dc_physical_to_logical_scalar(phys_x - pr.x, scale),
            .y = lr.y + dc_h.display_config_core_h__dc_physical_to_logical_scalar(phys_y - pr.y, scale),
        };
    }

    fn boundingRect(rects: []const display.Rect) display.Rect {
        if (rects.len == 0) return .{};
        const r = dc_h.display_config_core_h__dc_bounding_rect(@constCast(@ptrCast(rects.ptr)), rects.len);
        return .{ .x = r.x, .y = r.y, .width = r.width, .height = r.height };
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

    try std.testing.expect(!topo.hasOverlappingPhysicalMonitors());
    try std.testing.expectEqual(@as(usize, 2), topo.paths.items.len);
    try std.testing.expectEqual(@as(usize, 4), topo.modes.items.len);

    // Primary monitor is anchored at (0, 0) with native physical 3840x2160 resolution
    try std.testing.expect(topo.devmodes.items[1].is_primary);
    try std.testing.expectEqual(@as(i32, 0), topo.devmodes.items[1].position.x);
    try std.testing.expectEqual(@as(i32, 0), topo.devmodes.items[1].position.y);
    try std.testing.expectEqual(@as(u32, 3840), topo.devmodes.items[1].pels_width);
    try std.testing.expectEqual(@as(u32, 2160), topo.devmodes.items[1].pels_height);
    try std.testing.expectEqual(@as(u32, 144), topo.devmodes.items[1].display_frequency);
    try std.testing.expectEqual(@as(u32, 144), topo.devmodes.items[1].dpi);

    // Secondary left monitor touches primary at x = -1920..0 with zero overlap and zero gap
    try std.testing.expectEqual(@as(i32, -1920), topo.devmodes.items[0].position.x);
    try std.testing.expectEqual(@as(u32, 1920), topo.devmodes.items[0].pels_width);
    try std.testing.expectEqual(@as(u32, 1080), topo.devmodes.items[0].pels_height);
    try std.testing.expectEqual(@as(u32, 96), topo.devmodes.items[0].dpi);
    try std.testing.expectEqual(@as(i32, -1920), topo.logical_rects.items[0].x);
    try std.testing.expectEqual(@as(i32, 180), topo.logical_rects.items[0].y);

    // Target mode carries physical 3840x2160 resolution
    const tgt_idx = topo.paths.items[1].target_info.mode_info_idx;
    try std.testing.expectEqual(@as(u32, 3840), topo.modes.items[tgt_idx].target_mode.active_width);
    try std.testing.expectEqual(@as(u32, 2160), topo.modes.items[tgt_idx].target_mode.active_height);

    // Logical <-> physical point roundtrip on primary 150% monitor
    const phys = topo.logicalPointToPhysical(1000, 500);
    try std.testing.expectEqual(@as(i32, 1500), phys.x);
    try std.testing.expectEqual(@as(i32, 750), phys.y);
    try std.testing.expectEqual(@as(?usize, 1), topo.monitorAtPhysicalPoint(phys.x, phys.y));
    const back = topo.physicalToLogical(phys.x, phys.y);
    try std.testing.expectEqual(@as(i32, 1000), back.x);
    try std.testing.expectEqual(@as(i32, 500), back.y);
}

test "4K @ 150% primary + 1080p @ 100% secondary side-by-side non-overlapping physical topology" {
    const allocator = std.testing.allocator;
    const outputs = [_]display.OutputState{
        // Output 0: 4K 3840x2160 @ 150% -> 2560x1440 logical at (0, 0)
        .{
            .global_id = 1,
            .logical_x = 0,
            .logical_y = 0,
            .logical_w = 2560,
            .logical_h = 1440,
            .physical_w = 3840,
            .physical_h = 2160,
            .integer_scale = 2,
            .refresh_mhz = 144000,
        },
        // Output 1: 1080p 1920x1080 @ 100% -> 1920x1080 logical at (2560, 0)
        .{
            .global_id = 2,
            .logical_x = 2560,
            .logical_y = 0,
            .logical_w = 1920,
            .logical_h = 1080,
            .physical_w = 1920,
            .physical_h = 1080,
            .integer_scale = 1,
            .refresh_mhz = 60000,
        },
    };

    var topo = try MonitorTopology.buildFromOutputs(allocator, &outputs, &.{}, 0);
    defer topo.deinit();

    // Exact fractional scale derivation and DPI
    try std.testing.expectEqual(@as(u32, 180), topo.scales_120.items[0]);
    try std.testing.expectEqual(@as(u32, 120), topo.scales_120.items[1]);
    try std.testing.expectEqual(@as(u32, 144), topo.devmodes.items[0].dpi);
    try std.testing.expectEqual(@as(u32, 96), topo.devmodes.items[1].dpi);

    // Zero overlap, zero gap: 4K spans [0, 3840), 1080p spans [3840, 5760)
    try std.testing.expect(!topo.hasOverlappingPhysicalMonitors());
    try std.testing.expectEqual(@as(i32, 0), topo.physical_rects.items[0].x);
    try std.testing.expectEqual(@as(i32, 3840), topo.physical_rects.items[0].width);
    try std.testing.expectEqual(@as(i32, 2160), topo.physical_rects.items[0].height);
    try std.testing.expectEqual(@as(i32, 3840), topo.physical_rects.items[1].x);
    try std.testing.expectEqual(@as(i32, 0), topo.physical_rects.items[1].y);
    try std.testing.expectEqual(@as(i32, 1920), topo.physical_rects.items[1].width);
    try std.testing.expectEqual(@as(i32, 1080), topo.physical_rects.items[1].height);

    // Unified physical virtual desktop is 5760x2160; logical virtual desktop is 4480x1440
    const phys_vd = topo.physicalVirtualDesktop();
    try std.testing.expectEqual(@as(i32, 0), phys_vd.x);
    try std.testing.expectEqual(@as(i32, 0), phys_vd.y);
    try std.testing.expectEqual(@as(i32, 5760), phys_vd.width);
    try std.testing.expectEqual(@as(i32, 2160), phys_vd.height);

    const log_vd = topo.logicalVirtualDesktop();
    try std.testing.expectEqual(@as(i32, 4480), log_vd.width);
    try std.testing.expectEqual(@as(i32, 1440), log_vd.height);

    // MONITORINFO reports native physical rects & primary flag
    const mi0 = topo.monitorInfo(0).?;
    try std.testing.expect(mi0.isPrimary());
    try std.testing.expectEqual(@as(i32, 3840), mi0.rc_monitor.right);
    try std.testing.expectEqual(@as(i32, 2160), mi0.rc_monitor.bottom);
    try std.testing.expectEqual(@as(u32, 144), mi0.dpi_x);

    const mi1 = topo.monitorInfo(1).?;
    try std.testing.expect(!mi1.isPrimary());
    try std.testing.expectEqual(@as(i32, 3840), mi1.rc_monitor.left);
    try std.testing.expectEqual(@as(i32, 5760), mi1.rc_monitor.right);
    try std.testing.expectEqual(@as(i32, 1080), mi1.rc_monitor.bottom);
    try std.testing.expectEqual(@as(u32, 96), mi1.dpi_x);

    // Cross-monitor point mapping: right edge of 4K and left edge of 1080p
    try std.testing.expectEqual(@as(?usize, 0), topo.monitorAtLogicalPoint(2559, 1439));
    try std.testing.expectEqual(@as(?usize, 1), topo.monitorAtLogicalPoint(2560, 0));

    const edge_4k = topo.logicalToPhysical(2559, 1439);
    try std.testing.expectEqual(@as(i32, 3839), edge_4k.x);
    try std.testing.expectEqual(@as(i32, 2159), edge_4k.y);
    try std.testing.expectEqual(@as(?usize, 0), topo.monitorAtPhysicalPoint(edge_4k.x, edge_4k.y));

    const start_1080p = topo.logicalToPhysical(2560, 0);
    try std.testing.expectEqual(@as(i32, 3840), start_1080p.x);
    try std.testing.expectEqual(@as(i32, 0), start_1080p.y);
    try std.testing.expectEqual(@as(?usize, 1), topo.monitorAtPhysicalPoint(start_1080p.x, start_1080p.y));

    const mid_1080p = topo.logicalToPhysical(3520, 540);
    try std.testing.expectEqual(@as(i32, 4800), mid_1080p.x);
    try std.testing.expectEqual(@as(i32, 540), mid_1080p.y);
    const back_1080p = topo.physicalToLogical(4800, 540);
    try std.testing.expectEqual(@as(i32, 3520), back_1080p.x);
    try std.testing.expectEqual(@as(i32, 540), back_1080p.y);
}

test "Vertical stacked & mixed 125%/150%/175%/200% multi-monitor topologies have zero overlap" {
    const allocator = std.testing.allocator;

    // Vertical: 4K @ 150% primary on top, 1080p @ 100% centered below
    const vertical = [_]display.OutputState{
        .{
            .global_id = 1,
            .logical_x = 0,
            .logical_y = 0,
            .logical_w = 2560,
            .logical_h = 1440,
            .physical_w = 3840,
            .physical_h = 2160,
            .fractional_scale_120 = 180,
        },
        .{
            .global_id = 2,
            .logical_x = 320,
            .logical_y = 1440,
            .logical_w = 1920,
            .logical_h = 1080,
            .physical_w = 1920,
            .physical_h = 1080,
            .fractional_scale_120 = 120,
        },
    };
    var vtopo = try MonitorTopology.buildFromOutputs(allocator, &vertical, &.{}, 0);
    defer vtopo.deinit();

    try std.testing.expect(!vtopo.hasOverlappingPhysicalMonitors());
    try std.testing.expectEqual(@as(i32, 2160), vtopo.physical_rects.items[1].y);
    try std.testing.expectEqual(@as(i32, 960), vtopo.physical_rects.items[1].x); // centered under 3840
    try std.testing.expectEqual(@as(i32, 3240), vtopo.physicalVirtualDesktop().height);

    // 4-monitor mixed scales: 125% (150), 150% (180), 175% (210), 200% (240)
    const mixed = [_]display.OutputState{
        .{ .global_id = 1, .logical_x = 0, .logical_y = 0, .logical_w = 3072, .logical_h = 1728, .physical_w = 3840, .physical_h = 2160, .fractional_scale_120 = 150 },
        .{ .global_id = 2, .logical_x = 3072, .logical_y = 0, .logical_w = 2560, .logical_h = 1440, .physical_w = 3840, .physical_h = 2160, .fractional_scale_120 = 180 },
        .{ .global_id = 3, .logical_x = 5632, .logical_y = 0, .logical_w = 2194, .logical_h = 1234, .physical_w = 3840, .physical_h = 2160, .fractional_scale_120 = 210 },
        .{ .global_id = 4, .logical_x = 7826, .logical_y = 0, .logical_w = 1920, .logical_h = 1080, .physical_w = 3840, .physical_h = 2160, .fractional_scale_120 = 240 },
    };
    var mtopo = try MonitorTopology.buildFromOutputs(allocator, &mixed, &.{}, 0);
    defer mtopo.deinit();

    try std.testing.expect(!mtopo.hasOverlappingPhysicalMonitors());
    try std.testing.expectEqual(@as(u32, 120), mtopo.devmodes.items[0].dpi);
    try std.testing.expectEqual(@as(u32, 144), mtopo.devmodes.items[1].dpi);
    try std.testing.expectEqual(@as(u32, 168), mtopo.devmodes.items[2].dpi);
    try std.testing.expectEqual(@as(u32, 192), mtopo.devmodes.items[3].dpi);
    try std.testing.expectEqual(@as(i32, 0), mtopo.physical_rects.items[0].x);
    try std.testing.expectEqual(@as(i32, 3840), mtopo.physical_rects.items[1].x);
    try std.testing.expectEqual(@as(i32, 7680), mtopo.physical_rects.items[2].x);
    try std.testing.expectEqual(@as(i32, 11520), mtopo.physical_rects.items[3].x);
    try std.testing.expectEqual(@as(i32, 15360), mtopo.physicalVirtualDesktop().width);
}
