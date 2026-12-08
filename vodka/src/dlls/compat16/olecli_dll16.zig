// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE olecli.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit OLE 1.0 Client Library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_next_client_doc = std.atomic.Value(u32).init(0x2100);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OleQueryLinkFromClip16(_: ?[*:0]const u8, _: u16, _: u16) callconv(win_cc) u16 {
    return 1; // OLE_ERROR_CLIPBOARD (not present)
}

pub export fn OleQueryCreateFromClip16(_: ?[*:0]const u8, _: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn OleCreateLinkFromClip16(_: ?[*:0]const u8, _: u32, _: u32, _: ?[*:0]const u8, _: u32, _: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn OleCreateFromClip16(_: ?[*:0]const u8, _: u32, _: u32, _: ?[*:0]const u8, _: u32, _: u16, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn OleQueryType16(_: ?*const anyopaque, out_type: ?*u32) callconv(win_cc) u16 {
    if (out_type) |t| t.* = 3; // OT_STATIC
    return 0; // OLE_OK
}

pub export fn OleRegisterClientDoc16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, out_doc: ?*u32) callconv(win_cc) u32 {
    if (out_doc) |d| d.* = g_next_client_doc.fetchAdd(1, .monotonic);
    return 0; // OLE_OK
}

pub export fn OleRevokeClientDoc16(_: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleRenameClientDoc16(_: u32, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleRevertClientDoc16(_: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn OleSavedClientDoc16(_: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn OleEnumObjects16(_: u32, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn OleIsDcMeta16(_: u16) callconv(win_cc) u16 {
    return 0;
}

test "olecli_dll16 register and revoke client doc" {
    var doc: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), OleRegisterClientDoc16("App", "Doc1", 0, &doc));
    try std.testing.expect(doc != 0);
    try std.testing.expectEqual(@as(u32, 0), OleRevokeClientDoc16(doc));
}
