// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ole32.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// From-scratch COM apartment/class registry, IMalloc, in-memory IStream/ILockBytes/IStorage,
// Monikers/ROT, OLE clipboard/drag-drop, and STGMEDIUM lifecycle backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com/com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const Guid = core.Guid;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

// ============================================================================
// COM Apartment, GUID, Memory & Activation
// ============================================================================

pub export fn CoInitialize(reserved: ?*anyopaque) callconv(win_cc) i32 {
    return core.coInitializeEx(reserved, core.COINIT_APARTMENTTHREADED);
}

pub export fn CoInitializeEx(reserved: ?*anyopaque, coinit: u32) callconv(win_cc) i32 {
    return core.coInitializeEx(reserved, coinit);
}

pub export fn CoUninitialize() callconv(win_cc) void {
    core.coUninitialize();
}

pub export fn CoGetApartmentType(apt_type: ?*i32, apt_qual: ?*i32) callconv(win_cc) i32 {
    return core.coGetApartmentType(apt_type, apt_qual);
}

pub export fn CoGetCurrentProcess() callconv(win_cc) u32 {
    return core.coGetCurrentProcess();
}

pub export fn CoCreateGuid(pguid: ?*Guid) callconv(win_cc) i32 {
    return core.coCreateGuid(pguid);
}

pub export fn IsEqualGUID(a: ?*const Guid, b: ?*const Guid) callconv(win_cc) i32 {
    const ga = a orelse return 0;
    const gb = b orelse return 0;
    return if (ga.eql(gb.*)) 1 else 0;
}

pub export fn CLSIDFromString(lpsz: ?[*:0]const u16, pclsid: ?*Guid) callconv(win_cc) i32 {
    return core.clsidFromString(lpsz, pclsid);
}

pub export fn IIDFromString(lpsz: ?[*:0]const u16, lpiid: ?*Guid) callconv(win_cc) i32 {
    return core.iidFromString(lpsz, lpiid);
}

pub export fn CLSIDFromProgID(lpsz_progid: ?[*:0]const u16, lpclsid: ?*Guid) callconv(win_cc) i32 {
    return core.clsidFromString(lpsz_progid, lpclsid);
}

pub export fn CLSIDFromProgIDEx(lpsz_progid: ?[*:0]const u16, lpclsid: ?*Guid) callconv(win_cc) i32 {
    return core.clsidFromString(lpsz_progid, lpclsid);
}

pub export fn ProgIDFromCLSID(_: ?*const Guid, lplpsz_progid: ?*?[*]u16) callconv(win_cc) i32 {
    if (lplpsz_progid) |p| p.* = null;
    return core.REGDB_E_CLASSNOTREG;
}

pub export fn StringFromGUID2(rguid: ?*const Guid, lpsz: ?[*]u16, cch_max: i32) callconv(win_cc) i32 {
    return core.stringFromGuid2(rguid, lpsz, cch_max);
}

pub export fn StringFromCLSID(rclsid: ?*const Guid, lplpsz: ?*?[*]u16) callconv(win_cc) i32 {
    return core.stringFromClsid(rclsid, lplpsz);
}

pub export fn StringFromIID(riid: ?*const Guid, lplpsz: ?*?[*]u16) callconv(win_cc) i32 {
    return core.stringFromClsid(riid, lplpsz);
}

pub export fn CoTaskMemAlloc(cb: usize) callconv(win_cc) ?*anyopaque {
    return core.coTaskMemAlloc(cb);
}

pub export fn CoTaskMemRealloc(pv: ?*anyopaque, cb: usize) callconv(win_cc) ?*anyopaque {
    return core.coTaskMemRealloc(pv, cb);
}

pub export fn CoTaskMemFree(pv: ?*anyopaque) callconv(win_cc) void {
    core.coTaskMemFree(pv);
}

pub export fn CoGetMalloc(dw_mem_context: u32, pp_malloc: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.coGetMalloc(dw_mem_context, pp_malloc);
}

pub export fn CoCreateInstance(
    rclsid: ?*const Guid,
    p_unk_outer: ?*anyopaque,
    dw_cls_context: u32,
    riid: ?*const Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.coCreateInstance(rclsid, p_unk_outer, dw_cls_context, riid, ppv);
}

