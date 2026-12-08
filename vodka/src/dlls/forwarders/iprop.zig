// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE iprop.dll (OLE Property Storage).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const VT_EMPTY: u16 = 0;
pub const VT_NULL: u16 = 1;
pub const VT_I2: u16 = 2;
pub const VT_I4: u16 = 3;
pub const VT_R4: u16 = 4;
pub const VT_R8: u16 = 5;
pub const VT_BOOL: u16 = 11;
pub const VT_UI1: u16 = 17;
pub const VT_UI2: u16 = 18;
pub const VT_UI4: u16 = 19;
pub const VT_I8: u16 = 20;
pub const VT_UI8: u16 = 21;
pub const VT_LPSTR: u16 = 30;
pub const VT_LPWSTR: u16 = 31;
pub const VT_FILETIME: u16 = 64;
pub const VT_CLSID: u16 = 72;

pub const FMTID_SummaryInformation = abi.Guid{
    .data1 = 0xF29F85E0,
    .data2 = 0x4FF9,
    .data3 = 0x1068,
    .data4 = .{ 0xAB, 0x91, 0x08, 0x00, 0x2B, 0x27, 0xB3, 0xD9 },
};

pub const FMTID_DocSummaryInformation = abi.Guid{
    .data1 = 0xD5CDD502,
    .data2 = 0x2E9C,
    .data3 = 0x101B,
    .data4 = .{ 0x93, 0x97, 0x08, 0x00, 0x2B, 0x2C, 0xF9, 0xAE },
};

pub const FMTID_UserDefinedProperties = abi.Guid{
    .data1 = 0xD5CDD505,
    .data2 = 0x2E9C,
    .data3 = 0x101B,
    .data4 = .{ 0x93, 0x97, 0x08, 0x00, 0x2B, 0x2C, 0xF9, 0xAE },
};

pub const PROPVARIANT = extern struct {
    vt: u16,
    wReserved1: u16 = 0,
    wReserved2: u16 = 0,
    wReserved3: u16 = 0,
    data: extern union {
        iVal: i16,
        lVal: i32,
        ulVal: u32,
        hVal: i64,
        uhVal: u64,
        fltVal: f32,
        dblVal: f64,
        pszVal: ?[*:0]u8,
        pwszVal: ?[*:0]u16,
        puuid: ?*abi.Guid,
    },
};

const POOL_SLOTS = 32;
const POOL_BYTES = 256;

var g_str_pool: [POOL_SLOTS][POOL_BYTES]u8 = @splat(@splat(0));
var g_str_used: [POOL_SLOTS]bool = @splat(false);

fn allocPoolSlot() ?usize {
    for (&g_str_used, 0..) |*u, idx| {
        if (!u.*) {
            u.* = true;
            return idx;
        }
    }
    return null;
}

fn freePoolPtr(ptr: usize) void {
    const base = @intFromPtr(&g_str_pool[0]);
    const end = base + @sizeOf(@TypeOf(g_str_pool));
    if (ptr >= base and ptr < end) {
        const idx = (ptr - base) / POOL_BYTES;
        if (idx < POOL_SLOTS) g_str_used[idx] = false;
    }
}

const MAX_STORAGES = 16;

const PropStorageObj = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    used: u32,
    fmtid: abi.Guid,
    flags: u32,
};

const PropSetStorageObj = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    used: u32,
};

fn propStgQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown)) {
        _ = propStgAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn propStgAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *PropStorageObj = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn propStgRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *PropStorageObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.used = 0;
    return 0;
}

fn propSetAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *PropSetStorageObj = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn propSetRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *PropSetStorageObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.used = 0;
    return 0;
}

const g_propstg_vtbl = com.IUnknownVtbl{
    .QueryInterface = propStgQueryInterface,
    .AddRef = propStgAddRef,
    .Release = propStgRelease,
};

const g_propset_vtbl = com.IUnknownVtbl{
    .QueryInterface = propStgQueryInterface,
    .AddRef = propSetAddRef,
    .Release = propSetRelease,
};

var g_storages: [MAX_STORAGES]PropStorageObj = @splat(.{
    .lpVtbl = &g_propstg_vtbl,
    .ref_count = 0,
    .used = 0,
    .fmtid = std.mem.zeroes(abi.Guid),
    .flags = 0,
});

var g_set_storages: [MAX_STORAGES]PropSetStorageObj = @splat(.{
    .lpVtbl = &g_propset_vtbl,
    .ref_count = 0,
    .used = 0,
});

const BASE32_ALPHABET = "abcdefghijklmnopqrstuvwxyz012345";

