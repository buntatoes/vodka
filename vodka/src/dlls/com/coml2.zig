// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE coml2.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch COM Structured Storage & ILockBytes runtime backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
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
    _: ?*const core.Guid,
    pp_obj: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.stgOpenStorage(pwcs_name, null, grf_mode, null, 0, pp_obj);
}

pub export fn StgCreateStorageEx(
    pwcs_name: ?[*:0]const u16,
    grf_mode: u32,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*const core.Guid,
    pp_obj: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.stgCreateDocfile(pwcs_name, grf_mode, 0, pp_obj);
}

pub export fn StgOpenStorageOnILockBytes(_: ?*anyopaque, _: ?*anyopaque, grf_mode: u32, _: ?*anyopaque, reserved: u32, ppstg_open: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.stgCreateDocfile(null, grf_mode, reserved, ppstg_open);
}

pub export fn StgIsStorageFile(pwcs_name: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.stgIsStorageFile(pwcs_name);
}

pub export fn StgIsStorageILockBytes(plkbyt: ?*anyopaque) callconv(win_cc) i32 {
    return if (plkbyt != null) core.S_FALSE else core.STG_E_INVALIDPOINTER;
}

pub export fn StgSetTimes(_: ?[*:0]const u16, _: ?*const core.FILETIME, _: ?*const core.FILETIME, _: ?*const core.FILETIME) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn ReadClassStg(pstg: ?*anyopaque, pclsid: ?*core.Guid) callconv(win_cc) i32 {
    return core.readClassStg(pstg, pclsid);
}

pub export fn WriteClassStg(pstg: ?*anyopaque, rclsid: ?*const core.Guid) callconv(win_cc) i32 {
    return core.writeClassStg(pstg, rclsid);
}

pub export fn ReadClassStm(pstm: ?*anyopaque, pclsid: ?*core.Guid) callconv(win_cc) i32 {
    return core.readClassStm(pstm, pclsid);
}

pub export fn WriteClassStm(pstm: ?*anyopaque, rclsid: ?*const core.Guid) callconv(win_cc) i32 {
    return core.writeClassStm(pstm, rclsid);
}

pub export fn GetConvertStg(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn FmtIdToPropStgName(pfmtid: ?*const core.Guid, osz_name: ?[*]u16) callconv(win_cc) i32 {
    const g = pfmtid orelse return core.E_INVALIDARG;
    const dst = osz_name orelse return core.E_INVALIDARG;
    var gbuf: [38]u8 = undefined;
    const n = core.formatGuidAscii(g, &gbuf, false, true);
    const out_n = @min(n, 30);
    dst[0] = 0x0005;
    for (0..out_n) |i| dst[1 + i] = gbuf[i];
    dst[1 + out_n] = 0;
    return core.S_OK;
}

pub export fn PropStgNameToFmtId(osz_name: ?[*:0]const u16, pfmtid: ?*core.Guid) callconv(win_cc) i32 {
    const out = pfmtid orelse return core.E_INVALIDARG;
    out.* = core.GUID_NULL;
    if (osz_name == null) return core.E_INVALIDARG;
    return core.S_OK;
}

pub export fn StgCreatePropSetStg(_: ?*anyopaque, _: u32, ppprpsetstg: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppprpsetstg) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn StgCreatePropStg(_: ?*anyopaque, _: ?*const core.Guid, _: ?*const core.Guid, _: u32, _: u32, pppropstg: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pppropstg) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn StgOpenPropStg(_: ?*anyopaque, _: ?*const core.Guid, _: u32, _: u32, pppropstg: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pppropstg) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn Coml2DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return Coml2DllGetClassObject(rclsid, riid, ppv);
}

test "Vodka PE coml2 ILockBytes and Storage" {
    var lb: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateILockBytesOnHGlobal(0, 1, &lb));
    var hg: usize = 0;
    try std.testing.expectEqual(core.S_OK, GetHGlobalFromILockBytes(lb, &hg));
    try std.testing.expect(hg != 0);
    _ = core.unkRelease(lb);
}
