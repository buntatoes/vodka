// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE combase.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch COM apartment/lifetime, class registry, marshaling, IMalloc,
// in-memory IStream, PROPVARIANT, and WinRT HSTRING/Ro* runtime backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com/com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

// ============================================================================
// COM Apartment, Lifetime & Memory
// ============================================================================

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

pub export fn CoCreateGuid(pguid: ?*core.Guid) callconv(win_cc) i32 {
    return core.coCreateGuid(pguid);
}

pub export fn CLSIDFromString(lpsz: ?[*:0]const u16, pclsid: ?*core.Guid) callconv(win_cc) i32 {
    return core.clsidFromString(lpsz, pclsid);
}

pub export fn IIDFromString(lpsz: ?[*:0]const u16, lpiid: ?*core.Guid) callconv(win_cc) i32 {
    return core.iidFromString(lpsz, lpiid);
}

pub export fn CLSIDFromProgID(lpsz_progid: ?[*:0]const u16, lpclsid: ?*core.Guid) callconv(win_cc) i32 {
    if (lpsz_progid == null or lpclsid == null) return core.E_INVALIDARG;
    return core.clsidFromString(lpsz_progid, lpclsid);
}

pub export fn CLSIDFromProgIDEx(lpsz_progid: ?[*:0]const u16, lpclsid: ?*core.Guid) callconv(win_cc) i32 {
    return CLSIDFromProgID(lpsz_progid, lpclsid);
}

pub export fn StringFromGUID2(rguid: ?*const core.Guid, lpsz: ?[*]u16, cch_max: i32) callconv(win_cc) i32 {
    return core.stringFromGuid2(rguid, lpsz, cch_max);
}

pub export fn StringFromCLSID(rclsid: ?*const core.Guid, lplpsz: ?*?[*]u16) callconv(win_cc) i32 {
    return core.stringFromClsid(rclsid, lplpsz);
}

pub export fn StringFromIID(riid: ?*const core.Guid, lplpsz: ?*?[*]u16) callconv(win_cc) i32 {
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
    rclsid: ?*const core.Guid,
    p_unk_outer: ?*anyopaque,
    dw_cls_context: u32,
    riid: ?*const core.Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.coCreateInstance(rclsid, p_unk_outer, dw_cls_context, riid, ppv);
}

pub export fn CoCreateInstanceEx(
    rclsid: ?*const core.Guid,
    p_unk_outer: ?*anyopaque,
    dw_cls_context: u32,
    server_info: ?*anyopaque,
    dw_count: u32,
    p_results: ?[*]core.MULTI_QI,
) callconv(win_cc) i32 {
    return core.coCreateInstanceEx(rclsid, p_unk_outer, dw_cls_context, server_info, dw_count, p_results);
}

pub export fn CoCreateInstanceFromApp(
    rclsid: ?*const core.Guid,
    p_unk_outer: ?*anyopaque,
    dw_cls_context: u32,
    reserved: ?*anyopaque,
    dw_count: u32,
    p_results: ?[*]core.MULTI_QI,
) callconv(win_cc) i32 {
    return core.coCreateInstanceEx(rclsid, p_unk_outer, dw_cls_context, reserved, dw_count, p_results);
}

pub export fn CoGetClassObject(
    rclsid: ?*const core.Guid,
    dw_cls_context: u32,
    pv_reserved: ?*anyopaque,
    riid: ?*const core.Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.coGetClassObject(rclsid, dw_cls_context, pv_reserved, riid, ppv);
}

