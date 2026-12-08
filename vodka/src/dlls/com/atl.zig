// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE atl.dll (ATL 3.0; x86_64, i386, aarch64 Windows PE).
// From-scratch Active Template Library runtime backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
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

pub export fn AtlGetVersion(_: ?*anyopaque) callconv(win_cc) u32 {
    return 0x0300;
}

pub export fn AtlAxWinInit() callconv(win_cc) i32 {
    return core.atlAxWinInit();
}

pub export fn AtlCreateTargetDC(hdc: usize, _: ?*const anyopaque) callconv(win_cc) usize {
    return if (hdc != 0) hdc else 1;
}

pub export fn AtlHiMetricToPixel(lp_hi: ?*const core.SIZE, lp_px: ?*core.SIZE) callconv(win_cc) void {
    core.atlHiMetricToPixel(lp_hi, lp_px);
}

pub export fn AtlPixelToHiMetric(lp_px: ?*const core.SIZE, lp_hi: ?*core.SIZE) callconv(win_cc) void {
    core.atlPixelToHiMetric(lp_px, lp_hi);
}

pub export fn AtlComPtrAssign(pp: ?*?*anyopaque, lp: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return core.atlComPtrAssign(pp, lp);
}

pub export fn AtlComQIPtrAssign(pp: ?*?*anyopaque, lp: ?*anyopaque, riid: ?*const core.Guid) callconv(win_cc) ?*anyopaque {
    return core.atlComQIPtrAssign(pp, lp, riid);
}

pub export fn AtlInternalQueryInterface(p_this: ?*anyopaque, _: ?*const anyopaque, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    out.* = null;
    if (p_this == null or riid == null) return core.E_INVALIDARG;
    if (riid.?.eql(core.IID_IUnknown)) {
        out.* = p_this;
        _ = core.unkAddRef(p_this);
        return core.S_OK;
    }
    return core.E_NOINTERFACE;
}

pub export fn AtlAdvise(_: ?*anyopaque, _: ?*anyopaque, _: ?*const core.Guid, pdw: ?*u32) callconv(win_cc) i32 {
    if (pdw) |p| p.* = 1;
    return core.S_OK;
}

pub export fn AtlUnadvise(_: ?*anyopaque, _: ?*const core.Guid, _: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlFreeMarshalStream(pstm: ?*anyopaque) callconv(win_cc) i32 {
    if (pstm) |s| _ = core.unkRelease(s);
    return core.S_OK;
}

pub export fn AtlMarshalPtrInProc(p_unk: ?*anyopaque, _: ?*const core.Guid, ppstm: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppstm orelse return core.E_INVALIDARG;
    const hr = core.createStreamOnHGlobal(0, 1, out);
    if (hr != core.S_OK) return hr;
    if (p_unk) |u| _ = core.unkAddRef(u);
    return core.S_OK;
}

pub export fn AtlUnmarshalPtr(pstm: ?*anyopaque, _: ?*const core.Guid, pp_unk: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_unk) |p| p.* = null;
    if (pstm == null) return core.E_INVALIDARG;
    return core.E_NOINTERFACE;
}

pub export fn AtlModuleInit(pm: ?*anyopaque, _: ?*anyopaque, _: usize) callconv(win_cc) i32 {
    return if (pm != null) core.S_OK else core.E_INVALIDARG;
}

pub export fn AtlModuleTerm(pm: ?*anyopaque) callconv(win_cc) i32 {
    return if (pm != null) core.S_OK else core.E_INVALIDARG;
}

