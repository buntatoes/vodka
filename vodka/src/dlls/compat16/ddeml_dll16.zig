// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ddeml.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Dynamic Data Exchange Management Library (DDEML):
// instance registration, HSZ string handle table, and DDE data handles.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const MAX_HSZ = 32;
const HszEntry = struct {
    in_use: bool = false,
    hsz: u32 = 0,
    ref_count: u32 = 0,
    len: u8 = 0,
    text: [96]u8 = @splat(0),
};

var g_next_inst = std.atomic.Value(u32).init(1);
var g_dde_err = std.atomic.Value(u32).init(0);
var g_hsz_table: [MAX_HSZ]HszEntry = @splat(.{});

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DdeInitialize16(pid_inst: ?*u32, _: u32, _: u32, _: u32) callconv(win_cc) u16 {
    const p = pid_inst orelse return 0x4006; // DMLERR_INVALIDPARAMETER
    if (p.* == 0) p.* = g_next_inst.fetchAdd(1, .monotonic);
    g_dde_err.store(0, .monotonic);
    return 0; // DMLERR_NO_ERROR
}

pub export fn DdeUninitialize16(id_inst: u32) callconv(win_cc) u16 {
    return if (id_inst != 0) 1 else 0;
}

pub export fn DdeGetLastError16(_: u32) callconv(win_cc) u16 {
    return @truncate(g_dde_err.load(.monotonic));
}

pub export fn DdeCreateStringHandle16(_: u32, str: ?[*:0]const u8, _: i16) callconv(win_cc) u32 {
    const s = core.cStrSlice(str);
    if (s.len == 0) return 0;
    for (&g_hsz_table) |*e| {
        if (e.in_use and core.eqlAsciiIgnoreCase(e.text[0..e.len], s)) {
            e.ref_count += 1;
            return e.hsz;
        }
    }
    for (&g_hsz_table, 0..) |*e, i| {
        if (!e.in_use) {
            e.in_use = true;
            e.hsz = 0xD001 + @as(u32, @intCast(i));
            e.ref_count = 1;
            e.len = @intCast(core.copyCString(&e.text, s));
            return e.hsz;
        }
    }
    return 0;
}

pub export fn DdeFreeStringHandle16(_: u32, hsz: u32) callconv(win_cc) u16 {
    for (&g_hsz_table) |*e| {
        if (e.in_use and e.hsz == hsz) {
            if (e.ref_count > 1) {
                e.ref_count -= 1;
            } else {
                e.in_use = false;
            }
            return 1;
        }
    }
    return 0;
}

pub export fn DdeKeepStringHandle16(_: u32, hsz: u32) callconv(win_cc) u16 {
    for (&g_hsz_table) |*e| {
        if (e.in_use and e.hsz == hsz) {
            e.ref_count += 1;
            return 1;
        }
    }
    return 0;
}

pub export fn DdeQueryString16(_: u32, hsz: u32, buf: ?[*]u8, max_len: u32, _: i16) callconv(win_cc) u32 {
    for (g_hsz_table) |e| {
        if (e.in_use and e.hsz == hsz) {
            if (buf == null or max_len == 0) return e.len;
            return core.copyCString(buf.?[0..max_len], e.text[0..e.len]);
        }
    }
    return 0;
}

pub export fn DdeCmpStringHandles16(a: u32, b: u32) callconv(win_cc) i16 {
    if (a == b) return 0;
    return if (a < b) -1 else 1;
}

pub export fn DdeConnect16(_: u32, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn DdeDisconnect16(_: u32) callconv(win_cc) u16 {
    return 1;
}

pub export fn DdeNameService16(_: u32, _: u32, _: u32, _: u16) callconv(win_cc) u32 {
    return 1;
}

pub export fn DdeClientTransaction16(_: u32, _: u32, _: u32, _: u32, _: u16, _: u16, _: u32, _: ?*u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn DdeEnableCallback16(_: u32, _: u32, _: u16) callconv(win_cc) u16 {
    return 1;
}

test "ddeml_dll16 initialize and string handle lifecycle" {
    var inst: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0), DdeInitialize16(&inst, 0, 0, 0));
    try std.testing.expect(inst != 0);
    const hsz = DdeCreateStringHandle16(inst, "PROGMAN", 1004);
    try std.testing.expect(hsz != 0);
    var out: [32]u8 = undefined;
    const n = DdeQueryString16(inst, hsz, &out, 32, 1004);
    try std.testing.expectEqualStrings("PROGMAN", out[0..n]);
    try std.testing.expectEqual(@as(u16, 1), DdeFreeStringHandle16(inst, hsz));
    try std.testing.expectEqual(@as(u16, 1), DdeUninitialize16(inst));
}
