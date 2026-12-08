// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch d2d1.dll — Direct2D 1.0 / 1.1 Vector Graphics Engine.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("imaging_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const abi = core.abi;
const win_cc = core.win_cc;
const DllBool = core.DllBool;

// ============================================================================
// Direct2D GUIDs & Constants
// ============================================================================

pub const IID_ID2D1Factory = abi.Guid{
    .data1 = 0x06152247,
    .data2 = 0x6f50,
    .data3 = 0x465a,
    .data4 = .{ 0x92, 0x45, 0x11, 0x8b, 0xfd, 0x3b, 0x60, 0x07 },
};

pub const IID_ID2D1Factory1 = abi.Guid{
    .data1 = 0xbb12d362,
    .data2 = 0xdaee,
    .data3 = 0x4b9a,
    .data4 = .{ 0xaa, 0x1d, 0x14, 0xba, 0x40, 0x1c, 0xfa, 0x1f },
};

pub const IID_ID2D1RenderTarget = abi.Guid{
    .data1 = 0x2cd90694,
    .data2 = 0x12e2,
    .data3 = 0x11dc,
    .data4 = .{ 0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9 },
};

pub const IID_ID2D1SolidColorBrush = abi.Guid{
    .data1 = 0x2cd906a9,
    .data2 = 0x12e2,
    .data3 = 0x11dc,
    .data4 = .{ 0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9 },
};

pub const IID_ID2D1PathGeometry = abi.Guid{
    .data1 = 0x2cd906a5,
    .data2 = 0x12e2,
    .data3 = 0x11dc,
    .data4 = .{ 0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9 },
};

pub const IID_ID2D1GeometrySink = abi.Guid{
    .data1 = 0x2cd9069f,
    .data2 = 0x12e2,
    .data3 = 0x11dc,
    .data4 = .{ 0x9f, 0xed, 0x00, 0x11, 0x43, 0xa0, 0x55, 0xf9 },
};

pub const IID_ID2D1Device = abi.Guid{
    .data1 = 0x47dd575d,
    .data2 = 0xac05,
    .data3 = 0x4cdd,
    .data4 = .{ 0x80, 0x49, 0x9b, 0x02, 0xcd, 0x16, 0xf4, 0x4c },
};

pub const IID_ID2D1DeviceContext = abi.Guid{
    .data1 = 0xe8f7fe7a,
    .data2 = 0x191c,
    .data3 = 0x466d,
    .data4 = .{ 0xad, 0x95, 0x97, 0x56, 0x78, 0xbd, 0xa9, 0x98 },
};

pub const D2D1_COLOR_SPACE_CUSTOM: u32 = 0;
pub const D2D1_COLOR_SPACE_SRGB: u32 = 1;
pub const D2D1_COLOR_SPACE_SCRGB: u32 = 2;

pub const D2D1_PIXEL_FORMAT = extern struct {
    format: u32 = 87, // DXGI_FORMAT_B8G8R8A8_UNORM
    alphaMode: u32 = 1, // D2D1_ALPHA_MODE_PREMULTIPLIED
};

pub const D2D1_ELLIPSE = extern struct {
    point: core.Point2F = .{},
    radiusX: f32 = 0,
    radiusY: f32 = 0,
};

pub const D2D1_BEZIER_SEGMENT = extern struct {
    point1: core.Point2F = .{},
    point2: core.Point2F = .{},
    point3: core.Point2F = .{},
};

pub const D2D1_QUADRATIC_BEZIER_SEGMENT = extern struct {
    point1: core.Point2F = .{},
    point2: core.Point2F = .{},
};

pub const D2D1_ARC_SEGMENT = extern struct {
    point: core.Point2F = .{},
    size: core.SizeF = .{},
    rotationAngle: f32 = 0,
    sweepDirection: u32 = 0,
    arcSize: u32 = 0,
};

pub const D2D1_BRUSH_PROPERTIES = extern struct {
    opacity: f32 = 1.0,
    transform: core.Matrix3x2F = core.Matrix3x2F.identity(),
};

pub const D2D1_RENDER_TARGET_PROPERTIES = extern struct {
    rtType: u32 = 0,
    pixelFormat: D2D1_PIXEL_FORMAT = .{},
    dpiX: f32 = 96.0,
    dpiY: f32 = 96.0,
    usage: u32 = 0,
    minLevel: u32 = 0,
};

pub const D2D1_HWND_RENDER_TARGET_PROPERTIES = extern struct {
    hwnd: ?*anyopaque = null,
    pixelSize: core.SizeU = .{ .width = 256, .height = 256 },
    presentOptions: u32 = 0,
};

// ============================================================================
// COM Vtables
// ============================================================================

pub const ID2D1SolidColorBrushVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFactory: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    SetOpacity: *const fn (*anyopaque, f32) callconv(win_cc) void,
    SetTransform: *const fn (*anyopaque, ?*const core.Matrix3x2F) callconv(win_cc) void,
    GetOpacity: *const fn (*anyopaque) callconv(win_cc) f32,
    GetTransform: *const fn (*anyopaque, ?*core.Matrix3x2F) callconv(win_cc) void,
    SetColor: *const fn (*anyopaque, ?*const core.ColorF) callconv(win_cc) void,
    GetColor: *const fn (*anyopaque, *core.ColorF) callconv(win_cc) *core.ColorF,
};

pub const ID2D1GeometrySinkVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetFillMode: *const fn (*anyopaque, u32) callconv(win_cc) void,
    SetSegmentFlags: *const fn (*anyopaque, u32) callconv(win_cc) void,
    BeginFigure: *const fn (*anyopaque, core.Point2F, u32) callconv(win_cc) void,
    AddLines: *const fn (*anyopaque, ?[*]const core.Point2F, u32) callconv(win_cc) void,
    AddBeziers: *const fn (*anyopaque, ?[*]const D2D1_BEZIER_SEGMENT, u32) callconv(win_cc) void,
    EndFigure: *const fn (*anyopaque, u32) callconv(win_cc) void,
    Close: *const fn (*anyopaque) callconv(win_cc) i32,
    AddLine: *const fn (*anyopaque, core.Point2F) callconv(win_cc) void,
    AddBezier: *const fn (*anyopaque, ?*const D2D1_BEZIER_SEGMENT) callconv(win_cc) void,
    AddQuadraticBezier: *const fn (*anyopaque, ?*const D2D1_QUADRATIC_BEZIER_SEGMENT) callconv(win_cc) void,
    AddQuadraticBeziers: *const fn (*anyopaque, ?[*]const D2D1_QUADRATIC_BEZIER_SEGMENT, u32) callconv(win_cc) void,
    AddArc: *const fn (*anyopaque, ?*const D2D1_ARC_SEGMENT) callconv(win_cc) void,
};

