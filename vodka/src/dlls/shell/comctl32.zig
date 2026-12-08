// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE comctl32.dll (x86_64, i386, aarch64).
// From-scratch Common Controls: ImageList, DSA, DPA, Window Subclassing,
// TaskDialog, PropertySheet, Toolbar/Status/UpDown, Icons, DrawShadowText,
// and FlatSB backed by shell_core.zig.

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

pub const TASKDIALOGCONFIG_HEAD = extern struct {
    cbSize: u32,
    hwndParent: usize,
    hInstance: usize,
    dwFlags: u32,
    dwCommonButtons: u32,
};

pub const SCROLLINFO = extern struct {
    cbSize: u32,
    fMask: u32,
    nMin: i32,
    nMax: i32,
    nPage: u32,
    nPos: i32,
    nTrackPos: i32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetVersion(pdvi: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const dvi = pdvi orelse return abi.E_INVALIDARG;
    dvi.dwMajorVersion = 5;
    dvi.dwMinorVersion = 82;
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

// ImageList API
pub export fn ImageList_Create(cx: i32, cy: i32, flags: u32, c_initial: i32, c_grow: i32) callconv(win_cc) usize {
    return core.imageListCreate(cx, cy, flags, c_initial, c_grow);
}

pub export fn ImageList_Destroy(himl: usize) callconv(win_cc) i32 {
    return core.imageListDestroy(himl);
}

pub export fn ImageList_Add(himl: usize, hbm_image: usize, hbm_mask: usize) callconv(win_cc) i32 {
    return core.imageListAdd(himl, hbm_image, hbm_mask, 0xFFFFFFFF);
}

pub export fn ImageList_AddMasked(himl: usize, hbm_image: usize, cr_mask: u32) callconv(win_cc) i32 {
    return core.imageListAdd(himl, hbm_image, 0, cr_mask);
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

pub export fn ImageList_SetBkColor(himl: usize, clr_bk: u32) callconv(win_cc) u32 {
    return core.imageListSetBkColor(himl, clr_bk);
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

pub export fn ImageList_Copy(himl_dst: usize, i_dst: i32, himl_src: usize, i_src: i32, flags: u32) callconv(win_cc) i32 {
    return core.imageListCopy(himl_dst, i_dst, himl_src, i_src, flags);
}

pub export fn ImageList_GetIcon(himl: usize, i: i32, _: u32) callconv(win_cc) usize {
    return if (i >= 0 and i < core.imageListGetImageCount(himl)) 0x1C50 + @as(usize, @intCast(i)) else 0;
}

pub export fn ImageList_BeginDrag(himl: usize, i_track: i32, _: i32, _: i32) callconv(win_cc) i32 {
    return if (i_track >= 0 and i_track < core.imageListGetImageCount(himl)) 1 else 0;
}

pub export fn ImageList_EndDrag() callconv(win_cc) void {}
pub export fn ImageList_DragMove(_: i32, _: i32) callconv(win_cc) i32 {
    return 1;
}
pub export fn ImageList_DragEnter(_: usize, _: i32, _: i32) callconv(win_cc) i32 {
    return 1;
}
pub export fn ImageList_DragLeave(_: usize) callconv(win_cc) i32 {
    return 1;
}

// DSA API
pub export fn DSA_Create(cb_item: i32, c_item_grow: i32) callconv(win_cc) usize {
    return core.dsaCreate(cb_item, c_item_grow);
}

pub export fn DSA_Destroy(hdsa: usize) callconv(win_cc) i32 {
    return core.dsaDestroy(hdsa);
}

pub export fn DSA_DestroyCallback(hdsa: usize, pfn_cb: ?*const fn (?*anyopaque, ?*anyopaque) callconv(win_cc) i32, p_data: ?*anyopaque) callconv(win_cc) void {
    if (pfn_cb) |cb| {
        const count = core.dsaGetItemCount(hdsa);
        var i: i32 = 0;
        while (i < count) : (i += 1) {
            if (cb(core.dsaGetItemPtr(hdsa, i), p_data) == 0) break;
        }
    }
    _ = core.dsaDestroy(hdsa);
}

pub export fn DSA_GetItem(hdsa: usize, index: i32, p_item: ?[*]u8) callconv(win_cc) i32 {
    return core.dsaGetItem(hdsa, index, p_item);
}

pub export fn DSA_GetItemPtr(hdsa: usize, index: i32) callconv(win_cc) ?*anyopaque {
    return core.dsaGetItemPtr(hdsa, index);
}

pub export fn DSA_SetItem(hdsa: usize, index: i32, p_item: ?[*]const u8) callconv(win_cc) i32 {
    return core.dsaSetItem(hdsa, index, p_item);
}

pub export fn DSA_InsertItem(hdsa: usize, index: i32, p_item: ?[*]const u8) callconv(win_cc) i32 {
    return core.dsaInsertItem(hdsa, index, p_item);
}

pub export fn DSA_DeleteItem(hdsa: usize, index: i32) callconv(win_cc) i32 {
    return core.dsaDeleteItem(hdsa, index);
}

pub export fn DSA_DeleteAllItems(hdsa: usize) callconv(win_cc) void {
    core.dsaDeleteAllItems(hdsa);
}

pub export fn DSA_GetItemCount(hdsa: usize) callconv(win_cc) i32 {
    return core.dsaGetItemCount(hdsa);
}

// DPA API
pub export fn DPA_Create(c_item_grow: i32) callconv(win_cc) usize {
    return core.dpaCreate(c_item_grow);
}

pub export fn DPA_CreateEx(c_item_grow: i32, _: usize) callconv(win_cc) usize {
    return core.dpaCreate(c_item_grow);
}

pub export fn DPA_Destroy(hdpa: usize) callconv(win_cc) i32 {
    return core.dpaDestroy(hdpa);
}

pub export fn DPA_DestroyCallback(hdpa: usize, pfn_cb: ?*const fn (?*anyopaque, ?*anyopaque) callconv(win_cc) i32, p_data: ?*anyopaque) callconv(win_cc) void {
    if (pfn_cb) |cb| {
        const count = core.dpaGetPtrCount(hdpa);
        var i: i32 = 0;
        while (i < count) : (i += 1) {
            if (cb(core.dpaGetPtr(hdpa, i), p_data) == 0) break;
        }
    }
    _ = core.dpaDestroy(hdpa);
}

pub export fn DPA_GetPtr(hdpa: usize, index: isize) callconv(win_cc) ?*anyopaque {
    return core.dpaGetPtr(hdpa, index);
}

pub export fn DPA_SetPtr(hdpa: usize, index: i32, ptr: ?*anyopaque) callconv(win_cc) i32 {
    return core.dpaSetPtr(hdpa, index, ptr);
}

pub export fn DPA_InsertPtr(hdpa: usize, index: i32, ptr: ?*anyopaque) callconv(win_cc) i32 {
    return core.dpaInsertPtr(hdpa, index, ptr);
}

pub export fn DPA_DeletePtr(hdpa: usize, index: i32) callconv(win_cc) ?*anyopaque {
    return core.dpaDeletePtr(hdpa, index);
}

pub export fn DPA_DeleteAllPtrs(hdpa: usize) callconv(win_cc) i32 {
    return core.dpaDeleteAllPtrs(hdpa);
}

pub export fn DPA_GetPtrCount(hdpa: usize) callconv(win_cc) i32 {
    return core.dpaGetPtrCount(hdpa);
}

pub export fn DPA_GetPtrIndex(hdpa: usize, ptr: ?*const anyopaque) callconv(win_cc) i32 {
    return core.dpaGetPtrIndex(hdpa, ptr);
}

// Window Subclassing API
pub export fn SetWindowSubclass(hwnd: usize, pfn: ?core.SUBCLASSPROC, id: usize, ref_data: usize) callconv(win_cc) i32 {
    return core.setWindowSubclass(hwnd, pfn, id, ref_data);
}

pub export fn RemoveWindowSubclass(hwnd: usize, pfn: ?core.SUBCLASSPROC, id: usize) callconv(win_cc) i32 {
    return core.removeWindowSubclass(hwnd, pfn, id);
}

pub export fn GetWindowSubclass(hwnd: usize, pfn: ?core.SUBCLASSPROC, id: usize, out_ref: ?*usize) callconv(win_cc) i32 {
    return core.getWindowSubclass(hwnd, pfn, id, out_ref);
}

pub export fn DefSubclassProc(hwnd: usize, msg: u32, wparam: usize, lparam: isize) callconv(win_cc) isize {
    return core.defSubclassProc(hwnd, msg, wparam, lparam);
}

// TaskDialog, PropertySheet, Controls, Icons, ShadowText, FlatSB
pub export fn TaskDialog(_: usize, _: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, pn_button: ?*i32) callconv(win_cc) i32 {
    if (pn_button) |b| b.* = 1; // IDOK
    return abi.S_OK;
}

pub export fn TaskDialogIndirect(cfg: ?*const TASKDIALOGCONFIG_HEAD, pn_button: ?*i32, pn_radio: ?*i32, pf_verif: ?*i32) callconv(win_cc) i32 {
    if (cfg == null) return abi.E_INVALIDARG;
    if (pn_button) |b| b.* = 1; // IDOK
    if (pn_radio) |r| r.* = 0;
    if (pf_verif) |v| v.* = 0;
    return abi.S_OK;
}

pub export fn CreatePropertySheetPageA(lppsp: ?*const anyopaque) callconv(win_cc) usize {
    return if (lppsp != null) 0x4101 else 0;
}

pub export fn CreatePropertySheetPageW(lppsp: ?*const anyopaque) callconv(win_cc) usize {
    return if (lppsp != null) 0x4102 else 0;
}

pub export fn DestroyPropertySheetPage(hpage: usize) callconv(win_cc) i32 {
    return if (hpage != 0) 1 else 0;
}

pub export fn PropertySheetA(lppsh: ?*const anyopaque) callconv(win_cc) isize {
    return if (lppsh != null) 1 else -1;
}

pub export fn PropertySheetW(lppsh: ?*const anyopaque) callconv(win_cc) isize {
    return if (lppsh != null) 1 else -1;
}

pub export fn CreateToolbarEx(_: usize, _: u32, id: u32, _: i32, _: usize, _: usize, _: ?*const anyopaque, _: i32, _: i32, _: i32, _: i32, _: i32, _: u32) callconv(win_cc) usize {
    return 0x4200 + (id & 0xFF);
}

pub export fn CreateStatusWindowA(_: i32, _: ?[*:0]const u8, _: usize, id: u32) callconv(win_cc) usize {
    return 0x4300 + (id & 0xFF);
}

pub export fn CreateStatusWindowW(_: i32, _: ?[*:0]const u16, _: usize, id: u32) callconv(win_cc) usize {
    return 0x4300 + (id & 0xFF);
}

pub export fn CreateUpDownControl(_: u32, _: i32, _: i32, _: i32, _: i32, _: usize, id: i32, _: usize, _: usize, _: i32, _: i32, _: i32) callconv(win_cc) usize {
    return 0x4400 + (@as(usize, @intCast(id & 0xFF)));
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
    return 16; // nominal line height
}

pub export fn InitializeFlatSB(_: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn UninitializeFlatSB(_: usize) callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn FlatSB_GetScrollInfo(_: usize, _: i32, psi: ?*SCROLLINFO) callconv(win_cc) i32 {
    if (psi) |si| {
        si.nMin = 0;
        si.nMax = 100;
        si.nPage = 10;
        si.nPos = 0;
        si.nTrackPos = 0;
    }
    return 1;
}

pub export fn FlatSB_SetScrollInfo(_: usize, _: i32, psi: ?*const SCROLLINFO, _: i32) callconv(win_cc) i32 {
    return if (psi) |si| si.nPos else 0;
}

pub export fn FlatSB_GetScrollPos(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn FlatSB_SetScrollPos(_: usize, _: i32, pos: i32, _: i32) callconv(win_cc) i32 {
    return pos;
}

pub export fn FlatSB_GetScrollProp(_: usize, _: u32, pval: ?*isize) callconv(win_cc) i32 {
    if (pval) |v| v.* = 0;
    return 1;
}

pub export fn FlatSB_SetScrollProp(_: usize, _: u32, _: isize, _: i32) callconv(win_cc) i32 {
    return 1;
}

pub export fn FlatSB_GetScrollRange(_: usize, _: i32, pmin: ?*i32, pmax: ?*i32) callconv(win_cc) i32 {
    if (pmin) |a| a.* = 0;
    if (pmax) |b| b.* = 100;
    return 1;
}

pub export fn FlatSB_SetScrollRange(_: usize, _: i32, _: i32, _: i32, _: i32) callconv(win_cc) i32 {
    return 1;
}

pub export fn FlatSB_EnableScrollBar(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn FlatSB_ShowScrollBar(_: usize, _: i32, _: i32) callconv(win_cc) i32 {
    return 1;
}

test "Vodka PE comctl32 ImageList, DSA, DPA, and TaskDialog" {
    const icc = INITCOMMONCONTROLSEX{ .dwSize = @sizeOf(INITCOMMONCONTROLSEX), .dwICC = 0xFF };
    try std.testing.expectEqual(@as(i32, 1), InitCommonControlsEx(&icc));
    const il = ImageList_Create(16, 16, 0x20, 2, 2);
    try std.testing.expect(il != 0);
    try std.testing.expectEqual(@as(i32, 0), ImageList_ReplaceIcon(il, -1, 0xABCD));
    try std.testing.expectEqual(@as(i32, 1), ImageList_GetImageCount(il));
    try std.testing.expectEqual(@as(i32, 1), ImageList_Destroy(il));

    var btn: i32 = 0;
    try std.testing.expectEqual(abi.S_OK, TaskDialog(0, 0, null, null, null, 1, null, &btn));
    try std.testing.expectEqual(@as(i32, 1), btn);
}