pub export fn CoCreateInstanceEx(
    rclsid: ?*const Guid,
    p_unk_outer: ?*anyopaque,
    dw_cls_context: u32,
    server_info: ?*anyopaque,
    dw_count: u32,
    p_results: ?[*]core.MULTI_QI,
) callconv(win_cc) i32 {
    return core.coCreateInstanceEx(rclsid, p_unk_outer, dw_cls_context, server_info, dw_count, p_results);
}

pub export fn CoGetClassObject(
    rclsid: ?*const Guid,
    dw_cls_context: u32,
    pv_reserved: ?*anyopaque,
    riid: ?*const Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.coGetClassObject(rclsid, dw_cls_context, pv_reserved, riid, ppv);
}

pub export fn CoRegisterClassObject(
    rclsid: ?*const Guid,
    p_unk: ?*anyopaque,
    dw_cls_context: u32,
    flags: u32,
    lpdw_register: ?*u32,
) callconv(win_cc) i32 {
    return core.coRegisterClassObject(rclsid, p_unk, dw_cls_context, flags, lpdw_register);
}

pub export fn CoRevokeClassObject(dw_register: u32) callconv(win_cc) i32 {
    return core.coRevokeClassObject(dw_register);
}

pub export fn CoResumeClassObjects() callconv(win_cc) i32 {
    return core.coResumeClassObjects();
}

pub export fn CoSuspendClassObjects() callconv(win_cc) i32 {
    return core.coSuspendClassObjects();
}

pub export fn CoFreeUnusedLibraries() callconv(win_cc) void {}

pub export fn CoFreeUnusedLibrariesEx(_: u32, _: u32) callconv(win_cc) void {}

pub export fn CoWaitForMultipleHandles(
    dw_flags: u32,
    dw_timeout: u32,
    c_handles: u32,
    p_handles: ?[*]const usize,
    lpdw_index: ?*u32,
) callconv(win_cc) i32 {
    return core.coWaitForMultipleHandles(dw_flags, dw_timeout, c_handles, p_handles, lpdw_index);
}

pub export fn CoIncrementMTAUsage(p_cookie: ?*usize) callconv(win_cc) i32 {
    return core.coIncrementMTAUsage(p_cookie);
}

pub export fn CoDecrementMTAUsage(cookie: usize) callconv(win_cc) i32 {
    return core.coDecrementMTAUsage(cookie);
}

