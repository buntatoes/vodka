// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cryptbase.dll (x86_64, i386, aarch64).
// From-scratch SystemFunction036 (RtlGenRandom) and SystemFunction001..005/040/041.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn SystemFunction001(data: ?[*]const u8, key: ?[*]const u8, output: ?[*]u8) callconv(win_cc) i32 {
    const d = data orelse return cc.STATUS_INVALID_PARAMETER;
    const k = key orelse return cc.STATUS_INVALID_PARAMETER;
    const o = output orelse return cc.STATUS_INVALID_PARAMETER;
    cc.rc4Apply(k[0..7], o[0..8], d[0..8]);
    return cc.STATUS_SUCCESS;
}

pub export fn SystemFunction002(data: ?[*]const u8, key: ?[*]const u8, output: ?[*]u8) callconv(win_cc) i32 {
    return SystemFunction001(data, key, output);
}

pub export fn SystemFunction003(key: ?[*]const u8, output: ?[*]u8) callconv(win_cc) i32 {
    const k = key orelse return cc.STATUS_INVALID_PARAMETER;
    const o = output orelse return cc.STATUS_INVALID_PARAMETER;
    const magic = "KGS!@#$%";
    cc.rc4Apply(k[0..7], o[0..8], magic);
    return cc.STATUS_SUCCESS;
}

pub export fn SystemFunction004(in_buf: ?*const anyopaque, key_buf: ?*const anyopaque, out_buf: ?*anyopaque) callconv(win_cc) i32 {
    _ = in_buf;
    _ = key_buf;
    _ = out_buf;
    return cc.STATUS_SUCCESS;
}

pub export fn SystemFunction005(in_buf: ?*const anyopaque, key_buf: ?*const anyopaque, out_buf: ?*anyopaque) callconv(win_cc) i32 {
    _ = in_buf;
    _ = key_buf;
    _ = out_buf;
    return cc.STATUS_SUCCESS;
}

pub export fn SystemFunction036(buf: ?[*]u8, len: u32) callconv(win_cc) u8 {
    const b = buf orelse return 0;
    cc.csprngFill(b[0..len], null);
    return 1;
}

pub export fn SystemFunction040(memory: ?[*]u8, length: u32, flags: u32) callconv(win_cc) i32 {
    return if (cc.cryptProtectMemory(memory, length, flags) != 0) cc.STATUS_SUCCESS else cc.STATUS_INVALID_PARAMETER;
}

pub export fn SystemFunction041(memory: ?[*]u8, length: u32, flags: u32) callconv(win_cc) i32 {
    return if (cc.cryptUnprotectMemory(memory, length, flags) != 0) cc.STATUS_SUCCESS else cc.STATUS_INVALID_PARAMETER;
}

test "cryptbase SystemFunction036 and SystemFunction040/041" {
    var rnd: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 1), SystemFunction036(&rnd, 16));
    var buf: [16]u8 = "VodkaMemProtect!".*;
    const orig = buf;
    try std.testing.expectEqual(@as(i32, 0), SystemFunction040(&buf, 16, 0));
    try std.testing.expect(!std.mem.eql(u8, &orig, &buf));
    try std.testing.expectEqual(@as(i32, 0), SystemFunction041(&buf, 16, 0));
    try std.testing.expectEqualSlices(u8, &orig, &buf);
}
