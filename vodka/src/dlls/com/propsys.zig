// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE propsys.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch Windows Property System: PROPVARIANT helpers, PROPERTYKEY
// parsing/formatting, canonical property names, and in-memory IPropertyStore.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn PropVariantInit(pvar: ?*core.PROPVARIANT) callconv(win_cc) void {
    core.propVariantInit(pvar);
}

pub export fn PropVariantClear(pvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.propVariantClear(pvar);
}

pub export fn PropVariantCopy(dst: ?*core.PROPVARIANT, src: ?*const core.PROPVARIANT) callconv(win_cc) i32 {
    return core.propVariantCopy(dst, src);
}

pub export fn ClearPropVariantArray(rgvars: ?[*]core.PROPVARIANT, c_vars: u32) callconv(win_cc) void {
    const arr = rgvars orelse return;
    for (0..c_vars) |i| _ = core.propVariantClear(&arr[i]);
}

pub export fn PSCreateMemoryPropertyStore(riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.psCreateMemoryPropertyStore(riid, ppv);
}

pub export fn PSCreatePropertyStoreFromObject(_: ?*anyopaque, _: u32, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.psCreateMemoryPropertyStore(riid, ppv);
}

pub export fn PSPropertyKeyFromString(psz: ?[*:0]const u16, pkey: ?*core.PROPERTYKEY) callconv(win_cc) i32 {
    return core.psPropertyKeyFromString(psz, pkey);
}

pub export fn PSStringFromPropertyKey(pkey: ?*const core.PROPERTYKEY, psz: ?[*]u16, cch: u32) callconv(win_cc) i32 {
    return core.psStringFromPropertyKey(pkey, psz, cch);
}

pub export fn PSGetPropertyKeyFromName(psz_name: ?[*:0]const u16, pkey: ?*core.PROPERTYKEY) callconv(win_cc) i32 {
    return core.psGetPropertyKeyFromName(psz_name, pkey);
}

pub export fn PSGetPropertySystem(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOINTERFACE;
}

pub export fn PSGetPropertyDescription(_: ?*const core.PROPERTYKEY, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.TYPE_E_ELEMENTNOTFOUND;
}