pub const ID2D1PathGeometryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFactory: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetBounds: *const fn (*anyopaque, ?*const core.Matrix3x2F, ?*core.RectF) callconv(win_cc) i32,
    GetWidenedBounds: *const fn (*anyopaque, f32, ?*anyopaque, ?*const core.Matrix3x2F, f32, ?*core.RectF) callconv(win_cc) i32,
    StrokeContainsPoint: *const fn (*anyopaque, core.Point2F, f32, ?*anyopaque, ?*const core.Matrix3x2F, f32, ?*i32) callconv(win_cc) i32,
    FillContainsPoint: *const fn (*anyopaque, core.Point2F, ?*const core.Matrix3x2F, f32, ?*i32) callconv(win_cc) i32,
    CompareWithGeometry: *const fn (*anyopaque, ?*anyopaque, ?*const core.Matrix3x2F, f32, ?*u32) callconv(win_cc) i32,
    Simplify: *const fn (*anyopaque, u32, ?*const core.Matrix3x2F, f32, ?*anyopaque) callconv(win_cc) i32,
    Tessellate: *const fn (*anyopaque, ?*const core.Matrix3x2F, f32, ?*anyopaque) callconv(win_cc) i32,
    CombineWithGeometry: *const fn (*anyopaque, ?*anyopaque, u32, ?*const core.Matrix3x2F, f32, ?*anyopaque) callconv(win_cc) i32,
    Outline: *const fn (*anyopaque, ?*const core.Matrix3x2F, f32, ?*anyopaque) callconv(win_cc) i32,
    ComputeArea: *const fn (*anyopaque, ?*const core.Matrix3x2F, f32, ?*f32) callconv(win_cc) i32,
    ComputeLength: *const fn (*anyopaque, ?*const core.Matrix3x2F, f32, ?*f32) callconv(win_cc) i32,
    ComputePointAtLength: *const fn (*anyopaque, f32, ?*const core.Matrix3x2F, f32, ?*core.Point2F, ?*core.Point2F) callconv(win_cc) i32,
    Widen: *const fn (*anyopaque, f32, ?*anyopaque, ?*const core.Matrix3x2F, f32, ?*anyopaque) callconv(win_cc) i32,
    Open: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Stream: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetSegmentCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetFigureCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
};

pub const ID2D1RenderTargetVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFactory: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    CreateSolidColorBrush: *const fn (*anyopaque, ?*const core.ColorF, ?*const D2D1_BRUSH_PROPERTIES, *?*anyopaque) callconv(win_cc) i32,
    DrawLine: *const fn (*anyopaque, core.Point2F, core.Point2F, ?*anyopaque, f32, ?*anyopaque) callconv(win_cc) void,
    DrawRectangle: *const fn (*anyopaque, ?*const core.RectF, ?*anyopaque, f32, ?*anyopaque) callconv(win_cc) void,
    FillRectangle: *const fn (*anyopaque, ?*const core.RectF, ?*anyopaque) callconv(win_cc) void,
    DrawEllipse: *const fn (*anyopaque, ?*const D2D1_ELLIPSE, ?*anyopaque, f32, ?*anyopaque) callconv(win_cc) void,
    FillEllipse: *const fn (*anyopaque, ?*const D2D1_ELLIPSE, ?*anyopaque) callconv(win_cc) void,
    DrawGeometry: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, f32, ?*anyopaque) callconv(win_cc) void,
    FillGeometry: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetTransform: *const fn (*anyopaque, ?*const core.Matrix3x2F) callconv(win_cc) void,
    GetTransform: *const fn (*anyopaque, ?*core.Matrix3x2F) callconv(win_cc) void,
    SetAntialiasMode: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetAntialiasMode: *const fn (*anyopaque) callconv(win_cc) u32,
    Clear: *const fn (*anyopaque, ?*const core.ColorF) callconv(win_cc) void,
    BeginDraw: *const fn (*anyopaque) callconv(win_cc) void,
    EndDraw: *const fn (*anyopaque, ?*u64, ?*u64) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque, ?*u64, ?*u64) callconv(win_cc) i32,
    SetDpi: *const fn (*anyopaque, f32, f32) callconv(win_cc) void,
    GetDpi: *const fn (*anyopaque, ?*f32, ?*f32) callconv(win_cc) void,
    GetSize: *const fn (*anyopaque, *core.SizeF) callconv(win_cc) *core.SizeF,
    GetPixelSize: *const fn (*anyopaque, *core.SizeU) callconv(win_cc) *core.SizeU,
    GetPixelFormat: *const fn (*anyopaque, *D2D1_PIXEL_FORMAT) callconv(win_cc) *D2D1_PIXEL_FORMAT,
};

pub const ID2D1DeviceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFactory: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    CreateDeviceContext: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    CreatePrintControl: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetMaximumTextureMemory: *const fn (*anyopaque, u64) callconv(win_cc) void,
    GetMaximumTextureMemory: *const fn (*anyopaque) callconv(win_cc) u64,
    ClearResources: *const fn (*anyopaque, u32) callconv(win_cc) void,
};

pub const ID2D1FactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    ReloadSystemMetrics: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDesktopDpi: *const fn (*anyopaque, ?*f32, ?*f32) callconv(win_cc) void,
    CreateRectangleGeometry: *const fn (*anyopaque, ?*const core.RectF, *?*anyopaque) callconv(win_cc) i32,
    CreateRoundedRectangleGeometry: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateEllipseGeometry: *const fn (*anyopaque, ?*const D2D1_ELLIPSE, *?*anyopaque) callconv(win_cc) i32,
    CreateGeometryGroup: *const fn (*anyopaque, u32, ?*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateTransformedGeometry: *const fn (*anyopaque, ?*anyopaque, ?*const core.Matrix3x2F, *?*anyopaque) callconv(win_cc) i32,
    CreatePathGeometry: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateStrokeStyle: *const fn (*anyopaque, ?*const anyopaque, ?[*]const f32, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateDrawingStateBlock: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateWicBitmapRenderTarget: *const fn (*anyopaque, ?*anyopaque, ?*const D2D1_RENDER_TARGET_PROPERTIES, *?*anyopaque) callconv(win_cc) i32,
    CreateHwndRenderTarget: *const fn (*anyopaque, ?*const D2D1_RENDER_TARGET_PROPERTIES, ?*const D2D1_HWND_RENDER_TARGET_PROPERTIES, *?*anyopaque) callconv(win_cc) i32,
    CreateDxgiSurfaceRenderTarget: *const fn (*anyopaque, ?*anyopaque, ?*const D2D1_RENDER_TARGET_PROPERTIES, *?*anyopaque) callconv(win_cc) i32,
    CreateDCRenderTarget: *const fn (*anyopaque, ?*const D2D1_RENDER_TARGET_PROPERTIES, *?*anyopaque) callconv(win_cc) i32,
};

// ============================================================================
// Object Pools & Implementations
// ============================================================================

const MAX_BRUSHES = 64;
const MAX_PATHS = 32;
const MAX_PATH_POINTS = 256;
const MAX_RENDER_TARGETS = 8;
const RT_MAX_DIM = 128; // Software backing canvas up to 128x128 per target in static BSS

const SolidBrushObj = extern struct {
    lpVtbl: *const ID2D1SolidColorBrushVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    color: core.ColorF = .{},
    opacity: f32 = 1.0,
    transform: core.Matrix3x2F = core.Matrix3x2F.identity(),
};

const GeometrySinkObj = extern struct {
    lpVtbl: *const ID2D1GeometrySinkVtbl,
    ref_count: u32 = 0,
    path_idx: u32 = 0,
    is_open: u32 = 0,
    in_figure: u32 = 0,
    fill_mode: u32 = 0,
    seg_flags: u32 = 0,
};

const PathGeometryObj = extern struct {
    lpVtbl: *const ID2D1PathGeometryVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    figure_count: u32 = 0,
    segment_count: u32 = 0,
    point_count: u32 = 0,
    points: [MAX_PATH_POINTS]core.Point2F = std.mem.zeroes([MAX_PATH_POINTS]core.Point2F),
    sink: GeometrySinkObj = .{ .lpVtbl = &g_sink_vtbl },
};

const RenderTargetObj = extern struct {
    lpVtbl: *const ID2D1RenderTargetVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    width: u32 = 64,
    height: u32 = 64,
    dpi_x: f32 = 96.0,
    dpi_y: f32 = 96.0,
    antialias_mode: u32 = 0,
    drawing: u32 = 0,
    transform: core.Matrix3x2F = core.Matrix3x2F.identity(),
    pixel_format: D2D1_PIXEL_FORMAT = .{},
    slot_idx: u32 = 0,
};

const DeviceObj = extern struct {
    lpVtbl: *const ID2D1DeviceVtbl,
    ref_count: u32 = 1,
    max_tex_mem: u64 = 256 * 1024 * 1024,
};

const FactoryObj = extern struct {
    lpVtbl: *const ID2D1FactoryVtbl,
    ref_count: u32 = 1,
};

var g_lock = core.SpinLock{};
var g_brushes: [MAX_BRUSHES]SolidBrushObj = undefined;
var g_brushes_init: bool = false;
var g_paths: [MAX_PATHS]PathGeometryObj = undefined;
var g_paths_init: bool = false;
var g_rts: [MAX_RENDER_TARGETS]RenderTargetObj = undefined;
var g_rts_init: bool = false;
var g_rt_pixels: [MAX_RENDER_TARGETS][RT_MAX_DIM * RT_MAX_DIM * 4]u8 = std.mem.zeroes([MAX_RENDER_TARGETS][RT_MAX_DIM * RT_MAX_DIM * 4]u8);

fn ensurePoolsLocked() void {
    if (!g_brushes_init) {
        for (&g_brushes) |*b| b.* = .{ .lpVtbl = &g_brush_vtbl };
        g_brushes_init = true;
    }
    if (!g_paths_init) {
        for (&g_paths, 0..) |*p, idx| {
            p.* = .{ .lpVtbl = &g_path_vtbl };
            p.sink = .{ .lpVtbl = &g_sink_vtbl, .path_idx = @intCast(idx) };
        }
        g_paths_init = true;
    }
    if (!g_rts_init) {
        for (&g_rts, 0..) |*rt, idx| {
            rt.* = .{ .lpVtbl = &g_rt_vtbl, .slot_idx = @intCast(idx) };
        }
        g_rts_init = true;
    }
}

fn rtCanvas(rt: *RenderTargetObj) core.Canvas {
    const w: u32 = @min(rt.width, RT_MAX_DIM);
    const h: u32 = @min(rt.height, RT_MAX_DIM);
    return .{
        .width = w,
        .height = h,
        .stride = w * 4,
        .pixels = &g_rt_pixels[rt.slot_idx],
    };
}

fn brushColorRgba(brush_ptr: ?*anyopaque) core.Rgba8 {
    const bp = brush_ptr orelse return .{ .r = 255, .g = 255, .b = 255, .a = 255 };
    const b: *const SolidBrushObj = @ptrCast(@alignCast(bp));
    var c = b.color;
    c.a *= core.clampF32(b.opacity, 0.0, 1.0);
    return c.toRgba8();
}

// --- SolidColorBrush Methods ---

fn brushQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID2D1SolidColorBrush)) {
        _ = brushAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn brushAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const b: *SolidBrushObj = @ptrCast(@alignCast(self));
    b.ref_count += 1;
    return b.ref_count;
}

