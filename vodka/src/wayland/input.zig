// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wayland seat, pointer, relative-mouse, and Linux evdev -> Win32 virtual-key
// input translation engine (zero libxkbregistry dependency).

const std = @import("std");
const wire = @import("wire.zig");
const display = @import("display.zig");
const window = @import("window.zig");

/// Denominator for exact 24.8 wl_fixed_t * 120ths scale conversion (256 * 120 = 30720).
pub const FIXED_SCALE_DENOM: i64 = 256 * display.FRACTIONAL_SCALE_DENOM;
pub const MAX_TOUCH_POINTS: usize = 16;

// Linux input-event-codes.h pointer button codes
pub const BTN_LEFT: u32 = 0x110;
pub const BTN_RIGHT: u32 = 0x111;
pub const BTN_MIDDLE: u32 = 0x112;
pub const BTN_SIDE: u32 = 0x113;
pub const BTN_EXTRA: u32 = 0x114;

// Win32 mouse event flags
pub const MOUSEEVENTF_MOVE: u32 = 0x0001;
pub const MOUSEEVENTF_LEFTDOWN: u32 = 0x0002;
pub const MOUSEEVENTF_LEFTUP: u32 = 0x0004;
pub const MOUSEEVENTF_RIGHTDOWN: u32 = 0x0008;
pub const MOUSEEVENTF_RIGHTUP: u32 = 0x0010;
pub const MOUSEEVENTF_MIDDLEDOWN: u32 = 0x0020;
pub const MOUSEEVENTF_MIDDLEUP: u32 = 0x0040;
pub const MOUSEEVENTF_XDOWN: u32 = 0x0080;
pub const MOUSEEVENTF_XUP: u32 = 0x0100;
pub const MOUSEEVENTF_WHEEL: u32 = 0x0800;
pub const MOUSEEVENTF_HWHEEL: u32 = 0x1000;
pub const MOUSEEVENTF_ABSOLUTE: u32 = 0x8000;

pub const XBUTTON1: u32 = 0x0001;
pub const XBUTTON2: u32 = 0x0002;
pub const WHEEL_DELTA: i32 = 120;

// Win32 Virtual Key codes
pub const VK_BACK: u16 = 0x08;
pub const VK_TAB: u16 = 0x09;
pub const VK_RETURN: u16 = 0x0D;
pub const VK_SHIFT: u16 = 0x10;
pub const VK_CONTROL: u16 = 0x11;
pub const VK_MENU: u16 = 0x12;
pub const VK_CAPITAL: u16 = 0x14;
pub const VK_ESCAPE: u16 = 0x1B;
pub const VK_SPACE: u16 = 0x20;
pub const VK_PRIOR: u16 = 0x21;
pub const VK_NEXT: u16 = 0x22;
pub const VK_END: u16 = 0x23;
pub const VK_HOME: u16 = 0x24;
pub const VK_LEFT: u16 = 0x25;
pub const VK_UP: u16 = 0x26;
pub const VK_RIGHT: u16 = 0x27;
pub const VK_DOWN: u16 = 0x28;
pub const VK_INSERT: u16 = 0x2D;
pub const VK_DELETE: u16 = 0x2E;
pub const VK_LSHIFT: u16 = 0xA0;
pub const VK_RSHIFT: u16 = 0xA1;
pub const VK_LCONTROL: u16 = 0xA2;
pub const VK_RCONTROL: u16 = 0xA3;
pub const VK_LMENU: u16 = 0xA4;
pub const VK_RMENU: u16 = 0xA5;

pub const MouseEvent = struct {
    flags: u32,
    data: u32 = 0,
};

pub fn translatePointerButton(linux_btn: u32, pressed: bool) ?MouseEvent {
    return switch (linux_btn) {
        BTN_LEFT => .{ .flags = if (pressed) MOUSEEVENTF_LEFTDOWN else MOUSEEVENTF_LEFTUP },
        BTN_RIGHT => .{ .flags = if (pressed) MOUSEEVENTF_RIGHTDOWN else MOUSEEVENTF_RIGHTUP },
        BTN_MIDDLE => .{ .flags = if (pressed) MOUSEEVENTF_MIDDLEDOWN else MOUSEEVENTF_MIDDLEUP },
        BTN_SIDE => .{ .flags = if (pressed) MOUSEEVENTF_XDOWN else MOUSEEVENTF_XUP, .data = XBUTTON1 },
        BTN_EXTRA => .{ .flags = if (pressed) MOUSEEVENTF_XDOWN else MOUSEEVENTF_XUP, .data = XBUTTON2 },
        else => null,
    };
}

