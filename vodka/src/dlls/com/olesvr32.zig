// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE olesvr32.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch OLE 1.0 Server Library backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const OLE_OK: u32 = 0;
pub const OLE_ERROR_GENERIC: u32 = 1;
pub const OLE_ERROR_HANDLE: u32 = 24;

var g_srv_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0x5E00);
var g_doc_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0xD000);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OleRegisterServer(_: ?[*:0]const u8, _: ?*anyopaque, lplhsrv: ?*usize, _: usize, _: u32) callconv(win_cc) u32 {
    const out = lplhsrv orelse return OLE_ERROR_GENERIC;
    out.* = g_srv_seq.fetchAdd(1, .monotonic);
    return OLE_OK;
}

pub export fn OleRevokeServer(lhsrv: usize) callconv(win_cc) u32 {
    return if (lhsrv != 0) OLE_OK else OLE_ERROR_HANDLE;
}

pub export fn OleBlockServer(lhsrv: usize) callconv(win_cc) u32 {
    return if (lhsrv != 0) OLE_OK else OLE_ERROR_HANDLE;
}

pub export fn OleUnblockServer(lhsrv: usize, lp_flag: ?*i32) callconv(win_cc) u32 {
    if (lp_flag) |f| f.* = 0;
    return if (lhsrv != 0) OLE_OK else OLE_ERROR_HANDLE;
}

pub export fn OleRegisterServerDoc(lhsrv: usize, _: ?[*:0]const u8, _: ?*anyopaque, lplhdoc: ?*usize) callconv(win_cc) u32 {
    if (lhsrv == 0) return OLE_ERROR_HANDLE;
    const out = lplhdoc orelse return OLE_ERROR_GENERIC;
    out.* = g_doc_seq.fetchAdd(1, .monotonic);
    return OLE_OK;
}

pub export fn OleRevokeServerDoc(lhdoc: usize) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_HANDLE;
}

pub export fn OleRenameServerDoc(lhdoc: usize, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_HANDLE;
}

pub export fn OleRevertServerDoc(lhdoc: usize) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_HANDLE;
}

pub export fn OleSavedServerDoc(lhdoc: usize) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_HANDLE;
}

pub export fn OleRevokeObject(_: ?*anyopaque) callconv(win_cc) u32 {
    return OLE_OK;
}

pub export fn OleQueryServerVersion() callconv(win_cc) u32 {
    return 0x00010000;
}

test "Vodka PE olesvr32 server and doc lifecycle" {
    var srv: usize = 0;
    var doc: usize = 0;
    try std.testing.expectEqual(OLE_OK, OleRegisterServer("VodkaServer", null, &srv, 0, 0));
    try std.testing.expectEqual(OLE_OK, OleRegisterServerDoc(srv, "Doc1", null, &doc));
    try std.testing.expectEqual(OLE_OK, OleSavedServerDoc(doc));
    try std.testing.expectEqual(OLE_OK, OleRevokeServerDoc(doc));
    try std.testing.expectEqual(OLE_OK, OleRevokeServer(srv));
}