fn brushRelease(self: *anyopaque) callconv(win_cc) u32 {
    const b: *SolidBrushObj = @ptrCast(@alignCast(self));
    if (b.ref_count > 0) b.ref_count -= 1;
    if (b.ref_count == 0) b.in_use = 0;
    return b.ref_count;
}

fn resourceGetFactory(_: *anyopaque, pp_factory: *?*anyopaque) callconv(win_cc) void {
    pp_factory.* = &g_factory;
}

fn brushSetOpacity(self: *anyopaque, opacity: f32) callconv(win_cc) void {
    const b: *SolidBrushObj = @ptrCast(@alignCast(self));
    b.opacity = opacity;
}

fn brushSetTransform(self: *anyopaque, mat: ?*const core.Matrix3x2F) callconv(win_cc) void {
    const b: *SolidBrushObj = @ptrCast(@alignCast(self));
    if (mat) |m| b.transform = m.*;
}

fn brushGetOpacity(self: *anyopaque) callconv(win_cc) f32 {
    const b: *const SolidBrushObj = @ptrCast(@alignCast(self));
    return b.opacity;
}

fn brushGetTransform(self: *anyopaque, mat: ?*core.Matrix3x2F) callconv(win_cc) void {
    const b: *const SolidBrushObj = @ptrCast(@alignCast(self));
    if (mat) |m| m.* = b.transform;
}

fn brushSetColor(self: *anyopaque, color: ?*const core.ColorF) callconv(win_cc) void {
    const b: *SolidBrushObj = @ptrCast(@alignCast(self));
    if (color) |c| b.color = c.*;
}

fn brushGetColor(self: *anyopaque, out: *core.ColorF) callconv(win_cc) *core.ColorF {
    const b: *const SolidBrushObj = @ptrCast(@alignCast(self));
    out.* = b.color;
    return out;
}

const g_brush_vtbl = ID2D1SolidColorBrushVtbl{
    .QueryInterface = brushQI,
    .AddRef = brushAddRef,
    .Release = brushRelease,
    .GetFactory = resourceGetFactory,
    .SetOpacity = brushSetOpacity,
    .SetTransform = brushSetTransform,
    .GetOpacity = brushGetOpacity,
    .GetTransform = brushGetTransform,
    .SetColor = brushSetColor,
    .GetColor = brushGetColor,
};

// --- GeometrySink & PathGeometry Methods ---

fn sinkQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID2D1GeometrySink)) {
        _ = sinkAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn sinkAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    s.ref_count += 1;
    return s.ref_count;
}

fn sinkRelease(self: *anyopaque) callconv(win_cc) u32 {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    if (s.ref_count > 0) s.ref_count -= 1;
    return s.ref_count;
}

fn sinkSetFillMode(self: *anyopaque, mode: u32) callconv(win_cc) void {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    s.fill_mode = mode;
}

fn sinkSetSegmentFlags(self: *anyopaque, flags: u32) callconv(win_cc) void {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    s.seg_flags = flags;
}

fn pathPushPoint(p: *PathGeometryObj, pt: core.Point2F) void {
    if (p.point_count < MAX_PATH_POINTS) {
        p.points[p.point_count] = pt;
        p.point_count += 1;
    }
}

fn sinkBeginFigure(self: *anyopaque, start: core.Point2F, _: u32) callconv(win_cc) void {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    if (s.is_open == 0) return;
    const p = &g_paths[s.path_idx];
    s.in_figure = 1;
    p.figure_count += 1;
    pathPushPoint(p, start);
}

fn sinkAddLines(self: *anyopaque, pts: ?[*]const core.Point2F, count: u32) callconv(win_cc) void {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    const arr = pts orelse return;
    if (s.is_open == 0) return;
    const p = &g_paths[s.path_idx];
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        pathPushPoint(p, arr[i]);
        p.segment_count += 1;
    }
}

fn sinkAddBeziers(self: *anyopaque, segs: ?[*]const D2D1_BEZIER_SEGMENT, count: u32) callconv(win_cc) void {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    const arr = segs orelse return;
    if (s.is_open == 0) return;
    const p = &g_paths[s.path_idx];
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        pathPushPoint(p, arr[i].point3);
        p.segment_count += 1;
    }
}

fn sinkEndFigure(self: *anyopaque, _: u32) callconv(win_cc) void {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    s.in_figure = 0;
}

