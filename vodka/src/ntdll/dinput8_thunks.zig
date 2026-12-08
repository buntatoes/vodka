// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// DirectInput 8 COM runtime (`dinput8.dll`) backed by live Vodka keyboard,
// pointer, and XInput/evdev gamepad state (both immediate `GetDeviceState`
// and buffered `GetDeviceData` transitions).

const std = @import("std");
const builtin = @import("builtin");
const gui_thunks = @import("gui_thunks.zig");
const net_input_thunks = @import("net_input_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

pub const DI_OK: i32 = 0;
pub const DI_BUFFEROVERFLOW: i32 = 1;
pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
pub const E_POINTER: i32 = @bitCast(@as(u32, 0x80004003));
pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
pub const DIERR_INVALIDPARAM: i32 = @bitCast(@as(u32, 0x80070057));
pub const DIERR_UNSUPPORTED: i32 = @bitCast(@as(u32, 0x80004001));
pub const DIERR_NOTACQUIRED: i32 = @bitCast(@as(u32, 0x8007001E));
pub const DIERR_DEVICENOTREG: i32 = @bitCast(@as(u32, 0x80040154));

pub const DI8DEVCLASS_ALL: u32 = 0;
pub const DI8DEVCLASS_DEVICE: u32 = 1;
pub const DI8DEVCLASS_POINTER: u32 = 2;
pub const DI8DEVCLASS_KEYBOARD: u32 = 3;
pub const DI8DEVCLASS_GAMECTRL: u32 = 4;

pub const DI8DEVTYPE_MOUSE: u32 = 0x12;
pub const DI8DEVTYPE_KEYBOARD: u32 = 0x13;
pub const DI8DEVTYPE_GAMEPAD: u32 = 0x15;

pub const DIPROPAXISMODE_ABS: u32 = 0;
pub const DIPROPAXISMODE_REL: u32 = 1;

pub const DIGDD_PEEK: u32 = 0x00000001;

pub const Guid = extern struct {
    data1: u32 = 0,
    data2: u16 = 0,
    data3: u16 = 0,
    data4: [8]u8 = @splat(0),

    pub fn eql(self: Guid, other: Guid) bool {
        return self.data1 == other.data1 and
            self.data2 == other.data2 and
            self.data3 == other.data3 and
            std.mem.eql(u8, &self.data4, &other.data4);
    }
};

pub const IID_IUnknown = Guid{
    .data1 = 0x00000000,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};
pub const IID_IDirectInput8A = Guid{
    .data1 = 0xBF798030,
    .data2 = 0x483A,
    .data3 = 0x4DA2,
    .data4 = .{ 0xAA, 0x99, 0x5D, 0x64, 0xED, 0x36, 0x97, 0x00 },
};
pub const IID_IDirectInput8W = Guid{
    .data1 = 0xBF798031,
    .data2 = 0x483A,
    .data3 = 0x4DA2,
    .data4 = .{ 0xAA, 0x99, 0x5D, 0x64, 0xED, 0x36, 0x97, 0x00 },
};
pub const IID_IDirectInputDevice8A = Guid{
    .data1 = 0x54D41080,
    .data2 = 0xDC15,
    .data3 = 0x4833,
    .data4 = .{ 0xA4, 0x1B, 0x74, 0x8F, 0x73, 0xA3, 0x81, 0x79 },
};
pub const IID_IDirectInputDevice8W = Guid{
    .data1 = 0x54D41081,
    .data2 = 0xDC15,
    .data3 = 0x4833,
    .data4 = .{ 0xA4, 0x1B, 0x74, 0x8F, 0x73, 0xA3, 0x81, 0x79 },
};
pub const GUID_SysMouse = Guid{
    .data1 = 0x6F1D2B60,
    .data2 = 0xD5A0,
    .data3 = 0x11CF,
    .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 },
};
pub const GUID_SysKeyboard = Guid{
    .data1 = 0x6F1D2B61,
    .data2 = 0xD5A0,
    .data3 = 0x11CF,
    .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 },
};
pub const GUID_Gamepad0 = Guid{
    .data1 = 0x6F1D2B70,
    .data2 = 0xD5A0,
    .data3 = 0x11CF,
    .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x01 },
};
pub const GUID_XAxis = Guid{
    .data1 = 0xA36D02E0,
    .data2 = 0xC9F3,
    .data3 = 0x11CF,
    .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 },
};
pub const GUID_YAxis = Guid{
    .data1 = 0xA36D02E1,
    .data2 = 0xC9F3,
    .data3 = 0x11CF,
    .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 },
};
pub const GUID_ZAxis = Guid{
    .data1 = 0xA36D02E2,
    .data2 = 0xC9F3,
    .data3 = 0x11CF,
    .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 },
};
pub const GUID_Button = Guid{
    .data1 = 0xA36D02F0,
    .data2 = 0xC9F3,
    .data3 = 0x11CF,
    .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 },
};

pub const DiDeviceObjectInstanceA = extern struct {
    dwSize: u32 = @sizeOf(DiDeviceObjectInstanceA),
    guidType: Guid = .{},
    dwOfs: u32 = 0,
    dwType: u32 = 0,
    dwFlags: u32 = 0,
    tszName: [260]u8 = @splat(0),
    dwFFMaxForce: u32 = 0,
    dwFFForceResolution: u32 = 0,
    wCollectionNumber: u16 = 0,
    wDesignatorIndex: u16 = 0,
    wUsagePage: u16 = 0,
    wUsage: u16 = 0,
    dwDimension: u32 = 0,
    wExponent: u16 = 0,
    wReportId: u16 = 0,
};

pub const DiDeviceObjectInstanceW = extern struct {
    dwSize: u32 = @sizeOf(DiDeviceObjectInstanceW),
    guidType: Guid = .{},
    dwOfs: u32 = 0,
    dwType: u32 = 0,
    dwFlags: u32 = 0,
    tszName: [260]u16 = @splat(0),
    dwFFMaxForce: u32 = 0,
    dwFFForceResolution: u32 = 0,
    wCollectionNumber: u16 = 0,
    wDesignatorIndex: u16 = 0,
    wUsagePage: u16 = 0,
    wUsage: u16 = 0,
    dwDimension: u32 = 0,
    wExponent: u16 = 0,
    wReportId: u16 = 0,
};

pub const DiDevCaps = extern struct {
    dwSize: u32 = @sizeOf(DiDevCaps),
    dwFlags: u32 = 0,
    dwDevType: u32 = 0,
    dwAxes: u32 = 0,
    dwButtons: u32 = 0,
    dwPOVs: u32 = 0,
    dwFFSamplePeriod: u32 = 0,
    dwFFMinTimeResolution: u32 = 0,
    dwFirmwareRevision: u32 = 0,
    dwHardwareRevision: u32 = 0,
    dwFFDriverVersion: u32 = 0,
};

pub const DiPropHeader = extern struct {
    dwSize: u32 = 0,
    dwHeaderSize: u32 = 0,
    dwObj: u32 = 0,
    dwHow: u32 = 0,
};

pub const DiPropDword = extern struct {
    diph: DiPropHeader = .{},
    dwData: u32 = 0,
};

pub const DiPropRange = extern struct {
    diph: DiPropHeader = .{},
    lMin: i32 = 0,
    lMax: i32 = 0,
};

pub const DiDeviceInstanceA = extern struct {
    dwSize: u32 = @sizeOf(DiDeviceInstanceA),
    guidInstance: Guid = .{},
    guidProduct: Guid = .{},
    dwDevType: u32 = 0,
    tszInstanceName: [260]u8 = @splat(0),
    tszProductName: [260]u8 = @splat(0),
    guidFFDriver: Guid = .{},
    wUsagePage: u16 = 0,
    wUsage: u16 = 0,
};

