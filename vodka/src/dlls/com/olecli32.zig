// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE olecli32.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch OLE 1.0 Client Library backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const OLE_OK: u32 = 0;
pub const OLE_ERROR_GENERIC: u32 = 1;
pub const OLE_ERROR_OBJECT: u32 = 25;

var g_client_doc_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0xC100);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OleRegisterClientDoc(_: ?[*:0]const u8, _: ?[*:0]const u8, _: i32, lplhdoc: ?*usize) callconv(win_cc) u32 {
    const out = lplhdoc orelse return OLE_ERROR_GENERIC;
    out.* = g_client_doc_seq.fetchAdd(1, .monotonic);
    return OLE_OK;
}

pub export fn OleRevokeClientDoc(lhdoc: usize) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_OBJECT;
}

pub export fn OleRenameClientDoc(lhdoc: usize, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_OBJECT;
}

pub export fn OleRevertClientDoc(lhdoc: usize) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_OBJECT;
}

pub export fn OleSavedClientDoc(lhdoc: usize) callconv(win_cc) u32 {
    return if (lhdoc != 0) OLE_OK else OLE_ERROR_OBJECT;
}

pub export fn OleQueryLinkFromClip(_: ?[*:0]const u8, _: u32, _: u32) callconv(win_cc) u32 {
    return OLE_ERROR_GENERIC;
}

pub export fn OleQueryCreateFromClip(_: ?[*:0]const u8, _: u32, _: u32) callconv(win_cc) u32 {
    return OLE_ERROR_GENERIC;
}

pub export fn OleCreateLinkFromClip(_: ?[*:0]const u8, _: ?*anyopaque, _: usize, _: ?[*:0]const u8, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return OLE_ERROR_GENERIC;
}

pub export fn OleCreateFromClip(_: ?[*:0]const u8, _: ?*anyopaque, _: usize, _: ?[*:0]const u8, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return OLE_ERROR_GENERIC;
}

pub export fn OleQueryType(_: ?*anyopaque, lp_type: ?*i32) callconv(win_cc) u32 {
    if (lp_type) |t| t.* = 2; // OT_EMBEDDED
    return OLE_OK;
}

pub export fn OleSetHostNames(_: ?*anyopaque, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return OLE_OK;
}

pub export fn OleSaveToStream(_: ?*anyopaque, pstm: ?*anyopaque) callconv(win_cc) i32 {
    return if (pstm != null) core.S_OK else core.E_INVALIDARG;
}

pub export fn OleLoadFromStream(pstm: ?*anyopaque, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    if (pstm == null or riid == null or ppv == null) return core.E_INVALIDARG;
    var clsid: core.Guid = .{};
    const hr = core.readClassStm(pstm, &clsid);
    if (hr != core.S_OK) return hr;
    return core.coCreateInstance(&clsid, null, 1, riid, ppv);
}

pub export fn OleCreate(rclsid: ?*const core.Guid, riid: ?*const core.Guid, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.coCreateInstance(rclsid, null, 1, riid, ppv);
}

pub export fn OleCreateFromFile(rclsid: ?*const core.Guid, _: ?[*:0]const u16, riid: ?*const core.Guid, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.coCreateInstance(rclsid, null, 1, riid, ppv);
}

pub export fn OleIsDcMeta(_: usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn OleQueryClientVersion() callconv(win_cc) u32 {
    return 0x00010000;
}

test "Vodka PE olecli32 client document registration" {
    var doc: usize = 0;
    try std.testing.expectEqual(OLE_OK, OleRegisterClientDoc("VodkaClass", "Doc1", 0, &doc));
    try std.testing.expect(doc != 0);
    try std.testing.expectEqual(OLE_OK, OleSavedClientDoc(doc));
    try std.testing.expectEqual(OLE_OK, OleRevokeClientDoc(doc));
}