fn sinkClose(self: *anyopaque) callconv(win_cc) i32 {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    s.is_open = 0;
    s.in_figure = 0;
    return abi.S_OK;
}

fn sinkAddLine(self: *anyopaque, pt: core.Point2F) callconv(win_cc) void {
    const s: *GeometrySinkObj = @ptrCast(@alignCast(self));
    if (s.is_open == 0) return;
    const p = &g_paths[s.path_idx];
    pathPushPoint(p, pt);
    p.segment_count += 1;
}

fn sinkAddBezier(self: *anyopaque, seg: ?*const D2D1_BEZIER_SEGMENT) callconv(win_cc) void {
    const b = seg orelse return;
    sinkAddLine(self, b.point3);
}

fn sinkAddQuadraticBezier(self: *anyopaque, seg: ?*const D2D1_QUADRATIC_BEZIER_SEGMENT) callconv(win_cc) void {
    const b = seg orelse return;
    sinkAddLine(self, b.point2);
}

fn sinkAddQuadraticBeziers(self: *anyopaque, segs: ?[*]const D2D1_QUADRATIC_BEZIER_SEGMENT, count: u32) callconv(win_cc) void {
    const arr = segs orelse return;
    var i: u32 = 0;
    while (i < count) : (i += 1) sinkAddLine(self, arr[i].point2);
}

fn sinkAddArc(self: *anyopaque, seg: ?*const D2D1_ARC_SEGMENT) callconv(win_cc) void {
    const a = seg orelse return;
    sinkAddLine(self, a.point);
}

const g_sink_vtbl = ID2D1GeometrySinkVtbl{
    .QueryInterface = sinkQI,
    .AddRef = sinkAddRef,
    .Release = sinkRelease,
    .SetFillMode = sinkSetFillMode,
    .SetSegmentFlags = sinkSetSegmentFlags,
    .BeginFigure = sinkBeginFigure,
    .AddLines = sinkAddLines,
    .AddBeziers = sinkAddBeziers,
    .EndFigure = sinkEndFigure,
    .Close = sinkClose,
    .AddLine = sinkAddLine,
    .AddBezier = sinkAddBezier,
    .AddQuadraticBezier = sinkAddQuadraticBezier,
    .AddQuadraticBeziers = sinkAddQuadraticBeziers,
    .AddArc = sinkAddArc,
};

fn pathQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID2D1PathGeometry)) {
        _ = pathAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn pathAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const p: *PathGeometryObj = @ptrCast(@alignCast(self));
    p.ref_count += 1;
    return p.ref_count;
}

fn pathRelease(self: *anyopaque) callconv(win_cc) u32 {
    const p: *PathGeometryObj = @ptrCast(@alignCast(self));
    if (p.ref_count > 0) p.ref_count -= 1;
    if (p.ref_count == 0) p.in_use = 0;
    return p.ref_count;
}

fn pathGetBounds(self: *anyopaque, world: ?*const core.Matrix3x2F, out: ?*core.RectF) callconv(win_cc) i32 {
    const rect = out orelse return abi.E_POINTER;
    const p: *const PathGeometryObj = @ptrCast(@alignCast(self));
    if (p.point_count == 0) {
        rect.* = .{};
        return abi.S_OK;
    }
    const m = if (world) |w| w.* else core.Matrix3x2F.identity();
    const p0 = m.transformPoint(p.points[0]);
    var min_x = p0.x;
    var min_y = p0.y;
    var max_x = p0.x;
    var max_y = p0.y;
    var i: u32 = 1;
    while (i < p.point_count) : (i += 1) {
        const tp = m.transformPoint(p.points[i]);
        if (tp.x < min_x) min_x = tp.x;
        if (tp.y < min_y) min_y = tp.y;
        if (tp.x > max_x) max_x = tp.x;
        if (tp.y > max_y) max_y = tp.y;
    }
    rect.* = .{ .left = min_x, .top = min_y, .right = max_x, .bottom = max_y };
    return abi.S_OK;
}

fn pathGetWidenedBounds(self: *anyopaque, stroke: f32, _: ?*anyopaque, world: ?*const core.Matrix3x2F, _: f32, out: ?*core.RectF) callconv(win_cc) i32 {
    const hr = pathGetBounds(self, world, out);
    if (hr == abi.S_OK) {
        if (out) |r| {
            const half = stroke * 0.5;
            r.left -= half;
            r.top -= half;
            r.right += half;
            r.bottom += half;
        }
    }
    return hr;
}

fn pathStrokeContains(_: *anyopaque, _: core.Point2F, _: f32, _: ?*anyopaque, _: ?*const core.Matrix3x2F, _: f32, contains: ?*i32) callconv(win_cc) i32 {
    if (contains) |c| c.* = 0;
    return abi.S_OK;
}

fn pathFillContains(self: *anyopaque, pt: core.Point2F, world: ?*const core.Matrix3x2F, _: f32, contains: ?*i32) callconv(win_cc) i32 {
    const c = contains orelse return abi.E_POINTER;
    var b = core.RectF{};
    _ = pathGetBounds(self, world, &b);
    c.* = if (pt.x >= b.left and pt.x <= b.right and pt.y >= b.top and pt.y <= b.bottom) 1 else 0;
    return abi.S_OK;
}

fn pathCompare(_: *anyopaque, _: ?*anyopaque, _: ?*const core.Matrix3x2F, _: f32, rel: ?*u32) callconv(win_cc) i32 {
    if (rel) |r| r.* = 0;
    return abi.S_OK;
}