pub const DiDeviceInstanceW = extern struct {
    dwSize: u32 = @sizeOf(DiDeviceInstanceW),
    guidInstance: Guid = .{},
    guidProduct: Guid = .{},
    dwDevType: u32 = 0,
    tszInstanceName: [260]u16 = @splat(0),
    tszProductName: [260]u16 = @splat(0),
    guidFFDriver: Guid = .{},
    wUsagePage: u16 = 0,
    wUsage: u16 = 0,
};

pub const DiMouseState2 = extern struct {
    lX: i32 = 0,
    lY: i32 = 0,
    lZ: i32 = 0,
    rgbButtons: [8]u8 = @splat(0),
};

pub const DiJoyState = extern struct {
    lX: i32 = 0,
    lY: i32 = 0,
    lZ: i32 = 0,
    lRx: i32 = 0,
    lRy: i32 = 0,
    lRz: i32 = 0,
    rglSlider: [2]i32 = @splat(0),
    rgdwPOV: [4]u32 = .{ 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF },
    rgbButtons: [32]u8 = @splat(0),
};

pub const DiDeviceObjectData = extern struct {
    dwOfs: u32 = 0,
    dwData: u32 = 0,
    dwTimeStamp: u32 = 0,
    dwSequence: u32 = 0,
    uAppData: usize = 0,
};

comptime {
    if (@sizeOf(DiDevCaps) != 44) @compileError("DIDEVCAPS size mismatch");
    if (@sizeOf(DiDeviceInstanceA) != 580) @compileError("DIDEVICEINSTANCEA size mismatch");
    if (@sizeOf(DiDeviceInstanceW) != 1100) @compileError("DIDEVICEINSTANCEW size mismatch");
    if (@sizeOf(DiMouseState2) != 20) @compileError("DIMOUSESTATE2 size mismatch");
    if (@sizeOf(DiJoyState) != 80) @compileError("DIJOYSTATE size mismatch");
    if (@sizeOf(DiDeviceObjectData) != 24) @compileError("DIDEVICEOBJECTDATA x64 size mismatch");
    if (@sizeOf(DiDeviceObjectInstanceA) != 316) @compileError("DIDEVICEOBJECTINSTANCEA size mismatch");
    if (@sizeOf(DiDeviceObjectInstanceW) != 576) @compileError("DIDEVICEOBJECTINSTANCEW size mismatch");
}

const DeviceKind = enum(u8) {
    keyboard,
    mouse,
    gamepad,
};

const EVENT_RING_CAP: usize = 256;

const DiDeviceObj = struct {
    vtbl: *const IDirectInputDevice8Vtbl = &g_device8_vtbl,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(1),
    is_unicode: bool = false,
    kind: DeviceKind = .keyboard,
    acquired: bool = false,
    axis_mode: u32 = DIPROPAXISMODE_REL,
    buffer_size: u32 = 0,
    range_min: i32 = -32768,
    range_max: i32 = 32767,
    coop_flags: u32 = 0,
    event_handle: usize = 0,
    prev_kb: [256]u8 = @splat(0),
    prev_mouse_btns: [8]u8 = @splat(0),
    last_state_x: i64 = 0,
    last_state_y: i64 = 0,
    last_state_z: i64 = 0,
    last_data_x: i64 = 0,
    last_data_y: i64 = 0,
    last_data_z: i64 = 0,
    ring: [EVENT_RING_CAP]DiDeviceObjectData = @splat(.{}),
    ring_head: usize = 0,
    ring_tail: usize = 0,
    seq: u32 = 1,
    in_use: bool = false,

    fn pushEvent(self: *DiDeviceObj, ofs: u32, data: u32) void {
        const next_tail = (self.ring_tail + 1) % EVENT_RING_CAP;
        if (next_tail == self.ring_head) {
            self.ring_head = (self.ring_head + 1) % EVENT_RING_CAP;
        }
        self.ring[self.ring_tail] = .{
            .dwOfs = ofs,
            .dwData = data,
            .dwTimeStamp = self.seq * 16,
            .dwSequence = self.seq,
            .uAppData = 0,
        };
        self.seq +%= 1;
        self.ring_tail = next_tail;
    }

    fn bufferedCount(self: *const DiDeviceObj) usize {
        if (self.ring_tail >= self.ring_head) return self.ring_tail - self.ring_head;
        return EVENT_RING_CAP - self.ring_head + self.ring_tail;
    }
};

const DiRootObj = struct {
    vtbl: *const IDirectInput8Vtbl = &g_di8_vtbl,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(1),
    is_unicode: bool = false,
    in_use: bool = false,
};

var g_di_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_roots: [16]DiRootObj = @splat(.{});
var g_devices: [32]DiDeviceObj = @splat(.{});

