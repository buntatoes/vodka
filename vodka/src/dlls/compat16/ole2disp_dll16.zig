// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ole2disp.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit OLE Automation: BSTR16 string pool, Variant16 init/coercion,
// and SafeArray16 descriptor/lock helpers.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const SAFEARRAYBOUND16 = extern struct {
    cElements: u32,
    lLbound: i32,
};

pub const SAFEARRAY16 = extern struct {
    cDims: u16,
    fFeatures: u16,
    cbElements: u16,
    cLocks: u16,
    pvData: u32,
    rgsabound: [1]SAFEARRAYBOUND16,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn SysAllocStringLen16(src: ?[*]const u8, len: u16) callconv(win_cc) u32 {
    const h = core.globalAlloc16(core.GMEM_FIXED | core.GMEM_ZEROINIT, @as(u32, len) + 5);
    if (h == 0) return 0;
    const seg = core.globalLock16(h);
    const flat = core.mapSL(seg) orelse return 0;
    const bytes: [*]u8 = @ptrCast(flat);
    const hdr: *align(1) u32 = @ptrCast(bytes);
    hdr.* = len;
    if (src) |s| {
        if (len > 0) @memcpy(bytes[4 .. 4 + len], s[0..len]);
    }
    bytes[4 + len] = 0;
    return seg + 4;
}

pub export fn SysAllocString16(src: ?[*:0]const u8) callconv(win_cc) u32 {
    const s = src orelse return 0;
    const slice = std.mem.span(s);
    const len: u16 = @intCast(@min(slice.len, 4080));
    return SysAllocStringLen16(slice.ptr, len);
}

pub export fn SysStringLen16(bstr: u32) callconv(win_cc) u16 {
    if (bstr < 4) return 0;
    const flat = core.mapSL(bstr - 4) orelse return 0;
    const hdr: *align(1) const u32 = @ptrCast(flat);
    return @truncate(hdr.*);
}

pub export fn SysFreeString16(bstr: u32) callconv(win_cc) void {
    if (bstr == 0) return;
    const sel: u16 = @truncate(bstr >> 16);
    _ = core.globalFree16(sel);
}

pub export fn SysReAllocStringLen16(pbstr: ?*u32, src: ?[*]const u8, len: u16) callconv(win_cc) u16 {
    const p = pbstr orelse return 0;
    const next = SysAllocStringLen16(src, len);
    if (next == 0) return 0;
    if (p.* != 0) SysFreeString16(p.*);
    p.* = next;
    return 1;
}

pub export fn SysReAllocString16(pbstr: ?*u32, src: ?[*:0]const u8) callconv(win_cc) u16 {
    const s = core.cStrSlice(src);
    return SysReAllocStringLen16(pbstr, s.ptr, @intCast(@min(s.len, 4080)));
}

pub export fn VariantInit16(v: ?*[16]u8) callconv(win_cc) void {
    if (v) |p| @memset(p, 0);
}

pub export fn VariantChangeType16(dst: ?*[16]u8, src: ?*const [16]u8, _: u16, vt: u16) callconv(win_cc) i32 {
    const d = dst orelse return core.E_INVALIDARG;
    const s = src orelse return core.E_INVALIDARG;
    d.* = s.*;
    const vt_ptr: *align(1) u16 = @ptrCast(&d[0]);
    vt_ptr.* = vt;
    return core.S_OK;
}

pub export fn SafeArrayGetDim16(psa: ?*const SAFEARRAY16) callconv(win_cc) u16 {
    return if (psa) |a| a.cDims else 0;
}

pub export fn SafeArrayGetElemsize16(psa: ?*const SAFEARRAY16) callconv(win_cc) u16 {
    return if (psa) |a| a.cbElements else 0;
}

pub export fn SafeArrayGetLBound16(psa: ?*const SAFEARRAY16, dim: u16, out: ?*i32) callconv(win_cc) i32 {
    const a = psa orelse return core.E_INVALIDARG;
    const o = out orelse return core.E_INVALIDARG;
    if (dim == 0 or dim > a.cDims) return core.E_INVALIDARG;
    o.* = a.rgsabound[0].lLbound;
    return core.S_OK;
}

pub export fn SafeArrayGetUBound16(psa: ?*const SAFEARRAY16, dim: u16, out: ?*i32) callconv(win_cc) i32 {
    const a = psa orelse return core.E_INVALIDARG;
    const o = out orelse return core.E_INVALIDARG;
    if (dim == 0 or dim > a.cDims) return core.E_INVALIDARG;
    o.* = a.rgsabound[0].lLbound + @as(i32, @intCast(a.rgsabound[0].cElements)) - 1;
    return core.S_OK;
}

pub export fn SafeArrayLock16(psa: ?*SAFEARRAY16) callconv(win_cc) i32 {
    const a = psa orelse return core.E_INVALIDARG;
    a.cLocks +|= 1;
    return core.S_OK;
}

pub export fn SafeArrayUnlock16(psa: ?*SAFEARRAY16) callconv(win_cc) i32 {
    const a = psa orelse return core.E_INVALIDARG;
    if (a.cLocks > 0) a.cLocks -= 1;
    return core.S_OK;
}

pub export fn SafeArrayAccessData16(psa: ?*SAFEARRAY16, ppdata: ?*u32) callconv(win_cc) i32 {
    const a = psa orelse return core.E_INVALIDARG;
    const out = ppdata orelse return core.E_INVALIDARG;
    a.cLocks +|= 1;
    out.* = a.pvData;
    return core.S_OK;
}

pub export fn SafeArrayUnaccessData16(psa: ?*SAFEARRAY16) callconv(win_cc) i32 {
    return SafeArrayUnlock16(psa);
}

pub export fn RegisterActiveObject16(_: ?*anyopaque, _: ?*const core.Guid, _: u32, out_reg: ?*u32) callconv(win_cc) i32 {
    if (out_reg) |r| r.* = 1;
    return core.S_OK;
}

test "ole2disp_dll16 BSTR16 and SafeArray16 helpers" {
    const bstr = SysAllocString16("VodkaBSTR");
    try std.testing.expect(bstr != 0);
    try std.testing.expectEqual(@as(u16, 9), SysStringLen16(bstr));
    SysFreeString16(bstr);

    var sa = SAFEARRAY16{
        .cDims = 1,
        .fFeatures = 0,
        .cbElements = 4,
        .cLocks = 0,
        .pvData = 0,
        .rgsabound = .{.{ .cElements = 10, .lLbound = 1 }},
    };
    var lb: i32 = 0;
    var ub: i32 = 0;
    try std.testing.expectEqual(core.S_OK, SafeArrayGetLBound16(&sa, 1, &lb));
    try std.testing.expectEqual(core.S_OK, SafeArrayGetUBound16(&sa, 1, &ub));
    try std.testing.expectEqual(@as(i32, 1), lb);
    try std.testing.expectEqual(@as(i32, 10), ub);
}
