// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Multi-monitor topology and native Wayland fractional-scaling math
// (wp_fractional_scale_v1 120ths precision, logical-to-physical pixel scaling,
// virtual desktop bounding box, and Win32 DPI computation).

const std = @import("std");

pub const FRACTIONAL_SCALE_DENOM: u32 = 120;
pub const BASE_DPI: u32 = 96;

pub const Rect = struct {
    x: i32 = 0,
    y: i32 = 0,
    width: i32 = 0,
    height: i32 = 0,
};

pub const OutputMode = struct {
    width: i32,
    height: i32,
    refresh_mhz: i32,
    current: bool = false,
};

pub const OutputState = struct {
    global_id: u32,
    name: [64]u8 = @splat(0),
    name_len: usize = 0,
    logical_x: i32 = 0,
    logical_y: i32 = 0,
    logical_w: i32 = 0,
    logical_h: i32 = 0,
    physical_w: i32 = 0,
    physical_h: i32 = 0,
    integer_scale: u32 = 1,
    fractional_scale_120: u32 = FRACTIONAL_SCALE_DENOM, // 120 = 1.0x, 150 = 1.25x, 180 = 1.5x

    pub fn effectiveScale120(self: OutputState) u32 {
        if (self.fractional_scale_120 > 0 and self.fractional_scale_120 != FRACTIONAL_SCALE_DENOM) {
            return self.fractional_scale_120;
        }
        return self.integer_scale * FRACTIONAL_SCALE_DENOM;
    }

    pub fn dpi(self: OutputState) u32 {
        return (BASE_DPI * self.effectiveScale120() + (FRACTIONAL_SCALE_DENOM / 2)) / FRACTIONAL_SCALE_DENOM;
    }
};

/// Convert logical Wayland surface coordinate/size to physical framebuffer pixels using 120ths scale.
pub inline fn logicalToPhysical(logical: i32, scale_120: u32) i32 {
    const s: i64 = if (scale_120 == 0) FRACTIONAL_SCALE_DENOM else scale_120;
    const v: i64 = @as(i64, logical) * s;
    const rounded = if (v >= 0) @divTrunc(v + 60, 120) else @divTrunc(v - 60, 120);
    return @intCast(rounded);
}

/// Convert physical framebuffer pixel size back to logical Wayland surface size using 120ths scale.
pub inline fn physicalToLogical(physical: i32, scale_120: u32) i32 {
    const s: i64 = if (scale_120 == 0) FRACTIONAL_SCALE_DENOM else scale_120;
    const v: i64 = @as(i64, physical) * 120;
    const rounded = if (v >= 0) @divTrunc(v + @divTrunc(s, 2), s) else @divTrunc(v - @divTrunc(s, 2), s);
    return @intCast(rounded);
}

/// Compute unified multi-monitor virtual desktop bounding rectangle across all outputs.
pub fn computeVirtualDesktop(outputs: []const OutputState) Rect {
    if (outputs.len == 0) return .{};

    var min_x: i32 = std.math.maxInt(i32);
    var min_y: i32 = std.math.maxInt(i32);
    var max_x: i32 = std.math.minInt(i32);
    var max_y: i32 = std.math.minInt(i32);

    for (outputs) |out| {
        const w = if (out.logical_w > 0) out.logical_w else out.physical_w;
        const h = if (out.logical_h > 0) out.logical_h else out.physical_h;
        if (out.logical_x < min_x) min_x = out.logical_x;
        if (out.logical_y < min_y) min_y = out.logical_y;
        if (out.logical_x + w > max_x) max_x = out.logical_x + w;
        if (out.logical_y + h > max_y) max_y = out.logical_y + h;
    }

    return .{
        .x = min_x,
        .y = min_y,
        .width = max_x - min_x,
        .height = max_y - min_y,
    };
}

test "Fractional scale 120ths conversions and Win32 DPI math" {
    // 1.25x (150/120): 1920 logical -> 2400 physical, DPI 120
    try std.testing.expectEqual(@as(i32, 2400), logicalToPhysical(1920, 150));
    try std.testing.expectEqual(@as(i32, 1920), physicalToLogical(2400, 150));

    // 1.5x (180/120): 2560 logical -> 3840 physical (4K at 150%), DPI 144
    try std.testing.expectEqual(@as(i32, 3840), logicalToPhysical(2560, 180));
    try std.testing.expectEqual(@as(i32, 2560), physicalToLogical(3840, 180));

    const out = OutputState{
        .global_id = 1,
        .logical_w = 2560,
        .logical_h = 1440,
        .fractional_scale_120 = 180,
    };
    try std.testing.expectEqual(@as(u32, 144), out.dpi());
}

test "Multi-monitor virtual desktop bounding box" {
    const monitors = [_]OutputState{
        .{ .global_id = 1, .logical_x = -1920, .logical_y = 0, .logical_w = 1920, .logical_h = 1080 },
        .{ .global_id = 2, .logical_x = 0, .logical_y = 0, .logical_w = 2560, .logical_h = 1440 },
    };
    const vd = computeVirtualDesktop(&monitors);
    try std.testing.expectEqual(@as(i32, -1920), vd.x);
    try std.testing.expectEqual(@as(i32, 0), vd.y);
    try std.testing.expectEqual(@as(i32, 4480), vd.width);
    try std.testing.expectEqual(@as(i32, 1440), vd.height);
}
