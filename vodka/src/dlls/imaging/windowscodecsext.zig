// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch windowscodecsext.dll — WIC Color Transform Extension.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("imaging_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const abi = core.abi;
const com = core.com;
const win_cc = core.win_cc;
const DllBool = core.DllBool;

// ============================================================================
// WIC Color Transform GUIDs & Pixel Format Mapping
// ============================================================================

pub const CLSID_WICDefaultColorTransform = abi.Guid{
    .data1 = 0xb66f034f,
    .data2 = 0xd0e2,
    .data3 = 0x40ab,
    .data4 = .{ 0xb4, 0x36, 0x6d, 0xe3, 0x9e, 0x32, 0x1a, 0x94 },
};

pub const IID_IWICBitmapSource = abi.Guid{
    .data1 = 0x00000120,
    .data2 = 0xa8f2,
    .data3 = 0x4877,
    .data4 = .{ 0xba, 0x0a, 0xfd, 0x2b, 0x66, 0x45, 0xfb, 0x94 },
};

pub const IID_IWICColorTransform = abi.Guid{
    .data1 = 0xb66f034f,
    .data2 = 0xd0e2,
    .data3 = 0x40ab,
    .data4 = .{ 0xb4, 0x36, 0x6d, 0xe3, 0x9e, 0x32, 0x1a, 0x94 },
};

const GUID_WICPixelFormat8bppGray = abi.Guid{ .data1 = 0x6fddc324, .data2 = 0x4e03, .data3 = 0x4bfe, .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x08 } };
const GUID_WICPixelFormat24bppBGR = abi.Guid{ .data1 = 0x6fddc324, .data2 = 0x4e03, .data3 = 0x4bfe, .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0c } };
const GUID_WICPixelFormat24bppRGB = abi.Guid{ .data1 = 0x6fddc324, .data2 = 0x4e03, .data3 = 0x4bfe, .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0d } };
const GUID_WICPixelFormat32bppBGR = abi.Guid{ .data1 = 0x6fddc324, .data2 = 0x4e03, .data3 = 0x4bfe, .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0e } };
const GUID_WICPixelFormat32bppBGRA = abi.Guid{ .data1 = 0x6fddc324, .data2 = 0x4e03, .data3 = 0x4bfe, .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0f } };
const GUID_WICPixelFormat32bppPBGRA = abi.Guid{ .data1 = 0x6fddc324, .data2 = 0x4e03, .data3 = 0x4bfe, .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x10 } };
const GUID_WICPixelFormat32bppRGBA = abi.Guid{ .data1 = 0xf5c7ad2d, .data2 = 0x6a8d, .data3 = 0x43dd, .data4 = .{ 0xa7, 0xa8, 0xa2, 0x99, 0x35, 0x26, 0x1a, 0xe9 } };
const GUID_WICPixelFormat32bppPRGBA = abi.Guid{ .data1 = 0x3cc4a650, .data2 = 0xa527, .data3 = 0x4d37, .data4 = .{ 0xa9, 0x16, 0x31, 0x42, 0xc7, 0xeb, 0xed, 0xba } };

fn guidToPixelFormat(g: abi.Guid) ?core.PixelFormat {
    if (g.eql(GUID_WICPixelFormat32bppBGRA)) return .bgra32;
    if (g.eql(GUID_WICPixelFormat32bppRGBA)) return .rgba32;
    if (g.eql(GUID_WICPixelFormat32bppPBGRA)) return .pbgra32;
    if (g.eql(GUID_WICPixelFormat32bppPRGBA)) return .prgba32;
    if (g.eql(GUID_WICPixelFormat32bppBGR)) return .bgr32;
    if (g.eql(GUID_WICPixelFormat24bppBGR)) return .bgr24;
    if (g.eql(GUID_WICPixelFormat24bppRGB)) return .rgb24;
    if (g.eql(GUID_WICPixelFormat8bppGray)) return .gray8;
    return null;
}

fn pixelFormatToGuid(fmt: core.PixelFormat) abi.Guid {
    return switch (fmt) {
        .bgra32 => GUID_WICPixelFormat32bppBGRA,
        .rgba32 => GUID_WICPixelFormat32bppRGBA,
        .pbgra32 => GUID_WICPixelFormat32bppPBGRA,
        .prgba32 => GUID_WICPixelFormat32bppPRGBA,
        .bgr32 => GUID_WICPixelFormat32bppBGR,
        .bgr24 => GUID_WICPixelFormat24bppBGR,
        .rgb24 => GUID_WICPixelFormat24bppRGB,
        .gray8 => GUID_WICPixelFormat8bppGray,
    };
}

pub const WICRect = extern struct {
    X: i32 = 0,
    Y: i32 = 0,
    Width: i32 = 0,
    Height: i32 = 0,
};

pub const IWICBitmapSourceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetSize: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetPixelFormat: *const fn (*anyopaque, ?*abi.Guid) callconv(win_cc) i32,
    GetResolution: *const fn (*anyopaque, ?*f64, ?*f64) callconv(win_cc) i32,
    CopyPalette: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CopyPixels: *const fn (*anyopaque, ?*const WICRect, u32, u32, ?[*]u8) callconv(win_cc) i32,
};

