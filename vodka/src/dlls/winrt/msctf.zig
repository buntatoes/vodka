// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msctf.dll (x86_64, i386, aarch64).
// From-scratch Text Services Framework (TSF) COM server and TF_* APIs.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = core.CLSID_TF_ThreadMgr, .iid = core.IID_ITfThreadMgr, .instance = &core.g_tf_thread_mgr_obj },
        .{ .clsid = core.CLSID_TF_InputProcessorProfiles, .iid = core.IID_ITfInputProcessorProfiles, .instance = &core.g_tf_ipp_obj },
        .{ .clsid = core.CLSID_TF_CategoryMgr, .iid = core.IID_ITfCategoryMgr, .instance = &core.g_tf_cat_mgr_obj },
        .{ .clsid = core.CLSID_TF_DisplayAttributeMgr, .iid = core.IID_ITfDisplayAttributeMgr, .instance = &core.g_tf_display_attr_mgr_obj },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn TF_CreateThreadMgr(pptim: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfCreateThreadMgr(pptim);
}

pub export fn TF_GetThreadMgr(pptim: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfGetThreadMgr(pptim);
}

pub export fn TF_CreateInputProcessorProfiles(ppipr: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfCreateInputProcessorProfiles(ppipr);
}

pub export fn TF_CreateCategoryMgr(ppcat: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfCreateCategoryMgr(ppcat);
}

pub export fn TF_CreateDisplayAttributeMgr(ppdam: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfCreateDisplayAttributeMgr(ppdam);
}

pub export fn TF_CreateLangBarMgr(pppbm: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfCreateLangBarMgr(pppbm);
}

pub export fn TF_CreateLangBarItemMgr(pplbim: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfCreateLangBarItemMgr(pplbim);
}

pub export fn SetInputScope(hwnd: usize, input_scope: i32) callconv(win_cc) i32 {
    return core.setInputScope(hwnd, input_scope);
}

pub export fn SetInputScopes(
    hwnd: usize,
    input_scopes: ?[*]const i32,
    count: u32,
    _: ?*const anyopaque,
    _: u32,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
) callconv(win_cc) i32 {
    if (hwnd == 0) return core.E_INVALIDARG;
    if (input_scopes != null and count > 0) {
        return core.setInputScope(hwnd, input_scopes.?[0]);
    }
    return core.S_OK;
}

pub export fn SetInputScopeXML(_: usize, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn TF_GetInputScope(hwnd: usize, scope_out: ?*i32) callconv(win_cc) i32 {
    if (scope_out) |s| s.* = core.getInputScope(hwnd);
    return core.S_OK;
}

pub export fn TF_InitMlngInfo() callconv(win_cc) i32 { return core.S_OK; }
pub export fn TF_InvalidAssemblyListCacheIfExist() callconv(win_cc) i32 { return core.S_OK; }
pub export fn TF_InvalidAssemblyListCache() callconv(win_cc) i32 { return core.S_OK; }
pub export fn TF_MlngInfoCount() callconv(win_cc) u32 { return 1; }
pub export fn TF_IsCtfmonRunning() callconv(win_cc) i32 { return 0; }
pub export fn TF_IsInMarshaling(_: u32) callconv(win_cc) i32 { return 0; }
pub export fn TF_CUASAppFix(_: ?[*:0]const u16) callconv(win_cc) i32 { return core.S_OK; }
pub export fn TF_CheckThreadInputIdle(_: u32, _: u32) callconv(win_cc) i32 { return 0; }
pub export fn TF_ClearLangBarAddIns(_: ?*const core.Guid) callconv(win_cc) i32 { return core.S_OK; }
pub export fn TF_CreateCicLoadMutex(_: ?*i32) callconv(win_cc) ?*anyopaque { return null; }
pub export fn TF_DllDetachInOther() callconv(win_cc) i32 { return core.S_OK; }
pub export fn TF_GetGlobalCompartment(pp: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.tfCreateDisplayAttributeMgr(pp);
}
pub export fn TF_GetLangIcon(_: u16, _: ?[*]u16, _: u32) callconv(win_cc) ?*anyopaque { return null; }
pub export fn TF_GetMlngHKL(_: u32, hkl: ?*usize, _: ?[*]u16, _: u32) callconv(win_cc) i32 {
    if (hkl) |h| h.* = 0x04090409;
    return 1;
}
pub export fn TF_GetMlngIconIndex(_: u32) callconv(win_cc) i32 { return 0; }
pub export fn TF_GetThreadFlags(_: u32, f1: ?*u32, f2: ?*u32, f3: ?*u32) callconv(win_cc) i32 {
    if (f1) |p| p.* = 0;
    if (f2) |p| p.* = 0;
    if (f3) |p| p.* = 0;
    return 1;
}
pub export fn TF_InatExtractIcon(_: u16) callconv(win_cc) ?*anyopaque { return null; }
pub export fn TF_InitSystem() callconv(win_cc) i32 { return core.S_OK; }
pub export fn TF_RunInputCPL() callconv(win_cc) i32 { return core.S_OK; }

test "msctf TF_CreateThreadMgr, InputProcessorProfiles, CategoryMgr, DisplayAttributeMgr" {
    var tm: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, TF_CreateThreadMgr(&tm));
    try std.testing.expect(tm != null);

    var ipp: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, TF_CreateInputProcessorProfiles(&ipp));
    try std.testing.expect(ipp != null);
    const ipp_obj: *core.ComObject = @ptrCast(@alignCast(ipp.?));
    const ipp_vtbl: *const core.ITfInputProcessorProfilesVtbl = @ptrCast(@alignCast(ipp_obj.lpVtbl));
    var lang: u16 = 0;
    try std.testing.expectEqual(core.S_OK, ipp_vtbl.GetCurrentLanguage(ipp_obj, &lang));
    try std.testing.expectEqual(@as(u16, 0x0409), lang);

    var cat: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, TF_CreateCategoryMgr(&cat));
    const cat_obj: *core.ComObject = @ptrCast(@alignCast(cat.?));
    const cat_vtbl: *const core.ITfCategoryMgrVtbl = @ptrCast(@alignCast(cat_obj.lpVtbl));
    var atom: u32 = 0;
    try std.testing.expectEqual(core.S_OK, cat_vtbl.RegisterGUID(cat_obj, &core.IID_ITfThreadMgr, &atom));
    try std.testing.expect(atom > 0);
    var roundtrip: core.Guid = undefined;
    try std.testing.expectEqual(core.S_OK, cat_vtbl.GetGUID(cat_obj, atom, &roundtrip));
    try std.testing.expect(roundtrip.eql(core.IID_ITfThreadMgr));

    var dam: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, TF_CreateDisplayAttributeMgr(&dam));
    try std.testing.expect(dam != null);
}