pub export fn AtlModuleGetClassObject(_: ?*anyopaque, _: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn AtlModuleRegisterClassObjects(_: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlModuleRevokeClassObjects(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlModuleRegisterServer(_: ?*anyopaque, _: i32, _: ?*const core.Guid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlModuleUnregisterServer(_: ?*anyopaque, _: ?*const core.Guid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlModuleUnregisterServerEx(_: ?*anyopaque, _: i32, _: ?*const core.Guid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlModuleRegisterTypeLib(_: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlModuleLoadTypeLib(_: ?*anyopaque, _: ?[*:0]const u16, pbstr_path: ?*?core.BSTR, pptlib: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pbstr_path) |b| b.* = null;
    if (pptlib) |t| t.* = null;
    return core.TYPE_E_CANTLOADLIBRARY;
}

pub export fn AtlModuleUpdateRegistryFromResourceD(_: ?*anyopaque, _: ?[*:0]const u16, _: i32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlModuleAddCreateWndData(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}

pub export fn AtlModuleExtractCreateWndData(_: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn AtlModuleRegisterWndClassInfoA(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u16 {
    return 1;
}

pub export fn AtlModuleRegisterWndClassInfoW(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u16 {
    return 1;
}

pub export fn AtlModuleAddTermFunc(_: ?*anyopaque, _: ?*const anyopaque, _: usize) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlWaitWithMessageLoop(_: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn AtlAxCreateControl(_: ?[*:0]const u16, _: usize, _: ?*anyopaque, pp_unk: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_unk) |p| p.* = null;
    return core.S_OK;
}

pub export fn AtlAxCreateControlEx(_: ?[*:0]const u16, _: usize, _: ?*anyopaque, pp_unk_cont: ?*?*anyopaque, pp_unk_ctrl: ?*?*anyopaque, _: ?*const core.Guid, _: ?*anyopaque) callconv(win_cc) i32 {
    if (pp_unk_cont) |p| p.* = null;
    if (pp_unk_ctrl) |p| p.* = null;
    return core.S_OK;
}

pub export fn AtlAxAttachControl(_: ?*anyopaque, _: usize, pp_unk_cont: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_unk_cont) |p| p.* = null;
    return core.S_OK;
}

pub export fn AtlAxGetControl(_: usize, pp_unk: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_unk) |p| p.* = null;
    return core.E_FAIL;
}

pub export fn AtlAxGetHost(_: usize, pp_unk: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_unk) |p| p.* = null;
    return core.E_FAIL;
}

pub export fn AtlAxDialogBoxA(_: usize, _: ?[*:0]const u8, _: usize, _: ?*const anyopaque, _: isize) callconv(win_cc) isize {
    return 0;
}

pub export fn AtlAxDialogBoxW(_: usize, _: ?[*:0]const u16, _: usize, _: ?*const anyopaque, _: isize) callconv(win_cc) isize {
    return 0;
}

pub export fn AtlAxCreateDialogA(_: usize, _: ?[*:0]const u8, _: usize, _: ?*const anyopaque, _: isize) callconv(win_cc) usize {
    return 0;
}

pub export fn AtlAxCreateDialogW(_: usize, _: ?[*:0]const u16, _: usize, _: ?*const anyopaque, _: isize) callconv(win_cc) usize {
    return 0;
}

pub export fn AtlRegisterClassCategoriesHelper(_: ?*const core.Guid, _: ?*const anyopaque, _: i32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlIPersistStreamInit_Load(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlIPersistStreamInit_Save(_: ?*anyopaque, _: i32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlIPersistPropertyBag_Load(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlIPersistPropertyBag_Save(_: ?*anyopaque, _: i32, _: i32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AtlGetObjectSourceInterface(_: ?*anyopaque, plibid: ?*core.Guid, piid: ?*core.Guid, pdw_maj: ?*u16, pdw_min: ?*u16) callconv(win_cc) i32 {
    if (plibid) |g| g.* = core.GUID_NULL;
    if (piid) |g| g.* = core.GUID_NULL;
    if (pdw_maj) |m| m.* = 0;
    if (pdw_min) |m| m.* = 0;
    return core.E_NOINTERFACE;
}

test "Vodka PE atl.dll version, HiMetric & AxWinInit" {
    try std.testing.expectEqual(@as(u32, 0x0300), AtlGetVersion(null));
    try std.testing.expectEqual(@as(i32, 1), AtlAxWinInit());
    const px = core.SIZE{ .cx = 96, .cy = 96 };
    var hi = core.SIZE{};
    AtlPixelToHiMetric(&px, &hi);
    try std.testing.expectEqual(@as(i32, 2540), hi.cx);
    var back = core.SIZE{};
    AtlHiMetricToPixel(&hi, &back);
    try std.testing.expectEqual(@as(i32, 96), back.cx);
}