fn pathNoopSimplify(_: *anyopaque, _: u32, _: ?*const core.Matrix3x2F, _: f32, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn pathNoopTess(_: *anyopaque, _: ?*const core.Matrix3x2F, _: f32, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn pathNoopCombine(_: *anyopaque, _: ?*anyopaque, _: u32, _: ?*const core.Matrix3x2F, _: f32, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn pathComputeArea(self: *anyopaque, world: ?*const core.Matrix3x2F, _: f32, area_out: ?*f32) callconv(win_cc) i32 {
    const out = area_out orelse return abi.E_POINTER;
    var b = core.RectF{};
    _ = pathGetBounds(self, world, &b);
    out.* = @max(@as(f32, 0.0), (b.right - b.left) * (b.bottom - b.top));
    return abi.S_OK;
}

fn pathComputeLength(self: *anyopaque, world: ?*const core.Matrix3x2F, _: f32, len_out: ?*f32) callconv(win_cc) i32 {
    const out = len_out orelse return abi.E_POINTER;
    const p: *const PathGeometryObj = @ptrCast(@alignCast(self));
    const m = if (world) |w| w.* else core.Matrix3x2F.identity();
    var total: f32 = 0.0;
    var i: u32 = 1;
    while (i < p.point_count) : (i += 1) {
        const a = m.transformPoint(p.points[i - 1]);
        const b = m.transformPoint(p.points[i]);
        const dx = b.x - a.x;
        const dy = b.y - a.y;
        total += @sqrt(dx * dx + dy * dy);
    }
    out.* = total;
    return abi.S_OK;
}

fn pathComputePointAtLength(self: *anyopaque, _: f32, world: ?*const core.Matrix3x2F, _: f32, pt: ?*core.Point2F, tan: ?*core.Point2F) callconv(win_cc) i32 {
    const p: *const PathGeometryObj = @ptrCast(@alignCast(self));
    const m = if (world) |w| w.* else core.Matrix3x2F.identity();
    if (pt) |o| o.* = if (p.point_count > 0) m.transformPoint(p.points[0]) else .{};
    if (tan) |t| t.* = .{ .x = 1.0, .y = 0.0 };
    return abi.S_OK;
}

fn pathWiden(_: *anyopaque, _: f32, _: ?*anyopaque, _: ?*const core.Matrix3x2F, _: f32, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn pathOpen(self: *anyopaque, pp_sink: *?*anyopaque) callconv(win_cc) i32 {
    const p: *PathGeometryObj = @ptrCast(@alignCast(self));
    p.sink.is_open = 1;
    p.sink.ref_count += 1;
    pp_sink.* = &p.sink;
    return abi.S_OK;
}

fn pathStream(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn pathGetSegmentCount(self: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const o = out orelse return abi.E_POINTER;
    const p: *const PathGeometryObj = @ptrCast(@alignCast(self));
    o.* = p.segment_count;
    return abi.S_OK;
}

fn pathGetFigureCount(self: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const o = out orelse return abi.E_POINTER;
    const p: *const PathGeometryObj = @ptrCast(@alignCast(self));
    o.* = p.figure_count;
    return abi.S_OK;
}

const g_path_vtbl = ID2D1PathGeometryVtbl{
    .QueryInterface = pathQI,
    .AddRef = pathAddRef,
    .Release = pathRelease,
    .GetFactory = resourceGetFactory,
    .GetBounds = pathGetBounds,
    .GetWidenedBounds = pathGetWidenedBounds,
    .StrokeContainsPoint = pathStrokeContains,
    .FillContainsPoint = pathFillContains,
    .CompareWithGeometry = pathCompare,
    .Simplify = pathNoopSimplify,
    .Tessellate = pathNoopTess,
    .CombineWithGeometry = pathNoopCombine,
    .Outline = pathNoopTess,
    .ComputeArea = pathComputeArea,
    .ComputeLength = pathComputeLength,
    .ComputePointAtLength = pathComputePointAtLength,
    .Widen = pathWiden,
    .Open = pathOpen,
    .Stream = pathStream,
    .GetSegmentCount = pathGetSegmentCount,
    .GetFigureCount = pathGetFigureCount,
};

// --- RenderTarget / DeviceContext Methods ---

fn rtQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID2D1RenderTarget) or id.eql(IID_ID2D1DeviceContext)) {
        _ = rtAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn rtAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    rt.ref_count += 1;
    return rt.ref_count;
}

fn rtRelease(self: *anyopaque) callconv(win_cc) u32 {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    if (rt.ref_count > 0) rt.ref_count -= 1;
    if (rt.ref_count == 0) rt.in_use = 0;
    return rt.ref_count;
}

fn rtCreateSolidColorBrush(_: *anyopaque, color: ?*const core.ColorF, props: ?*const D2D1_BRUSH_PROPERTIES, pp_brush: *?*anyopaque) callconv(win_cc) i32 {
    pp_brush.* = null;
    const col = color orelse return abi.E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_brushes) |*b| {
        if (b.in_use == 0) {
            b.* = .{
                .lpVtbl = &g_brush_vtbl,
                .in_use = 1,
                .ref_count = 1,
                .color = col.*,
                .opacity = if (props) |p| p.opacity else 1.0,
                .transform = if (props) |p| p.transform else core.Matrix3x2F.identity(),
            };
            pp_brush.* = b;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn rtDrawLine(self: *anyopaque, p0: core.Point2F, p1: core.Point2F, brush: ?*anyopaque, _: f32, _: ?*anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const a = rt.transform.transformPoint(p0);
    const b = rt.transform.transformPoint(p1);
    var c = rtCanvas(rt);
    c.drawLine(@intFromFloat(@round(a.x)), @intFromFloat(@round(a.y)), @intFromFloat(@round(b.x)), @intFromFloat(@round(b.y)), brushColorRgba(brush));
}

fn rtDrawRectangle(self: *anyopaque, rect_opt: ?*const core.RectF, brush: ?*anyopaque, _: f32, _: ?*anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const r = rect_opt orelse return;
    const tl = rt.transform.transformPoint(.{ .x = r.left, .y = r.top });
    const br = rt.transform.transformPoint(.{ .x = r.right, .y = r.bottom });
    var c = rtCanvas(rt);
    c.drawRect(
        @intFromFloat(@round(tl.x)),
        @intFromFloat(@round(tl.y)),
        @intFromFloat(@round(br.x - tl.x)),
        @intFromFloat(@round(br.y - tl.y)),
        brushColorRgba(brush),
    );
}

fn rtFillRectangle(self: *anyopaque, rect_opt: ?*const core.RectF, brush: ?*anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const r = rect_opt orelse return;
    const tl = rt.transform.transformPoint(.{ .x = r.left, .y = r.top });
    const br = rt.transform.transformPoint(.{ .x = r.right, .y = r.bottom });
    var c = rtCanvas(rt);
    c.fillRect(
        @intFromFloat(@round(tl.x)),
        @intFromFloat(@round(tl.y)),
        @intFromFloat(@round(br.x - tl.x)),
        @intFromFloat(@round(br.y - tl.y)),
        brushColorRgba(brush),
    );
}

fn rtDrawEllipse(self: *anyopaque, ell_opt: ?*const D2D1_ELLIPSE, brush: ?*anyopaque, _: f32, _: ?*anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const e = ell_opt orelse return;
    const ctr = rt.transform.transformPoint(e.point);
    var c = rtCanvas(rt);
    c.drawEllipse(ctr.x - e.radiusX, ctr.y - e.radiusY, e.radiusX * 2.0, e.radiusY * 2.0, brushColorRgba(brush));
}

fn rtFillEllipse(self: *anyopaque, ell_opt: ?*const D2D1_ELLIPSE, brush: ?*anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const e = ell_opt orelse return;
    const ctr = rt.transform.transformPoint(e.point);
    var c = rtCanvas(rt);
    c.fillEllipse(ctr.x - e.radiusX, ctr.y - e.radiusY, e.radiusX * 2.0, e.radiusY * 2.0, brushColorRgba(brush));
}

fn rtDrawGeometry(self: *anyopaque, geo_opt: ?*anyopaque, brush: ?*anyopaque, _: f32, _: ?*anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const gp = geo_opt orelse return;
    const p: *const PathGeometryObj = @ptrCast(@alignCast(gp));
    if (p.point_count < 2) return;
    var c = rtCanvas(rt);
    const col = brushColorRgba(brush);
    var i: u32 = 1;
    while (i < p.point_count) : (i += 1) {
        const a = rt.transform.transformPoint(p.points[i - 1]);
        const b = rt.transform.transformPoint(p.points[i]);
        c.drawLine(@intFromFloat(@round(a.x)), @intFromFloat(@round(a.y)), @intFromFloat(@round(b.x)), @intFromFloat(@round(b.y)), col);
    }
}

fn rtFillGeometry(self: *anyopaque, geo_opt: ?*anyopaque, brush: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const gp = geo_opt orelse return;
    var bounds = core.RectF{};
    _ = pathGetBounds(gp, &rt.transform, &bounds);
    var c = rtCanvas(rt);
    c.fillRect(
        @intFromFloat(@round(bounds.left)),
        @intFromFloat(@round(bounds.top)),
        @intFromFloat(@round(bounds.right - bounds.left)),
        @intFromFloat(@round(bounds.bottom - bounds.top)),
        brushColorRgba(brush),
    );
}

fn rtSetTransform(self: *anyopaque, mat: ?*const core.Matrix3x2F) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    rt.transform = if (mat) |m| m.* else core.Matrix3x2F.identity();
}

fn rtGetTransform(self: *anyopaque, mat: ?*core.Matrix3x2F) callconv(win_cc) void {
    const rt: *const RenderTargetObj = @ptrCast(@alignCast(self));
    if (mat) |m| m.* = rt.transform;
}

fn rtSetAntialiasMode(self: *anyopaque, mode: u32) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    rt.antialias_mode = mode;
}

fn rtGetAntialiasMode(self: *anyopaque) callconv(win_cc) u32 {
    const rt: *const RenderTargetObj = @ptrCast(@alignCast(self));
    return rt.antialias_mode;
}

fn rtClear(self: *anyopaque, color: ?*const core.ColorF) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    const col = if (color) |c| c.toRgba8() else core.Rgba8{ .r = 0, .g = 0, .b = 0, .a = 255 };
    var canvas = rtCanvas(rt);
    canvas.clear(col);
}

fn rtBeginDraw(self: *anyopaque) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    rt.drawing = 1;
}

fn rtEndDraw(self: *anyopaque, tag1: ?*u64, tag2: ?*u64) callconv(win_cc) i32 {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    rt.drawing = 0;
    if (tag1) |t| t.* = 0;
    if (tag2) |t| t.* = 0;
    return abi.S_OK;
}

fn rtFlush(_: *anyopaque, tag1: ?*u64, tag2: ?*u64) callconv(win_cc) i32 {
    if (tag1) |t| t.* = 0;
    if (tag2) |t| t.* = 0;
    return abi.S_OK;
}

fn rtSetDpi(self: *anyopaque, dpi_x: f32, dpi_y: f32) callconv(win_cc) void {
    const rt: *RenderTargetObj = @ptrCast(@alignCast(self));
    rt.dpi_x = if (dpi_x > 0) dpi_x else 96.0;
    rt.dpi_y = if (dpi_y > 0) dpi_y else 96.0;
}

fn rtGetDpi(self: *anyopaque, dpi_x: ?*f32, dpi_y: ?*f32) callconv(win_cc) void {
    const rt: *const RenderTargetObj = @ptrCast(@alignCast(self));
    if (dpi_x) |x| x.* = rt.dpi_x;
    if (dpi_y) |y| y.* = rt.dpi_y;
}

fn rtGetSize(self: *anyopaque, out: *core.SizeF) callconv(win_cc) *core.SizeF {
    const rt: *const RenderTargetObj = @ptrCast(@alignCast(self));
    out.* = .{
        .width = @as(f32, @floatFromInt(rt.width)) * (96.0 / rt.dpi_x),
        .height = @as(f32, @floatFromInt(rt.height)) * (96.0 / rt.dpi_y),
    };
    return out;
}

fn rtGetPixelSize(self: *anyopaque, out: *core.SizeU) callconv(win_cc) *core.SizeU {
    const rt: *const RenderTargetObj = @ptrCast(@alignCast(self));
    out.* = .{ .width = rt.width, .height = rt.height };
    return out;
}

fn rtGetPixelFormat(self: *anyopaque, out: *D2D1_PIXEL_FORMAT) callconv(win_cc) *D2D1_PIXEL_FORMAT {
    const rt: *const RenderTargetObj = @ptrCast(@alignCast(self));
    out.* = rt.pixel_format;
    return out;
}

const g_rt_vtbl = ID2D1RenderTargetVtbl{
    .QueryInterface = rtQI,
    .AddRef = rtAddRef,
    .Release = rtRelease,
    .GetFactory = resourceGetFactory,
    .CreateSolidColorBrush = rtCreateSolidColorBrush,
    .DrawLine = rtDrawLine,
    .DrawRectangle = rtDrawRectangle,
    .FillRectangle = rtFillRectangle,
    .DrawEllipse = rtDrawEllipse,
    .FillEllipse = rtFillEllipse,
    .DrawGeometry = rtDrawGeometry,
    .FillGeometry = rtFillGeometry,
    .SetTransform = rtSetTransform,
    .GetTransform = rtGetTransform,
    .SetAntialiasMode = rtSetAntialiasMode,
    .GetAntialiasMode = rtGetAntialiasMode,
    .Clear = rtClear,
    .BeginDraw = rtBeginDraw,
    .EndDraw = rtEndDraw,
    .Flush = rtFlush,
    .SetDpi = rtSetDpi,
    .GetDpi = rtGetDpi,
    .GetSize = rtGetSize,
    .GetPixelSize = rtGetPixelSize,
    .GetPixelFormat = rtGetPixelFormat,
};

fn allocRenderTarget(width: u32, height: u32, dpi_x: f32, dpi_y: f32, pf: D2D1_PIXEL_FORMAT) ?*RenderTargetObj {
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_rts, 0..) |*rt, idx| {
        if (rt.in_use == 0) {
            const w: u32 = if (width > 0) @min(width, RT_MAX_DIM) else 64;
            const h: u32 = if (height > 0) @min(height, RT_MAX_DIM) else 64;
            rt.* = .{
                .lpVtbl = &g_rt_vtbl,
                .in_use = 1,
                .ref_count = 1,
                .width = w,
                .height = h,
                .dpi_x = if (dpi_x > 0) dpi_x else 96.0,
                .dpi_y = if (dpi_y > 0) dpi_y else 96.0,
                .pixel_format = pf,
                .slot_idx = @intCast(idx),
            };
            @memset(&g_rt_pixels[idx], 0);
            return rt;
        }
    }
    return null;
}

