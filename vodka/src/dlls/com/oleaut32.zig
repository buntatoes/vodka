// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE oleaut32.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch OLE Automation: BSTR, VARIANT, SAFEARRAY, Date/Time, scalar
// conversions, IDispatch/ITypeLib, IErrorInfo, and IPicture/IFont backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

// ============================================================================
// BSTR API
// ============================================================================

pub export fn SysAllocString(psz: ?[*:0]const u16) callconv(win_cc) ?core.BSTR {
    return core.sysAllocString(psz);
}

pub export fn SysAllocStringLen(str_in: ?[*]const u16, ui: u32) callconv(win_cc) ?core.BSTR {
    return core.sysAllocStringLen(str_in, ui);
}

pub export fn SysAllocStringByteLen(psz: ?[*]const u8, len: u32) callconv(win_cc) ?core.BSTR {
    return core.sysAllocStringByteLen(psz, len);
}

pub export fn SysReAllocString(pbstr: ?*?core.BSTR, psz: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.sysReAllocString(pbstr, psz);
}

pub export fn SysReAllocStringLen(pbstr: ?*?core.BSTR, psz: ?[*]const u16, len: u32) callconv(win_cc) i32 {
    return core.sysReAllocStringLen(pbstr, psz, len);
}

pub export fn SysFreeString(bstr: ?core.BSTR) callconv(win_cc) void {
    core.sysFreeString(bstr);
}

pub export fn SysStringLen(bstr: ?core.BSTR) callconv(win_cc) u32 {
    return core.sysStringLen(bstr);
}

pub export fn SysStringByteLen(bstr: ?core.BSTR) callconv(win_cc) u32 {
    return core.sysStringByteLen(bstr);
}

// ============================================================================
// VARIANT API
// ============================================================================

pub export fn VariantInit(pvarg: ?*core.VARIANT) callconv(win_cc) void {
    core.variantInit(pvarg);
}

pub export fn VariantClear(pvarg: ?*core.VARIANT) callconv(win_cc) i32 {
    return core.variantClear(pvarg);
}

pub export fn VariantCopy(dst: ?*core.VARIANT, src: ?*const core.VARIANT) callconv(win_cc) i32 {
    return core.variantCopy(dst, src);
}

pub export fn VariantCopyInd(dst: ?*core.VARIANT, src: ?*const core.VARIANT) callconv(win_cc) i32 {
    return core.variantCopyInd(dst, src);
}

pub export fn VariantChangeType(dst: ?*core.VARIANT, src: ?*const core.VARIANT, w_flags: u16, vt: u16) callconv(win_cc) i32 {
    return core.variantChangeType(dst, src, w_flags, vt);
}

pub export fn VariantChangeTypeEx(dst: ?*core.VARIANT, src: ?*const core.VARIANT, lcid: u32, w_flags: u16, vt: u16) callconv(win_cc) i32 {
    return core.variantChangeTypeEx(dst, src, lcid, w_flags, vt);
}

// ============================================================================
// SAFEARRAY API
// ============================================================================

pub export fn SafeArrayCreate(vt: u16, c_dims: u32, rgsabound: ?[*]const core.SAFEARRAYBOUND) callconv(win_cc) ?*core.SAFEARRAY {
    return core.safeArrayCreate(vt, c_dims, rgsabound);
}

pub export fn SafeArrayCreateEx(vt: u16, c_dims: u32, rgsabound: ?[*]const core.SAFEARRAYBOUND, pv_extra: ?*anyopaque) callconv(win_cc) ?*core.SAFEARRAY {
    return core.safeArrayCreateEx(vt, c_dims, rgsabound, pv_extra);
}

pub export fn SafeArrayCreateVector(vt: u16, l_lbound: i32, c_elements: u32) callconv(win_cc) ?*core.SAFEARRAY {
    return core.safeArrayCreateVector(vt, l_lbound, c_elements);
}

pub export fn SafeArrayCreateVectorEx(vt: u16, l_lbound: i32, c_elements: u32, pv_extra: ?*anyopaque) callconv(win_cc) ?*core.SAFEARRAY {
    return core.safeArrayCreateVectorEx(vt, l_lbound, c_elements, pv_extra);
}