pub export fn CoRegisterClassObject(
    rclsid: ?*const core.Guid,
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

pub export fn CoAddRefServerProcess() callconv(win_cc) u32 {
    return core.coAddRefServerProcess();
}

pub export fn CoReleaseServerProcess() callconv(win_cc) u32 {
    return core.coReleaseServerProcess();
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

pub export fn CoFileTimeNow(pft: ?*core.FILETIME) callconv(win_cc) i32 {
    const out = pft orelse return core.E_INVALIDARG;
    out.* = .{ .dwLowDateTime = 0x1D000000, .dwHighDateTime = 0x01DB0000 };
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

pub export fn CoCreateFreeThreadedMarshaler(punk_outer: ?*anyopaque, ppunk_marshal: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppunk_marshal orelse return core.E_POINTER;
    out.* = punk_outer;
    if (punk_outer) |u| _ = core.unkAddRef(u);
    return core.S_OK;
}

pub export fn CoMarshalInterThreadInterfaceInStream(
    _: ?*const core.Guid,
    p_unk: ?*anyopaque,
    pp_stm: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_stm orelse return core.E_INVALIDARG;
    const hr = core.createStreamOnHGlobal(0, 1, out);
    if (hr != core.S_OK) return hr;
    if (p_unk) |u| {
        _ = core.unkAddRef(u);
        var ptr_val: usize = @intFromPtr(u);
        const obj: *const core.ComObject = @ptrCast(@alignCast(out.*.?));
        const vtbl: *const core.IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        var put: u32 = 0;
        _ = vtbl.Write(out.*.?, &ptr_val, @sizeOf(usize), &put);
        _ = vtbl.Seek(out.*.?, 0, core.STREAM_SEEK_SET, null);
    }
    return core.S_OK;
}

pub export fn CoGetInterfaceAndReleaseStream(
    p_stm: ?*anyopaque,
    riid: ?*const core.Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    out.* = null;
    const stm = p_stm orelse return core.E_INVALIDARG;
    defer _ = core.unkRelease(stm);
    const obj: *const core.ComObject = @ptrCast(@alignCast(stm));
    const vtbl: *const core.IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var ptr_val: usize = 0;
    var got: u32 = 0;
    _ = vtbl.Read(stm, &ptr_val, @sizeOf(usize), &got);
    if (got != @sizeOf(usize) or ptr_val == 0) return core.E_FAIL;
    const target: *anyopaque = @ptrFromInt(ptr_val);
    const hr = core.unkQueryInterface(target, riid, out);
    _ = core.unkRelease(target);
    return hr;
}

pub export fn CoGetTreatAsClass(clsid_old: ?*const core.Guid, pclsid_new: ?*core.Guid) callconv(win_cc) i32 {
    const out = pclsid_new orelse return core.E_INVALIDARG;
    const old = clsid_old orelse return core.E_INVALIDARG;
    out.* = old.*;
    return core.S_FALSE;
}

pub export fn CoTreatAsClass(_: ?*const core.Guid, _: ?*const core.Guid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoRegisterPSClsid(_: ?*const core.Guid, _: ?*const core.Guid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoGetPSClsid(_: ?*const core.Guid, pclsid: ?*core.Guid) callconv(win_cc) i32 {
    if (pclsid) |p| p.* = core.GUID_NULL;
    return core.REGDB_E_CLASSNOTREG;
}

pub export fn CoRegisterMallocSpy(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoRevokeMallocSpy() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CoRegisterMessageFilter(_: ?*anyopaque, prev: ?*?*anyopaque) callconv(win_cc) i32 {
    if (prev) |p| p.* = null;
    return core.S_OK;
}

pub export fn CoGetCallContext(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn CoGetObjectContext(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn CoGetContextToken(p_token: ?*usize) callconv(win_cc) i32 {
    const out = p_token orelse return core.E_POINTER;
    out.* = 1;
    return core.S_OK;
}

pub export fn CoGetCallerTID(p_tid: ?*u32) callconv(win_cc) i32 {
    const out = p_tid orelse return core.E_POINTER;
    out.* = 1;
    return core.S_FALSE;
}

pub export fn CoGetCurrentLogicalThreadId(pguid: ?*core.Guid) callconv(win_cc) i32 {
    return core.coCreateGuid(pguid);
}

pub export fn CreateStreamOnHGlobal(hglobal: usize, delete_on_release: i32, ppstm: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createStreamOnHGlobal(hglobal, delete_on_release, ppstm);
}

pub export fn GetHGlobalFromStream(pstm: ?*anyopaque, phglobal: ?*usize) callconv(win_cc) i32 {
    return core.getHGlobalFromStream(pstm, phglobal);
}

pub export fn CreateErrorInfo(pperr: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createErrorInfo(pperr);
}

pub export fn SetErrorInfo(dw_reserved: u32, perr: ?*anyopaque) callconv(win_cc) i32 {
    return core.setErrorInfo(dw_reserved, perr);
}

pub export fn GetErrorInfo(dw_reserved: u32, pperr: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.getErrorInfo(dw_reserved, pperr);
}

pub export fn CoCreateErrorInfo(pperr: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createErrorInfo(pperr);
}

pub export fn CoSetErrorInfo(dw_reserved: u32, perr: ?*anyopaque) callconv(win_cc) i32 {
    return core.setErrorInfo(dw_reserved, perr);
}

pub export fn CoGetErrorInfo(dw_reserved: u32, pperr: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.getErrorInfo(dw_reserved, pperr);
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

// ============================================================================
// WinRT Runtime & HSTRING
// ============================================================================

pub export fn RoInitialize(init_type: u32) callconv(win_cc) i32 {
    return core.roInitialize(init_type);
}

pub export fn RoUninitialize() callconv(win_cc) void {
    core.roUninitialize();
}

pub export fn WindowsCreateString(source: ?[*]const u16, length: u32, out_str: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.windowsCreateString(source, length, out_str);
}

pub export fn WindowsCreateStringReference(
    source: ?[*]const u16,
    length: u32,
    header: ?*core.HSTRING_HEADER,
    out_str: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.windowsCreateStringReference(source, length, header, out_str);
}

pub export fn WindowsDeleteString(hstr: ?*anyopaque) callconv(win_cc) i32 {
    return core.windowsDeleteString(hstr);
}

pub export fn WindowsGetStringRawBuffer(hstr: ?*anyopaque, length_out: ?*u32) callconv(win_cc) [*:0]const u16 {
    return core.windowsGetStringRawBuffer(hstr, length_out);
}

pub export fn WindowsGetStringLen(hstr: ?*anyopaque) callconv(win_cc) u32 {
    return core.windowsGetStringLen(hstr);
}

pub export fn WindowsIsStringEmpty(hstr: ?*anyopaque) callconv(win_cc) i32 {
    return core.windowsIsStringEmpty(hstr);
}

pub export fn WindowsDuplicateString(hstr: ?*anyopaque, out_str: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.windowsDuplicateString(hstr, out_str);
}

pub export fn WindowsCompareStringOrdinal(s1: ?*anyopaque, s2: ?*anyopaque, result: ?*i32) callconv(win_cc) i32 {
    return core.windowsCompareStringOrdinal(s1, s2, result);
}

pub export fn WindowsConcatString(s1: ?*anyopaque, s2: ?*anyopaque, out_str: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.windowsConcatString(s1, s2, out_str);
}

pub export fn RoGetActivationFactory(_: ?*anyopaque, _: ?*const core.Guid, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    if (factory) |f| f.* = null;
    return core.REGDB_E_CLASSNOTREG;
}

pub export fn RoActivateInstance(_: ?*anyopaque, instance: ?*?*anyopaque) callconv(win_cc) i32 {
    if (instance) |inst| inst.* = null;
    return core.REGDB_E_CLASSNOTREG;
}

pub export fn RoOriginateError(_: i32, _: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn RoOriginateErrorW(_: i32, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return 1;
}

pub export fn GetRestrictedErrorInfo(pp_info: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_info) |p| p.* = null;
    return core.S_FALSE;
}

pub export fn SetRestrictedErrorInfo(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

test "Vodka PE combase WinRT/COM lifecycle & HSTRING" {
    try std.testing.expectEqual(@as(i32, 0), RoInitialize(1));
    const txt = [_:0]u16{ 'V', 'o', 'd', 'k', 'a' };
    var hs: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, WindowsCreateString(&txt, 5, &hs));
    try std.testing.expectEqual(@as(u32, 5), WindowsGetStringLen(hs));
    try std.testing.expectEqual(core.S_OK, WindowsDeleteString(hs));
    RoUninitialize();
}
