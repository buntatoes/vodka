// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ole2.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit OLE 2.0 runtime: initialization, drag-drop registration,
// clipboard ownership, storage/moniker helpers, and menu descriptors.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_ole_init = std.atomic.Value(u32).init(0);
var g_clip_owner: ?*anyopaque = null;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OleBuildVersion16() callconv(win_cc) u32 {
    return (23 << 16) | 639;
}

pub export fn OleInitialize16(_: ?*anyopaque) callconv(win_cc) i32 {
    const prev = g_ole_init.fetchAdd(1, .acq_rel);
    return if (prev == 0) core.S_OK else core.S_FALSE;
}

pub export fn OleUninitialize16() callconv(win_cc) void {
    const cur = g_ole_init.load(.monotonic);
    if (cur > 0) _ = g_ole_init.fetchSub(1, .acq_rel);
}

pub export fn DllGetClassObject16(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*u32) callconv(win_cc) i32 {
    if (ppv) |p| p.* = 0;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn RegisterDragDrop16(hwnd: u16, _: u32) callconv(win_cc) i32 {
    return if (hwnd != 0) core.S_OK else core.E_INVALIDARG;
}

pub export fn RevokeDragDrop16(hwnd: u16) callconv(win_cc) i32 {
    return if (hwnd != 0) core.S_OK else core.E_INVALIDARG;
}

pub export fn OleSetClipboard16(data_obj: ?*anyopaque) callconv(win_cc) i32 {
    g_clip_owner = data_obj;
    return core.S_OK;
}

pub export fn OleGetClipboard16(pp_data: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_data orelse return core.E_POINTER;
    out.* = g_clip_owner;
    return core.S_OK;
}

pub export fn OleFlushClipboard16() callconv(win_cc) i32 {
    g_clip_owner = null;
    return core.S_OK;
}

pub export fn OleIsCurrentClipboard16(data_obj: ?*anyopaque) callconv(win_cc) i32 {
    return if (data_obj != null and data_obj == g_clip_owner) core.S_OK else core.S_FALSE;
}

pub export fn OleSetMenuDescriptor16(_: u16, _: u16, _: u16, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn ReleaseStgMedium16(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn ReadClassStg16(_: u32, clsid: ?*core.Guid) callconv(win_cc) i32 {
    if (clsid) |c| c.* = std.mem.zeroes(core.Guid);
    return core.S_OK;
}

pub export fn WriteClassStg16(_: u32, _: ?*const core.Guid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn GetRunningObjectTable16(_: u32, out_rot: ?*u32) callconv(win_cc) i32 {
    if (out_rot) |r| r.* = 0;
    return core.E_NOTIMPL;
}

pub export fn CreateFileMoniker16(_: ?[*:0]const u8, out_mk: ?*u32) callconv(win_cc) i32 {
    if (out_mk) |m| m.* = 0;
    return core.E_NOTIMPL;
}

pub export fn CreateItemMoniker16(_: ?[*:0]const u8, _: ?[*:0]const u8, out_mk: ?*u32) callconv(win_cc) i32 {
    if (out_mk) |m| m.* = 0;
    return core.E_NOTIMPL;
}

pub export fn CreateILockBytesOnHGlobal16(_: u16, _: u16, out_lb: ?*u32) callconv(win_cc) i32 {
    if (out_lb) |p| p.* = 0;
    return core.E_NOTIMPL;
}

test "ole2_dll16 init and clipboard state" {
    try std.testing.expectEqual(core.S_OK, OleInitialize16(null));
    var dummy: u32 = 1;
    try std.testing.expectEqual(core.S_OK, OleSetClipboard16(&dummy));
    try std.testing.expectEqual(core.S_OK, OleIsCurrentClipboard16(&dummy));
    try std.testing.expectEqual(core.S_OK, OleFlushClipboard16());
    OleUninitialize16();
}
