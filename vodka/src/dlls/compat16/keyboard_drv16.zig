// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE keyboard.drv16 (x86_64, i386, aarch64).
// From-scratch 16-bit Keyboard Driver: ANSI/OEM translation, virtual key mapping,
// keyboard type/codepage queries, and key name formatting.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const KBINFO16 = extern struct {
    Begin_First_range: u8,
    End_First_range: u8,
    Begin_Second_range: u8,
    End_Second_range: u8,
    stateSize: u16,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn Inquire16(info: ?*KBINFO16) callconv(win_cc) u16 {
    if (info) |p| {
        p.* = .{
            .Begin_First_range = 0,
            .End_First_range = 0,
            .Begin_Second_range = 0,
            .End_Second_range = 0,
            .stateSize = 16,
        };
    }
    return @sizeOf(KBINFO16);
}

pub export fn Enable16(_: u32, _: ?*anyopaque) callconv(win_cc) u16 {
    return 1;
}

pub export fn Disable16() callconv(win_cc) u16 {
    return 0;
}

pub export fn ToAscii16(vk: u16, _: u16, _: ?[*]const u8, out_ch: ?*u16, _: u16) callconv(win_cc) i16 {
    if (vk >= 'A' and vk <= 'Z') {
        if (out_ch) |p| p.* = vk + 32;
        return 1;
    }
    if (vk >= '0' and vk <= '9') {
        if (out_ch) |p| p.* = vk;
        return 1;
    }
    return 0;
}

pub export fn AnsiToOem16(src: ?[*:0]const u8, dst: ?[*]u8) callconv(win_cc) i16 {
    const s = core.cStrSlice(src);
    const d = dst orelse return 0;
    @memcpy(d[0..s.len], s);
    d[s.len] = 0;
    return -1;
}

pub export fn OemToAnsi16(src: ?[*:0]const u8, dst: ?[*]u8) callconv(win_cc) i16 {
    return AnsiToOem16(src, dst);
}

pub export fn AnsiToOemBuff16(src: ?[*]const u8, dst: ?[*]u8, len: u16) callconv(win_cc) void {
    const s = src orelse return;
    const d = dst orelse return;
    const n: usize = if (len == 0) 65536 else len;
    @memcpy(d[0..n], s[0..n]);
}

pub export fn OemToAnsiBuff16(src: ?[*]const u8, dst: ?[*]u8, len: u16) callconv(win_cc) void {
    AnsiToOemBuff16(src, dst, len);
}

pub export fn SetSpeed16(speed: u16) callconv(win_cc) u16 {
    return speed;
}

pub export fn ScreenSwitchEnable16(_: u16) callconv(win_cc) u32 {
    return 0;
}

pub export fn OemKeyScan16(ch: u16) callconv(win_cc) u32 {
    return @as(u32, ch & 0xFF);
}

pub export fn VkKeyScan16(ch: u16) callconv(win_cc) i16 {
    if (ch >= 'a' and ch <= 'z') return @intCast(ch - 32);
    if (ch >= 'A' and ch <= 'Z') return @intCast(ch | 0x0100);
    if (ch >= 0x20 and ch < 0x7F) return @intCast(ch);
    return -1;
}

pub export fn GetKeyboardType16(type_flag: u16) callconv(win_cc) i16 {
    return switch (type_flag) {
        0 => 4, // Enhanced 101/102-key keyboard
        1 => 0,
        2 => 12, // 12 function keys
        else => 0,
    };
}

pub export fn MapVirtualKey16(code: u16, map_type: u16) callconv(win_cc) u16 {
    return if (map_type == 2) code else code & 0x7F;
}

pub export fn GetKBCodePage16() callconv(win_cc) u16 {
    return 437; // US OEM codepage
}

pub export fn GetKeyNameText16(_: i32, buf: ?[*]u8, size: u16) callconv(win_cc) i16 {
    const d = buf orelse return 0;
    if (size == 0) return 0;
    return @intCast(core.copyCString(d[0..size], "Key"));
}

test "keyboard_drv16 layout, codepage, and vk scan" {
    try std.testing.expectEqual(@as(i16, 4), GetKeyboardType16(0));
    try std.testing.expectEqual(@as(u16, 437), GetKBCodePage16());
    try std.testing.expectEqual(@as(i16, 'A'), VkKeyScan16('a'));
    var ch: u16 = 0;
    try std.testing.expectEqual(@as(i16, 1), ToAscii16('A', 0, null, &ch, 0));
    try std.testing.expectEqual(@as(u16, 'a'), ch);
}
