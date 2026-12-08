// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Multi-monitor topology and native Wayland fractional-scaling math
// (wp_fractional_scale_v1 120ths precision, logical-to-physical pixel scaling,
// virtual desktop bounding box, and Win32 DPI computation).

const std = @import("std");
const protocol = @import("protocol.zig");

pub const FRACTIONAL_SCALE_DENOM: u32 = 120;
pub const BASE_DPI: u32 = 96;

pub const Rect = extern struct {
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

/// Convert a 120ths fractional scale factor to Win32 DPI (120 -> 96, 150 -> 120, 180 -> 144, 210 -> 168, 240 -> 192).
pub inline fn scale120ToDpi(scale_120: u32) u32 {
    const s: u64 = if (scale_120 == 0) FRACTIONAL_SCALE_DENOM else scale_120;
    return @intCast(@divTrunc(@as(u64, BASE_DPI) * s + (FRACTIONAL_SCALE_DENOM / 2), FRACTIONAL_SCALE_DENOM));
}

/// Derive fractional scale in 1/120th units from physical mode dimensions and logical xdg-output dimensions.
/// Accounts for 90/270-degree output transforms where logical width corresponds to physical height.
pub fn deriveScale120FromDimensions(
    physical_w: i32,
    physical_h: i32,
    logical_w: i32,
    logical_h: i32,
    transform: i32,
) u32 {
    const swapped = protocol.OutputTransform.swapsDimensions(transform);
    const eff_pw = if (swapped) physical_h else physical_w;
    if (eff_pw > 0 and logical_w > 0) {
        const num: i64 = @as(i64, eff_pw) * FRACTIONAL_SCALE_DENOM + @divTrunc(@as(i64, logical_w), 2);
        const derived = @divTrunc(num, @as(i64, logical_w));
        if (derived > 0) return @intCast(derived);
    }
    const eff_ph = if (swapped) physical_w else physical_h;
    if (eff_ph > 0 and logical_h > 0) {
        const num: i64 = @as(i64, eff_ph) * FRACTIONAL_SCALE_DENOM + @divTrunc(@as(i64, logical_h), 2);
        const derived = @divTrunc(num, @as(i64, logical_h));
        if (derived > 0) return @intCast(derived);
    }
    return FRACTIONAL_SCALE_DENOM;
}

pub const OutputState = struct {
    global_id: u32,
    wl_output_id: u32 = 0,
    xdg_output_id: u32 = 0,
    name: [64]u8 = @splat(0),
    name_len: usize = 0,
    description: [128]u8 = @splat(0),
    description_len: usize = 0,
    logical_x: i32 = 0,
    logical_y: i32 = 0,
    logical_w: i32 = 0,
    logical_h: i32 = 0,
    physical_w: i32 = 0,
    physical_h: i32 = 0,
    refresh_mhz: u32 = 60000,
    transform: i32 = protocol.OutputTransform.normal,
    integer_scale: u32 = 1,
    fractional_scale_120: u32 = FRACTIONAL_SCALE_DENOM, // 120 = 1.0x, 150 = 1.25x, 180 = 1.5x, 210 = 1.75x, 240 = 2.0x
    has_explicit_fractional_scale: bool = false,
    has_xdg_logical_pos: bool = false,
    has_xdg_logical_size: bool = false,
    done: bool = false,

    pub fn nameSlice(self: *const OutputState) []const u8 {
        return self.name[0..self.name_len];
    }

    /// Compute the effective fractional scale in 120ths:
    /// 1. Explicit wp_fractional_scale_v1 scale if reported (or non-1.0 fractional_scale_120 set directly)
    /// 2. Derived from physical_w * 120 / logical_w rounded to nearest 1/120th
    /// 3. Fallback to wl_output.scale * 120
    pub fn effectiveScale120(self: OutputState) u32 {
        if (self.has_explicit_fractional_scale and self.fractional_scale_120 > 0) {
            return self.fractional_scale_120;
        }
        if (self.fractional_scale_120 > 0 and self.fractional_scale_120 != FRACTIONAL_SCALE_DENOM) {
            return self.fractional_scale_120;
        }
        if ((self.physical_w > 0 and self.logical_w > 0) or (self.physical_h > 0 and self.logical_h > 0)) {
            return deriveScale120FromDimensions(
                self.physical_w,
                self.physical_h,
                self.logical_w,
                self.logical_h,
                self.transform,
            );
        }
        const int_scale = @max(@as(u32, 1), self.integer_scale);
        return int_scale * FRACTIONAL_SCALE_DENOM;
    }

    pub fn dpi(self: OutputState) u32 {
        return scale120ToDpi(self.effectiveScale120());
    }

    /// Physical pixel width taking output transform into account.
    pub fn orientedPhysicalWidth(self: OutputState) i32 {
        const swapped = protocol.OutputTransform.swapsDimensions(self.transform);
        const w = if (swapped) self.physical_h else self.physical_w;
        if (w > 0) return w;
        if (self.logical_w > 0) return @intCast(logicalSizeToPhysicalCeil(self.logical_w, self.effectiveScale120()));
        return 0;
    }

    /// Physical pixel height taking output transform into account.
    pub fn orientedPhysicalHeight(self: OutputState) i32 {
        const swapped = protocol.OutputTransform.swapsDimensions(self.transform);
        const h = if (swapped) self.physical_w else self.physical_h;
        if (h > 0) return h;
        if (self.logical_h > 0) return @intCast(logicalSizeToPhysicalCeil(self.logical_h, self.effectiveScale120()));
        return 0;
    }

    pub fn effectiveLogicalWidth(self: OutputState) i32 {
        if (self.logical_w > 0) return self.logical_w;
        const pw = self.orientedPhysicalWidth();
        return if (pw > 0) physicalToLogical(pw, self.effectiveScale120()) else 0;
    }

    pub fn effectiveLogicalHeight(self: OutputState) i32 {
        if (self.logical_h > 0) return self.logical_h;
        const ph = self.orientedPhysicalHeight();
        return if (ph > 0) physicalToLogical(ph, self.effectiveScale120()) else 0;
    }

    pub fn setFractionalScale(self: *OutputState, scale_120: u32) void {
        if (scale_120 == 0) return;
        self.fractional_scale_120 = scale_120;
        self.has_explicit_fractional_scale = true;
    }

    pub fn applyGeometry(self: *OutputState, ev: protocol.OutputGeometryEvent) void {
        if (!self.has_xdg_logical_pos) {
            self.logical_x = ev.x;
            self.logical_y = ev.y;
        }
        self.transform = ev.transform;
    }

    pub fn applyMode(self: *OutputState, ev: protocol.OutputModeEvent) void {
        if (ev.isCurrent() or self.physical_w == 0) {
            if (ev.width > 0) self.physical_w = ev.width;
            if (ev.height > 0) self.physical_h = ev.height;
            if (ev.refresh_mhz > 0) self.refresh_mhz = @intCast(ev.refresh_mhz);
        }
    }

    pub fn applyScale(self: *OutputState, factor: i32) void {
        if (factor > 0) {
            self.integer_scale = @intCast(factor);
        }
    }

    pub fn applyName(self: *OutputState, name_str: []const u8) void {
        const n = @min(name_str.len, self.name.len);
        @memcpy(self.name[0..n], name_str[0..n]);
        self.name_len = n;
    }

    pub fn applyDescription(self: *OutputState, desc_str: []const u8) void {
        const n = @min(desc_str.len, self.description.len);
        @memcpy(self.description[0..n], desc_str[0..n]);
        self.description_len = n;
    }

    pub fn applyXdgLogicalPosition(self: *OutputState, pos: protocol.XdgOutputPosition) void {
        self.logical_x = pos.x;
        self.logical_y = pos.y;
        self.has_xdg_logical_pos = true;
    }

    pub fn applyXdgLogicalSize(self: *OutputState, sz: protocol.XdgOutputSize) void {
        if (sz.width > 0) self.logical_w = sz.width;
        if (sz.height > 0) self.logical_h = sz.height;
        self.has_xdg_logical_size = true;
    }

    pub fn markDone(self: *OutputState) void {
        self.done = true;
    }
};

/// Convert logical Wayland surface coordinate/size to physical framebuffer pixels using 120ths scale (rounded).
pub inline fn logicalToPhysical(logical: i32, scale_120: u32) i32 {
    const s: i64 = if (scale_120 == 0) FRACTIONAL_SCALE_DENOM else scale_120;
    const v: i64 = @as(i64, logical) * s;
    const rounded = if (v >= 0) @divTrunc(v + 60, 120) else @divTrunc(v - 60, 120);
    return @intCast(rounded);
}

/// Convert a positive logical surface extent to physical backing buffer pixels using ceil(logical * scale_120 / 120).
pub inline fn logicalSizeToPhysicalCeil(logical: i32, scale_120: u32) u32 {
    if (logical <= 0) return 1;
    const s: u64 = if (scale_120 == 0) FRACTIONAL_SCALE_DENOM else scale_120;
    const num: u64 = @as(u64, @intCast(logical)) * s;
    return @intCast(@max(@as(u64, 1), (num + FRACTIONAL_SCALE_DENOM - 1) / FRACTIONAL_SCALE_DENOM));
}

/// Convert physical framebuffer pixel size back to logical Wayland surface size using 120ths scale.
pub inline fn physicalToLogical(physical: i32, scale_120: u32) i32 {
    const s: i64 = if (scale_120 == 0) FRACTIONAL_SCALE_DENOM else scale_120;
    const v: i64 = @as(i64, physical) * 120;
    const rounded = if (v >= 0) @divTrunc(v + @divTrunc(s, 2), s) else @divTrunc(v - @divTrunc(s, 2), s);
    return @intCast(rounded);
}

/// Compute unified multi-monitor virtual desktop bounding rectangle across all outputs (logical space).
pub fn computeVirtualDesktop(outputs: []const OutputState) Rect {
    if (outputs.len == 0) return .{};

    var min_x: i32 = std.math.maxInt(i32);
    var min_y: i32 = std.math.maxInt(i32);
    var max_x: i32 = std.math.minInt(i32);
    var max_y: i32 = std.math.minInt(i32);

    for (outputs) |out| {
        const w = out.effectiveLogicalWidth();
        const h = out.effectiveLogicalHeight();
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

test "Fractional scale 120ths conversions, ceil backing sizing, and Win32 DPI math" {
    // Standard Win32 DPI scale factors
    try std.testing.expectEqual(@as(u32, 96), scale120ToDpi(120)); // 100%
    try std.testing.expectEqual(@as(u32, 120), scale120ToDpi(150)); // 125%
    try std.testing.expectEqual(@as(u32, 144), scale120ToDpi(180)); // 150%
    try std.testing.expectEqual(@as(u32, 168), scale120ToDpi(210)); // 175%
    try std.testing.expectEqual(@as(u32, 192), scale120ToDpi(240)); // 200%

    // 1.25x (150/120): 1920 logical -> 2400 physical, 1280x720 -> 1600x900
    try std.testing.expectEqual(@as(i32, 2400), logicalToPhysical(1920, 150));
    try std.testing.expectEqual(@as(i32, 1920), physicalToLogical(2400, 150));
    try std.testing.expectEqual(@as(u32, 1600), logicalSizeToPhysicalCeil(1280, 150));
    try std.testing.expectEqual(@as(u32, 900), logicalSizeToPhysicalCeil(720, 150));

    // 1.5x (180/120): 2560x1440 logical -> 3840x2160 physical (4K at 150%), DPI 144
    try std.testing.expectEqual(@as(i32, 3840), logicalToPhysical(2560, 180));
    try std.testing.expectEqual(@as(i32, 2560), physicalToLogical(3840, 180));
    try std.testing.expectEqual(@as(u32, 3840), logicalSizeToPhysicalCeil(2560, 180));
    try std.testing.expectEqual(@as(u32, 2160), logicalSizeToPhysicalCeil(1440, 180));

    // Non-integer product rounds up with ceil (101 * 150 / 120 = 126.25 -> 127)
    try std.testing.expectEqual(@as(u32, 127), logicalSizeToPhysicalCeil(101, 150));

    const out = OutputState{
        .global_id = 1,
        .logical_w = 2560,
        .logical_h = 1440,
        .fractional_scale_120 = 180,
    };
    try std.testing.expectEqual(@as(u32, 144), out.dpi());
}

test "OutputState derives exact fractional scale from wl_output + zxdg_output_v1 events" {
    // 4K monitor @ 150% where compositor reports wl_output.scale = 2, mode = 3840x2160, xdg_output logical = 2560x1440
    var out_4k = OutputState{ .global_id = 1, .wl_output_id = 10, .xdg_output_id = 20 };
    out_4k.applyMode(.{ .flags = protocol.OutputModeFlags.current, .width = 3840, .height = 2160, .refresh_mhz = 144000 });
    out_4k.applyScale(2);
    out_4k.applyXdgLogicalPosition(.{ .x = 0, .y = 0 });
    out_4k.applyXdgLogicalSize(.{ .width = 2560, .height = 1440 });
    out_4k.applyName("DP-1");
    out_4k.markDone();

    try std.testing.expectEqual(@as(u32, 180), out_4k.effectiveScale120());
    try std.testing.expectEqual(@as(u32, 144), out_4k.dpi());
    try std.testing.expectEqualStrings("DP-1", out_4k.nameSlice());

    // 1080p monitor @ 100%
    var out_1080p = OutputState{ .global_id = 2, .wl_output_id = 11, .xdg_output_id = 21 };
    out_1080p.applyMode(.{ .flags = protocol.OutputModeFlags.current, .width = 1920, .height = 1080, .refresh_mhz = 60000 });
    out_1080p.applyScale(1);
    out_1080p.applyXdgLogicalPosition(.{ .x = 2560, .y = 0 });
    out_1080p.applyXdgLogicalSize(.{ .width = 1920, .height = 1080 });
    out_1080p.markDone();

    try std.testing.expectEqual(@as(u32, 120), out_1080p.effectiveScale120());
    try std.testing.expectEqual(@as(u32, 96), out_1080p.dpi());

    // Explicit wp_fractional_scale_v1 overrides derived/integer scale (e.g. 175% = 210/120 -> 168 DPI)
    out_4k.setFractionalScale(210);
    try std.testing.expectEqual(@as(u32, 210), out_4k.effectiveScale120());
    try std.testing.expectEqual(@as(u32, 168), out_4k.dpi());

    // Fallback to integer scale * 120 when zxdg_output logical_size is absent
    var out_no_xdg = OutputState{ .global_id = 3 };
    out_no_xdg.applyMode(.{ .flags = protocol.OutputModeFlags.current, .width = 3840, .height = 2160, .refresh_mhz = 60000 });
    out_no_xdg.applyScale(2);
    try std.testing.expectEqual(@as(u32, 240), out_no_xdg.effectiveScale120());
    try std.testing.expectEqual(@as(u32, 192), out_no_xdg.dpi());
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
