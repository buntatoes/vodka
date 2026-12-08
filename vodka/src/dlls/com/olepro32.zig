// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE olepro32.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch OLE Property / Picture / Font / Color compatibility DLL backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OleIconToCursor(_: usize, hicon: usize) callconv(win_cc) usize {
    return hicon;
}

pub export fn OleCreatePropertyFrameIndirect(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn OleCreatePropertyFrame(
    _: usize,
    _: u32,
    _: u32,
    _: ?[*:0]const u16,
    _: u32,
    _: ?*?*anyopaque,
    _: u32,
    _: ?*const core.Guid,
    _: u32,
    _: u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn OleLoadPicture(pstm: ?*anyopaque, l_size: i32, f_runmode: i32, riid: ?*const core.Guid, lplpv_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.oleLoadPicture(pstm, l_size, f_runmode, riid, lplpv_obj);
}

pub export fn OleCreatePictureIndirect(lp_pict: ?*const core.PICTDESC, riid: ?*const core.Guid, f_own: i32, lplpv_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.oleCreatePictureIndirect(lp_pict, riid, f_own, lplpv_obj);
}

pub export fn OleCreateFontIndirect(lp_font: ?*const core.FONTDESC, riid: ?*const core.Guid, lplpv_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.oleCreateFontIndirect(lp_font, riid, lplpv_obj);
}

pub export fn OleTranslateColor(clr: u32, hpal: usize, pcolorref: ?*u32) callconv(win_cc) i32 {
    return core.oleTranslateColor(clr, hpal, pcolorref);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

test "Vodka PE olepro32 color translation and font creation" {
    var rgb: u32 = 0;
    try std.testing.expectEqual(core.S_OK, OleTranslateColor(0x00112233, 0, &rgb));
    try std.testing.expectEqual(@as(u32, 0x00112233), rgb);
    var fnt: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, OleCreateFontIndirect(null, &core.IID_IFont, &fnt));
    try std.testing.expect(fnt != null);
    _ = core.unkRelease(fnt);
}
