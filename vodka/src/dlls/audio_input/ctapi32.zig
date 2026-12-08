// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ctapi32.dll (x86_64, i386, aarch64).
// From-scratch Card Terminal API (CT-API 1.1) smart card terminal interface.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CT_init(ctn: u16, pn: u16) callconv(win_cc) i8 {
    return core.ctInitImpl(ctn, pn);
}

pub export fn CT_data(
    ctn: u16,
    dad: ?*u8,
    sad: ?*u8,
    lenc: u16,
    command: ?[*]const u8,
    lenr: ?*u16,
    response: ?[*]u8,
) callconv(win_cc) i8 {
    return core.ctDataImpl(ctn, dad, sad, lenc, command, lenr, response);
}

pub export fn CT_close(ctn: u16) callconv(win_cc) i8 {
    return core.ctCloseImpl(ctn);
}

test "Vodka PE ctapi32 smart card terminal APDU transaction" {
    try std.testing.expectEqual(@as(i8, 0), CT_init(1, 0));
    var dad: u8 = 1; // CT
    var sad: u8 = 2; // Host
    const cmd = [_]u8{ 0x20, 0x11, 0x00, 0x00, 0x00 }; // RESET CT
    var rsp: [16]u8 = @splat(0);
    var lenr: u16 = rsp.len;
    try std.testing.expectEqual(@as(i8, 0), CT_data(1, &dad, &sad, cmd.len, &cmd, &lenr, &rsp));
    try std.testing.expectEqual(@as(u16, 2), lenr);
    try std.testing.expectEqual(@as(u8, 0x90), rsp[0]);
    try std.testing.expectEqual(@as(u8, 0x00), rsp[1]);
    try std.testing.expectEqual(@as(i8, 0), CT_close(1));
}
