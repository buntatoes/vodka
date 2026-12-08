// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msdmo.dll (x86_64, i386, aarch64).
// From-scratch DirectX Media Object registration, enumeration, and DMO_MEDIA_TYPE helpers.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DMORegister(
    szName: ?[*:0]const u16,
    clsidDMO: ?*const core.Guid,
    guidCategory: ?*const core.Guid,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    return core.dmoRegisterImpl(szName, clsidDMO, guidCategory);
}

pub export fn DMOUnregister(clsidDMO: ?*const core.Guid, guidCategory: ?*const core.Guid) callconv(win_cc) i32 {
    return core.dmoUnregisterImpl(clsidDMO, guidCategory);
}

pub export fn DMOEnum(
    _: ?*const core.Guid,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
    _: ?*const anyopaque,
    ppEnum: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppEnum orelse return core.E_POINTER;
    const e = core.createDmoEnum() orelse {
        out.* = null;
        return core.E_OUTOFMEMORY;
    };
    out.* = e;
    return core.S_OK;
}

pub export fn DMOGetTypes(
    _: ?*const core.Guid,
    _: u32,
    pcInputTypes: ?*u32,
    _: ?*anyopaque,
    _: u32,
    pcOutputTypes: ?*u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (pcInputTypes) |p| p.* = 0;
    if (pcOutputTypes) |p| p.* = 0;
    return core.S_OK;
}

pub export fn DMOGetName(_: ?*const core.Guid, szName: ?[*]u16) callconv(win_cc) i32 {
    const out = szName orelse return core.E_POINTER;
    _ = core.copyUtf16("Vodka Audio DMO", out[0..80]);
    return core.S_OK;
}

pub export fn MoInitMediaType(pmt: ?*core.DmoMediaType, cbFormat: u32) callconv(win_cc) i32 {
    return core.moInitMediaTypeImpl(pmt, cbFormat);
}

pub export fn MoFreeMediaType(pmt: ?*core.DmoMediaType) callconv(win_cc) i32 {
    return core.moFreeMediaTypeImpl(pmt);
}

pub export fn MoCopyMediaType(pmtDest: ?*core.DmoMediaType, pmtSrc: ?*const core.DmoMediaType) callconv(win_cc) i32 {
    return core.moCopyMediaTypeImpl(pmtDest, pmtSrc);
}

pub export fn MoCreateMediaType(ppmt: ?*?*core.DmoMediaType, cbFormat: u32) callconv(win_cc) i32 {
    return core.moCreateMediaTypeImpl(ppmt, cbFormat);
}

pub export fn MoDeleteMediaType(pmt: ?*core.DmoMediaType) callconv(win_cc) i32 {
    return core.moDeleteMediaTypeImpl(pmt);
}

test "Vodka PE msdmo media type allocation, copy, register, and enum" {
    var mt1: ?*core.DmoMediaType = null;
    try std.testing.expectEqual(core.S_OK, MoCreateMediaType(&mt1, 18));
    mt1.?.lSampleSize = 4;
    mt1.?.pbFormat.?[0] = 0xAB;

    var mt2: core.DmoMediaType = undefined;
    try std.testing.expectEqual(core.S_OK, MoCopyMediaType(&mt2, mt1.?));
    try std.testing.expectEqual(@as(u32, 4), mt2.lSampleSize);
    try std.testing.expectEqual(@as(u8, 0xAB), mt2.pbFormat.?[0]);
    try std.testing.expectEqual(core.S_OK, MoFreeMediaType(&mt2));
    try std.testing.expectEqual(core.S_OK, MoDeleteMediaType(mt1.?));

    const clsid = core.Guid{ .data1 = 0x12345678, .data2 = 1, .data3 = 2, .data4 = .{ 1, 2, 3, 4, 5, 6, 7, 8 } };
    const cat = core.Guid{ .data1 = 0x87654321, .data2 = 3, .data3 = 4, .data4 = .{ 8, 7, 6, 5, 4, 3, 2, 1 } };
    const wname = std.unicode.utf8ToUtf16LeStringLiteral("Vodka Test Effect");
    try std.testing.expectEqual(core.S_OK, DMORegister(wname, &clsid, &cat, 0, 0, null, 0, null));

    var en: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DMOEnum(&cat, 0, 0, null, 0, null, &en));
    defer _ = core.comRelease(en.?);
    const evtbl: *const core.IEnumDMOVtbl = @ptrCast(@alignCast(core.headerFromPtr(en.?).lpVtbl));
    var out_id: [1]core.Guid = undefined;
    var fetched: u32 = 0;
    try std.testing.expectEqual(core.S_OK, evtbl.Next(en.?, 1, &out_id, null, &fetched));
    try std.testing.expectEqual(@as(u32, 1), fetched);
    try std.testing.expect(out_id[0].eql(clsid));
    try std.testing.expectEqual(core.S_OK, DMOUnregister(&clsid, &cat));
}