fn lockDi() void {
    while (g_di_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}

fn unlockDi() void {
    g_di_lock.store(0, .release);
}

/// Maps a DirectInput `DIK_*` scancode (0..255) to primary and fallback Windows `VK_*` codes.
fn dikToVk(dik: u8) struct { primary: u8, fallback: u8 } {
    return switch (dik) {
        0x01 => .{ .primary = 0x1B, .fallback = 0 }, // DIK_ESCAPE -> VK_ESCAPE
        0x02 => .{ .primary = '1', .fallback = 0 },
        0x03 => .{ .primary = '2', .fallback = 0 },
        0x04 => .{ .primary = '3', .fallback = 0 },
        0x05 => .{ .primary = '4', .fallback = 0 },
        0x06 => .{ .primary = '5', .fallback = 0 },
        0x07 => .{ .primary = '6', .fallback = 0 },
        0x08 => .{ .primary = '7', .fallback = 0 },
        0x09 => .{ .primary = '8', .fallback = 0 },
        0x0A => .{ .primary = '9', .fallback = 0 },
        0x0B => .{ .primary = '0', .fallback = 0 },
        0x0C => .{ .primary = 0xBD, .fallback = 0 }, // DIK_MINUS -> VK_OEM_MINUS
        0x0D => .{ .primary = 0xBB, .fallback = 0 }, // DIK_EQUALS -> VK_OEM_PLUS
        0x0E => .{ .primary = 0x08, .fallback = 0 }, // DIK_BACK -> VK_BACK
        0x0F => .{ .primary = 0x09, .fallback = 0 }, // DIK_TAB -> VK_TAB
        0x10 => .{ .primary = 'Q', .fallback = 0 },
        0x11 => .{ .primary = 'W', .fallback = 0 },
        0x12 => .{ .primary = 'E', .fallback = 0 },
        0x13 => .{ .primary = 'R', .fallback = 0 },
        0x14 => .{ .primary = 'T', .fallback = 0 },
        0x15 => .{ .primary = 'Y', .fallback = 0 },
        0x16 => .{ .primary = 'U', .fallback = 0 },
        0x17 => .{ .primary = 'I', .fallback = 0 },
        0x18 => .{ .primary = 'O', .fallback = 0 },
        0x19 => .{ .primary = 'P', .fallback = 0 },
        0x1A => .{ .primary = 0xDB, .fallback = 0 }, // DIK_LBRACKET
        0x1B => .{ .primary = 0xDD, .fallback = 0 }, // DIK_RBRACKET
        0x1C => .{ .primary = 0x0D, .fallback = 0 }, // DIK_RETURN -> VK_RETURN
        0x1D => .{ .primary = 0xA2, .fallback = 0x11 }, // DIK_LCONTROL -> VK_LCONTROL / VK_CONTROL
        0x1E => .{ .primary = 'A', .fallback = 0 },
        0x1F => .{ .primary = 'S', .fallback = 0 },
        0x20 => .{ .primary = 'D', .fallback = 0 },
        0x21 => .{ .primary = 'F', .fallback = 0 },
        0x22 => .{ .primary = 'G', .fallback = 0 },
        0x23 => .{ .primary = 'H', .fallback = 0 },
        0x24 => .{ .primary = 'J', .fallback = 0 },
        0x25 => .{ .primary = 'K', .fallback = 0 },
        0x26 => .{ .primary = 'L', .fallback = 0 },
        0x27 => .{ .primary = 0xBA, .fallback = 0 }, // DIK_SEMICOLON
        0x28 => .{ .primary = 0xDE, .fallback = 0 }, // DIK_APOSTROPHE
        0x29 => .{ .primary = 0xC0, .fallback = 0 }, // DIK_GRAVE
        0x2A => .{ .primary = 0xA0, .fallback = 0x10 }, // DIK_LSHIFT -> VK_LSHIFT / VK_SHIFT
        0x2B => .{ .primary = 0xDC, .fallback = 0 }, // DIK_BACKSLASH
        0x2C => .{ .primary = 'Z', .fallback = 0 },
        0x2D => .{ .primary = 'X', .fallback = 0 },
        0x2E => .{ .primary = 'C', .fallback = 0 },
        0x2F => .{ .primary = 'V', .fallback = 0 },
        0x30 => .{ .primary = 'B', .fallback = 0 },
        0x31 => .{ .primary = 'N', .fallback = 0 },
        0x32 => .{ .primary = 'M', .fallback = 0 },
        0x33 => .{ .primary = 0xBC, .fallback = 0 }, // DIK_COMMA
        0x34 => .{ .primary = 0xBE, .fallback = 0 }, // DIK_PERIOD
        0x35 => .{ .primary = 0xBF, .fallback = 0 }, // DIK_SLASH
        0x36 => .{ .primary = 0xA1, .fallback = 0x10 }, // DIK_RSHIFT
        0x37 => .{ .primary = 0x6A, .fallback = 0 }, // DIK_MULTIPLY
        0x38 => .{ .primary = 0xA4, .fallback = 0x12 }, // DIK_LMENU
        0x39 => .{ .primary = 0x20, .fallback = 0 }, // DIK_SPACE -> VK_SPACE
        0x3A => .{ .primary = 0x14, .fallback = 0 }, // DIK_CAPITAL
        0x3B => .{ .primary = 0x70, .fallback = 0 }, // DIK_F1
        0x3C => .{ .primary = 0x71, .fallback = 0 }, // DIK_F2
        0x3D => .{ .primary = 0x72, .fallback = 0 }, // DIK_F3
        0x3E => .{ .primary = 0x73, .fallback = 0 }, // DIK_F4
        0x3F => .{ .primary = 0x74, .fallback = 0 }, // DIK_F5
        0x40 => .{ .primary = 0x75, .fallback = 0 }, // DIK_F6
        0x41 => .{ .primary = 0x76, .fallback = 0 }, // DIK_F7
        0x42 => .{ .primary = 0x77, .fallback = 0 }, // DIK_F8
        0x43 => .{ .primary = 0x78, .fallback = 0 }, // DIK_F9
        0x44 => .{ .primary = 0x79, .fallback = 0 }, // DIK_F10
        0x45 => .{ .primary = 0x90, .fallback = 0 }, // DIK_NUMLOCK
        0x46 => .{ .primary = 0x91, .fallback = 0 }, // DIK_SCROLL
        0x47 => .{ .primary = 0x67, .fallback = 0 }, // DIK_NUMPAD7
        0x48 => .{ .primary = 0x68, .fallback = 0 }, // DIK_NUMPAD8
        0x49 => .{ .primary = 0x69, .fallback = 0 }, // DIK_NUMPAD9
        0x4A => .{ .primary = 0x6D, .fallback = 0 }, // DIK_SUBTRACT
        0x4B => .{ .primary = 0x64, .fallback = 0 }, // DIK_NUMPAD4
        0x4C => .{ .primary = 0x65, .fallback = 0 }, // DIK_NUMPAD5
        0x4D => .{ .primary = 0x66, .fallback = 0 }, // DIK_NUMPAD6
        0x4E => .{ .primary = 0x6B, .fallback = 0 }, // DIK_ADD
        0x4F => .{ .primary = 0x61, .fallback = 0 }, // DIK_NUMPAD1
        0x50 => .{ .primary = 0x62, .fallback = 0 }, // DIK_NUMPAD2
        0x51 => .{ .primary = 0x63, .fallback = 0 }, // DIK_NUMPAD3
        0x52 => .{ .primary = 0x60, .fallback = 0 }, // DIK_NUMPAD0
        0x53 => .{ .primary = 0x6E, .fallback = 0 }, // DIK_DECIMAL
        0x57 => .{ .primary = 0x7A, .fallback = 0 }, // DIK_F11
        0x58 => .{ .primary = 0x7B, .fallback = 0 }, // DIK_F12
        0x9C => .{ .primary = 0x0D, .fallback = 0 }, // DIK_NUMPADENTER -> VK_RETURN
        0x9D => .{ .primary = 0xA3, .fallback = 0x11 }, // DIK_RCONTROL
        0xB5 => .{ .primary = 0x6F, .fallback = 0 }, // DIK_DIVIDE
        0xB8 => .{ .primary = 0xA5, .fallback = 0x12 }, // DIK_RMENU
        0xC7 => .{ .primary = 0x24, .fallback = 0 }, // DIK_HOME
        0xC8 => .{ .primary = 0x26, .fallback = 0 }, // DIK_UP
        0xC9 => .{ .primary = 0x21, .fallback = 0 }, // DIK_PRIOR
        0xCB => .{ .primary = 0x25, .fallback = 0 }, // DIK_LEFT
        0xCD => .{ .primary = 0x27, .fallback = 0 }, // DIK_RIGHT
        0xCF => .{ .primary = 0x23, .fallback = 0 }, // DIK_END
        0xD0 => .{ .primary = 0x28, .fallback = 0 }, // DIK_DOWN
        0xD1 => .{ .primary = 0x22, .fallback = 0 }, // DIK_NEXT
        0xD2 => .{ .primary = 0x2D, .fallback = 0 }, // DIK_INSERT
        0xD3 => .{ .primary = 0x2E, .fallback = 0 }, // DIK_DELETE
        else => .{ .primary = 0, .fallback = 0 },
    };
}

fn fillLiveKeyboardState(out: *[256]u8) void {
    var vk_state: [256]u8 = @splat(0);
    gui_thunks.copyKeyStateSnapshot(&vk_state);
    @memset(out, 0);
    for (0..256) |i| {
        const m = dikToVk(@intCast(i));
        if (m.primary != 0 and (vk_state[m.primary] & 0x80) != 0) {
            out[i] = 0x80;
        } else if (m.fallback != 0 and (vk_state[m.fallback] & 0x80) != 0) {
            out[i] = 0x80;
        }
    }
}

fn fillLiveGamepadState(out: *DiJoyState, range_min: i32, range_max: i32) void {
    out.* = .{};
    var xs: net_input_thunks.XInputState = .{};
    if (net_input_thunks.thunkXInputGetState(0, &xs) != 0) return;

    const gp = xs.Gamepad;
    const span: i64 = @as(i64, range_max) - @as(i64, range_min);
    const scaleAxis = struct {
        fn call(val: i16, rmin: i32, rspan: i64) i32 {
            const norm: i64 = @as(i64, val) + 32768;
            return @intCast(@as(i64, rmin) + @divTrunc(norm * rspan, 65535));
        }
    }.call;

    out.lX = scaleAxis(gp.sThumbLX, range_min, span);
    out.lY = scaleAxis(-@as(i16, @intCast(@max(@as(i32, gp.sThumbLY), -32767))), range_min, span);
    out.lRx = scaleAxis(gp.sThumbRX, range_min, span);
    out.lRy = scaleAxis(-@as(i16, @intCast(@max(@as(i32, gp.sThumbRY), -32767))), range_min, span);
    const trig_diff: i32 = @as(i32, gp.bLeftTrigger) - @as(i32, gp.bRightTrigger);
    out.lZ = @intCast(@as(i64, range_min) + @divTrunc(@as(i64, trig_diff + 255) * span, 510));

    // D-pad to POV hundredths of a degree.
    const up = (gp.wButtons & 0x0001) != 0;
    const dn = (gp.wButtons & 0x0002) != 0;
    const lt = (gp.wButtons & 0x0004) != 0;
    const rt = (gp.wButtons & 0x0008) != 0;
    out.rgdwPOV[0] = if (up and rt) 4500 else if (rt and dn) 13500 else if (dn and lt) 22500 else if (lt and up) 31500 else if (up) 0 else if (rt) 9000 else if (dn) 18000 else if (lt) 27000 else 0xFFFFFFFF;

    const btn_masks = [_]u16{
        0x1000, // A -> 0
        0x2000, // B -> 1
        0x4000, // X -> 2
        0x8000, // Y -> 3
        0x0100, // LB -> 4
        0x0200, // RB -> 5
        0x0020, // Back -> 6
        0x0010, // Start -> 7
        0x0040, // LThumb -> 8
        0x0080, // RThumb -> 9
    };
    for (btn_masks, 0..) |mask, idx| {
        if ((gp.wButtons & mask) != 0) out.rgbButtons[idx] = 0x80;
    }
}

fn copyStrA(dst: *[260]u8, src: []const u8) void {
    @memset(dst, 0);
    const n = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
}

fn copyStrW(dst: *[260]u16, src: []const u8) void {
    @memset(dst, 0);
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = src[i];
}

fn fillDeviceInstanceA(out: *DiDeviceInstanceA, kind: DeviceKind) void {
    const keep_size = if (out.dwSize != 0) out.dwSize else @sizeOf(DiDeviceInstanceA);
    out.* = .{};
    out.dwSize = keep_size;
    switch (kind) {
        .keyboard => {
            out.guidInstance = GUID_SysKeyboard;
            out.guidProduct = GUID_SysKeyboard;
            out.dwDevType = DI8DEVTYPE_KEYBOARD | (4 << 8); // DI8DEVTYPEKEYBOARD_PCENH
            copyStrA(&out.tszInstanceName, "Keyboard");
            copyStrA(&out.tszProductName, "Keyboard");
            out.wUsagePage = 1;
            out.wUsage = 6;
        },
        .mouse => {
            out.guidInstance = GUID_SysMouse;
            out.guidProduct = GUID_SysMouse;
            out.dwDevType = DI8DEVTYPE_MOUSE | (2 << 8); // DI8DEVTYPEMOUSE_TRADITIONAL
            copyStrA(&out.tszInstanceName, "Mouse");
            copyStrA(&out.tszProductName, "Mouse");
            out.wUsagePage = 1;
            out.wUsage = 2;
        },
        .gamepad => {
            out.guidInstance = GUID_Gamepad0;
            out.guidProduct = GUID_Gamepad0;
            out.dwDevType = DI8DEVTYPE_GAMEPAD | (2 << 8); // DI8DEVTYPEGAMEPAD_STANDARD
            copyStrA(&out.tszInstanceName, "Controller (XBOX 360 For Windows)");
            copyStrA(&out.tszProductName, "Controller (XBOX 360 For Windows)");
            out.wUsagePage = 1;
            out.wUsage = 5;
        },
    }
}

fn fillDeviceInstanceW(out: *DiDeviceInstanceW, kind: DeviceKind) void {
    const keep_size = if (out.dwSize != 0) out.dwSize else @sizeOf(DiDeviceInstanceW);
    out.* = .{};
    out.dwSize = keep_size;
    switch (kind) {
        .keyboard => {
            out.guidInstance = GUID_SysKeyboard;
            out.guidProduct = GUID_SysKeyboard;
            out.dwDevType = DI8DEVTYPE_KEYBOARD | (4 << 8);
            copyStrW(&out.tszInstanceName, "Keyboard");
            copyStrW(&out.tszProductName, "Keyboard");
            out.wUsagePage = 1;
            out.wUsage = 6;
        },
        .mouse => {
            out.guidInstance = GUID_SysMouse;
            out.guidProduct = GUID_SysMouse;
            out.dwDevType = DI8DEVTYPE_MOUSE | (2 << 8);
            copyStrW(&out.tszInstanceName, "Mouse");
            copyStrW(&out.tszProductName, "Mouse");
            out.wUsagePage = 1;
            out.wUsage = 2;
        },
        .gamepad => {
            out.guidInstance = GUID_Gamepad0;
            out.guidProduct = GUID_Gamepad0;
            out.dwDevType = DI8DEVTYPE_GAMEPAD | (2 << 8);
            copyStrW(&out.tszInstanceName, "Controller (XBOX 360 For Windows)");
            copyStrW(&out.tszProductName, "Controller (XBOX 360 For Windows)");
            out.wUsagePage = 1;
            out.wUsage = 5;
        },
    }
}

// ---- IDirectInputDevice8A/W Vtable ----

pub const IDirectInputDevice8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetCapabilities: *const fn (*anyopaque, ?*DiDevCaps) callconv(win64_cc) i32,
    EnumObjects: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win64_cc) i32,
    GetProperty: *const fn (*anyopaque, usize, ?*DiPropHeader) callconv(win64_cc) i32,
    SetProperty: *const fn (*anyopaque, usize, ?*const DiPropHeader) callconv(win64_cc) i32,
    Acquire: *const fn (*anyopaque) callconv(win64_cc) i32,
    Unacquire: *const fn (*anyopaque) callconv(win64_cc) i32,
    GetDeviceState: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win64_cc) i32,
    GetDeviceData: *const fn (*anyopaque, u32, ?*anyopaque, ?*u32, u32) callconv(win64_cc) i32,
    SetDataFormat: *const fn (*anyopaque, ?*const anyopaque) callconv(win64_cc) i32,
    SetEventNotification: *const fn (*anyopaque, usize) callconv(win64_cc) i32,
    SetCooperativeLevel: *const fn (*anyopaque, usize, u32) callconv(win64_cc) i32,
    GetObjectInfo: *const fn (*anyopaque, ?*anyopaque, u32, u32) callconv(win64_cc) i32,
    GetDeviceInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    RunControlPanel: *const fn (*anyopaque, usize, u32) callconv(win64_cc) i32,
    Initialize: *const fn (*anyopaque, usize, u32, ?*const Guid) callconv(win64_cc) i32,
    CreateEffect: *const fn (*anyopaque, ?*const Guid, ?*const anyopaque, ?*?*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    EnumEffects: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win64_cc) i32,
    GetEffectInfo: *const fn (*anyopaque, ?*anyopaque, ?*const Guid) callconv(win64_cc) i32,
    GetForceFeedbackState: *const fn (*anyopaque, ?*u32) callconv(win64_cc) i32,
    SendForceFeedbackCommand: *const fn (*anyopaque, u32) callconv(win64_cc) i32,
    EnumCreatedEffectObjects: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win64_cc) i32,
    Escape: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    Poll: *const fn (*anyopaque) callconv(win64_cc) i32,
    SendDeviceData: *const fn (*anyopaque, u32, ?*const anyopaque, ?*u32, u32) callconv(win64_cc) i32,
    EnumEffectsInFile: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win64_cc) i32,
    WriteEffectToFile: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque, u32) callconv(win64_cc) i32,
    BuildActionMap: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win64_cc) i32,
    SetActionMap: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, u32) callconv(win64_cc) i32,
    GetImageInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
};