pub export fn SafeArrayAllocDescriptor(c_dims: u32, ppsa_out: ?*?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayAllocDescriptorEx(core.VT_EMPTY, c_dims, ppsa_out);
}

pub export fn SafeArrayAllocDescriptorEx(vt: u16, c_dims: u32, ppsa_out: ?*?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayAllocDescriptorEx(vt, c_dims, ppsa_out);
}

pub export fn SafeArrayAllocData(psa: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayAllocData(psa);
}

pub export fn SafeArrayDestroy(psa: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayDestroy(psa);
}

pub export fn SafeArrayDestroyDescriptor(psa: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayDestroyDescriptor(psa);
}

pub export fn SafeArrayDestroyData(psa: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayDestroyData(psa);
}

pub export fn SafeArrayCopy(psa: ?*core.SAFEARRAY, ppsa_out: ?*?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayCopy(psa, ppsa_out);
}

pub export fn SafeArrayCopyData(src: ?*core.SAFEARRAY, dst: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayCopyData(src, dst);
}

pub export fn SafeArrayAccessData(psa: ?*core.SAFEARRAY, ppv_data: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.safeArrayAccessData(psa, ppv_data);
}

pub export fn SafeArrayUnaccessData(psa: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayUnaccessData(psa);
}

pub export fn SafeArrayLock(psa: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayLock(psa);
}

pub export fn SafeArrayUnlock(psa: ?*core.SAFEARRAY) callconv(win_cc) i32 {
    return core.safeArrayUnlock(psa);
}

pub export fn SafeArrayGetDim(psa: ?*const core.SAFEARRAY) callconv(win_cc) u32 {
    return core.safeArrayGetDim(psa);
}

pub export fn SafeArrayGetElemsize(psa: ?*const core.SAFEARRAY) callconv(win_cc) u32 {
    return core.safeArrayGetElemsize(psa);
}

pub export fn SafeArrayGetLBound(psa: ?*const core.SAFEARRAY, n_dim: u32, pl_lbound: ?*i32) callconv(win_cc) i32 {
    return core.safeArrayGetLBound(psa, n_dim, pl_lbound);
}

pub export fn SafeArrayGetUBound(psa: ?*const core.SAFEARRAY, n_dim: u32, pl_ubound: ?*i32) callconv(win_cc) i32 {
    return core.safeArrayGetUBound(psa, n_dim, pl_ubound);
}

pub export fn SafeArrayGetElement(psa: ?*core.SAFEARRAY, rg_indices: ?[*]const i32, pv: ?*anyopaque) callconv(win_cc) i32 {
    return core.safeArrayGetElement(psa, rg_indices, pv);
}

pub export fn SafeArrayPutElement(psa: ?*core.SAFEARRAY, rg_indices: ?[*]const i32, pv: ?*anyopaque) callconv(win_cc) i32 {
    return core.safeArrayPutElement(psa, rg_indices, pv);
}

pub export fn SafeArrayPtrOfIndex(psa: ?*core.SAFEARRAY, rg_indices: ?[*]const i32, ppv_data: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.safeArrayPtrOfIndex(psa, rg_indices, ppv_data);
}

pub export fn SafeArrayRedim(psa: ?*core.SAFEARRAY, psabound_new: ?*const core.SAFEARRAYBOUND) callconv(win_cc) i32 {
    return core.safeArrayRedim(psa, psabound_new);
}

pub export fn SafeArrayGetVartype(psa: ?*const core.SAFEARRAY, pvt: ?*u16) callconv(win_cc) i32 {
    return core.safeArrayGetVartype(psa, pvt);
}

pub export fn SafeArraySetIID(psa: ?*core.SAFEARRAY, guid: ?*const core.Guid) callconv(win_cc) i32 {
    return core.safeArraySetIID(psa, guid);
}

pub export fn SafeArrayGetIID(psa: ?*const core.SAFEARRAY, pguid: ?*core.Guid) callconv(win_cc) i32 {
    return core.safeArrayGetIID(psa, pguid);
}

// ============================================================================
// Date/Time & Scalar Conversions
// ============================================================================

pub export fn SystemTimeToVariantTime(lp_st: ?*const core.SYSTEMTIME, pvtime: ?*f64) callconv(win_cc) i32 {
    return core.systemTimeToVariantTime(lp_st, pvtime);
}

