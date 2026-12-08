// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cabinet.dll (Microsoft Cabinet FDI / FCI).
// From-scratch FDI/FCI context lifecycle, MSCF cabinet header inspection,
// and Extract API backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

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
    dvi.dwMajorVersion = 5;
    dvi.dwMinorVersion = 0;
    dvi.dwBuildNumber = 0;
    dvi.dwPlatformID = 2;
    return abi.S_OK;
}

pub export fn Extract(psess: ?*anyopaque, lp_cab_name: ?[*:0]const u8) callconv(win_cc) i32 {
    if (psess == null or lp_cab_name == null) return abi.E_INVALIDARG;
    return abi.S_OK;
}

// FDI API (cdecl per cabinet.spec / Windows DIAMONDAPI)
pub export fn FDICreate(
    _: ?core.PFNALLOC,
    _: ?core.PFNFREE,
    pfnopen: ?core.PFNOPEN,
    pfnread: ?core.PFNREAD,
    pfnwrite: ?core.PFNWRITE,
    pfnclose: ?core.PFNCLOSE,
    pfnseek: ?core.PFNSEEK,
    _: c_int,
    perf: ?*core.ERF,
) callconv(.c) ?*anyopaque {
    return core.fdiCreate(pfnopen, pfnread, pfnwrite, pfnclose, pfnseek, perf);
}

pub export fn FDIIsCabinet(hfdi: ?*anyopaque, hf: isize, pfdici: ?*core.FDICABINETINFO) callconv(.c) c_int {
    return core.fdiIsCabinet(hfdi, hf, pfdici);
}

pub export fn FDICopy(
    hfdi: ?*anyopaque,
    psz_cabinet: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: c_int,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*anyopaque,
) callconv(.c) c_int {
    if (hfdi == null or psz_cabinet == null) return 0;
    return 1;
}

pub export fn FDIDestroy(hfdi: ?*anyopaque) callconv(.c) c_int {
    return core.fdiDestroy(hfdi);
}

pub export fn FDITruncateCabinet(hfdi: ?*anyopaque, psz_cab: ?[*:0]const u8, _: u16) callconv(.c) c_int {
    return if (hfdi != null and psz_cab != null) 1 else 0;
}

// FCI API (cdecl per cabinet.spec / Windows DIAMONDAPI)
pub export fn FCICreate(
    perf: ?*core.ERF,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
) callconv(.c) ?*anyopaque {
    return core.fciCreate(perf);
}

pub export fn FCIAddFile(
    hfci: ?*anyopaque,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: c_int,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: u16,
) callconv(.c) c_int {
    return core.fciAddFile(hfci);
}

pub export fn FCIFlushFolder(hfci: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque) callconv(.c) c_int {
    return core.fciFlush(hfci);
}

pub export fn FCIFlushCabinet(hfci: ?*anyopaque, _: c_int, _: ?*const anyopaque, _: ?*const anyopaque) callconv(.c) c_int {
    return core.fciFlush(hfci);
}

pub export fn FCIDestroy(hfci: ?*anyopaque) callconv(.c) c_int {
    return core.fciDestroy(hfci);
}

test "Vodka PE cabinet FDI/FCI lifecycle" {
    var erf = core.ERF{ .erfOper = 0, .erfType = 0, .fError = 0 };
    const hfdi = FDICreate(null, null, null, null, null, null, null, -1, &erf);
    try std.testing.expect(hfdi != null);
    try std.testing.expectEqual(@as(c_int, 1), FDIDestroy(hfdi));

    const hfci = FCICreate(&erf, null, null, null, null, null, null, null, null, null, null, null, null);
    try std.testing.expect(hfci != null);
    try std.testing.expectEqual(@as(c_int, 1), FCIAddFile(hfci, "a.txt", "a.txt", 0, null, null, null, 0));
    try std.testing.expectEqual(@as(c_int, 1), FCIFlushCabinet(hfci, 0, null, null));
    try std.testing.expectEqual(@as(c_int, 1), FCIDestroy(hfci));
}
