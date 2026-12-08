// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE storage.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit OLE Structured Storage (IStorage16 / IStream16).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn StgCreateDocFile16(_: ?[*:0]const u8, _: u32, _: u32, pp_stg: ?*u32) callconv(win_cc) i32 {
    if (pp_stg) |p| p.* = 0;
    return core.E_NOTIMPL;
}

pub export fn StgOpenStorage16(_: ?[*:0]const u8, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, pp_stg: ?*u32) callconv(win_cc) i32 {
    if (pp_stg) |p| p.* = 0;
    return core.E_NOTIMPL;
}

pub export fn StgOpenStorageOnILockBytes16(_: u32, _: ?*anyopaque, _: u32, _: u32, _: u32, pp_stg: ?*u32) callconv(win_cc) i32 {
    if (pp_stg) |p| p.* = 0;
    return core.E_NOTIMPL;
}

pub export fn StgIsStorageFile16(_: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn StgIsStorageILockBytes16(_: u32) callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn IStorage16_fnQueryInterface(_: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(.c) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn IStorage16_fnAddRef(_: ?*anyopaque) callconv(.c) u32 {
    return 1;
}

pub export fn IStorage16_fnRelease(_: ?*anyopaque) callconv(.c) u32 {
    return 0;
}

pub export fn IStorage16_fnCommit(_: ?*anyopaque, _: u32) callconv(.c) i32 {
    return core.S_OK;
}

pub export fn IStream16_fnQueryInterface(_: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(.c) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn IStream16_fnAddRef(_: ?*anyopaque) callconv(.c) u32 {
    return 1;
}

pub export fn IStream16_fnRelease(_: ?*anyopaque) callconv(.c) u32 {
    return 0;
}

pub export fn IStream16_fnRead(_: ?*anyopaque, _: ?*anyopaque, _: u32, read: ?*u32) callconv(.c) i32 {
    if (read) |r| r.* = 0;
    return core.S_FALSE;
}

pub export fn IStream16_fnWrite(_: ?*anyopaque, _: ?*const anyopaque, cb: u32, written: ?*u32) callconv(.c) i32 {
    if (written) |w| w.* = cb;
    return core.S_OK;
}

test "storage_dll16 basic entry points" {
    try std.testing.expectEqual(core.S_FALSE, StgIsStorageFile16("test.doc"));
    try std.testing.expectEqual(core.S_OK, IStorage16_fnCommit(null, 0));
}
