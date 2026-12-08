// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Pure-Zig Linux evdev scancode -> Win32 Virtual-Key (VK_*) -> UTF-16
// character translator. Full US QWERTY layout with Shift/Ctrl/Alt/CapsLock/NumLock
// modifier tracking, dead-key accent composition, and repeat-rate state.

const std = @import("std");
const xkb_h = @import("xkb_core_h");

// Extended Win32 Virtual-Key codes (full US QWERTY + numpad + OEM + modifiers)
pub const VK_BACK: u16 = 0x08;
pub const VK_TAB: u16 = 0x09;
pub const VK_RETURN: u16 = 0x0D;
pub const VK_SHIFT: u16 = 0x10;
pub const VK_CONTROL: u16 = 0x11;
pub const VK_MENU: u16 = 0x12;
pub const VK_PAUSE: u16 = 0x13;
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
pub const VK_SNAPSHOT: u16 = 0x2C;
pub const VK_INSERT: u16 = 0x2D;
pub const VK_DELETE: u16 = 0x2E;
pub const VK_LWIN: u16 = 0x5B;
pub const VK_RWIN: u16 = 0x5C;
pub const VK_APPS: u16 = 0x5D;
pub const VK_NUMPAD0: u16 = 0x60;
pub const VK_NUMPAD1: u16 = 0x61;
pub const VK_NUMPAD2: u16 = 0x62;
pub const VK_NUMPAD3: u16 = 0x63;
pub const VK_NUMPAD4: u16 = 0x64;
pub const VK_NUMPAD5: u16 = 0x65;
pub const VK_NUMPAD6: u16 = 0x66;
pub const VK_NUMPAD7: u16 = 0x67;
pub const VK_NUMPAD8: u16 = 0x68;
pub const VK_NUMPAD9: u16 = 0x69;
pub const VK_MULTIPLY: u16 = 0x6A;
pub const VK_ADD: u16 = 0x6B;
pub const VK_SUBTRACT: u16 = 0x6D;
pub const VK_DECIMAL: u16 = 0x6E;
pub const VK_DIVIDE: u16 = 0x6F;
pub const VK_NUMLOCK: u16 = 0x90;
pub const VK_SCROLL: u16 = 0x91;
pub const VK_LSHIFT: u16 = 0xA0;
pub const VK_RSHIFT: u16 = 0xA1;
pub const VK_LCONTROL: u16 = 0xA2;
pub const VK_RCONTROL: u16 = 0xA3;
pub const VK_LMENU: u16 = 0xA4;
pub const VK_RMENU: u16 = 0xA5;
pub const VK_OEM_1: u16 = 0xBA; // ;:
pub const VK_OEM_PLUS: u16 = 0xBB; // =+
pub const VK_OEM_COMMA: u16 = 0xBC; // ,<
pub const VK_OEM_MINUS: u16 = 0xBD; // -_
pub const VK_OEM_PERIOD: u16 = 0xBE; // .>
pub const VK_OEM_2: u16 = 0xBF; // /?
pub const VK_OEM_3: u16 = 0xC0; // `~
pub const VK_OEM_4: u16 = 0xDB; // [{
pub const VK_OEM_5: u16 = 0xDC; // \|
pub const VK_OEM_6: u16 = 0xDD; // ]}
pub const VK_OEM_7: u16 = 0xDE; // '"

pub const Modifiers = packed struct(u16) {
    lshift: bool = false,
    rshift: bool = false,
    lctrl: bool = false,
    rctrl: bool = false,
    lalt: bool = false,
    ralt: bool = false,
    caps_lock: bool = false,
    num_lock: bool = false,
    scroll_lock: bool = false,
    _pad: u7 = 0,

    pub fn shift(self: Modifiers) bool {
        return self.lshift or self.rshift;
    }

    pub fn ctrl(self: Modifiers) bool {
        return self.lctrl or self.rctrl;
    }

    pub fn alt(self: Modifiers) bool {
        return self.lalt or self.ralt;
    }
};

pub const DeadKey = enum(u8) {
    none = 0,
    acute = 1, // '
    grave = 2, // `
    circumflex = 3, // ^
    diaeresis = 4, // "
    tilde = 5, // ~

    pub fn spacingChar(self: DeadKey) u16 {
        return xkb_h.xkb_core_h__xkb_dead_key_spacing_char(@intFromEnum(self));
    }

    pub fn combine(self: DeadKey, base: u16) ?u16 {
        const res = xkb_h.xkb_core_h__xkb_dead_key_combine(@intFromEnum(self), base);
        return if (res == 0) null else res;
    }
};

