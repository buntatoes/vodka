// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE olesvr.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit OLE 1.0 Server Library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_next_svr = std.atomic.Value(u32).init(0x3100);
var g_next_svr_doc = std.atomic.Value(u32).init(0x3200);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OleRegisterServer16(_: ?[*:0]const u8, _: ?*anyopaque, out_svr: ?*u32, _: u16, _: u16) callconv(win_cc) u32 {
    if (out_svr) |s| s.* = g_next_svr.fetchAdd(1, .monotonic);
    return 0; // OLE_OK
}

pub export fn OleRevokeServer16(_: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleBlockServer16(_: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleUnblockServer16(_: u32, out_more: ?*u16) callconv(win_cc) u32 {
    if (out_more) |m| m.* = 0;
    return 0;
}

pub export fn OleRegisterServerDoc16(_: u32, _: ?[*:0]const u8, _: ?*anyopaque, out_doc: ?*u32) callconv(win_cc) u32 {
    if (out_doc) |d| d.* = g_next_svr_doc.fetchAdd(1, .monotonic);
    return 0;
}

pub export fn OleRevokeServerDoc16(_: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleRenameServerDoc16(_: u32, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleRevertServerDoc16(_: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleSavedServerDoc16(_: u32) callconv(win_cc) u32 {
    return 0;
}

test "olesvr_dll16 server and document registration" {
    var svr: u32 = 0;
    var doc: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), OleRegisterServer16("VodkaSvr", null, &svr, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), OleRegisterServerDoc16(svr, "Doc", null, &doc));
    try std.testing.expect(svr != 0 and doc != 0);
    try std.testing.expectEqual(@as(u32, 0), OleRevokeServerDoc16(doc));
    try std.testing.expectEqual(@as(u32, 0), OleRevokeServer16(svr));
}