pub const IWICColorTransformVtbl = extern struct {
    base: IWICBitmapSourceVtbl,
    Initialize: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*const abi.Guid) callconv(win_cc) i32,
};

const MAX_TRANSFORMS = 8;

const ColorTransformObj = extern struct {
    lpVtbl: *const IWICColorTransformVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    source: ?*anyopaque = null,
    dst_fmt: core.PixelFormat = .bgra32,
};

var g_lock = core.SpinLock{};
var g_transforms: [MAX_TRANSFORMS]ColorTransformObj = undefined;
var g_init: bool = false;

fn ensurePoolLocked() void {
    if (!g_init) {
        for (&g_transforms) |*t| t.* = .{ .lpVtbl = &g_xform_vtbl };
        g_init = true;
    }
}

fn callSourceVtbl(src_ptr: *anyopaque) *const IWICBitmapSourceVtbl {
    const obj: *const com.ComObject = @ptrCast(@alignCast(src_ptr));
    return @ptrCast(@alignCast(obj.lpVtbl));
}

fn ctQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapSource) or id.eql(IID_IWICColorTransform)) {
        _ = ctAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn ctAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const ct: *ColorTransformObj = @ptrCast(@alignCast(self));
    ct.ref_count += 1;
    return ct.ref_count;
}

fn ctRelease(self: *anyopaque) callconv(win_cc) u32 {
    const ct: *ColorTransformObj = @ptrCast(@alignCast(self));
    if (ct.ref_count > 0) ct.ref_count -= 1;
    if (ct.ref_count == 0) ct.in_use = 0;
    return ct.ref_count;
}

fn ctGetSize(self: *anyopaque, w: ?*u32, h: ?*u32) callconv(win_cc) i32 {
    const ct: *const ColorTransformObj = @ptrCast(@alignCast(self));
    const src = ct.source orelse return abi.E_FAIL;
    return callSourceVtbl(src).GetSize(src, w, h);
}

fn ctGetPixelFormat(self: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    const ct: *const ColorTransformObj = @ptrCast(@alignCast(self));
    if (out) |g| g.* = pixelFormatToGuid(ct.dst_fmt);
    return abi.S_OK;
}

fn ctGetResolution(self: *anyopaque, dx: ?*f64, dy: ?*f64) callconv(win_cc) i32 {
    const ct: *const ColorTransformObj = @ptrCast(@alignCast(self));
    const src = ct.source orelse return abi.E_FAIL;
    return callSourceVtbl(src).GetResolution(src, dx, dy);
}

fn ctCopyPalette(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn ctCopyPixels(self: *anyopaque, rect_opt: ?*const WICRect, dst_stride: u32, dst_size: u32, dst_buf: ?[*]u8) callconv(win_cc) i32 {
    const ct: *const ColorTransformObj = @ptrCast(@alignCast(self));
    const src = ct.source orelse return abi.E_FAIL;
    const dst = dst_buf orelse return abi.E_POINTER;
    const sv = callSourceVtbl(src);

    var sw: u32 = 0;
    var sh: u32 = 0;
    if (sv.GetSize(src, &sw, &sh) != abi.S_OK) return abi.E_FAIL;
    var sguid: abi.Guid = undefined;
    if (sv.GetPixelFormat(src, &sguid) != abi.S_OK) return abi.E_FAIL;
    const sfmt = guidToPixelFormat(sguid) orelse return abi.E_INVALIDARG;

    const rw: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Width)) else sw;
    const rh: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Height)) else sh;
    const rx: i32 = if (rect_opt) |r| r.X else 0;
    const ry: i32 = if (rect_opt) |r| r.Y else 0;
    const sbpp = sfmt.bytesPerPixel();
    const dbpp = ct.dst_fmt.bytesPerPixel();
    const srow_bytes = @as(usize, rw) * sbpp;
    const drow_bytes = @as(usize, rw) * dbpp;
    if (dst_stride < drow_bytes or @as(usize, dst_stride) * @as(usize, rh) > dst_size) return abi.E_INVALIDARG;

    var row_tmp: [1024 * 4]u8 = undefined;
    if (srow_bytes > row_tmp.len) return abi.E_OUTOFMEMORY;

    var y: u32 = 0;
    while (y < rh) : (y += 1) {
        const line_rect = WICRect{ .X = rx, .Y = ry + @as(i32, @intCast(y)), .Width = @intCast(rw), .Height = 1 };
        const hr = sv.CopyPixels(src, &line_rect, @intCast(srow_bytes), @intCast(srow_bytes), &row_tmp);
        if (hr != abi.S_OK) return hr;
        const d_off = @as(usize, y) * @as(usize, dst_stride);
        if (!core.convertScanline(sfmt, row_tmp[0..srow_bytes], ct.dst_fmt, dst[d_off .. d_off + drow_bytes], rw)) {
            return abi.E_FAIL;
        }
    }
    return abi.S_OK;
}