/// Translate Linux evdev keycode (Wayland wl_keyboard.key) to Win32 Virtual Key (VK_*).
pub fn evdevToVirtualKey(evdev: u32) u16 {
    return switch (evdev) {
        1 => VK_ESCAPE,
        2 => '1',
        3 => '2',
        4 => '3',
        5 => '4',
        6 => '5',
        7 => '6',
        8 => '7',
        9 => '8',
        10 => '9',
        11 => '0',
        14 => VK_BACK,
        15 => VK_TAB,
        16 => 'Q',
        17 => 'W',
        18 => 'E',
        19 => 'R',
        20 => 'T',
        21 => 'Y',
        22 => 'U',
        23 => 'I',
        24 => 'O',
        25 => 'P',
        28 => VK_RETURN,
        29 => VK_LCONTROL,
        30 => 'A',
        31 => 'S',
        32 => 'D',
        33 => 'F',
        34 => 'G',
        35 => 'H',
        36 => 'J',
        37 => 'K',
        38 => 'L',
        42 => VK_LSHIFT,
        44 => 'Z',
        45 => 'X',
        46 => 'C',
        47 => 'V',
        48 => 'B',
        49 => 'N',
        50 => 'M',
        54 => VK_RSHIFT,
        56 => VK_LMENU,
        57 => VK_SPACE,
        58 => VK_CAPITAL,
        59...68 => @intCast(0x70 + (evdev - 59)), // F1..F10
        87 => 0x7A, // F11
        88 => 0x7B, // F12
        97 => VK_RCONTROL,
        100 => VK_RMENU,
        102 => VK_HOME,
        103 => VK_UP,
        104 => VK_PRIOR,
        105 => VK_LEFT,
        106 => VK_RIGHT,
        107 => VK_END,
        108 => VK_DOWN,
        109 => VK_NEXT,
        110 => VK_INSERT,
        111 => VK_DELETE,
        else => 0,
    };
}

pub const ScaledPoint = struct {
    x_px: i32 = 0,
    y_px: i32 = 0,
    x_f64: f64 = 0,
    y_f64: f64 = 0,
    scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,
};