// --- ID2D1Device ---

fn devQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID2D1Device)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn devAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn devRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn devCreateDeviceContext(_: *anyopaque, _: u32, pp_ctx: *?*anyopaque) callconv(win_cc) i32 {
    const rt = allocRenderTarget(64, 64, 96.0, 96.0, .{}) orelse {
        pp_ctx.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_ctx.* = rt;
    return abi.S_OK;
}

fn devCreatePrintControl(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*const anyopaque, pp_pc: *?*anyopaque) callconv(win_cc) i32 {
    pp_pc.* = null;
    return abi.E_NOTIMPL;
}

fn devSetMaxTexMem(self: *anyopaque, max_mem: u64) callconv(win_cc) void {
    const d: *DeviceObj = @ptrCast(@alignCast(self));
    d.max_tex_mem = max_mem;
}

fn devGetMaxTexMem(self: *anyopaque) callconv(win_cc) u64 {
    const d: *const DeviceObj = @ptrCast(@alignCast(self));
    return d.max_tex_mem;
}

fn devClearResources(_: *anyopaque, _: u32) callconv(win_cc) void {}

const g_device_vtbl = ID2D1DeviceVtbl{
    .QueryInterface = devQI,
    .AddRef = devAddRef,
    .Release = devRelease,
    .GetFactory = resourceGetFactory,
    .CreateDeviceContext = devCreateDeviceContext,
    .CreatePrintControl = devCreatePrintControl,
    .SetMaximumTextureMemory = devSetMaxTexMem,
    .GetMaximumTextureMemory = devGetMaxTexMem,
    .ClearResources = devClearResources,
};

var g_device = DeviceObj{ .lpVtbl = &g_device_vtbl };

// --- ID2D1Factory ---

fn facQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ID2D1Factory) or id.eql(IID_ID2D1Factory1)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn facAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn facRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn facReloadMetrics(_: *anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn facGetDesktopDpi(_: *anyopaque, dpi_x: ?*f32, dpi_y: ?*f32) callconv(win_cc) void {
    if (dpi_x) |x| x.* = 96.0;
    if (dpi_y) |y| y.* = 96.0;
}

fn allocPathGeometry() ?*PathGeometryObj {
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_paths, 0..) |*p, idx| {
        if (p.in_use == 0) {
            p.* = .{
                .lpVtbl = &g_path_vtbl,
                .in_use = 1,
                .ref_count = 1,
                .sink = .{ .lpVtbl = &g_sink_vtbl, .path_idx = @intCast(idx) },
            };
            return p;
        }
    }
    return null;
}