pub const KeyTranslation = struct {
    vkey: u16 = 0,
    scancode: u16 = 0,
    extended: bool = false,
    chars: [2]u16 = .{ 0, 0 },
    char_len: u8 = 0,
    is_dead: bool = false,
};

pub const RepeatState = struct {
    rate_hz: u32 = 25,
    delay_ms: u32 = 600,
    active_evdev: u32 = 0,
    pressed_time_ms: u64 = 0,
    next_repeat_ms: u64 = 0,

    pub fn intervalMs(self: RepeatState) u64 {
        return xkb_h.xkb_core_h__xkb_repeat_interval_ms(self.rate_hz);
    }

    pub fn onKeyDown(self: *RepeatState, evdev: u32, now_ms: u64) void {
        self.active_evdev = evdev;
        self.pressed_time_ms = now_ms;
        self.next_repeat_ms = if (self.rate_hz > 0) now_ms + self.delay_ms else 0;
    }

    pub fn onKeyUp(self: *RepeatState, evdev: u32) void {
        if (self.active_evdev == evdev) {
            self.active_evdev = 0;
            self.next_repeat_ms = 0;
        }
    }

    pub fn pollRepeat(self: *RepeatState, now_ms: u64) ?u32 {
        if (self.active_evdev == 0 or self.rate_hz == 0 or self.next_repeat_ms == 0) return null;
        if (now_ms >= self.next_repeat_ms) {
            self.next_repeat_ms = now_ms + self.intervalMs();
            return self.active_evdev;
        }
        return null;
    }
};

/// Map a Linux evdev keycode to Win32 Virtual-Key code (full US QWERTY + numpad + nav + OEM).
pub fn evdevToVirtualKey(evdev: u32, num_lock: bool) struct { vkey: u16, extended: bool } {
    const r = xkb_h.xkb_core_h__xkb_evdev_to_vkey(evdev, num_lock);
    return .{ .vkey = r.vkey, .extended = r.extended };
}

pub const KeyboardTranslator = struct {
    mods: Modifiers = .{},
    dead_key: DeadKey = .none,
    repeat: RepeatState = .{},
    key_down: [256]bool = @splat(false),

    pub fn setRepeatInfo(self: *KeyboardTranslator, rate_hz: u32, delay_ms: u32) void {
        self.repeat.rate_hz = rate_hz;
        self.repeat.delay_ms = delay_ms;
    }

    pub fn triggerDeadKey(self: *KeyboardTranslator, dk: DeadKey) void {
        self.dead_key = dk;
    }

    fn baseCharForVk(vk: u16, mods: Modifiers) ?u16 {
        const ch = xkb_h.xkb_core_h__xkb_base_char_for_vk(vk, mods.shift(), mods.ctrl(), mods.alt(), mods.caps_lock);
        return if (ch == 0) null else ch;
    }

    pub fn processKey(self: *KeyboardTranslator, evdev: u32, pressed: bool, now_ms: u64) KeyTranslation {
        // Update modifier and toggle key states
        switch (evdev) {
            42 => self.mods.lshift = pressed,
            54 => self.mods.rshift = pressed,
            29 => self.mods.lctrl = pressed,
            97 => self.mods.rctrl = pressed,
            56 => self.mods.lalt = pressed,
            100 => self.mods.ralt = pressed,
            58 => if (pressed) {
                self.mods.caps_lock = !self.mods.caps_lock;
            },
            69 => if (pressed) {
                self.mods.num_lock = !self.mods.num_lock;
            },
            70 => if (pressed) {
                self.mods.scroll_lock = !self.mods.scroll_lock;
            },
            else => {},
        }

        const mapped = evdevToVirtualKey(evdev, self.mods.num_lock);
        if (mapped.vkey < 256) self.key_down[mapped.vkey] = pressed;

        if (pressed) {
            if (!isModifierEvdev(evdev)) self.repeat.onKeyDown(evdev, now_ms);
        } else {
            self.repeat.onKeyUp(evdev);
        }

        var out = KeyTranslation{
            .vkey = mapped.vkey,
            .scancode = @intCast(@min(evdev, 0xFFFF)),
            .extended = mapped.extended,
        };
        if (!pressed or mapped.vkey == 0) return out;

        // AltGr (Right Alt) dead-key triggers on US-International accents
        if (self.mods.ralt and !self.mods.ctrl()) {
            const maybe_dead: DeadKey = switch (mapped.vkey) {
                VK_OEM_7 => if (self.mods.shift()) .diaeresis else .acute,
                VK_OEM_3 => if (self.mods.shift()) .tilde else .grave,
                '6' => if (self.mods.shift()) .circumflex else .none,
                else => .none,
            };
            if (maybe_dead != .none) {
                self.dead_key = maybe_dead;
                out.is_dead = true;
                return out;
            }
        }

        if (baseCharForVk(mapped.vkey, self.mods)) |ch| {
            if (self.dead_key != .none) {
                const dk = self.dead_key;
                self.dead_key = .none;
                if (dk.combine(ch)) |composed| {
                    out.chars[0] = composed;
                    out.char_len = 1;
                } else {
                    out.chars[0] = dk.spacingChar();
                    out.chars[1] = ch;
                    out.char_len = 2;
                }
            } else {
                out.chars[0] = ch;
                out.char_len = 1;
            }
        }
        return out;
    }

    fn isModifierEvdev(evdev: u32) bool {
        return xkb_h.xkb_core_h__xkb_is_modifier_evdev(evdev);
    }
};