fn base32DecodeChar(c: u16) ?u5 {
    if (c >= 'a' and c <= 'z') return @intCast(c - 'a');
    if (c >= 'A' and c <= 'Z') return @intCast(c - 'A');
    if (c >= '0' and c <= '5') return @intCast(26 + (c - '0'));
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn StgCreatePropStg(
    pUnk: ?*anyopaque,
    fmtid: ?*const abi.Guid,
    pclsid: ?*const abi.Guid,
    grfFlags: u32,
    dwReserved: u32,
    ppPropStg: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = pclsid;
    const out = ppPropStg orelse return abi.E_POINTER;
    out.* = null;
    if (pUnk == null or dwReserved != 0) return abi.E_INVALIDARG;
    const fid = fmtid orelse return abi.E_INVALIDARG;
    for (&g_storages) |*stg| {
        if (stg.used == 0) {
            stg.* = .{
                .lpVtbl = &g_propstg_vtbl,
                .ref_count = 1,
                .used = 1,
                .fmtid = fid.*,
                .flags = grfFlags,
            };
            out.* = stg;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn StgOpenPropStg(
    pUnk: ?*anyopaque,
    fmtid: ?*const abi.Guid,
    grfFlags: u32,
    dwReserved: u32,
    ppPropStg: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    return StgCreatePropStg(pUnk, fmtid, null, grfFlags, dwReserved, ppPropStg);
}

pub export fn StgCreatePropSetStg(
    pStorage: ?*anyopaque,
    dwReserved: u32,
    ppPropSetStg: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const out = ppPropSetStg orelse return abi.E_POINTER;
    out.* = null;
    if (pStorage == null or dwReserved != 0) return abi.E_INVALIDARG;
    for (&g_set_storages) |*s| {
        if (s.used == 0) {
            s.* = .{
                .lpVtbl = &g_propset_vtbl,
                .ref_count = 1,
                .used = 1,
            };
            out.* = s;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn FmtIdToPropStgName(pfmtid: ?*const abi.Guid, oszName: ?[*]u16) callconv(abi.win_cc) i32 {
    const fmtid = pfmtid orelse return abi.E_INVALIDARG;
    const out = oszName orelse return abi.E_INVALIDARG;

    if (fmtid.eql(FMTID_SummaryInformation)) {
        out[0] = 5;
        _ = utf16.asciiToUtf16Buf("SummaryInformation", out[1..28]);
        return abi.S_OK;
    }
    if (fmtid.eql(FMTID_DocSummaryInformation) or fmtid.eql(FMTID_UserDefinedProperties)) {
        out[0] = 5;
        _ = utf16.asciiToUtf16Buf("DocumentSummaryInformation", out[1..32]);
        return abi.S_OK;
    }

    const bytes = std.mem.asBytes(fmtid);
    out[0] = 5;
    var bit_pos: usize = 0;
    for (0..26) |i| {
        const byte_idx = bit_pos / 8;
        const bit_off: u3 = @intCast(bit_pos % 8);
        var val: u16 = @as(u16, bytes[byte_idx]) >> bit_off;
        if (bit_off > 3 and byte_idx + 1 < 16) {
            val |= @as(u16, bytes[byte_idx + 1]) << @intCast(8 - @as(u4, bit_off));
        }
        out[1 + i] = BASE32_ALPHABET[val & 0x1F];
        bit_pos += 5;
    }
    out[27] = 0;
    return abi.S_OK;
}

pub export fn PropStgNameToFmtId(oszName: ?[*:0]const u16, pfmtid: ?*abi.Guid) callconv(abi.win_cc) i32 {
    const name = oszName orelse return abi.E_INVALIDARG;
    const fmtid = pfmtid orelse return abi.E_INVALIDARG;
    const len = utf16.lenW(name);
    if (len < 2 or name[0] != 5) return abi.E_INVALIDARG;

    if (utf16.eqlUtf16IgnoreCaseAscii(name[1..len], "SummaryInformation")) {
        fmtid.* = FMTID_SummaryInformation;
        return abi.S_OK;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(name[1..len], "DocumentSummaryInformation")) {
        fmtid.* = FMTID_DocSummaryInformation;
        return abi.S_OK;
    }
    if (len != 27) return abi.E_INVALIDARG;

    var raw: [16]u8 = @splat(0);
    var bit_pos: usize = 0;
    for (0..26) |i| {
        const digit = base32DecodeChar(name[1 + i]) orelse return abi.E_INVALIDARG;
        const byte_idx = bit_pos / 8;
        const bit_off: u3 = @intCast(bit_pos % 8);
        raw[byte_idx] |= @as(u8, digit) << bit_off;
        if (bit_off > 3 and byte_idx + 1 < 16) {
            raw[byte_idx + 1] |= @as(u8, digit) >> @intCast(8 - @as(u4, bit_off));
        }
        bit_pos += 5;
    }
    fmtid.* = std.mem.bytesToValue(abi.Guid, &raw);
    return abi.S_OK;
}

pub export fn PropVariantClear(pvar: ?*PROPVARIANT) callconv(abi.win_cc) i32 {
    const v = pvar orelse return abi.S_OK;
    switch (v.vt) {
        VT_LPSTR => {
            if (v.data.pszVal) |p| freePoolPtr(@intFromPtr(p));
        },
        VT_LPWSTR => {
            if (v.data.pwszVal) |p| freePoolPtr(@intFromPtr(p));
        },
        VT_CLSID => {
            if (v.data.puuid) |p| freePoolPtr(@intFromPtr(p));
        },
        else => {},
    }
    v.* = std.mem.zeroes(PROPVARIANT);
    return abi.S_OK;
}

pub export fn PropVariantCopy(pvarDest: ?*PROPVARIANT, pvarSrc: ?*const PROPVARIANT) callconv(abi.win_cc) i32 {
    const dst = pvarDest orelse return abi.E_INVALIDARG;
    const src = pvarSrc orelse return abi.E_INVALIDARG;

    dst.* = std.mem.zeroes(PROPVARIANT);
    dst.vt = src.vt;

    switch (src.vt) {
        VT_EMPTY, VT_NULL => return abi.S_OK,
        VT_I2, VT_I4, VT_R4, VT_R8, VT_BOOL, VT_UI1, VT_UI2, VT_UI4, VT_I8, VT_UI8, VT_FILETIME => {
            dst.data = src.data;
            return abi.S_OK;
        },
        VT_LPSTR => {
            const s = src.data.pszVal orelse {
                dst.data.pszVal = null;
                return abi.S_OK;
            };
            const slen = utf16.lenA(s);
            if (slen + 1 > POOL_BYTES) return abi.E_OUTOFMEMORY;
            const slot = allocPoolSlot() orelse return abi.E_OUTOFMEMORY;
            @memcpy(g_str_pool[slot][0 .. slen + 1], s[0 .. slen + 1]);
            dst.data.pszVal = @ptrCast(&g_str_pool[slot][0]);
            return abi.S_OK;
        },
        VT_LPWSTR => {
            const w = src.data.pwszVal orelse {
                dst.data.pwszVal = null;
                return abi.S_OK;
            };
            const wlen = utf16.lenW(w);
            if ((wlen + 1) * 2 > POOL_BYTES) return abi.E_OUTOFMEMORY;
            const slot = allocPoolSlot() orelse return abi.E_OUTOFMEMORY;
            const dst_w: [*]u16 = @ptrCast(@alignCast(&g_str_pool[slot][0]));
            for (0 .. wlen + 1) |i| dst_w[i] = w[i];
            dst.data.pwszVal = @ptrCast(dst_w);
            return abi.S_OK;
        },
        VT_CLSID => {
            const g = src.data.puuid orelse {
                dst.data.puuid = null;
                return abi.S_OK;
            };
            const slot = allocPoolSlot() orelse return abi.E_OUTOFMEMORY;
            const dst_g: *abi.Guid = @ptrCast(@alignCast(&g_str_pool[slot][0]));
            dst_g.* = g.*;
            dst.data.puuid = dst_g;
            return abi.S_OK;
        },
        else => {
            dst.data = src.data;
            return abi.S_OK;
        },
    }
}

pub export fn FreePropVariantArray(cVariants: u32, rgvars: ?[*]PROPVARIANT) callconv(abi.win_cc) i32 {
    if (cVariants == 0) return abi.S_OK;
    const arr = rgvars orelse return abi.E_INVALIDARG;
    for (0..cVariants) |i| {
        _ = PropVariantClear(&arr[i]);
    }
    return abi.S_OK;
}

test "iprop FmtIdToPropStgName roundtrip and PropVariantCopy/Clear" {
    const custom_fmtid = abi.Guid{
        .data1 = 0x12345678,
        .data2 = 0x9ABC,
        .data3 = 0xDEF0,
        .data4 = .{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 },
    };
    var name: [32]u16 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, FmtIdToPropStgName(&custom_fmtid, &name));
    var decoded = std.mem.zeroes(abi.Guid);
    try std.testing.expectEqual(abi.S_OK, PropStgNameToFmtId(@ptrCast(&name), &decoded));
    try std.testing.expect(custom_fmtid.eql(decoded));

    try std.testing.expectEqual(abi.S_OK, FmtIdToPropStgName(&FMTID_SummaryInformation, &name));
    try std.testing.expectEqual(abi.S_OK, PropStgNameToFmtId(@ptrCast(&name), &decoded));
    try std.testing.expect(FMTID_SummaryInformation.eql(decoded));

    var src_str = "Hello Property".*;
    var src = PROPVARIANT{ .vt = VT_LPSTR, .data = .{ .pszVal = &src_str } };
    var dst = std.mem.zeroes(PROPVARIANT);
    try std.testing.expectEqual(abi.S_OK, PropVariantCopy(&dst, &src));
    try std.testing.expectEqual(VT_LPSTR, dst.vt);
    try std.testing.expectEqualStrings("Hello Property", std.mem.span(dst.data.pszVal.?));
    try std.testing.expectEqual(abi.S_OK, PropVariantClear(&dst));
    try std.testing.expectEqual(VT_EMPTY, dst.vt);

    var dummy: u32 = 1;
    var pstg: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, StgCreatePropStg(&dummy, &custom_fmtid, null, 0, 0, &pstg));
    try std.testing.expect(pstg != null);
    const obj: *PropStorageObj = @ptrCast(@alignCast(pstg.?));
    try std.testing.expectEqual(@as(u32, 0), obj.lpVtbl.Release(pstg.?));
}