/// Convert a Wayland surface-local 24.8 wl_fixed_t logical coordinate into exact rounded
/// physical client pixels: (fixed_24_8 * scale_120) / (256 * 120) with full subpixel precision.
pub inline fn fixedLogicalToPhysicalPx(fixed_24_8: wire.Fixed, scale_120: u32) i32 {
    const s: i64 = if (scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else scale_120;
    const num: i64 = @as(i64, fixed_24_8) * s;
    const half: i64 = FIXED_SCALE_DENOM / 2;
    const rounded = if (num >= 0)
        @divTrunc(num + half, FIXED_SCALE_DENOM)
    else
        @divTrunc(num - half, FIXED_SCALE_DENOM);
    return @intCast(rounded);
}

/// Convert a Wayland 24.8 wl_fixed_t logical coordinate into subpixel-accurate f64 physical pixels.
pub inline fn fixedLogicalToPhysicalF64(fixed_24_8: wire.Fixed, scale_120: u32) f64 {
    const s: i64 = if (scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else scale_120;
    const num: i64 = @as(i64, fixed_24_8) * s;
    return @as(f64, @floatFromInt(num)) / @as(f64, @floatFromInt(FIXED_SCALE_DENOM));
}

/// Determine the active client input coordinate scale for a window given its DPI awareness mode.
pub inline fn effectiveInputScale120(
    window_scale_120: u32,
    awareness: window.DpiAwareness,
    system_scale_120: u32,
) u32 {
    const ws = if (window_scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else window_scale_120;
    const ss = if (system_scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else system_scale_120;
    return switch (awareness) {
        .per_monitor_v2 => ws,
        .system_aware => ss,
        .unaware => display.FRACTIONAL_SCALE_DENOM,
    };
}

/// Map surface-local Wayland wl_fixed_t logical pointer coordinates to client pixel coordinates.
pub fn mapSurfacePointer(
    sx: wire.Fixed,
    sy: wire.Fixed,
    window_scale_120: u32,
    awareness: window.DpiAwareness,
    system_scale_120: u32,
) ScaledPoint {
    const eff_scale = effectiveInputScale120(window_scale_120, awareness, system_scale_120);
    return .{
        .x_px = fixedLogicalToPhysicalPx(sx, eff_scale),
        .y_px = fixedLogicalToPhysicalPx(sy, eff_scale),
        .x_f64 = fixedLogicalToPhysicalF64(sx, eff_scale),
        .y_f64 = fixedLogicalToPhysicalF64(sy, eff_scale),
        .scale_120 = eff_scale,
    };
}

/// Map surface-local Wayland wl_fixed_t coordinates to unified Win32 physical screen coordinates
/// given the window's physical screen origin `(window_origin_phys_x, window_origin_phys_y)`.
pub fn mapSurfacePointerToScreen(
    sx: wire.Fixed,
    sy: wire.Fixed,
    window_origin_phys_x: i32,
    window_origin_phys_y: i32,
    window_scale_120: u32,
) ScaledPoint {
    const s = if (window_scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else window_scale_120;
    const lx_px = fixedLogicalToPhysicalPx(sx, s);
    const ly_px = fixedLogicalToPhysicalPx(sy, s);
    const lx_f64 = fixedLogicalToPhysicalF64(sx, s);
    const ly_f64 = fixedLogicalToPhysicalF64(sy, s);
    return .{
        .x_px = window_origin_phys_x + lx_px,
        .y_px = window_origin_phys_y + ly_px,
        .x_f64 = @as(f64, @floatFromInt(window_origin_phys_x)) + lx_f64,
        .y_f64 = @as(f64, @floatFromInt(window_origin_phys_y)) + ly_f64,
        .scale_120 = s,
    };
}

/// Convert a physical client confinement rectangle (e.g. Win32 ClipCursor region) into Wayland
/// surface-local logical coordinates for zwp_pointer_constraints_v1 / wl_region.
pub fn physicalRectToLogicalSurface(phys_rect: display.Rect, scale_120: u32) display.Rect {
    const x0 = display.physicalToLogical(phys_rect.x, scale_120);
    const y0 = display.physicalToLogical(phys_rect.y, scale_120);
    const x1 = display.physicalToLogical(phys_rect.x + phys_rect.width, scale_120);
    const y1 = display.physicalToLogical(phys_rect.y + phys_rect.height, scale_120);
    return .{
        .x = x0,
        .y = y0,
        .width = @max(@as(i32, 0), x1 - x0),
        .height = @max(@as(i32, 0), y1 - y0),
    };
}

/// Convert a Wayland surface-local logical rectangle into physical client pixel coordinates.
pub fn logicalRectToPhysicalSurface(log_rect: display.Rect, scale_120: u32) display.Rect {
    const x0 = display.logicalToPhysical(log_rect.x, scale_120);
    const y0 = display.logicalToPhysical(log_rect.y, scale_120);
    const x1 = display.logicalToPhysical(log_rect.x + log_rect.width, scale_120);
    const y1 = display.logicalToPhysical(log_rect.y + log_rect.height, scale_120);
    return .{
        .x = x0,
        .y = y0,
        .width = @max(@as(i32, 0), x1 - x0),
        .height = @max(@as(i32, 0), y1 - y0),
    };
}

pub const PointerState = struct {
    focused_hwnd: window.Hwnd = 0,
    confined_hwnd: window.Hwnd = 0,
    locked: bool = false,
    x: f64 = 0,
    y: f64 = 0,
    scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,
    dpi_awareness: window.DpiAwareness = .per_monitor_v2,
    system_scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,
    phys_x: i32 = 0,
    phys_y: i32 = 0,
    phys_x_f64: f64 = 0,
    phys_y_f64: f64 = 0,
    client_x: i32 = 0,
    client_y: i32 = 0,
    accum_dx: f64 = 0,
    accum_dy: f64 = 0,
    enter_serial: u32 = 0,
    button_serial: u32 = 0,

    pub fn updateMotion(self: *PointerState, sx: wire.Fixed, sy: wire.Fixed) void {
        self.updateMotionScaled(sx, sy, self.scale_120, self.dpi_awareness, self.system_scale_120);
    }

    pub fn updateMotionScaled(
        self: *PointerState,
        sx: wire.Fixed,
        sy: wire.Fixed,
        window_scale_120: u32,
        awareness: window.DpiAwareness,
        system_scale_120: u32,
    ) void {
        const ws = if (window_scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else window_scale_120;
        const ss = if (system_scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else system_scale_120;
        self.scale_120 = ws;
        self.dpi_awareness = awareness;
        self.system_scale_120 = ss;
        self.x = wire.fixedToF64(sx);
        self.y = wire.fixedToF64(sy);

        self.phys_x = fixedLogicalToPhysicalPx(sx, ws);
        self.phys_y = fixedLogicalToPhysicalPx(sy, ws);
        self.phys_x_f64 = fixedLogicalToPhysicalF64(sx, ws);
        self.phys_y_f64 = fixedLogicalToPhysicalF64(sy, ws);

        const mapped = mapSurfacePointer(sx, sy, ws, awareness, ss);
        self.client_x = mapped.x_px;
        self.client_y = mapped.y_px;
    }

    pub fn updateMotionForWindow(
        self: *PointerState,
        sx: wire.Fixed,
        sy: wire.Fixed,
        win: *const window.WindowSurface,
        system_scale_120: u32,
    ) void {
        self.focused_hwnd = win.hwnd;
        self.updateMotionScaled(sx, sy, win.scale_120, win.dpi_awareness, system_scale_120);
    }

    pub fn accumulateRelative(self: *PointerState, dx: f64, dy: f64) struct { ix: i32, iy: i32 } {
        self.accum_dx += dx;
        self.accum_dy += dy;
        const ix: i32 = @intFromFloat(@trunc(self.accum_dx));
        const iy: i32 = @intFromFloat(@trunc(self.accum_dy));
        self.accum_dx -= @floatFromInt(ix);
        self.accum_dy -= @floatFromInt(iy);
        return .{ .ix = ix, .iy = iy };
    }

    pub fn accumulateRelativeScaled(
        self: *PointerState,
        dx_logical: f64,
        dy_logical: f64,
        scale_120: u32,
    ) struct { ix: i32, iy: i32 } {
        const factor: f64 = @as(f64, @floatFromInt(if (scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else scale_120)) /
            @as(f64, @floatFromInt(display.FRACTIONAL_SCALE_DENOM));
        return self.accumulateRelative(dx_logical * factor, dy_logical * factor);
    }
};

pub const TouchPoint = struct {
    id: i32 = 0,
    active: bool = false,
    hwnd: window.Hwnd = 0,
    logical_x: f64 = 0,
    logical_y: f64 = 0,
    phys_x: i32 = 0,
    phys_y: i32 = 0,
    client_x: i32 = 0,
    client_y: i32 = 0,
    scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,
};

pub const TouchState = struct {
    points: [MAX_TOUCH_POINTS]TouchPoint = @splat(.{}),

    pub fn onTouchDown(
        self: *TouchState,
        touch_id: i32,
        hwnd: window.Hwnd,
        sx: wire.Fixed,
        sy: wire.Fixed,
        window_scale_120: u32,
        awareness: window.DpiAwareness,
        system_scale_120: u32,
    ) ?TouchPoint {
        const ws = if (window_scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else window_scale_120;
        const mapped = mapSurfacePointer(sx, sy, ws, awareness, system_scale_120);
        const pt = TouchPoint{
            .id = touch_id,
            .active = true,
            .hwnd = hwnd,
            .logical_x = wire.fixedToF64(sx),
            .logical_y = wire.fixedToF64(sy),
            .phys_x = fixedLogicalToPhysicalPx(sx, ws),
            .phys_y = fixedLogicalToPhysicalPx(sy, ws),
            .client_x = mapped.x_px,
            .client_y = mapped.y_px,
            .scale_120 = mapped.scale_120,
        };
        for (&self.points) |*slot| {
            if (!slot.active or slot.id == touch_id) {
                slot.* = pt;
                return pt;
            }
        }
        return null;
    }

    pub fn onTouchMotion(
        self: *TouchState,
        touch_id: i32,
        sx: wire.Fixed,
        sy: wire.Fixed,
        window_scale_120: u32,
        awareness: window.DpiAwareness,
        system_scale_120: u32,
    ) ?TouchPoint {
        const ws = if (window_scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else window_scale_120;
        const mapped = mapSurfacePointer(sx, sy, ws, awareness, system_scale_120);
        for (&self.points) |*slot| {
            if (slot.active and slot.id == touch_id) {
                slot.logical_x = wire.fixedToF64(sx);
                slot.logical_y = wire.fixedToF64(sy);
                slot.phys_x = fixedLogicalToPhysicalPx(sx, ws);
                slot.phys_y = fixedLogicalToPhysicalPx(sy, ws);
                slot.client_x = mapped.x_px;
                slot.client_y = mapped.y_px;
                slot.scale_120 = mapped.scale_120;
                return slot.*;
            }
        }
        return null;
    }

    pub fn onTouchUp(self: *TouchState, touch_id: i32) bool {
        for (&self.points) |*slot| {
            if (slot.active and slot.id == touch_id) {
                slot.active = false;
                return true;
            }
        }
        return false;
    }
};

pub fn waylandAxisToWheelDelta(axis_value: wire.Fixed) i32 {
    // Wayland scroll step is conventionally 10.0 logical units per wheel detent (120 Win32 units).
    const v = wire.fixedToF64(axis_value);
    return @intFromFloat(@round((-v / 10.0) * @as(f64, @floatFromInt(WHEEL_DELTA))));
}

test "Input button, evdev keycode, relative motion, and wheel translations" {
    const left_down = translatePointerButton(BTN_LEFT, true).?;
    try std.testing.expectEqual(MOUSEEVENTF_LEFTDOWN, left_down.flags);
    const x1_up = translatePointerButton(BTN_SIDE, false).?;
    try std.testing.expectEqual(MOUSEEVENTF_XUP, x1_up.flags);
    try std.testing.expectEqual(XBUTTON1, x1_up.data);

    try std.testing.expectEqual(@as(u16, 'W'), evdevToVirtualKey(17));
    try std.testing.expectEqual(@as(u16, 'A'), evdevToVirtualKey(30));
    try std.testing.expectEqual(@as(u16, 'S'), evdevToVirtualKey(31));
    try std.testing.expectEqual(@as(u16, 'D'), evdevToVirtualKey(32));
    try std.testing.expectEqual(VK_SPACE, evdevToVirtualKey(57));
    try std.testing.expectEqual(@as(u16, 0x70), evdevToVirtualKey(59)); // F1
    try std.testing.expectEqual(@as(u16, 0x7B), evdevToVirtualKey(88)); // F12

    var ptr = PointerState{};
    const d1 = ptr.accumulateRelative(0.6, -0.4);
    try std.testing.expectEqual(@as(i32, 0), d1.ix);
    const d2 = ptr.accumulateRelative(0.7, -0.8);
    try std.testing.expectEqual(@as(i32, 1), d2.ix);
    try std.testing.expectEqual(@as(i32, -1), d2.iy);

    try std.testing.expectEqual(@as(i32, 120), waylandAxisToWheelDelta(wire.f64ToFixed(-10.0)));
    try std.testing.expectEqual(@as(i32, -120), waylandAxisToWheelDelta(wire.f64ToFixed(10.0)));
}

test "Fractional-scale pointer and touch coordinate scaling across 4K @ 150% and 1080p @ 100% monitors" {
    // 4K @ 150% (scale_120 = 180): logical (1000.0, 500.0) -> physical (1500, 750)
    try std.testing.expectEqual(@as(i32, 1500), fixedLogicalToPhysicalPx(wire.f64ToFixed(1000.0), 180));
    try std.testing.expectEqual(@as(i32, 750), fixedLogicalToPhysicalPx(wire.f64ToFixed(500.0), 180));

    // Subpixel precision: 2/3 logical pixel (fixed = 171) * 1.5x = 1.00195 physical pixel -> rounds to 1 (zero drift)
    try std.testing.expectEqual(@as(i32, 1), fixedLogicalToPhysicalPx(171, 180));

    // Full corner of 4K @ 150% surface (2560x1440 logical -> 3840x2160 physical)
    try std.testing.expectEqual(@as(i32, 3840), fixedLogicalToPhysicalPx(wire.f64ToFixed(2560.0), 180));
    try std.testing.expectEqual(@as(i32, 2160), fixedLogicalToPhysicalPx(wire.f64ToFixed(1440.0), 180));

    // 1080p @ 100% (scale_120 = 120): 1:1 mapping
    try std.testing.expectEqual(@as(i32, 1920), fixedLogicalToPhysicalPx(wire.f64ToFixed(1920.0), 120));
    try std.testing.expectEqual(@as(i32, 1080), fixedLogicalToPhysicalPx(wire.f64ToFixed(1080.0), 120));

    // Per-monitor DPI-aware vs system-aware vs DPI-unaware client coordinates on 4K @ 150%
    var win_pm = window.WindowSurface{
        .hwnd = 0x101,
        .dpi_awareness = .per_monitor_v2,
        .scale_120 = 180,
    };
    var ptr = PointerState{};
    ptr.updateMotionForWindow(wire.f64ToFixed(800.0), wire.f64ToFixed(600.0), &win_pm, 180);
    try std.testing.expectEqual(@as(i32, 1200), ptr.phys_x);
    try std.testing.expectEqual(@as(i32, 900), ptr.phys_y);
    try std.testing.expectEqual(@as(i32, 1200), ptr.client_x);
    try std.testing.expectEqual(@as(i32, 900), ptr.client_y);

    // Move to 1080p @ 100% monitor: per-monitor aware switches seamlessly to 1:1 physical pixels
    win_pm.scale_120 = 120;
    ptr.updateMotionForWindow(wire.f64ToFixed(800.0), wire.f64ToFixed(600.0), &win_pm, 180);
    try std.testing.expectEqual(@as(i32, 800), ptr.phys_x);
    try std.testing.expectEqual(@as(i32, 600), ptr.phys_y);
    try std.testing.expectEqual(@as(i32, 800), ptr.client_x);
    try std.testing.expectEqual(@as(i32, 600), ptr.client_y);

    // DPI-unaware window on 4K @ 150% receives 96-DPI logical coordinates while phys_x/y remain physical
    const win_unaware = window.WindowSurface{
        .hwnd = 0x102,
        .dpi_awareness = .unaware,
        .scale_120 = 180,
    };
    ptr.updateMotionForWindow(wire.f64ToFixed(800.0), wire.f64ToFixed(600.0), &win_unaware, 180);
    try std.testing.expectEqual(@as(i32, 1200), ptr.phys_x);
    try std.testing.expectEqual(@as(i32, 900), ptr.phys_y);
    try std.testing.expectEqual(@as(i32, 800), ptr.client_x);
    try std.testing.expectEqual(@as(i32, 600), ptr.client_y);

    // Screen-space mapping on right-hand 1080p @ 100% monitor starting at physical x = 3840
    const screen_pt = mapSurfacePointerToScreen(wire.f64ToFixed(500.0), wire.f64ToFixed(300.0), 3840, 0, 120);
    try std.testing.expectEqual(@as(i32, 4340), screen_pt.x_px);
    try std.testing.expectEqual(@as(i32, 300), screen_pt.y_px);

    // Cursor confinement rect physical <-> logical roundtrip on 4K @ 150%
    const phys_clip = display.Rect{ .x = 150, .y = 300, .width = 1920, .height = 1080 };
    const log_clip = physicalRectToLogicalSurface(phys_clip, 180);
    try std.testing.expectEqual(@as(i32, 100), log_clip.x);
    try std.testing.expectEqual(@as(i32, 200), log_clip.y);
    try std.testing.expectEqual(@as(i32, 1280), log_clip.width);
    try std.testing.expectEqual(@as(i32, 720), log_clip.height);
    const back_clip = logicalRectToPhysicalSurface(log_clip, 180);
    try std.testing.expectEqual(phys_clip.x, back_clip.x);
    try std.testing.expectEqual(phys_clip.y, back_clip.y);
    try std.testing.expectEqual(phys_clip.width, back_clip.width);
    try std.testing.expectEqual(phys_clip.height, back_clip.height);

    // Touch scaling on 4K @ 150%
    var touch = TouchState{};
    const t0 = touch.onTouchDown(1, 0x101, wire.f64ToFixed(640.0), wire.f64ToFixed(360.0), 180, .per_monitor_v2, 180).?;
    try std.testing.expectEqual(@as(i32, 960), t0.phys_x);
    try std.testing.expectEqual(@as(i32, 540), t0.phys_y);
    const t1 = touch.onTouchMotion(1, wire.f64ToFixed(1280.0), wire.f64ToFixed(720.0), 180, .per_monitor_v2, 180).?;
    try std.testing.expectEqual(@as(i32, 1920), t1.client_x);
    try std.testing.expectEqual(@as(i32, 1080), t1.client_y);
    try std.testing.expect(touch.onTouchUp(1));
}