pub export fn VariantTimeToSystemTime(vtime: f64, lp_st: ?*core.SYSTEMTIME) callconv(win_cc) i32 {
    return core.variantTimeToSystemTime(vtime, lp_st);
}

pub export fn DosDateTimeToVariantTime(w_dos_date: u16, w_dos_time: u16, pvtime: ?*f64) callconv(win_cc) i32 {
    const st = core.SYSTEMTIME{
        .wYear = 1980 + ((w_dos_date >> 9) & 0x7F),
        .wMonth = (w_dos_date >> 5) & 0x0F,
        .wDay = w_dos_date & 0x1F,
        .wHour = (w_dos_time >> 11) & 0x1F,
        .wMinute = (w_dos_time >> 5) & 0x3F,
        .wSecond = (w_dos_time & 0x1F) * 2,
    };
    return core.systemTimeToVariantTime(&st, pvtime);
}

pub export fn VariantTimeToDosDateTime(vtime: f64, pw_dos_date: ?*u16, pw_dos_time: ?*u16) callconv(win_cc) i32 {
    var st: core.SYSTEMTIME = .{};
    if (core.variantTimeToSystemTime(vtime, &st) == 0) return 0;
    if (st.wYear < 1980 or st.wYear > 2099) return 0;
    if (pw_dos_date) |pd| {
        pd.* = ((st.wYear - 1980) << 9) | (st.wMonth << 5) | st.wDay;
    }
    if (pw_dos_time) |pt| {
        pt.* = (st.wHour << 11) | (st.wMinute << 5) | (st.wSecond / 2);
    }
    return 1;
}

pub export fn VarI4FromStr(str_in: ?[*:0]const u16, lcid: u32, dw_flags: u32, pl_out: ?*i32) callconv(win_cc) i32 {
    return core.varI4FromStr(str_in, lcid, dw_flags, pl_out);
}

pub export fn VarR8FromStr(str_in: ?[*:0]const u16, lcid: u32, dw_flags: u32, pdbl_out: ?*f64) callconv(win_cc) i32 {
    return core.varR8FromStr(str_in, lcid, dw_flags, pdbl_out);
}

pub export fn VarBstrFromI4(l_in: i32, lcid: u32, dw_flags: u32, pbstr_out: ?*?core.BSTR) callconv(win_cc) i32 {
    return core.varBstrFromI4(l_in, lcid, dw_flags, pbstr_out);
}

pub export fn VarBstrFromR8(dbl_in: f64, lcid: u32, dw_flags: u32, pbstr_out: ?*?core.BSTR) callconv(win_cc) i32 {
    return core.varBstrFromR8(dbl_in, lcid, dw_flags, pbstr_out);
}

pub export fn VarBoolFromStr(str_in: ?[*:0]const u16, lcid: u32, dw_flags: u32, pbool_out: ?*i16) callconv(win_cc) i32 {
    return core.varBoolFromStr(str_in, lcid, dw_flags, pbool_out);
}

pub export fn VarBstrFromBool(bool_in: i16, lcid: u32, dw_flags: u32, pbstr_out: ?*?core.BSTR) callconv(win_cc) i32 {
    return core.varBstrFromBool(bool_in, lcid, dw_flags, pbstr_out);
}

pub export fn VarI4FromR8(dbl_in: f64, pl_out: ?*i32) callconv(win_cc) i32 {
    const out = pl_out orelse return core.E_INVALIDARG;
    if (dbl_in < -2147483648.0 or dbl_in > 2147483647.0) return core.DISP_E_OVERFLOW;
    out.* = @intFromFloat(@round(dbl_in));
    return core.S_OK;
}

pub export fn VarR8FromI4(l_in: i32, pdbl_out: ?*f64) callconv(win_cc) i32 {
    const out = pdbl_out orelse return core.E_INVALIDARG;
    out.* = @floatFromInt(l_in);
    return core.S_OK;
}

pub export fn VarI4FromBool(bool_in: i16, pl_out: ?*i32) callconv(win_cc) i32 {
    const out = pl_out orelse return core.E_INVALIDARG;
    out.* = bool_in;
    return core.S_OK;
}

pub export fn VarBoolFromI4(l_in: i32, pbool_out: ?*i16) callconv(win_cc) i32 {
    const out = pbool_out orelse return core.E_INVALIDARG;
    out.* = if (l_in != 0) core.VARIANT_TRUE else core.VARIANT_FALSE;
    return core.S_OK;
}

