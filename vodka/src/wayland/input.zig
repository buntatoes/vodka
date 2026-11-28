// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Wayland seat, pointer, relative-mouse, and Linux evdev -> Win32 virtual-key
// input translation engine (zero libxkbregistry dependency).

const std = @import("std");
const wire = @import("wire.zig");
const window = @import("window.zig");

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

pub const PointerState = struct {
    focused_hwnd: window.Hwnd = 0,
    confined_hwnd: window.Hwnd = 0,
    locked: bool = false,
    x: f64 = 0,
    y: f64 = 0,
    accum_dx: f64 = 0,
    accum_dy: f64 = 0,
    enter_serial: u32 = 0,
    button_serial: u32 = 0,

    pub fn updateMotion(self: *PointerState, sx: wire.Fixed, sy: wire.Fixed) void {
        self.x = wire.fixedToF64(sx);
        self.y = wire.fixedToF64(sy);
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