fn facCreatePathGeometry(_: *anyopaque, pp_path: *?*anyopaque) callconv(win_cc) i32 {
    const p = allocPathGeometry() orelse {
        pp_path.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_path.* = p;
    return abi.S_OK;
}

fn facCreateRectGeometry(_: *anyopaque, rect_opt: ?*const core.RectF, pp_geo: *?*anyopaque) callconv(win_cc) i32 {
    const r = rect_opt orelse {
        pp_geo.* = null;
        return abi.E_INVALIDARG;
    };
    const p = allocPathGeometry() orelse {
        pp_geo.* = null;
        return abi.E_OUTOFMEMORY;
    };
    p.figure_count = 1;
    p.segment_count = 4;
    pathPushPoint(p, .{ .x = r.left, .y = r.top });
    pathPushPoint(p, .{ .x = r.right, .y = r.top });
    pathPushPoint(p, .{ .x = r.right, .y = r.bottom });
    pathPushPoint(p, .{ .x = r.left, .y = r.bottom });
    pp_geo.* = p;
    return abi.S_OK;
}

fn facCreateRoundedRectGeometry(_: *anyopaque, _: ?*const anyopaque, pp_geo: *?*anyopaque) callconv(win_cc) i32 {
    return facCreatePathGeometry(&g_factory, pp_geo);
}

fn facCreateEllipseGeometry(_: *anyopaque, ell_opt: ?*const D2D1_ELLIPSE, pp_geo: *?*anyopaque) callconv(win_cc) i32 {
    const e = ell_opt orelse {
        pp_geo.* = null;
        return abi.E_INVALIDARG;
    };
    const p = allocPathGeometry() orelse {
        pp_geo.* = null;
        return abi.E_OUTOFMEMORY;
    };
    p.figure_count = 1;
    p.segment_count = 4;
    pathPushPoint(p, .{ .x = e.point.x - e.radiusX, .y = e.point.y - e.radiusY });
    pathPushPoint(p, .{ .x = e.point.x + e.radiusX, .y = e.point.y + e.radiusY });
    pp_geo.* = p;
    return abi.S_OK;
}

fn facCreateGeometryGroup(_: *anyopaque, _: u32, _: ?*anyopaque, _: u32, pp_geo: *?*anyopaque) callconv(win_cc) i32 {
    return facCreatePathGeometry(&g_factory, pp_geo);
}

fn facCreateTransformedGeometry(_: *anyopaque, _: ?*anyopaque, _: ?*const core.Matrix3x2F, pp_geo: *?*anyopaque) callconv(win_cc) i32 {
    return facCreatePathGeometry(&g_factory, pp_geo);
}

fn facCreateStrokeStyle(_: *anyopaque, _: ?*const anyopaque, _: ?[*]const f32, _: u32, pp_style: *?*anyopaque) callconv(win_cc) i32 {
    pp_style.* = &g_factory;
    return abi.S_OK;
}

fn facCreateDrawingStateBlock(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, pp_block: *?*anyopaque) callconv(win_cc) i32 {
    pp_block.* = &g_factory;
    return abi.S_OK;
}

fn facCreateWicBitmapRT(_: *anyopaque, _: ?*anyopaque, props: ?*const D2D1_RENDER_TARGET_PROPERTIES, pp_rt: *?*anyopaque) callconv(win_cc) i32 {
    const p = if (props) |pr| pr.* else D2D1_RENDER_TARGET_PROPERTIES{};
    const rt = allocRenderTarget(64, 64, p.dpiX, p.dpiY, p.pixelFormat) orelse {
        pp_rt.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_rt.* = rt;
    return abi.S_OK;
}

fn facCreateHwndRT(_: *anyopaque, props: ?*const D2D1_RENDER_TARGET_PROPERTIES, hwnd_props: ?*const D2D1_HWND_RENDER_TARGET_PROPERTIES, pp_rt: *?*anyopaque) callconv(win_cc) i32 {
    const p = if (props) |pr| pr.* else D2D1_RENDER_TARGET_PROPERTIES{};
    const hp = if (hwnd_props) |h| h.* else D2D1_HWND_RENDER_TARGET_PROPERTIES{};
    const rt = allocRenderTarget(hp.pixelSize.width, hp.pixelSize.height, p.dpiX, p.dpiY, p.pixelFormat) orelse {
        pp_rt.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_rt.* = rt;
    return abi.S_OK;
}

fn facCreateDxgiRT(_: *anyopaque, _: ?*anyopaque, props: ?*const D2D1_RENDER_TARGET_PROPERTIES, pp_rt: *?*anyopaque) callconv(win_cc) i32 {
    return facCreateWicBitmapRT(&g_factory, null, props, pp_rt);
}

fn facCreateDCRT(_: *anyopaque, props: ?*const D2D1_RENDER_TARGET_PROPERTIES, pp_rt: *?*anyopaque) callconv(win_cc) i32 {
    return facCreateWicBitmapRT(&g_factory, null, props, pp_rt);
}

const g_factory_vtbl = ID2D1FactoryVtbl{
    .QueryInterface = facQI,
    .AddRef = facAddRef,
    .Release = facRelease,
    .ReloadSystemMetrics = facReloadMetrics,
    .GetDesktopDpi = facGetDesktopDpi,
    .CreateRectangleGeometry = facCreateRectGeometry,
    .CreateRoundedRectangleGeometry = facCreateRoundedRectGeometry,
    .CreateEllipseGeometry = facCreateEllipseGeometry,
    .CreateGeometryGroup = facCreateGeometryGroup,
    .CreateTransformedGeometry = facCreateTransformedGeometry,
    .CreatePathGeometry = facCreatePathGeometry,
    .CreateStrokeStyle = facCreateStrokeStyle,
    .CreateDrawingStateBlock = facCreateDrawingStateBlock,
    .CreateWicBitmapRenderTarget = facCreateWicBitmapRT,
    .CreateHwndRenderTarget = facCreateHwndRT,
    .CreateDxgiSurfaceRenderTarget = facCreateDxgiRT,
    .CreateDCRenderTarget = facCreateDCRT,
};

var g_factory = FactoryObj{ .lpVtbl = &g_factory_vtbl };

// ============================================================================
// Exported Direct2D Functions (13 exports)
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn D2D1CreateFactory(
    _: u32,
    riid: ?*const abi.Guid,
    _: ?*const anyopaque,
    pp_if: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_if orelse return abi.E_POINTER;
    out.* = null;
    if (riid) |id| {
        if (!id.eql(abi.IID_IUnknown) and !id.eql(IID_ID2D1Factory) and !id.eql(IID_ID2D1Factory1)) {
            return abi.E_NOINTERFACE;
        }
    }
    out.* = &g_factory;
    return abi.S_OK;
}

pub export fn D2D1MakeRotateMatrix(
    angle: f32,
    center: core.Point2F,
    matrix: ?*core.Matrix3x2F,
) callconv(win_cc) void {
    const out = matrix orelse return;
    out.* = core.Matrix3x2F.rotation(angle, center.x, center.y);
}

pub export fn D2D1MakeSkewMatrix(
    angle_x: f32,
    angle_y: f32,
    center: core.Point2F,
    matrix: ?*core.Matrix3x2F,
) callconv(win_cc) void {
    const out = matrix orelse return;
    out.* = core.Matrix3x2F.skew(angle_x, angle_y, center.x, center.y);
}

pub export fn D2D1IsMatrixInvertible(matrix: ?*const core.Matrix3x2F) callconv(win_cc) DllBool {
    const m = matrix orelse return core.dllFalse();
    return if (m.isInvertible()) core.dllTrue() else core.dllFalse();
}

pub export fn D2D1InvertMatrix(matrix: ?*core.Matrix3x2F) callconv(win_cc) DllBool {
    const m = matrix orelse return core.dllFalse();
    if (m.invert()) |inv| {
        m.* = inv;
        return core.dllTrue();
    }
    return core.dllFalse();
}

pub export fn D2D1ConvertColorSpace(
    source_space: u32,
    dest_space: u32,
    color: ?*const core.ColorF,
) callconv(win_cc) core.ColorF {
    const c = if (color) |ptr| ptr.* else core.ColorF{};
    if (source_space == dest_space) return c;
    if (source_space == D2D1_COLOR_SPACE_SRGB and dest_space == D2D1_COLOR_SPACE_SCRGB) {
        return .{
            .r = core.srgbToLinear(c.r),
            .g = core.srgbToLinear(c.g),
            .b = core.srgbToLinear(c.b),
            .a = c.a,
        };
    }
    if (source_space == D2D1_COLOR_SPACE_SCRGB and dest_space == D2D1_COLOR_SPACE_SRGB) {
        return .{
            .r = core.linearToSrgb(c.r),
            .g = core.linearToSrgb(c.g),
            .b = core.linearToSrgb(c.b),
            .a = c.a,
        };
    }
    return c;
}

pub export fn D2D1SinCos(angle: f32, s: ?*f32, c: ?*f32) callconv(win_cc) void {
    if (s) |sp| sp.* = @sin(angle);
    if (c) |cp| cp.* = @cos(angle);
}

pub export fn D2D1Tan(angle: f32) callconv(win_cc) f32 {
    return @tan(angle);
}

pub export fn D2D1Vec3Length(x: f32, y: f32, z: f32) callconv(win_cc) f32 {
    return @sqrt(x * x + y * y + z * z);
}

pub export fn D2D1CreateDevice(
    _: ?*anyopaque,
    _: ?*const anyopaque,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_device orelse return abi.E_POINTER;
    out.* = &g_device;
    return abi.S_OK;
}

pub export fn D2D1CreateDeviceContext(
    _: ?*anyopaque,
    _: ?*const anyopaque,
    pp_ctx: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_ctx orelse return abi.E_POINTER;
    return devCreateDeviceContext(&g_device, 0, out);
}

pub export fn D2D1ComputeMaximumScaleFactor(matrix: ?*const core.Matrix3x2F) callconv(win_cc) f32 {
    const m = matrix orelse return 0.0;
    return m.computeMaximumScaleFactor();
}

// ============================================================================
// Unit Tests
// ============================================================================

test "d2d1 factory, math exports, render target, brush, and path geometry" {
    var m: core.Matrix3x2F = undefined;
    D2D1MakeRotateMatrix(90.0, .{ .x = 0, .y = 0 }, &m);
    try std.testing.expectEqual(core.dllTrue(), D2D1IsMatrixInvertible(&m));
    try std.testing.expectEqual(core.dllTrue(), D2D1InvertMatrix(&m));
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), D2D1ComputeMaximumScaleFactor(&m), 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 5.0), D2D1Vec3Length(3.0, 4.0, 0.0), 1e-4);

    const srgb = core.ColorF{ .r = 0.5, .g = 0.25, .b = 0.75, .a = 1.0 };
    const lin = D2D1ConvertColorSpace(D2D1_COLOR_SPACE_SRGB, D2D1_COLOR_SPACE_SCRGB, &srgb);
    const back = D2D1ConvertColorSpace(D2D1_COLOR_SPACE_SCRGB, D2D1_COLOR_SPACE_SRGB, &lin);
    try std.testing.expectApproxEqAbs(srgb.r, back.r, 1e-4);

    // Create factory, render target, solid brush, and path geometry
    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, D2D1CreateFactory(0, &IID_ID2D1Factory, null, &fac_ptr));
    const fac: *FactoryObj = @ptrCast(@alignCast(fac_ptr.?));

    var rt_ptr: ?*anyopaque = null;
    const hp = D2D1_HWND_RENDER_TARGET_PROPERTIES{ .pixelSize = .{ .width = 32, .height = 32 } };
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateHwndRenderTarget(fac_ptr.?, null, &hp, &rt_ptr));
    const rt: *RenderTargetObj = @ptrCast(@alignCast(rt_ptr.?));

    var brush_ptr: ?*anyopaque = null;
    const red = core.ColorF{ .r = 1.0, .g = 0.0, .b = 0.0, .a = 1.0 };
    try std.testing.expectEqual(abi.S_OK, rt.lpVtbl.CreateSolidColorBrush(rt_ptr.?, &red, null, &brush_ptr));

    rt.lpVtbl.BeginDraw(rt_ptr.?);
    const clear_col = core.ColorF{ .r = 0, .g = 0, .b = 0, .a = 1 };
    rt.lpVtbl.Clear(rt_ptr.?, &clear_col);
    const rect = core.RectF{ .left = 4, .top = 4, .right = 12, .bottom = 12 };
    rt.lpVtbl.FillRectangle(rt_ptr.?, &rect, brush_ptr);
    try std.testing.expectEqual(abi.S_OK, rt.lpVtbl.EndDraw(rt_ptr.?, null, null));

    // Verify rendered pixel inside software canvas
    const canvas = rtCanvas(rt);
    try std.testing.expectEqual(@as(u8, 255), canvas.getPixel(6, 6).?.r);
    try std.testing.expectEqual(@as(u8, 0), canvas.getPixel(0, 0).?.r);

    // Path geometry + geometry sink
    var path_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreatePathGeometry(fac_ptr.?, &path_ptr));
    const path: *PathGeometryObj = @ptrCast(@alignCast(path_ptr.?));
    var sink_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, path.lpVtbl.Open(path_ptr.?, &sink_ptr));
    const sink: *GeometrySinkObj = @ptrCast(@alignCast(sink_ptr.?));
    sink.lpVtbl.BeginFigure(sink_ptr.?, .{ .x = 0, .y = 0 }, 0);
    sink.lpVtbl.AddLine(sink_ptr.?, .{ .x = 10, .y = 0 });
    sink.lpVtbl.AddLine(sink_ptr.?, .{ .x = 10, .y = 20 });
    sink.lpVtbl.EndFigure(sink_ptr.?, 1);
    try std.testing.expectEqual(abi.S_OK, sink.lpVtbl.Close(sink_ptr.?));

    var segs: u32 = 0;
    var figs: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, path.lpVtbl.GetSegmentCount(path_ptr.?, &segs));
    try std.testing.expectEqual(abi.S_OK, path.lpVtbl.GetFigureCount(path_ptr.?, &figs));
    try std.testing.expectEqual(@as(u32, 2), segs);
    try std.testing.expectEqual(@as(u32, 1), figs);

    _ = sink.lpVtbl.Release(sink_ptr.?);
    _ = path.lpVtbl.Release(path_ptr.?);
    const bobj: *SolidBrushObj = @ptrCast(@alignCast(brush_ptr.?));
    _ = bobj.lpVtbl.Release(brush_ptr.?);
    _ = rt.lpVtbl.Release(rt_ptr.?);
}