pub export fn CoInitializeSecurity(
    _: ?*anyopaque,
    _: i32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoCreateFreeThreadedMarshaler(punk_outer: ?*anyopaque, ppunk_marshal: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppunk_marshal orelse return core.E_POINTER;
    out.* = punk_outer;
    if (punk_outer) |u| _ = core.unkAddRef(u);
    return core.S_OK;
}

pub export fn CoDisconnectObject(_: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoLockObjectExternal(p_unk: ?*anyopaque, f_lock: i32, _: i32) callconv(win_cc) i32 {
    const u = p_unk orelse return core.E_INVALIDARG;
    if (f_lock != 0) _ = core.unkAddRef(u) else _ = core.unkRelease(u);
    return core.S_OK;
}

pub export fn CoFileTimeNow(pft: ?*core.FILETIME) callconv(win_cc) i32 {
    const out = pft orelse return core.E_INVALIDARG;
    out.* = .{ .dwLowDateTime = 0x1D000000, .dwHighDateTime = 0x01DB0000 };
    return core.S_OK;
}

pub export fn CoBuildVersion() callconv(win_cc) u32 {
    return 0x00170000;
}

// ============================================================================
// OLE Storage, Streams, ILockBytes, Monikers & ROT
// ============================================================================

pub export fn CreateStreamOnHGlobal(hglobal: usize, delete_on_release: i32, ppstm: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createStreamOnHGlobal(hglobal, delete_on_release, ppstm);
}

pub export fn GetHGlobalFromStream(pstm: ?*anyopaque, phglobal: ?*usize) callconv(win_cc) i32 {
    return core.getHGlobalFromStream(pstm, phglobal);
}

pub export fn CreateILockBytesOnHGlobal(hglobal: usize, delete_on_release: i32, pplkbyt: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createILockBytesOnHGlobal(hglobal, delete_on_release, pplkbyt);
}

pub export fn GetHGlobalFromILockBytes(plkbyt: ?*anyopaque, phglobal: ?*usize) callconv(win_cc) i32 {
    return core.getHGlobalFromILockBytes(plkbyt, phglobal);
}

pub export fn StgCreateDocfile(pwcs_name: ?[*:0]const u16, grf_mode: u32, reserved: u32, ppstg_open: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.stgCreateDocfile(pwcs_name, grf_mode, reserved, ppstg_open);
}

pub export fn StgCreateDocfileOnILockBytes(_: ?*anyopaque, grf_mode: u32, reserved: u32, ppstg_open: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.stgCreateDocfile(null, grf_mode, reserved, ppstg_open);
}

pub export fn StgOpenStorage(
    pwcs_name: ?[*:0]const u16,
    pstg_priority: ?*anyopaque,
    grf_mode: u32,
    snb_exclude: ?*anyopaque,
    reserved: u32,
    ppstg_open: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.stgOpenStorage(pwcs_name, pstg_priority, grf_mode, snb_exclude, reserved, ppstg_open);
}

pub export fn StgOpenStorageEx(
    pwcs_name: ?[*:0]const u16,
    grf_mode: u32,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*const Guid,
    pp_object_open: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.stgOpenStorage(pwcs_name, null, grf_mode, null, 0, pp_object_open);
}

pub export fn StgCreateStorageEx(
    pwcs_name: ?[*:0]const u16,
    grf_mode: u32,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*const Guid,
    pp_object_open: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.stgCreateDocfile(pwcs_name, grf_mode, 0, pp_object_open);
}

pub export fn StgIsStorageFile(pwcs_name: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.stgIsStorageFile(pwcs_name);
}

pub export fn StgIsStorageILockBytes(plkbyt: ?*anyopaque) callconv(win_cc) i32 {
    return if (plkbyt != null) core.S_FALSE else core.STG_E_INVALIDPOINTER;
}

pub export fn ReadClassStg(pstg: ?*anyopaque, pclsid: ?*Guid) callconv(win_cc) i32 {
    return core.readClassStg(pstg, pclsid);
}

pub export fn WriteClassStg(pstg: ?*anyopaque, rclsid: ?*const Guid) callconv(win_cc) i32 {
    return core.writeClassStg(pstg, rclsid);
}

pub export fn ReadClassStm(pstm: ?*anyopaque, pclsid: ?*Guid) callconv(win_cc) i32 {
    return core.readClassStm(pstm, pclsid);
}

pub export fn WriteClassStm(pstm: ?*anyopaque, rclsid: ?*const Guid) callconv(win_cc) i32 {
    return core.writeClassStm(pstm, rclsid);
}

pub export fn CreateBindCtx(reserved: u32, ppbc: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createBindCtx(reserved, ppbc);
}

pub export fn CreateFileMoniker(lpsz_path: ?[*:0]const u16, ppmk: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createFileMoniker(lpsz_path, ppmk);
}

pub export fn CreateItemMoniker(lpsz_delim: ?[*:0]const u16, lpsz_item: ?[*:0]const u16, ppmk: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createItemMoniker(lpsz_delim, lpsz_item, ppmk);
}

pub export fn CreateGenericComposite(pmk_first: ?*anyopaque, pmk_rest: ?*anyopaque, ppmk_comp: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppmk_comp orelse return core.E_POINTER;
    out.* = pmk_rest orelse pmk_first;
    if (out.*) |o| _ = core.unkAddRef(o);
    return core.S_OK;
}

pub export fn CreatePointerMoniker(_: ?*anyopaque, ppmk: ?*?*anyopaque) callconv(win_cc) i32 {
    const dummy = [_:0]u16{ 'p', 't', 'r' };
    return core.createItemMoniker(null, &dummy, ppmk);
}

pub export fn GetRunningObjectTable(reserved: u32, pprot: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.getRunningObjectTable(reserved, pprot);
}

// ============================================================================
// OLE Lifecycle, Clipboard, DragDrop, Embedding & PropVariant
// ============================================================================

pub export fn OleInitialize(reserved: ?*anyopaque) callconv(win_cc) i32 {
    return core.oleInitialize(reserved);
}

pub export fn OleUninitialize() callconv(win_cc) void {
    core.oleUninitialize();
}

pub export fn OleBuildVersion() callconv(win_cc) u32 {
    return 0x00170000;
}

pub export fn OleGetClipboard(pp_data_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.oleGetClipboard(pp_data_obj);
}

pub export fn OleSetClipboard(p_data_obj: ?*anyopaque) callconv(win_cc) i32 {
    return core.oleSetClipboard(p_data_obj);
}

pub export fn OleFlushClipboard() callconv(win_cc) i32 {
    return core.oleFlushClipboard();
}

pub export fn OleIsCurrentClipboard(p_data_obj: ?*anyopaque) callconv(win_cc) i32 {
    return core.oleIsCurrentClipboard(p_data_obj);
}

pub export fn RegisterDragDrop(hwnd: usize, p_drop_target: ?*anyopaque) callconv(win_cc) i32 {
    return core.registerDragDrop(hwnd, p_drop_target);
}

pub export fn RevokeDragDrop(hwnd: usize) callconv(win_cc) i32 {
    return core.revokeDragDrop(hwnd);
}

pub export fn DoDragDrop(p_data_obj: ?*anyopaque, p_drop_source: ?*anyopaque, dw_ok_effects: u32, pdw_effect: ?*u32) callconv(win_cc) i32 {
    return core.doDragDrop(p_data_obj, p_drop_source, dw_ok_effects, pdw_effect);
}

pub export fn ReleaseStgMedium(p_med: ?*core.STGMEDIUM) callconv(win_cc) void {
    core.releaseStgMedium(p_med);
}

pub export fn OleSaveToStream(_: ?*anyopaque, pstm: ?*anyopaque) callconv(win_cc) i32 {
    if (pstm == null) return core.E_INVALIDARG;
    return core.S_OK;
}

pub export fn OleLoadFromStream(pstm: ?*anyopaque, riid: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    if (pstm == null or riid == null or ppv == null) return core.E_INVALIDARG;
    var clsid: Guid = .{};
    const hr = core.readClassStm(pstm, &clsid);
    if (hr != core.S_OK) return hr;
    return core.coCreateInstance(&clsid, null, 1, riid, ppv);
}

pub export fn OleCreate(
    rclsid: ?*const Guid,
    riid: ?*const Guid,
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.coCreateInstance(rclsid, null, 1, riid, ppv);
}

pub export fn OleCreateFromFile(
    rclsid: ?*const Guid,
    _: ?[*:0]const u16,
    riid: ?*const Guid,
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.coCreateInstance(rclsid, null, 1, riid, ppv);
}

pub export fn OleRun(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn OleIsRunning(_: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn OleLockRunning(_: ?*anyopaque, _: i32, _: i32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn OleSetContainedObject(_: ?*anyopaque, _: i32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn OleDraw(_: ?*anyopaque, _: u32, _: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn OleSave(_: ?*anyopaque, pstg: ?*anyopaque, _: i32) callconv(win_cc) i32 {
    if (pstg == null) return core.E_INVALIDARG;
    return core.S_OK;
}

pub export fn OleLoad(pstg: ?*anyopaque, riid: ?*const Guid, _: ?*anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    var clsid: Guid = .{};
    const hr = core.readClassStg(pstg, &clsid);
    if (hr != core.S_OK) return hr;
    return core.coCreateInstance(&clsid, null, 1, riid, ppv);
}

pub export fn PropVariantClear(pvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.propVariantClear(pvar);
}

pub export fn PropVariantCopy(dst: ?*core.PROPVARIANT, src: ?*const core.PROPVARIANT) callconv(win_cc) i32 {
    return core.propVariantCopy(dst, src);
}

pub export fn FreePropVariantArray(c_variants: u32, rgvars: ?[*]core.PROPVARIANT) callconv(win_cc) i32 {
    const arr = rgvars orelse return core.E_INVALIDARG;
    for (0..c_variants) |i| _ = core.propVariantClear(&arr[i]);
    return core.S_OK;
}

pub export fn DllGetClassObject(_: ?*const Guid, _: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

test "Vodka PE ole32 COM init, GUID, Stream & Clipboard" {
    try std.testing.expectEqual(@as(i32, 0), CoInitializeEx(null, 0));
    var g1: Guid = undefined;
    try std.testing.expectEqual(core.S_OK, CoCreateGuid(&g1));
    try std.testing.expectEqual(@as(i32, 1), IsEqualGUID(&g1, &g1));
    var stm: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateStreamOnHGlobal(0, 1, &stm));
    try std.testing.expect(stm != null);
    _ = core.unkRelease(stm);
    CoUninitialize();
}
