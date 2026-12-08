// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE oledlg.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch OLE User Interface dialog APIs.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const OLEUI_OK: u32 = 1;
pub const OLEUI_CANCEL: u32 = 2;
pub const OLEUI_ERR_STRUCTURENULL: u32 = 101;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OleUIInsertObjectA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIInsertObjectW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIBusyA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIBusyW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIPasteSpecialA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIPasteSpecialW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIEditLinksA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIEditLinksW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIChangeIconA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIChangeIconW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIConvertA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIConvertW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIObjectPropertiesA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIObjectPropertiesW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIChangeSourceA(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIChangeSourceW(lp: ?*anyopaque) callconv(win_cc) u32 {
    return if (lp == null) OLEUI_ERR_STRUCTURENULL else OLEUI_CANCEL;
}

pub export fn OleUIUpdateLinksA(_: ?*anyopaque, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) i32 {
    return 1;
}

pub export fn OleUIUpdateLinksW(_: ?*anyopaque, _: usize, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    return 1;
}

pub export fn OleUIAddVerbMenuA(
    _: ?*anyopaque,
    _: ?[*:0]const u8,
    _: usize,
    _: u32,
    _: u32,
    _: u32,
    _: i32,
    _: u32,
    lphmenu: ?*usize,
) callconv(win_cc) i32 {
    if (lphmenu) |h| h.* = 0;
    return 0;
}

pub export fn OleUIAddVerbMenuW(
    _: ?*anyopaque,
    _: ?[*:0]const u16,
    _: usize,
    _: u32,
    _: u32,
    _: u32,
    _: i32,
    _: u32,
    lphmenu: ?*usize,
) callconv(win_cc) i32 {
    if (lphmenu) |h| h.* = 0;
    return 0;
}

pub export fn OleUICanConvertOrActivateAs(_: ?*const core.Guid, _: i32, _: u16) callconv(win_cc) i32 {
    return 0;
}

pub export fn OleUIPromptUserA(_: u32, _: usize) callconv(win_cc) i32 {
    return 2; // IDCANCEL
}

pub export fn OleUIPromptUserW(_: u32, _: usize) callconv(win_cc) i32 {
    return 2;
}

test "Vodka PE oledlg UI dialogs" {
    var dummy: u32 = 0;
    try std.testing.expectEqual(OLEUI_ERR_STRUCTURENULL, OleUIInsertObjectW(null));
    try std.testing.expectEqual(OLEUI_CANCEL, OleUIInsertObjectW(&dummy));
    try std.testing.expectEqual(OLEUI_CANCEL, OleUIBusyA(&dummy));
}