pub export fn PSGetPropertyDescriptionListFromString(_: ?[*:0]const u16, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn PropVariantToInt16(pv: ?*const core.PROPVARIANT, out_i16: ?*i16) callconv(win_cc) i32 {
    const out = out_i16 orelse return core.E_POINTER;
    var v: i32 = 0;
    const hr = core.propVariantToInt32(pv, &v);
    if (hr != core.S_OK) return hr;
    if (v < std.math.minInt(i16) or v > std.math.maxInt(i16)) return core.DISP_E_OVERFLOW;
    out.* = @intCast(v);
    return core.S_OK;
}

pub export fn PropVariantToInt32(pv: ?*const core.PROPVARIANT, out_i32: ?*i32) callconv(win_cc) i32 {
    return core.propVariantToInt32(pv, out_i32);
}

pub export fn PropVariantToUInt32(pv: ?*const core.PROPVARIANT, out_u32: ?*u32) callconv(win_cc) i32 {
    return core.propVariantToUInt32(pv, out_u32);
}

pub export fn PropVariantToInt64(pv: ?*const core.PROPVARIANT, out_i64: ?*i64) callconv(win_cc) i32 {
    return core.propVariantToInt64(pv, out_i64);
}

pub export fn PropVariantToDouble(pv: ?*const core.PROPVARIANT, out_f64: ?*f64) callconv(win_cc) i32 {
    const out = out_f64 orelse return core.E_POINTER;
    const v = pv orelse return core.E_INVALIDARG;
    if (v.vt == core.VT_R8) {
        out.* = v.data.dblVal;
        return core.S_OK;
    }
    if (v.vt == core.VT_R4) {
        out.* = @floatCast(v.data.fltVal);
        return core.S_OK;
    }
    var i: i64 = 0;
    const hr = core.propVariantToInt64(pv, &i);
    if (hr != core.S_OK) return hr;
    out.* = @floatFromInt(i);
    return core.S_OK;
}

pub export fn PropVariantToBoolean(pv: ?*const core.PROPVARIANT, pf_ret: ?*i32) callconv(win_cc) i32 {
    return core.propVariantToBoolean(pv, pf_ret);
}

pub export fn PropVariantToString(pv: ?*const core.PROPVARIANT, psz: ?[*]u16, cch: u32) callconv(win_cc) i32 {
    return core.propVariantToString(pv, psz, cch);
}

pub export fn PropVariantToStringAlloc(pv: ?*const core.PROPVARIANT, ppsz_out: ?*?[*:0]u16) callconv(win_cc) i32 {
    return core.propVariantToStringAlloc(pv, ppsz_out);
}

pub export fn PropVariantToBSTR(pv: ?*const core.PROPVARIANT, pbstr_out: ?*?core.BSTR) callconv(win_cc) i32 {
    const out = pbstr_out orelse return core.E_POINTER;
    out.* = null;
    var tmp: [256]u16 = @splat(0);
    const hr = core.propVariantToString(pv, &tmp, tmp.len);
    if (hr != core.S_OK) return hr;
    out.* = core.sysAllocString(@ptrCast(&tmp)) orelse return core.E_OUTOFMEMORY;
    return core.S_OK;
}

pub export fn PropVariantToGUID(pv: ?*const core.PROPVARIANT, pguid: ?*core.Guid) callconv(win_cc) i32 {
    const out = pguid orelse return core.E_POINTER;
    const v = pv orelse return core.E_INVALIDARG;
    if (v.vt == core.VT_CLSID and v.data.puuid != null) {
        out.* = v.data.puuid.?.*;
        return core.S_OK;
    }
    if (v.vt == core.VT_LPWSTR and v.data.pwszVal != null) {
        return core.clsidFromString(v.data.pwszVal, out);
    }
    return core.E_INVALIDARG;
}

pub export fn PropVariantToBuffer(pv: ?*const core.PROPVARIANT, dst: ?*anyopaque, cb: u32) callconv(win_cc) i32 {
    const out = dst orelse return core.E_POINTER;
    const v = pv orelse return core.E_INVALIDARG;
    if (v.vt != core.VT_BLOB or v.data.blob.cbSize < cb or v.data.blob.pBlobData == null) return core.E_INVALIDARG;
    const d: [*]u8 = @ptrCast(out);
    @memcpy(d[0..cb], v.data.blob.pBlobData.?[0..cb]);
    return core.S_OK;
}

pub export fn InitPropVariantFromString(psz: ?[*:0]const u16, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.initPropVariantFromString(psz, ppropvar);
}

pub export fn InitPropVariantFromInt32(l_val: i32, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.initPropVariantFromInt32(l_val, ppropvar);
}

pub export fn InitPropVariantFromUInt32(ul_val: u32, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.initPropVariantFromUInt32(ul_val, ppropvar);
}

pub export fn InitPropVariantFromInt64(ll_val: i64, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.initPropVariantFromInt64(ll_val, ppropvar);
}

pub export fn InitPropVariantFromBoolean(f_val: i32, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.initPropVariantFromBoolean(f_val, ppropvar);
}

pub export fn InitPropVariantFromBuffer(pv: ?*const anyopaque, cb: u32, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.initPropVariantFromBuffer(pv, cb, ppropvar);
}

pub export fn InitPropVariantFromCLSID(clsid: ?*const core.Guid, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    return core.initPropVariantFromCLSID(clsid, ppropvar);
}

pub export fn InitPropVariantFromGUIDAsString(guid: ?*const core.Guid, ppropvar: ?*core.PROPVARIANT) callconv(win_cc) i32 {
    var wbuf: [40]u16 = @splat(0);
    if (core.stringFromGuid2(guid, &wbuf, 40) == 0) return core.E_INVALIDARG;
    return core.initPropVariantFromString(@ptrCast(&wbuf), ppropvar);
}

pub export fn PropVariantChangeType(dst: ?*core.PROPVARIANT, src: ?*const core.PROPVARIANT, _: i32, vt: u16) callconv(win_cc) i32 {
    const d = dst orelse return core.E_POINTER;
    const s = src orelse return core.E_INVALIDARG;
    if (s.vt == vt) return core.propVariantCopy(d, s);
    switch (vt) {
        core.VT_I4 => {
            var v: i32 = 0;
            const hr = core.propVariantToInt32(s, &v);
            if (hr != core.S_OK) return hr;
            return core.initPropVariantFromInt32(v, d);
        },
        core.VT_BOOL => {
            var b: i32 = 0;
            const hr = core.propVariantToBoolean(s, &b);
            if (hr != core.S_OK) return hr;
            return core.initPropVariantFromBoolean(b, d);
        },
        core.VT_LPWSTR => {
            var p: ?[*:0]u16 = null;
            const hr = core.propVariantToStringAlloc(s, &p);
            if (hr != core.S_OK) return hr;
            d.* = .{ .vt = core.VT_LPWSTR, .data = .{ .pwszVal = p } };
            return core.S_OK;
        },
        else => return core.DISP_E_TYPEMISMATCH,
    }
}

pub export fn PropVariantCompareEx(pv1: ?*const core.PROPVARIANT, pv2: ?*const core.PROPVARIANT, _: i32, _: i32) callconv(win_cc) i32 {
    var a: i64 = 0;
    var b: i64 = 0;
    if (core.propVariantToInt64(pv1, &a) == core.S_OK and core.propVariantToInt64(pv2, &b) == core.S_OK) {
        if (a < b) return -1;
        if (a > b) return 1;
        return 0;
    }
    return 0;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

test "Vodka PE propsys PROPERTYKEY & PROPVARIANT round-trip" {
    const nm = [_:0]u16{ 'S', 'y', 's', 't', 'e', 'm', '.', 'A', 'u', 't', 'h', 'o', 'r' };
    var key: core.PROPERTYKEY = .{};
    try std.testing.expectEqual(core.S_OK, PSGetPropertyKeyFromName(&nm, &key));

    var sbuf: [64]u16 = @splat(0);
    try std.testing.expectEqual(core.S_OK, PSStringFromPropertyKey(&key, &sbuf, 64));
    var parsed: core.PROPERTYKEY = .{};
    try std.testing.expectEqual(core.S_OK, PSPropertyKeyFromString(@ptrCast(&sbuf), &parsed));
    try std.testing.expect(key.eql(parsed));

    var pv: core.PROPVARIANT = .{};
    try std.testing.expectEqual(core.S_OK, InitPropVariantFromBoolean(1, &pv));
    var b: i32 = 0;
    try std.testing.expectEqual(core.S_OK, PropVariantToBoolean(&pv, &b));
    try std.testing.expectEqual(@as(i32, 1), b);
    try std.testing.expectEqual(core.S_OK, PropVariantClear(&pv));
}
