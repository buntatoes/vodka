// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Multi-monitor Win32 DISPLAYCONFIG_PATH_INFO / DISPLAYCONFIG_MODE_INFO /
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

fn rectsOverlapStrictly(a: display.Rect, b: display.Rect) bool {
    return a.x < b.x + b.width and b.x < a.x + a.width and
        a.y < b.y + b.height and b.y < a.y + a.height;
}

fn alignPerpendicular(
    u_pos: i32,
    u_size: i32,
    p_pos: i32,
    p_size: i32,
    p_phys_pos: i32,
    p_phys_size: i32,
    u_phys_size: i32,
    p_scale_120: u32,
) i32 {
    if (u_pos == p_pos) return p_phys_pos;
    if (u_pos + u_size == p_pos + p_size) return p_phys_pos + p_phys_size - u_phys_size;
    // Detect centered alignment along the shared edge (within 2 logical pixels for fractional rounding)
    const center_diff = (2 * (u_pos - p_pos) + u_size) - p_size;
    if (@abs(center_diff) <= 2) {
        return p_phys_pos + @divTrunc(p_phys_size - u_phys_size, 2);
    }
    return p_phys_pos + display.logicalToPhysical(u_pos - p_pos, p_scale_120);
}

fn edgeAdjacencyDistance(lu: display.Rect, lp: display.Rect) struct {
    side: enum { none, right, left, bottom, top },
    manhattan: i64,
} {
    const tol: i32 = 2;
    const vert_overlap = lu.y < lp.y + lp.height and lp.y < lu.y + lu.height;
    const horiz_overlap = lu.x < lp.x + lp.width and lp.x < lu.x + lu.width;

    if (vert_overlap and @abs(lu.x - (lp.x + lp.width)) <= tol) {
        return .{ .side = .right, .manhattan = 0 };
    }
    if (vert_overlap and @abs((lu.x + lu.width) - lp.x) <= tol) {
        return .{ .side = .left, .manhattan = 0 };
    }
    if (horiz_overlap and @abs(lu.y - (lp.y + lp.height)) <= tol) {
        return .{ .side = .bottom, .manhattan = 0 };
    }
    if (horiz_overlap and @abs((lu.y + lu.height) - lp.y) <= tol) {
        return .{ .side = .top, .manhattan = 0 };
    }

    const dx: i64 = if (lu.x >= lp.x + lp.width)
        @as(i64, lu.x) - @as(i64, lp.x + lp.width)
    else if (lp.x >= lu.x + lu.width)
        @as(i64, lp.x) - @as(i64, lu.x + lu.width)
    else
        0;
    const dy: i64 = if (lu.y >= lp.y + lp.height)
        @as(i64, lu.y) - @as(i64, lp.y + lp.height)
    else if (lp.y >= lu.y + lu.height)
        @as(i64, lp.y) - @as(i64, lu.y + lu.height)
    else
        0;
    return .{ .side = .none, .manhattan = dx + dy };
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
        const placed = try allocator.alloc(bool, outputs.len);
        defer allocator.free(placed);
        @memset(placed, false);
        placed[topo.primary_index] = true;

        var placed_count: usize = 1;
        while (placed_count < outputs.len) {
            var best_u: usize = 0;
            var best_p: usize = topo.primary_index;
            var best_side: @TypeOf(edgeAdjacencyDistance(.{}, .{}).side) = .none;
            var best_dist: i64 = std.math.maxInt(i64);
            var found = false;

            for (0..outputs.len) |u| {
                if (placed[u]) continue;
                for (0..outputs.len) |p| {
                    if (!placed[p]) continue;
                    const adj = edgeAdjacencyDistance(topo.logical_rects.items[u], topo.logical_rects.items[p]);
                    if (adj.side != .none) {
                        if (!found or best_side == .none) {
                            best_u = u;
                            best_p = p;
                            best_side = adj.side;
                            best_dist = 0;
                            found = true;
                        }
                    } else if (!found or (best_side == .none and adj.manhattan < best_dist)) {
                        best_u = u;
                        best_p = p;
                        best_side = .none;
                        best_dist = adj.manhattan;
                        found = true;
                    }
                }
            }

            const lu = topo.logical_rects.items[best_u];
            const lp = topo.logical_rects.items[best_p];
            const pp = topo.physical_rects.items[best_p];
            const p_scale = topo.scales_120.items[best_p];
            var pu = topo.physical_rects.items[best_u];

            switch (best_side) {
                .right => {
                    pu.x = pp.x + pp.width;
                    pu.y = alignPerpendicular(lu.y, lu.height, lp.y, lp.height, pp.y, pp.height, pu.height, p_scale);
                },
                .left => {
                    pu.x = pp.x - pu.width;
                    pu.y = alignPerpendicular(lu.y, lu.height, lp.y, lp.height, pp.y, pp.height, pu.height, p_scale);
                },
                .bottom => {
                    pu.y = pp.y + pp.height;
                    pu.x = alignPerpendicular(lu.x, lu.width, lp.x, lp.width, pp.x, pp.width, pu.width, p_scale);
                },
                .top => {
                    pu.y = pp.y - pu.height;
                    pu.x = alignPerpendicular(lu.x, lu.width, lp.x, lp.width, pp.x, pp.width, pu.width, p_scale);
                },
                .none => {
                    const dx_right = lu.x - (lp.x + lp.width);
                    const dx_left = lp.x - (lu.x + lu.width);
                    const dy_bottom = lu.y - (lp.y + lp.height);
                    const dy_top = lp.y - (lu.y + lu.height);
                    const sep_x = @max(dx_right, dx_left);
                    const sep_y = @max(dy_bottom, dy_top);

                    if (sep_x >= sep_y) {
                        if (dx_right >= dx_left) {
                            pu.x = pp.x + pp.width + display.logicalToPhysical(@max(0, dx_right), p_scale);
                        } else {
                            pu.x = pp.x - pu.width - display.logicalToPhysical(@max(0, dx_left), p_scale);
                        }
                        pu.y = alignPerpendicular(lu.y, lu.height, lp.y, lp.height, pp.y, pp.height, pu.height, p_scale);
                    } else {
                        if (dy_bottom >= dy_top) {
                            pu.y = pp.y + pp.height + display.logicalToPhysical(@max(0, dy_bottom), p_scale);
                        } else {
                            pu.y = pp.y - pu.height - display.logicalToPhysical(@max(0, dy_top), p_scale);
                        }
                        pu.x = alignPerpendicular(lu.x, lu.width, lp.x, lp.width, pp.x, pp.width, pu.width, p_scale);
                    }
                },
            }

            // Guarantee strict non-overlap against every already-placed monitor.
            var attempts: usize = 0;
            while (attempts < outputs.len * 2) : (attempts += 1) {
                var collided = false;
                for (0..outputs.len) |q| {
                    if (!placed[q]) continue;
                    const pq = topo.physical_rects.items[q];
                    if (rectsOverlapStrictly(pu, pq)) {
                        collided = true;
                        const push_right = (pq.x + pq.width) - pu.x;
                        const push_left = (pu.x + pu.width) - pq.x;
                        const push_down = (pq.y + pq.height) - pu.y;
                        const push_up = (pu.y + pu.height) - pq.y;
                        const min_x = @min(push_right, push_left);
                        const min_y = @min(push_down, push_up);
                        if (min_x <= min_y) {
                            if (push_right <= push_left) {
                                pu.x = pq.x + pq.width;
                            } else {
                                pu.x = pq.x - pu.width;
                            }
                        } else {
                            if (push_down <= push_up) {
                                pu.y = pq.y + pq.height;
                            } else {
                                pu.y = pq.y - pu.height;
                            }
                        }
                        break;
                    }
                }
                if (!collided) break;
            }

            topo.physical_rects.items[best_u] = pu;
            placed[best_u] = true;
            placed_count += 1;
        }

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
        for (self.logical_rects.items, 0..) |r, idx| {
            if (x >= r.x and x < r.x + r.width and y >= r.y and y < r.y + r.height) {
                return idx;
            }
        }
        return null;
    }

    pub fn monitorIndexAtLogical(self: *const MonitorTopology, x: i32, y: i32) ?usize {
        return self.monitorAtLogicalPoint(x, y);
    }

    pub fn monitorAtPhysicalPoint(self: *const MonitorTopology, x: i32, y: i32) ?usize {
        for (self.physical_rects.items, 0..) |r, idx| {
            if (x >= r.x and x < r.x + r.width and y >= r.y and y < r.y + r.height) {
                return idx;
            }
        }
        return null;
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
        const rects = self.physical_rects.items;
        for (rects, 0..) |a, i| {
            for (rects[i + 1 ..]) |b| {
                if (rectsOverlapStrictly(a, b)) return true;
            }
        }
        return false;
    }

    /// Convert an anchored Wayland logical point to unified Win32 physical virtual screen coordinates.
    pub fn logicalToPhysical(self: *const MonitorTopology, x: i32, y: i32) PointL {
        const hit = self.monitorAtLogicalPoint(x, y);
        const idx = hit orelse self.primary_index;
        if (idx >= self.logical_rects.items.len) return .{ .x = x, .y = y };
        const lr = self.logical_rects.items[idx];
        const pr = self.physical_rects.items[idx];
        const scale = self.scales_120.items[idx];
        var local_px = display.logicalToPhysical(x - lr.x, scale);
        var local_py = display.logicalToPhysical(y - lr.y, scale);
        if (hit != null) {
            local_px = std.math.clamp(local_px, 0, pr.width - 1);
            local_py = std.math.clamp(local_py, 0, pr.height - 1);
        }
        return .{
            .x = pr.x + local_px,
            .y = pr.y + local_py,
        };
    }

    pub fn logicalPointToPhysical(self: *const MonitorTopology, x: i32, y: i32) PointL {
        return self.logicalToPhysical(x, y);
    }

    /// Convert a unified Win32 physical virtual screen point back to anchored Wayland logical coordinates.
    pub fn physicalToLogical(self: *const MonitorTopology, phys_x: i32, phys_y: i32) PointL {
        const hit = self.monitorAtPhysicalPoint(phys_x, phys_y);
        const idx = hit orelse self.primary_index;
        if (idx >= self.logical_rects.items.len) return .{ .x = phys_x, .y = phys_y };
        const lr = self.logical_rects.items[idx];
        const pr = self.physical_rects.items[idx];
        const scale = self.scales_120.items[idx];
        var local_lx = display.physicalToLogical(phys_x - pr.x, scale);
        var local_ly = display.physicalToLogical(phys_y - pr.y, scale);
        if (hit != null) {
            local_lx = std.math.clamp(local_lx, 0, lr.width - 1);
            local_ly = std.math.clamp(local_ly, 0, lr.height - 1);
        }
        return .{
            .x = lr.x + local_lx,
            .y = lr.y + local_ly,
        };
    }

    /// Convert a physical coordinate on monitor `monitor_idx` back to anchored Win32 logical coordinates.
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

    fn boundingRect(rects: []const display.Rect) display.Rect {
        if (rects.len == 0) return .{};
        var min_x: i32 = std.math.maxInt(i32);
        var min_y: i32 = std.math.maxInt(i32);
        var max_x: i32 = std.math.minInt(i32);
        var max_y: i32 = std.math.minInt(i32);
        for (rects) |r| {
            if (r.x < min_x) min_x = r.x;
            if (r.y < min_y) min_y = r.y;
            if (r.x + r.width > max_x) max_x = r.x + r.width;
            if (r.y + r.height > max_y) max_y = r.y + r.height;
        }
        return .{
            .x = min_x,
            .y = min_y,
            .width = max_x - min_x,
            .height = max_y - min_y,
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