test "KeyboardTranslator US QWERTY, modifiers, CapsLock/NumLock, dead keys, and repeat" {
    var kb = KeyboardTranslator{};
    kb.setRepeatInfo(20, 500);

    // Lowercase 'a'
    const a_low = kb.processKey(30, true, 100);
    try std.testing.expectEqual(@as(u16, 'A'), a_low.vkey);
    try std.testing.expectEqual(@as(u8, 1), a_low.char_len);
    try std.testing.expectEqual(@as(u16, 'a'), a_low.chars[0]);

    // Shift + '1' -> '!'
    _ = kb.processKey(42, true, 110);
    const bang = kb.processKey(2, true, 120);
    try std.testing.expectEqual(@as(u16, '!'), bang.chars[0]);
    _ = kb.processKey(42, false, 130);

    // CapsLock toggles uppercase for letters but not digits
    _ = kb.processKey(58, true, 140);
    try std.testing.expectEqual(@as(u16, 'Q'), kb.processKey(16, true, 150).chars[0]);
    try std.testing.expectEqual(@as(u16, '2'), kb.processKey(3, true, 160).chars[0]);
    _ = kb.processKey(58, true, 170); // toggle off

    // Ctrl+C -> 0x03
    _ = kb.processKey(29, true, 180);
    try std.testing.expectEqual(@as(u16, 0x03), kb.processKey(46, true, 190).chars[0]);
    _ = kb.processKey(29, false, 200);

    // NumLock off vs on for keypad 7 (evdev 71)
    try std.testing.expectEqual(VK_HOME, kb.processKey(71, true, 210).vkey);
    _ = kb.processKey(69, true, 220); // NumLock ON
    const kp7 = kb.processKey(71, true, 230);
    try std.testing.expectEqual(VK_NUMPAD7, kp7.vkey);
    try std.testing.expectEqual(@as(u16, '7'), kp7.chars[0]);

    // Dead-key acute + 'e' -> 'é' (U+00E9)
    kb.triggerDeadKey(.acute);
    const e_acute = kb.processKey(18, true, 300);
    try std.testing.expectEqual(@as(u8, 1), e_acute.char_len);
    try std.testing.expectEqual(@as(u16, 0x00E9), e_acute.chars[0]);

    // Dead-key tilde + 'z' -> fallback "~z"
    kb.triggerDeadKey(.tilde);
    const fallback = kb.processKey(44, true, 310);
    try std.testing.expectEqual(@as(u8, 2), fallback.char_len);
    try std.testing.expectEqual(@as(u16, '~'), fallback.chars[0]);
    try std.testing.expectEqual(@as(u16, 'z'), fallback.chars[1]);

    // Key repeat fires after delay (500ms) and then every 50ms
    _ = kb.processKey(17, true, 1000); // 'W'
    try std.testing.expect(kb.repeat.pollRepeat(1400) == null);
    try std.testing.expectEqual(@as(?u32, 17), kb.repeat.pollRepeat(1500));
    try std.testing.expect(kb.repeat.pollRepeat(1520) == null);
    try std.testing.expectEqual(@as(?u32, 17), kb.repeat.pollRepeat(1550));
    _ = kb.processKey(17, false, 1560);
    try std.testing.expect(kb.repeat.pollRepeat(2000) == null);
}