fn ctInitialize(self: *anyopaque, src_opt: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, dst_guid: ?*const abi.Guid) callconv(win_cc) i32 {
    const ct: *ColorTransformObj = @ptrCast(@alignCast(self));
    const src = src_opt orelse return abi.E_INVALIDARG;
    const g = dst_guid orelse return abi.E_INVALIDARG;
    const dfmt = guidToPixelFormat(g.*) orelse return abi.E_INVALIDARG;
    ct.source = src;
    ct.dst_fmt = dfmt;
    return abi.S_OK;
}

const g_xform_vtbl = IWICColorTransformVtbl{
    .base = .{
        .QueryInterface = ctQI,
        .AddRef = ctAddRef,
        .Release = ctRelease,
        .GetSize = ctGetSize,
        .GetPixelFormat = ctGetPixelFormat,
        .GetResolution = ctGetResolution,
        .CopyPalette = ctCopyPalette,
        .CopyPixels = ctCopyPixels,
    },
    .Initialize = ctInitialize,
};

fn allocColorTransform() ?*ColorTransformObj {
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolLocked();
    for (&g_transforms) |*t| {
        if (t.in_use == 0) {
            t.* = .{ .lpVtbl = &g_xform_vtbl, .in_use = 1, .ref_count = 1 };
            return t;
        }
    }
    return null;
}

fn cfCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const ct = allocColorTransform() orelse return abi.E_OUTOFMEMORY;
    const hr = ctQI(ct, riid, ppv);
    _ = ctRelease(ct);
    return hr;
}

const g_cf_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = cfCreateInstance,
    .LockServer = com.staticLockServer,
};

var g_cf = com.ComObject{ .lpVtbl = &g_cf_vtbl };

// ============================================================================
// Exported Functions (4 exports)
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com.SimpleComServer{.{
        .clsid = CLSID_WICDefaultColorTransform,
        .iid = IID_IWICColorTransform,
        .instance = &g_cf,
    }};
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return abi.S_FALSE;
}

pub export fn WICCreateColorTransform_Proxy(pp_xform: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_xform orelse return abi.E_POINTER;
    const ct = allocColorTransform() orelse {
        out.* = null;
        return abi.E_OUTOFMEMORY;
    };
    out.* = ct;
    return abi.S_OK;
}

// ============================================================================
// Unit Tests
// ============================================================================

const MockSource = extern struct {
    lpVtbl: *const IWICBitmapSourceVtbl,
    pixel: [4]u8,
};

fn mockQI(self: *anyopaque, _: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = self;
    return abi.S_OK;
}
fn mockRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn mockGetSize(_: *anyopaque, w: ?*u32, h: ?*u32) callconv(win_cc) i32 {
    if (w) |o| o.* = 1;
    if (h) |o| o.* = 1;
    return abi.S_OK;
}
fn mockGetFmt(_: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    if (out) |g| g.* = GUID_WICPixelFormat32bppRGBA;
    return abi.S_OK;
}
fn mockGetRes(_: *anyopaque, dx: ?*f64, dy: ?*f64) callconv(win_cc) i32 {
    if (dx) |x| x.* = 96.0;
    if (dy) |y| y.* = 96.0;
    return abi.S_OK;
}
fn mockCopyPixels(self: *anyopaque, _: ?*const WICRect, _: u32, dst_size: u32, dst_buf: ?[*]u8) callconv(win_cc) i32 {
    const m: *const MockSource = @ptrCast(@alignCast(self));
    if (dst_size < 4) return abi.E_INVALIDARG;
    @memcpy(dst_buf.?[0..4], &m.pixel);
    return abi.S_OK;
}

const g_mock_vtbl = IWICBitmapSourceVtbl{
    .QueryInterface = mockQI,
    .AddRef = mockRef,
    .Release = mockRef,
    .GetSize = mockGetSize,
    .GetPixelFormat = mockGetFmt,
    .GetResolution = mockGetRes,
    .CopyPalette = ctCopyPalette,
    .CopyPixels = mockCopyPixels,
};

test "windowscodecsext WICCreateColorTransform_Proxy and DllGetClassObject" {
    var ct_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, WICCreateColorTransform_Proxy(&ct_ptr));
    const ct: *ColorTransformObj = @ptrCast(@alignCast(ct_ptr.?));

    var mock = MockSource{ .lpVtbl = &g_mock_vtbl, .pixel = .{ 255, 128, 64, 255 } };
    try std.testing.expectEqual(abi.S_OK, ct.lpVtbl.Initialize(ct_ptr.?, &mock, null, null, &GUID_WICPixelFormat24bppBGR));

    var out_bgr: [3]u8 = undefined;
    try std.testing.expectEqual(abi.S_OK, ct.lpVtbl.base.CopyPixels(ct_ptr.?, null, 3, 3, &out_bgr));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 64, 128, 255 }, &out_bgr);

    var cf_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_WICDefaultColorTransform, &abi.IID_IClassFactory, &cf_ptr));
    try std.testing.expect(cf_ptr != null);

    _ = ct.lpVtbl.base.Release(ct_ptr.?);
}
