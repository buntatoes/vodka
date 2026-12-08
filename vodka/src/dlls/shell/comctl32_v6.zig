// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE comctl32_v6.dll (Common Controls v6.16 SxS).
// Re-exports the full from-scratch ComCtl32 API with v6.16 version reporting.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const INITCOMMONCONTROLSEX = extern struct {
    dwSize: u32,
    dwICC: u32,
};

pub const DLLVERSIONINFO = extern struct {
    cbSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformID: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetVersion(pdvi: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const dvi = pdvi orelse return abi.E_INVALIDARG;
    dvi.dwMajorVersion = 6;
    dvi.dwMinorVersion = 16;
    dvi.dwBuildNumber = 19045;
    dvi.dwPlatformID = 2;
    return abi.S_OK;
}

pub export fn InitCommonControls() callconv(win_cc) void {
    _ = core.initCommonControlsEx(0xFFFF);
}

pub export fn InitCommonControlsEx(lp_icc: ?*const INITCOMMONCONTROLSEX) callconv(win_cc) i32 {
    const icc = lp_icc orelse return 0;
    if (icc.dwSize < @sizeOf(INITCOMMONCONTROLSEX)) return 0;
    return core.initCommonControlsEx(icc.dwICC);
}

pub export fn ImageList_Create(cx: i32, cy: i32, flags: u32, ci: i32, cg: i32) callconv(win_cc) usize {
    return core.imageListCreate(cx, cy, flags, ci, cg);
}
pub export fn ImageList_Destroy(himl: usize) callconv(win_cc) i32 {
    return core.imageListDestroy(himl);
}
pub export fn ImageList_Add(himl: usize, hbm: usize, mask: usize) callconv(win_cc) i32 {
    return core.imageListAdd(himl, hbm, mask, 0xFFFFFFFF);
}
pub export fn ImageList_AddMasked(himl: usize, hbm: usize, cr: u32) callconv(win_cc) i32 {
    return core.imageListAdd(himl, hbm, 0, cr);
}
pub export fn ImageList_ReplaceIcon(himl: usize, i: i32, hicon: usize) callconv(win_cc) i32 {
    return core.imageListReplaceIcon(himl, i, hicon);
}
pub export fn ImageList_Remove(himl: usize, i: i32) callconv(win_cc) i32 {
    return core.imageListRemove(himl, i);
}
pub export fn ImageList_GetImageCount(himl: usize) callconv(win_cc) i32 {
    return core.imageListGetImageCount(himl);
}
pub export fn ImageList_GetIconSize(himl: usize, cx: ?*i32, cy: ?*i32) callconv(win_cc) i32 {
    return core.imageListGetIconSize(himl, cx, cy);
}
pub export fn ImageList_SetIconSize(himl: usize, cx: i32, cy: i32) callconv(win_cc) i32 {
    return core.imageListSetIconSize(himl, cx, cy);
}
pub export fn ImageList_SetBkColor(himl: usize, clr: u32) callconv(win_cc) u32 {
    return core.imageListSetBkColor(himl, clr);
}
pub export fn ImageList_GetBkColor(himl: usize) callconv(win_cc) u32 {
    return core.imageListGetBkColor(himl);
}
pub export fn ImageList_Draw(himl: usize, i: i32, _: usize, _: i32, _: i32, _: u32) callconv(win_cc) i32 {
    return if (i >= 0 and i < core.imageListGetImageCount(himl)) 1 else 0;
}
pub export fn ImageList_DrawEx(himl: usize, i: i32, _: usize, _: i32, _: i32, _: i32, _: i32, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return if (i >= 0 and i < core.imageListGetImageCount(himl)) 1 else 0;
}
pub export fn ImageList_Duplicate(himl: usize) callconv(win_cc) usize {
    return core.imageListDuplicate(himl);
}
pub export fn ImageList_Copy(dst: usize, id: i32, src: usize, is: i32, fl: u32) callconv(win_cc) i32 {
    return core.imageListCopy(dst, id, src, is, fl);
}

pub export fn DSA_Create(cb: i32, grow: i32) callconv(win_cc) usize {
    return core.dsaCreate(cb, grow);
}
pub export fn DSA_Destroy(h: usize) callconv(win_cc) i32 {
    return core.dsaDestroy(h);
}
pub export fn DSA_GetItem(h: usize, idx: i32, p: ?[*]u8) callconv(win_cc) i32 {
    return core.dsaGetItem(h, idx, p);
}
pub export fn DSA_GetItemPtr(h: usize, idx: i32) callconv(win_cc) ?*anyopaque {
    return core.dsaGetItemPtr(h, idx);
}
pub export fn DSA_SetItem(h: usize, idx: i32, p: ?[*]const u8) callconv(win_cc) i32 {
    return core.dsaSetItem(h, idx, p);
}
pub export fn DSA_InsertItem(h: usize, idx: i32, p: ?[*]const u8) callconv(win_cc) i32 {
    return core.dsaInsertItem(h, idx, p);
}
pub export fn DSA_DeleteItem(h: usize, idx: i32) callconv(win_cc) i32 {
    return core.dsaDeleteItem(h, idx);
}
pub export fn DSA_GetItemCount(h: usize) callconv(win_cc) i32 {
    return core.dsaGetItemCount(h);
}

pub export fn DPA_Create(grow: i32) callconv(win_cc) usize {
    return core.dpaCreate(grow);
}
pub export fn DPA_Destroy(h: usize) callconv(win_cc) i32 {
    return core.dpaDestroy(h);
}
pub export fn DPA_GetPtr(h: usize, idx: isize) callconv(win_cc) ?*anyopaque {
    return core.dpaGetPtr(h, idx);
}
pub export fn DPA_SetPtr(h: usize, idx: i32, p: ?*anyopaque) callconv(win_cc) i32 {
    return core.dpaSetPtr(h, idx, p);
}
pub export fn DPA_InsertPtr(h: usize, idx: i32, p: ?*anyopaque) callconv(win_cc) i32 {
    return core.dpaInsertPtr(h, idx, p);
}
pub export fn DPA_DeletePtr(h: usize, idx: i32) callconv(win_cc) ?*anyopaque {
    return core.dpaDeletePtr(h, idx);
}
pub export fn DPA_GetPtrCount(h: usize) callconv(win_cc) i32 {
    return core.dpaGetPtrCount(h);
}

pub export fn SetWindowSubclass(hwnd: usize, pfn: ?core.SUBCLASSPROC, id: usize, ref_data: usize) callconv(win_cc) i32 {
    return core.setWindowSubclass(hwnd, pfn, id, ref_data);
}
pub export fn RemoveWindowSubclass(hwnd: usize, pfn: ?core.SUBCLASSPROC, id: usize) callconv(win_cc) i32 {
    return core.removeWindowSubclass(hwnd, pfn, id);
}
pub export fn GetWindowSubclass(hwnd: usize, pfn: ?core.SUBCLASSPROC, id: usize, out_ref: ?*usize) callconv(win_cc) i32 {
    return core.getWindowSubclass(hwnd, pfn, id, out_ref);
}
pub export fn DefSubclassProc(hwnd: usize, msg: u32, wp: usize, lp: isize) callconv(win_cc) isize {
    return core.defSubclassProc(hwnd, msg, wp, lp);
}

pub export fn TaskDialog(_: usize, _: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, pn_button: ?*i32) callconv(win_cc) i32 {
    if (pn_button) |b| b.* = 1;
    return abi.S_OK;
}
pub export fn TaskDialogIndirect(cfg: ?*const anyopaque, pn_button: ?*i32, pn_radio: ?*i32, pf_verif: ?*i32) callconv(win_cc) i32 {
    if (cfg == null) return abi.E_INVALIDARG;
    if (pn_button) |b| b.* = 1;
    if (pn_radio) |r| r.* = 0;
    if (pf_verif) |v| v.* = 0;
    return abi.S_OK;
}
pub export fn CreatePropertySheetPageA(p: ?*const anyopaque) callconv(win_cc) usize {
    return if (p != null) 0x4101 else 0;
}
pub export fn CreatePropertySheetPageW(p: ?*const anyopaque) callconv(win_cc) usize {
    return if (p != null) 0x4102 else 0;
}
pub export fn PropertySheetA(p: ?*const anyopaque) callconv(win_cc) isize {
    return if (p != null) 1 else -1;
}
pub export fn PropertySheetW(p: ?*const anyopaque) callconv(win_cc) isize {
    return if (p != null) 1 else -1;
}
pub export fn LoadIconMetric(_: usize, _: ?*const anyopaque, _: i32, phico: ?*usize) callconv(win_cc) i32 {
    const out = phico orelse return abi.E_INVALIDARG;
    out.* = 0x1C60;
    return abi.S_OK;
}
pub export fn LoadIconWithScaleDown(_: usize, _: ?*const anyopaque, _: i32, _: i32, phico: ?*usize) callconv(win_cc) i32 {
    const out = phico orelse return abi.E_INVALIDARG;
    out.* = 0x1C61;
    return abi.S_OK;
}
pub export fn DrawShadowText(_: usize, _: ?[*:0]const u16, _: u32, _: ?*anyopaque, _: u32, _: u32, _: u32, _: i32, _: i32) callconv(win_cc) i32 {
    return 16;
}

test "Vodka PE comctl32_v6 version reporting" {
    var dvi = DLLVERSIONINFO{ .cbSize = @sizeOf(DLLVERSIONINFO), .dwMajorVersion = 0, .dwMinorVersion = 0, .dwBuildNumber = 0, .dwPlatformID = 0 };
    try std.testing.expectEqual(abi.S_OK, DllGetVersion(&dvi));
    try std.testing.expectEqual(@as(u32, 6), dvi.dwMajorVersion);
}
