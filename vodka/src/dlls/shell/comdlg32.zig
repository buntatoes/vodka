// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE comdlg32.dll (x86_64, i386, aarch64).
// From-scratch Common Dialogs: Open/Save File, ChooseColor, ChooseFont,
// PrintDlg/Ex, PageSetupDlg, Find/ReplaceText, CommDlgExtendedError,
// and GetFileTitleA/W backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const com_base = common.com_base;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return com_base.defaultGetClassObject(&.{}, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn CommDlgExtendedError() callconv(win_cc) u32 {
    return core.commDlgExtendedError();
}

pub export fn GetFileTitleA(file: ?[*:0]const u8, buf: ?[*]u8, cb_buf: u16) callconv(win_cc) i16 {
    return core.getFileTitleA(file, buf, cb_buf);
}

pub export fn GetFileTitleW(file: ?[*:0]const u16, buf: ?[*]u16, cch_buf: u16) callconv(win_cc) i16 {
    return core.getFileTitleW(file, buf, cch_buf);
}

pub export fn GetOpenFileNameA(lpofn: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpofn == null) 0x0001 else 0);
    return 0; // clean user cancel in headless mode
}

pub export fn GetOpenFileNameW(lpofn: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpofn == null) 0x0001 else 0);
    return 0;
}

pub export fn GetSaveFileNameA(lpofn: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpofn == null) 0x0001 else 0);
    return 0;
}

pub export fn GetSaveFileNameW(lpofn: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpofn == null) 0x0001 else 0);
    return 0;
}

pub export fn ChooseColorA(lpcc: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpcc == null) 0x0001 else 0);
    return 0;
}

pub export fn ChooseColorW(lpcc: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpcc == null) 0x0001 else 0);
    return 0;
}

pub export fn ChooseFontA(lpcf: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpcf == null) 0x0001 else 0);
    return 0;
}

pub export fn ChooseFontW(lpcf: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lpcf == null) 0x0001 else 0);
    return 0;
}

pub export fn PrintDlgA(lppd: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lppd == null) 0x0001 else 0);
    return 0;
}

pub export fn PrintDlgW(lppd: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lppd == null) 0x0001 else 0);
    return 0;
}

pub export fn PrintDlgExA(lppd: ?*anyopaque) callconv(win_cc) i32 {
    return if (lppd != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn PrintDlgExW(lppd: ?*anyopaque) callconv(win_cc) i32 {
    return if (lppd != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn PageSetupDlgA(lppsd: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lppsd == null) 0x0001 else 0);
    return 0;
}

pub export fn PageSetupDlgW(lppsd: ?*anyopaque) callconv(win_cc) i32 {
    core.setCommDlgError(if (lppsd == null) 0x0001 else 0);
    return 0;
}

pub export fn FindTextA(lpfr: ?*anyopaque) callconv(win_cc) usize {
    core.setCommDlgError(if (lpfr == null) 0x0001 else 0);
    return if (lpfr != null) 0x4501 else 0;
}

pub export fn FindTextW(lpfr: ?*anyopaque) callconv(win_cc) usize {
    core.setCommDlgError(if (lpfr == null) 0x0001 else 0);
    return if (lpfr != null) 0x4502 else 0;
}

pub export fn ReplaceTextA(lpfr: ?*anyopaque) callconv(win_cc) usize {
    core.setCommDlgError(if (lpfr == null) 0x0001 else 0);
    return if (lpfr != null) 0x4503 else 0;
}

pub export fn ReplaceTextW(lpfr: ?*anyopaque) callconv(win_cc) usize {
    core.setCommDlgError(if (lpfr == null) 0x0001 else 0);
    return if (lpfr != null) 0x4504 else 0;
}

test "Vodka PE comdlg32 GetFileTitle and CommDlgExtendedError" {
    var title: [64]u8 = @splat(0);
    try std.testing.expectEqual(@as(i16, 0), GetFileTitleA("C:\\Docs\\readme.txt", &title, 64));
    try std.testing.expectEqualStrings("readme.txt", std.mem.sliceTo(&title, 0));
    try std.testing.expectEqual(@as(i32, 0), GetOpenFileNameA(null));
    try std.testing.expectEqual(@as(u32, 1), CommDlgExtendedError());
}
