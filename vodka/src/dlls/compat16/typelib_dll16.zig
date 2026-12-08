// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE typelib.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit OLE TypeLib Runtime: LHashValOfNameSys16, OaBuildVersion16,
// and LoadTypeLib16.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OaBuildVersion16() callconv(win_cc) u32 {
    return (23 << 16) | 639;
}

pub export fn LHashValOfNameSys16(_: u16, _: u32, name: ?[*:0]const u8) callconv(win_cc) u32 {
    const s = core.cStrSlice(name);
    var h: u32 = 0;
    for (s) |ch| {
        h = (h *% 33) ^ @as(u32, std.ascii.toLower(ch));
    }
    return h;
}

pub export fn LoadTypeLib16(_: ?[*:0]const u8, out_tlb: ?*u32) callconv(win_cc) i32 {
    if (out_tlb) |p| p.* = 0;
    return core.E_NOTIMPL;
}

pub export fn QueryPathOfRegTypeLib16(_: ?*const core.Guid, _: u16, _: u16, _: u16, out_bstr: ?*u32) callconv(win_cc) i32 {
    if (out_bstr) |p| p.* = 0;
    return core.E_NOTIMPL;
}

test "typelib_dll16 version and case-insensitive hash" {
    try std.testing.expect(OaBuildVersion16() != 0);
    try std.testing.expectEqual(
        LHashValOfNameSys16(0, 0x0409, "IDispatch"),
        LHashValOfNameSys16(0, 0x0409, "idispatch"),
    );
}