fn devFromPtr(p: *anyopaque) *DiDeviceObj {
    return @ptrCast(@alignCast(p));
}

fn devQueryInterface(self_p: *anyopaque, riid_opt: ?*const Guid, ppv_opt: ?*?*anyopaque) callconv(win64_cc) i32 {
    const ppv = ppv_opt orelse return E_POINTER;
    const riid = riid_opt orelse {
        ppv.* = null;
        return E_NOINTERFACE;
    };
    if (riid.eql(IID_IUnknown) or riid.eql(IID_IDirectInputDevice8A) or riid.eql(IID_IDirectInputDevice8W)) {
        _ = devAddRef(self_p);
        ppv.* = self_p;
        return DI_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn devAddRef(self_p: *anyopaque) callconv(win64_cc) u32 {
    const dev = devFromPtr(self_p);
    return dev.ref_count.fetchAdd(1, .acq_rel) + 1;
}

fn updateExclusiveMouseConfinement() void {
    var any_acq = false;
    var any_excl = false;
    for (&g_devices) |*d| {
        if (d.in_use and d.kind == .mouse and d.acquired) {
            any_acq = true;
            if ((d.coop_flags & 0x1) != 0) any_excl = true;
        }
    }
    gui_thunks.setDirectInputMouseState(any_acq, any_excl);
}

fn devRelease(self_p: *anyopaque) callconv(win64_cc) u32 {
    const dev = devFromPtr(self_p);
    const prev = dev.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        lockDi();
        dev.acquired = false;
        dev.in_use = false;
        unlockDi();
        updateExclusiveMouseConfinement();
        return 0;
    }
    return prev - 1;
}

fn devGetCapabilities(self_p: *anyopaque, caps_opt: ?*DiDevCaps) callconv(win64_cc) i32 {
    const caps = caps_opt orelse return E_POINTER;
    const dev = devFromPtr(self_p);
    const keep_size = if (caps.dwSize != 0) caps.dwSize else @sizeOf(DiDevCaps);
    caps.* = .{ .dwSize = keep_size, .dwFlags = 0x00000001 }; // DIDC_ATTACHED
    switch (dev.kind) {
        .keyboard => {
            caps.dwDevType = DI8DEVTYPE_KEYBOARD | (4 << 8);
            caps.dwButtons = 128;
        },
        .mouse => {
            caps.dwDevType = DI8DEVTYPE_MOUSE | (2 << 8);
            caps.dwAxes = 3;
            caps.dwButtons = 8;
        },
        .gamepad => {
            caps.dwDevType = DI8DEVTYPE_GAMEPAD | (2 << 8);
            caps.dwAxes = 6;
            caps.dwButtons = 10;
            caps.dwPOVs = 1;
        },
    }
    return DI_OK;
}

const EnumObjCbA = *const fn (*const DiDeviceObjectInstanceA, ?*anyopaque) callconv(win64_cc) i32;
const EnumObjCbW = *const fn (*const DiDeviceObjectInstanceW, ?*anyopaque) callconv(win64_cc) i32;

const MouseObjDesc = struct {
    guid: Guid,
    ofs: u32,
    dtype: u32,
    name: []const u8,
};

const g_mouse_objs = [_]MouseObjDesc{
    .{ .guid = GUID_XAxis, .ofs = 0, .dtype = 0x00000001 | (0 << 8), .name = "X-axis" }, // DIDFT_RELAXIS
    .{ .guid = GUID_YAxis, .ofs = 4, .dtype = 0x00000001 | (1 << 8), .name = "Y-axis" },
    .{ .guid = GUID_ZAxis, .ofs = 8, .dtype = 0x00000001 | (2 << 8), .name = "Wheel" },
    .{ .guid = GUID_Button, .ofs = 12, .dtype = 0x00000004 | (3 << 8), .name = "Button 0" }, // DIDFT_PSHBUTTON
    .{ .guid = GUID_Button, .ofs = 13, .dtype = 0x00000004 | (4 << 8), .name = "Button 1" },
    .{ .guid = GUID_Button, .ofs = 14, .dtype = 0x00000004 | (5 << 8), .name = "Button 2" },
    .{ .guid = GUID_Button, .ofs = 15, .dtype = 0x00000004 | (6 << 8), .name = "Button 3" },
    .{ .guid = GUID_Button, .ofs = 16, .dtype = 0x00000004 | (7 << 8), .name = "Button 4" },
};

fn devEnumObjects(self_p: *anyopaque, cb_opt: ?*const anyopaque, pv_ref: ?*anyopaque, dw_flags: u32) callconv(win64_cc) i32 {
    const cb_p = cb_opt orelse return DIERR_INVALIDPARAM;
    const dev = devFromPtr(self_p);
    gui_thunks.inputTrace("vodka-di8: EnumObjects kind={s} flags=0x{x}\n", .{ @tagName(dev.kind), dw_flags });
    if (dev.kind == .mouse) {
        const mask: u32 = if (dw_flags == 0) 0xFF else (dw_flags & 0xFF);
        for (g_mouse_objs) |mo| {
            if ((mo.dtype & mask) == 0) continue;
            if (dev.is_unicode) {
                var inst = DiDeviceObjectInstanceW{
                    .guidType = mo.guid,
                    .dwOfs = mo.ofs,
                    .dwType = mo.dtype,
                };
                copyStrW(&inst.tszName, mo.name);
                const cb: EnumObjCbW = @ptrCast(@alignCast(cb_p));
                if (cb(&inst, pv_ref) == 0) break;
            } else {
                var inst = DiDeviceObjectInstanceA{
                    .guidType = mo.guid,
                    .dwOfs = mo.ofs,
                    .dwType = mo.dtype,
                };
                copyStrA(&inst.tszName, mo.name);
                const cb: EnumObjCbA = @ptrCast(@alignCast(cb_p));
                if (cb(&inst, pv_ref) == 0) break;
            }
        }
    }
    return DI_OK;
}

fn devGetProperty(self_p: *anyopaque, rguid_prop: usize, diph_opt: ?*DiPropHeader) callconv(win64_cc) i32 {
    const diph = diph_opt orelse return DIERR_INVALIDPARAM;
    const dev = devFromPtr(self_p);
    switch (rguid_prop) {
        1 => { // DIPROP_BUFFERSIZE
            if (diph.dwSize >= @sizeOf(DiPropDword)) {
                const pd: *DiPropDword = @ptrCast(@alignCast(diph));
                pd.dwData = dev.buffer_size;
            }
            return DI_OK;
        },
        2 => { // DIPROP_AXISMODE
            if (diph.dwSize >= @sizeOf(DiPropDword)) {
                const pd: *DiPropDword = @ptrCast(@alignCast(diph));
                pd.dwData = dev.axis_mode;
            }
            return DI_OK;
        },
        4 => { // DIPROP_RANGE
            if (diph.dwSize >= @sizeOf(DiPropRange)) {
                const pr: *DiPropRange = @ptrCast(@alignCast(diph));
                pr.lMin = dev.range_min;
                pr.lMax = dev.range_max;
            }
            return DI_OK;
        },
        5, 6 => { // DIPROP_DEADZONE / DIPROP_SATURATION
            if (diph.dwSize >= @sizeOf(DiPropDword)) {
                const pd: *DiPropDword = @ptrCast(@alignCast(diph));
                pd.dwData = if (rguid_prop == 5) 0 else 10000;
            }
            return DI_OK;
        },
        24 => { // DIPROP_VIDPID
            if (diph.dwSize >= @sizeOf(DiPropDword)) {
                const pd: *DiPropDword = @ptrCast(@alignCast(diph));
                pd.dwData = 0x028E045E; // Xbox 360 Controller VID/PID
            }
            return DI_OK;
        },
        else => return DI_OK,
    }
}

fn devSetProperty(self_p: *anyopaque, rguid_prop: usize, diph_opt: ?*const DiPropHeader) callconv(win64_cc) i32 {
    const diph = diph_opt orelse return DIERR_INVALIDPARAM;
    const dev = devFromPtr(self_p);
    if (dev.kind == .mouse) {
        const val: u32 = if (diph.dwSize >= @sizeOf(DiPropDword)) @as(*const DiPropDword, @ptrCast(@alignCast(diph))).dwData else 0;
        gui_thunks.inputTrace("vodka-di8: mouse SetProperty prop={d} val={d} obj={d} how={d}\n", .{ rguid_prop, val, diph.dwObj, diph.dwHow });
    }
    switch (rguid_prop) {
        1 => { // DIPROP_BUFFERSIZE
            if (diph.dwSize >= @sizeOf(DiPropDword)) {
                const pd: *const DiPropDword = @ptrCast(@alignCast(diph));
                dev.buffer_size = pd.dwData;
            }
            return DI_OK;
        },
        2 => { // DIPROP_AXISMODE
            if (diph.dwSize >= @sizeOf(DiPropDword)) {
                const pd: *const DiPropDword = @ptrCast(@alignCast(diph));
                dev.axis_mode = pd.dwData;
            }
            return DI_OK;
        },
        4 => { // DIPROP_RANGE
            if (diph.dwSize >= @sizeOf(DiPropRange)) {
                const pr: *const DiPropRange = @ptrCast(@alignCast(diph));
                if (pr.lMax > pr.lMin) {
                    dev.range_min = pr.lMin;
                    dev.range_max = pr.lMax;
                }
            }
            return DI_OK;
        },
        else => return DI_OK,
    }
}

fn devAcquire(self_p: *anyopaque) callconv(win64_cc) i32 {
    const dev = devFromPtr(self_p);
    if (!dev.acquired) {
        const snap = gui_thunks.readDirectInputMouseSnapshot();
        dev.last_state_x = snap.total_x;
        dev.last_state_y = snap.total_y;
        dev.last_state_z = snap.total_z;
        dev.last_data_x = snap.total_x;
        dev.last_data_y = snap.total_y;
        dev.last_data_z = snap.total_z;
    }
    dev.acquired = true;
    updateExclusiveMouseConfinement();
    return DI_OK;
}

fn devUnacquire(self_p: *anyopaque) callconv(win64_cc) i32 {
    const dev = devFromPtr(self_p);
    dev.acquired = false;
    updateExclusiveMouseConfinement();
    return DI_OK;
}

var g_mouse_state_trace: u32 = 0;
var g_mouse_nonzero_trace: u32 = 0;
var g_mouse_data_trace: u32 = 0;

fn devGetDeviceState(self_p: *anyopaque, cb_data: u32, lpv_data_opt: ?*anyopaque) callconv(win64_cc) i32 {
    const lpv_data = lpv_data_opt orelse return DIERR_INVALIDPARAM;
    if (!builtin.is_test) gui_thunks.pumpWaylandEvents();
    const dev = devFromPtr(self_p);
    if (dev.kind == .mouse and g_mouse_state_trace < 5) {
        g_mouse_state_trace += 1;
        gui_thunks.inputTrace("vodka-di8: mouse GetDeviceState cb={d} axis_mode={d} acquired={}\n", .{ cb_data, dev.axis_mode, dev.acquired });
    }
    const out: [*]u8 = @ptrCast(lpv_data);
    @memset(out[0..cb_data], 0);
    switch (dev.kind) {
        .keyboard => {
            var kb: [256]u8 = undefined;
            fillLiveKeyboardState(&kb);
            const n = @min(@as(usize, cb_data), kb.len);
            @memcpy(out[0..n], kb[0..n]);
        },
        .mouse => {
            const snap = gui_thunks.readDirectInputMouseSnapshot();
            const dx: i32 = @truncate(snap.total_x -% dev.last_state_x);
            const dy: i32 = @truncate(snap.total_y -% dev.last_state_y);
            const dz: i32 = @truncate(snap.total_z -% dev.last_state_z);
            dev.last_state_x = snap.total_x;
            dev.last_state_y = snap.total_y;
            dev.last_state_z = snap.total_z;
            if ((dx != 0 or dy != 0 or dz != 0 or snap.buttons[0] != 0 or snap.buttons[1] != 0) and g_mouse_nonzero_trace < 20) {
                g_mouse_nonzero_trace += 1;
                gui_thunks.inputTrace("vodka-di8: mouse state self={*} dx={d} dy={d} dz={d} b0=0x{x} b1=0x{x}\n", .{ self_p, dx, dy, dz, snap.buttons[0], snap.buttons[1] });
            }
            var ms = DiMouseState2{
                .lX = if (dev.axis_mode == DIPROPAXISMODE_ABS) snap.abs_x else dx,
                .lY = if (dev.axis_mode == DIPROPAXISMODE_ABS) snap.abs_y else dy,
                .lZ = dz,
                .rgbButtons = snap.buttons,
            };
            const src = std.mem.asBytes(&ms);
            const n = @min(@as(usize, cb_data), src.len);
            @memcpy(out[0..n], src[0..n]);
        },
        .gamepad => {
            var js: DiJoyState = .{};
            fillLiveGamepadState(&js, dev.range_min, dev.range_max);
            const src = std.mem.asBytes(&js);
            const n = @min(@as(usize, cb_data), src.len);
            @memcpy(out[0..n], src[0..n]);
        },
    }
    return DI_OK;
}

fn pollTransitionsIntoRing(dev: *DiDeviceObj) void {
    switch (dev.kind) {
        .keyboard => {
            var cur: [256]u8 = undefined;
            fillLiveKeyboardState(&cur);
            for (0..256) |i| {
                if (cur[i] != dev.prev_kb[i]) {
                    dev.prev_kb[i] = cur[i];
                    dev.pushEvent(@intCast(i), cur[i]);
                }
            }
        },
        .mouse => {
            const snap = gui_thunks.readDirectInputMouseSnapshot();
            const dx: i32 = @truncate(snap.total_x -% dev.last_data_x);
            const dy: i32 = @truncate(snap.total_y -% dev.last_data_y);
            const dz: i32 = @truncate(snap.total_z -% dev.last_data_z);
            dev.last_data_x = snap.total_x;
            dev.last_data_y = snap.total_y;
            dev.last_data_z = snap.total_z;
            if (dx != 0) dev.pushEvent(0, @bitCast(dx)); // DIMOFS_X
            if (dy != 0) dev.pushEvent(4, @bitCast(dy)); // DIMOFS_Y
            if (dz != 0) dev.pushEvent(8, @bitCast(dz)); // DIMOFS_Z
            for (0..8) |b| {
                if (snap.buttons[b] != dev.prev_mouse_btns[b]) {
                    dev.prev_mouse_btns[b] = snap.buttons[b];
                    dev.pushEvent(@intCast(12 + b), snap.buttons[b]); // DIMOFS_BUTTON0..7
                }
            }
        },
        .gamepad => {},
    }
}

fn devGetDeviceData(
    self_p: *anyopaque,
    cb_object_data: u32,
    rgdod_opt: ?*anyopaque,
    pdw_inout_opt: ?*u32,
    dw_flags: u32,
) callconv(win64_cc) i32 {
    const pdw_inout = pdw_inout_opt orelse return DIERR_INVALIDPARAM;
    if (cb_object_data != 16 and cb_object_data != @sizeOf(DiDeviceObjectData)) {
        pdw_inout.* = 0;
        return DIERR_INVALIDPARAM;
    }
    if (!builtin.is_test) gui_thunks.pumpWaylandEvents();
    const dev = devFromPtr(self_p);
    if (dev.kind == .mouse and g_mouse_data_trace < 5) {
        g_mouse_data_trace += 1;
        gui_thunks.inputTrace("vodka-di8: mouse GetDeviceData cb={d} inout={d} flags=0x{x} buf={d}\n", .{ cb_object_data, pdw_inout.*, dw_flags, dev.buffer_size });
    }
    pollTransitionsIntoRing(dev);

    const peek = (dw_flags & DIGDD_PEEK) != 0;
    const avail = dev.bufferedCount();
    const want: usize = if (pdw_inout.* == 0xFFFFFFFF) avail else @min(@as(usize, pdw_inout.*), avail);

    if (rgdod_opt) |buf_p| {
        const out_bytes: [*]u8 = @ptrCast(buf_p);
        var idx = dev.ring_head;
        for (0..want) |i| {
            const ev = dev.ring[idx];
            const dst = out_bytes + i * cb_object_data;
            const src = std.mem.asBytes(&ev);
            @memcpy(dst[0..cb_object_data], src[0..cb_object_data]);
            idx = (idx + 1) % EVENT_RING_CAP;
        }
    }
    if (!peek) {
        dev.ring_head = (dev.ring_head + want) % EVENT_RING_CAP;
    }
    pdw_inout.* = @intCast(want);
    return DI_OK;
}

const DiDataFormatHdr = extern struct {
    dwSize: u32,
    dwObjSize: u32,
    dwFlags: u32,
    dwDataSize: u32,
    dwNumObjs: u32,
};

fn devSetDataFormat(self_p: *anyopaque, lpdf_opt: ?*const anyopaque) callconv(win64_cc) i32 {
    const dev = devFromPtr(self_p);
    if (dev.kind == .mouse) {
        if (lpdf_opt) |p| {
            const df: *const DiDataFormatHdr = @ptrCast(@alignCast(p));
            gui_thunks.inputTrace("vodka-di8: mouse SetDataFormat flags=0x{x} data_size={d} num_objs={d}\n", .{ df.dwFlags, df.dwDataSize, df.dwNumObjs });
        }
    }
    return DI_OK;
}

fn devSetEventNotification(self_p: *anyopaque, h_event: usize) callconv(win64_cc) i32 {
    const dev = devFromPtr(self_p);
    dev.event_handle = h_event;
    return DI_OK;
}

fn devSetCooperativeLevel(self_p: *anyopaque, hwnd: usize, flags: u32) callconv(win64_cc) i32 {
    const dev = devFromPtr(self_p);
    dev.coop_flags = flags;
    gui_thunks.inputTrace("vodka-di8: SetCooperativeLevel kind={s} hwnd=0x{x} flags=0x{x}\n", .{ @tagName(dev.kind), hwnd, flags });
    updateExclusiveMouseConfinement();
    return DI_OK;
}

fn devGetObjectInfo(self_p: *anyopaque, pdidoi_opt: ?*anyopaque, dw_obj: u32, dw_how: u32) callconv(win64_cc) i32 {
    const pdidoi = pdidoi_opt orelse return DIERR_INVALIDPARAM;
    const dev = devFromPtr(self_p);
    if (dev.kind == .mouse) {
        for (g_mouse_objs) |mo| {
            const match = (dw_how == 1 and mo.ofs == dw_obj) or (dw_how == 2 and mo.dtype == dw_obj);
            if (!match) continue;
            if (dev.is_unicode) {
                const dst: *DiDeviceObjectInstanceW = @ptrCast(@alignCast(pdidoi));
                const keep_sz = if (dst.dwSize != 0) dst.dwSize else @sizeOf(DiDeviceObjectInstanceW);
                dst.* = .{ .dwSize = keep_sz, .guidType = mo.guid, .dwOfs = mo.ofs, .dwType = mo.dtype };
                copyStrW(&dst.tszName, mo.name);
            } else {
                const dst: *DiDeviceObjectInstanceA = @ptrCast(@alignCast(pdidoi));
                const keep_sz = if (dst.dwSize != 0) dst.dwSize else @sizeOf(DiDeviceObjectInstanceA);
                dst.* = .{ .dwSize = keep_sz, .guidType = mo.guid, .dwOfs = mo.ofs, .dwType = mo.dtype };
                copyStrA(&dst.tszName, mo.name);
            }
            return DI_OK;
        }
    }
    return DI_OK;
}

fn devGetDeviceInfo(self_p: *anyopaque, pdidi_opt: ?*anyopaque) callconv(win64_cc) i32 {
    const pdidi = pdidi_opt orelse return DIERR_INVALIDPARAM;
    const dev = devFromPtr(self_p);
    if (dev.is_unicode) {
        const dst: *DiDeviceInstanceW = @ptrCast(@alignCast(pdidi));
        fillDeviceInstanceW(dst, dev.kind);
    } else {
        const dst: *DiDeviceInstanceA = @ptrCast(@alignCast(pdidi));
        fillDeviceInstanceA(dst, dev.kind);
    }
    return DI_OK;
}

fn devRunControlPanel(_: *anyopaque, _: usize, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devInitialize(_: *anyopaque, _: usize, _: u32, _: ?*const Guid) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devCreateEffect(_: *anyopaque, _: ?*const Guid, _: ?*const anyopaque, pp_eff_opt: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (pp_eff_opt) |p| p.* = null;
    return DIERR_UNSUPPORTED;
}

fn devEnumEffects(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devGetEffectInfo(_: *anyopaque, _: ?*anyopaque, _: ?*const Guid) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devGetForceFeedbackState(_: *anyopaque, state_opt: ?*u32) callconv(win64_cc) i32 {
    if (state_opt) |s| s.* = 0;
    return DI_OK;
}

fn devSendForceFeedbackCommand(_: *anyopaque, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devEscape(_: *anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devPoll(self_p: *anyopaque) callconv(win64_cc) i32 {
    const dev = devFromPtr(self_p);
    if (dev.buffer_size > 0) pollTransitionsIntoRing(dev);
    return DI_OK;
}

fn devSendDeviceData(_: *anyopaque, _: u32, _: ?*const anyopaque, pdw_inout_opt: ?*u32, _: u32) callconv(win64_cc) i32 {
    if (pdw_inout_opt) |p| p.* = 0;
    return DI_OK;
}

fn devEnumEffectsInFile(_: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devWriteEffectToFile(_: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devBuildActionMap(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devSetActionMap(_: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn devGetImageInfo(_: *anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return DIERR_UNSUPPORTED;
}

const g_device8_vtbl = IDirectInputDevice8Vtbl{
    .QueryInterface = devQueryInterface,
    .AddRef = devAddRef,
    .Release = devRelease,
    .GetCapabilities = devGetCapabilities,
    .EnumObjects = devEnumObjects,
    .GetProperty = devGetProperty,
    .SetProperty = devSetProperty,
    .Acquire = devAcquire,
    .Unacquire = devUnacquire,
    .GetDeviceState = devGetDeviceState,
    .GetDeviceData = devGetDeviceData,
    .SetDataFormat = devSetDataFormat,
    .SetEventNotification = devSetEventNotification,
    .SetCooperativeLevel = devSetCooperativeLevel,
    .GetObjectInfo = devGetObjectInfo,
    .GetDeviceInfo = devGetDeviceInfo,
    .RunControlPanel = devRunControlPanel,
    .Initialize = devInitialize,
    .CreateEffect = devCreateEffect,
    .EnumEffects = devEnumEffects,
    .GetEffectInfo = devGetEffectInfo,
    .GetForceFeedbackState = devGetForceFeedbackState,
    .SendForceFeedbackCommand = devSendForceFeedbackCommand,
    .EnumCreatedEffectObjects = devEnumEffects,
    .Escape = devEscape,
    .Poll = devPoll,
    .SendDeviceData = devSendDeviceData,
    .EnumEffectsInFile = devEnumEffectsInFile,
    .WriteEffectToFile = devWriteEffectToFile,
    .BuildActionMap = devBuildActionMap,
    .SetActionMap = devSetActionMap,
    .GetImageInfo = devGetImageInfo,
};

// ---- IDirectInput8A/W Vtable ----

pub const IDirectInput8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    CreateDevice: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque, ?*anyopaque) callconv(win64_cc) i32,
    EnumDevices: *const fn (*anyopaque, u32, ?*const anyopaque, ?*anyopaque, u32) callconv(win64_cc) i32,
    GetDeviceStatus: *const fn (*anyopaque, ?*const Guid) callconv(win64_cc) i32,
    RunControlPanel: *const fn (*anyopaque, usize, u32) callconv(win64_cc) i32,
    Initialize: *const fn (*anyopaque, usize, u32) callconv(win64_cc) i32,
    FindDevice: *const fn (*anyopaque, ?*const Guid, ?*const anyopaque, ?*Guid) callconv(win64_cc) i32,
    EnumDevicesBySemantics: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win64_cc) i32,
    ConfigureDevices: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32, ?*anyopaque) callconv(win64_cc) i32,
};

fn rootFromPtr(p: *anyopaque) *DiRootObj {
    return @ptrCast(@alignCast(p));
}

fn diQueryInterface(self_p: *anyopaque, riid_opt: ?*const Guid, ppv_opt: ?*?*anyopaque) callconv(win64_cc) i32 {
    const ppv = ppv_opt orelse return E_POINTER;
    const riid = riid_opt orelse {
        ppv.* = null;
        return E_NOINTERFACE;
    };
    if (riid.eql(IID_IUnknown) or riid.eql(IID_IDirectInput8A) or riid.eql(IID_IDirectInput8W)) {
        _ = diAddRef(self_p);
        ppv.* = self_p;
        return DI_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn diAddRef(self_p: *anyopaque) callconv(win64_cc) u32 {
    const root = rootFromPtr(self_p);
    return root.ref_count.fetchAdd(1, .acq_rel) + 1;
}

fn diRelease(self_p: *anyopaque) callconv(win64_cc) u32 {
    const root = rootFromPtr(self_p);
    const prev = root.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        lockDi();
        root.in_use = false;
        unlockDi();
        return 0;
    }
    return prev - 1;
}

fn diCreateDevice(self_p: *anyopaque, rguid_opt: ?*const Guid, pp_dev_opt: ?*?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    const pp_dev = pp_dev_opt orelse return E_POINTER;
    const root = rootFromPtr(self_p);
    const kind: DeviceKind = if (rguid_opt) |g| blk: {
        if (g.eql(GUID_SysKeyboard)) break :blk .keyboard;
        if (g.eql(GUID_SysMouse)) break :blk .mouse;
        if (g.eql(GUID_Gamepad0)) break :blk .gamepad;
        break :blk .gamepad;
    } else .keyboard;

    lockDi();
    defer unlockDi();
    const snap = gui_thunks.readDirectInputMouseSnapshot();
    for (&g_devices) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .is_unicode = root.is_unicode,
                .kind = kind,
                .last_state_x = snap.total_x,
                .last_state_y = snap.total_y,
                .last_state_z = snap.total_z,
                .last_data_x = snap.total_x,
                .last_data_y = snap.total_y,
                .last_data_z = snap.total_z,
                .in_use = true,
            };
            gui_thunks.inputTrace("vodka-di8: CreateDevice kind={s} unicode={}\n", .{ @tagName(kind), root.is_unicode });
            pp_dev.* = slot;
            return DI_OK;
        }
    }
    pp_dev.* = null;
    return E_OUTOFMEMORY;
}

const EnumCbA = *const fn (*const DiDeviceInstanceA, ?*anyopaque) callconv(win64_cc) i32;
const EnumCbW = *const fn (*const DiDeviceInstanceW, ?*anyopaque) callconv(win64_cc) i32;

fn hasLiveGamepad() bool {
    var xs: net_input_thunks.XInputState = .{};
    return net_input_thunks.thunkXInputGetState(0, &xs) == 0;
}

fn diEnumDevices(self_p: *anyopaque, dev_type: u32, cb_opt: ?*const anyopaque, pv_ref: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    const cb_p = cb_opt orelse return DIERR_INVALIDPARAM;
    const root = rootFromPtr(self_p);
    const base_type = dev_type & 0xFF;

    const want_kbd = base_type == DI8DEVCLASS_ALL or base_type == DI8DEVCLASS_KEYBOARD or base_type == DI8DEVTYPE_KEYBOARD;
    const want_mouse = base_type == DI8DEVCLASS_ALL or base_type == DI8DEVCLASS_POINTER or base_type == DI8DEVTYPE_MOUSE;
    const want_pad = (base_type == DI8DEVCLASS_ALL or base_type == DI8DEVCLASS_GAMECTRL or base_type == DI8DEVTYPE_GAMEPAD) and hasLiveGamepad();

    const kinds = [_]struct { want: bool, kind: DeviceKind }{
        .{ .want = want_kbd, .kind = .keyboard },
        .{ .want = want_mouse, .kind = .mouse },
        .{ .want = want_pad, .kind = .gamepad },
    };

    for (kinds) |item| {
        if (!item.want) continue;
        if (root.is_unicode) {
            var inst = DiDeviceInstanceW{};
            fillDeviceInstanceW(&inst, item.kind);
            const cb: EnumCbW = @ptrCast(@alignCast(cb_p));
            if (cb(&inst, pv_ref) == 0) break;
        } else {
            var inst = DiDeviceInstanceA{};
            fillDeviceInstanceA(&inst, item.kind);
            const cb: EnumCbA = @ptrCast(@alignCast(cb_p));
            if (cb(&inst, pv_ref) == 0) break;
        }
    }
    return DI_OK;
}

fn diGetDeviceStatus(_: *anyopaque, rguid_opt: ?*const Guid) callconv(win64_cc) i32 {
    const g = rguid_opt orelse return DIERR_INVALIDPARAM;
    if (g.eql(GUID_SysKeyboard) or g.eql(GUID_SysMouse)) return DI_OK;
    if (g.eql(GUID_Gamepad0) and hasLiveGamepad()) return DI_OK;
    return DIERR_DEVICENOTREG;
}

fn diRunControlPanel(_: *anyopaque, _: usize, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn diInitialize(_: *anyopaque, _: usize, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn diFindDevice(_: *anyopaque, _: ?*const Guid, _: ?*const anyopaque, _: ?*Guid) callconv(win64_cc) i32 {
    return DIERR_DEVICENOTREG;
}

fn diEnumDevicesBySemantics(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return DI_OK;
}

fn diConfigureDevices(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return DI_OK;
}

const g_di8_vtbl = IDirectInput8Vtbl{
    .QueryInterface = diQueryInterface,
    .AddRef = diAddRef,
    .Release = diRelease,
    .CreateDevice = diCreateDevice,
    .EnumDevices = diEnumDevices,
    .GetDeviceStatus = diGetDeviceStatus,
    .RunControlPanel = diRunControlPanel,
    .Initialize = diInitialize,
    .FindDevice = diFindDevice,
    .EnumDevicesBySemantics = diEnumDevicesBySemantics,
    .ConfigureDevices = diConfigureDevices,
};

pub fn thunkDirectInput8Create(
    _: usize,
    _: u32,
    riid_opt: ?*const Guid,
    pp_out_opt: ?*?*anyopaque,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    const pp_out = pp_out_opt orelse return DIERR_INVALIDPARAM;
    const is_unicode = if (riid_opt) |g| g.eql(IID_IDirectInput8W) else false;
    lockDi();
    defer unlockDi();
    for (&g_roots) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .is_unicode = is_unicode,
                .in_use = true,
            };
            pp_out.* = slot;
            return DI_OK;
        }
    }
    pp_out.* = null;
    return E_OUTOFMEMORY;
}

pub fn resolveDirectInputThunk(func_name: []const u8) ?usize {
    if (std.mem.eql(u8, func_name, "DirectInput8Create")) {
        return @intFromPtr(&thunkDirectInput8Create);
    }
    return null;
}