// ============================================================================
// IDispatch, TypeLib, ErrorInfo & OLE Pictures/Fonts
// ============================================================================

pub export fn DispGetIDsOfNames(ptinfo: ?*anyopaque, _: ?*anyopaque, c_names: u32, rgdispid: ?[*]i32) callconv(win_cc) i32 {
    if (ptinfo == null or rgdispid == null) return core.E_INVALIDARG;
    for (0..c_names) |i| rgdispid.?[i] = -1;
    return core.DISP_E_UNKNOWNNAME;
}

pub export fn DispInvoke(
    _this: ?*anyopaque,
    ptinfo: ?*anyopaque,
    _: i32,
    _: u16,
    _: ?*anyopaque,
    _: ?*core.VARIANT,
    _: ?*anyopaque,
    _: ?*u32,
) callconv(win_cc) i32 {
    if (_this == null or ptinfo == null) return core.E_INVALIDARG;
    return core.DISP_E_MEMBERNOTFOUND;
}

pub export fn LoadTypeLib(sz_file: ?[*:0]const u16, pptlib: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.loadTypeLibEx(sz_file, 0, pptlib);
}

pub export fn LoadTypeLibEx(sz_file: ?[*:0]const u16, regkind: u32, pptlib: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.loadTypeLibEx(sz_file, regkind, pptlib);
}

pub export fn LoadRegTypeLib(rguid: ?*const core.Guid, w_maj: u16, w_min: u16, lcid: u32, pptlib: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.loadRegTypeLib(rguid, w_maj, w_min, lcid, pptlib);
}

pub export fn RegisterTypeLib(ptlib: ?*anyopaque, sz_full_path: ?[*:0]const u16, sz_help_dir: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.registerTypeLib(ptlib, sz_full_path, sz_help_dir);
}

pub export fn UnRegisterTypeLib(_: ?*const core.Guid, _: u16, _: u16, _: u32, _: u32) callconv(win_cc) i32 {
    return core.S_OK;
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

pub export fn OleCreatePictureIndirect(lp_pict: ?*const core.PICTDESC, riid: ?*const core.Guid, f_own: i32, lplpv_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.oleCreatePictureIndirect(lp_pict, riid, f_own, lplpv_obj);
}

pub export fn OleCreateFontIndirect(lp_font: ?*const core.FONTDESC, riid: ?*const core.Guid, lplpv_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.oleCreateFontIndirect(lp_font, riid, lplpv_obj);
}

pub export fn OleLoadPicture(pstm: ?*anyopaque, l_size: i32, f_runmode: i32, riid: ?*const core.Guid, lplpv_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.oleLoadPicture(pstm, l_size, f_runmode, riid, lplpv_obj);
}

pub export fn OleIconToCursor(_: usize, hicon: usize) callconv(win_cc) usize {
    return hicon;
}

pub export fn OleTranslateColor(clr: u32, hpal: usize, pcolorref: ?*u32) callconv(win_cc) i32 {
    return core.oleTranslateColor(clr, hpal, pcolorref);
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

pub export fn OleCreatePropertyFrameIndirect(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn OaBuildVersion() callconv(win_cc) u32 {
    return 0x0A000000;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

test "Vodka PE oleaut32 BSTR, VARIANT, SAFEARRAY & Picture" {
    const s = [_:0]u16{ '4', '2' };
    const b = SysAllocString(&s) orelse return error.OutOfMemory;
    defer SysFreeString(b);
    try std.testing.expectEqual(@as(u32, 2), SysStringLen(b));

    var n: i32 = 0;
    try std.testing.expectEqual(core.S_OK, VarI4FromStr(@ptrCast(b), 0, 0, &n));
    try std.testing.expectEqual(@as(i32, 42), n);

    var pic: ?*anyopaque = null;
    const desc = core.PICTDESC{ .cbSizeofstruct = @sizeOf(core.PICTDESC), .picType = 1, .handle = 0x10 };
    try std.testing.expectEqual(core.S_OK, OleCreatePictureIndirect(&desc, &core.IID_IPicture, 1, &pic));
    try std.testing.expect(pic != null);
    _ = core.unkRelease(pic);
}
