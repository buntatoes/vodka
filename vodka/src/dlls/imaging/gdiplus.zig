// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch gdiplus.dll — GDI+ Flat API (2D Canvas, Brushes, Pens,
// Bitmaps, Matrices, Paths, Typography, and BMP/PNG Codec Descriptors).
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("imaging_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const abi = core.abi;
const utf16 = core.utf16;
const win_cc = core.win_cc;
const DllBool = core.DllBool;

// ============================================================================
// GDI+ Status Codes, Pixel Formats & Structs
// ============================================================================

pub const Ok: i32 = 0;
pub const GenericError: i32 = 1;
pub const InvalidParameter: i32 = 2;
pub const OutOfMemory: i32 = 3;
pub const ObjectBusy: i32 = 4;
pub const InsufficientBuffer: i32 = 5;
pub const NotImplemented: i32 = 6;
pub const FileNotFound: i32 = 10;

pub const PixelFormat24bppRGB: i32 = 0x00021808;
pub const PixelFormat32bppRGB: i32 = 0x00022009;
pub const PixelFormat32bppARGB: i32 = 0x0026200A;
pub const PixelFormat32bppPARGB: i32 = 0x000E200B;

pub const ImageTypeUnknown: i32 = 0;
pub const ImageTypeBitmap: i32 = 1;

pub const MatrixOrderPrepend: i32 = 0;
pub const MatrixOrderAppend: i32 = 1;

pub const GdiplusStartupInput = extern struct {
    GdiplusVersion: u32 = 1,
    DebugEventCallback: ?*anyopaque = null,
    SuppressBackgroundThread: i32 = 0,
    SuppressExternalCodecs: i32 = 0,
};

pub const GdiplusStartupOutput = extern struct {
    NotificationHook: ?*anyopaque = null,
    NotificationUnhook: ?*anyopaque = null,
};

pub const GpRectF = extern struct {
    X: f32 = 0,
    Y: f32 = 0,
    Width: f32 = 0,
    Height: f32 = 0,
};

pub const GpRect = extern struct {
    X: i32 = 0,
    Y: i32 = 0,
    Width: i32 = 0,
    Height: i32 = 0,
};

pub const BitmapData = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    Stride: i32 = 0,
    PixelFormat: i32 = PixelFormat32bppARGB,
    Scan0: ?*anyopaque = null,
    Reserved: usize = 0,
};

pub const ImageCodecInfo = extern struct {
    Clsid: abi.Guid,
    FormatID: abi.Guid,
    CodecName: ?[*:0]const u16,
    DllName: ?[*:0]const u16,
    FormatDescription: ?[*:0]const u16,
    FilenameExtension: ?[*:0]const u16,
    MimeType: ?[*:0]const u16,
    Flags: u32,
    Version: u32,
    SigCount: u32,
    SigSize: u32,
    SigPattern: ?[*]const u8,
    SigMask: ?[*]const u8,
};

// ============================================================================
// Fixed-Size Object & Allocator Pools (Freestanding Safe, Zero Syscalls)
// ============================================================================

const ALLOC_SLOTS = 64;
const ALLOC_SLOT_BYTES = 4096;
const MAX_BITMAPS = 16;
const BITMAP_MAX_DIM = 128;
const BITMAP_MAX_BYTES = BITMAP_MAX_DIM * BITMAP_MAX_DIM * 4;
const MAX_GRAPHICS = 16;
const MAX_PENS = 32;
const MAX_BRUSHES = 32;
const MAX_MATRICES = 32;
const MAX_PATHS = 16;
const MAX_PATH_PTS = 256;
const MAX_FONT_FAMILIES = 16;
const MAX_FONTS = 16;
const MAX_STR_FORMATS = 16;

const GpBitmap = struct {
    in_use: bool = false,
    slot_idx: usize = 0,
    width: u32 = 0,
    height: u32 = 0,
    stride: u32 = 0,
    pixel_format: i32 = PixelFormat32bppARGB,
    ext_scan0: ?[*]u8 = null,
    ext_stride: i32 = 0,
};

const GpGraphics = struct {
    in_use: bool = false,
    bitmap_idx: ?usize = null,
    smoothing_mode: i32 = 0,
};

const GpPen = struct {
    in_use: bool = false,
    color: u32 = 0xFF000000,
    width: f32 = 1.0,
};

const GpBrush = struct {
    in_use: bool = false,
    color: u32 = 0xFFFFFFFF,
};

const GpMatrix = struct {
    in_use: bool = false,
    mat: core.Matrix3x2F = core.Matrix3x2F.identity(),
};

const GpPath = struct {
    in_use: bool = false,
    fill_mode: i32 = 0,
    count: u32 = 0,
    points: [MAX_PATH_PTS]core.Point2F = std.mem.zeroes([MAX_PATH_PTS]core.Point2F),
};

const GpFontFamily = struct {
    in_use: bool = false,
    name: [64]u16 = std.mem.zeroes([64]u16),
    name_len: usize = 0,
    monospace: bool = false,
};

const GpFont = struct {
    in_use: bool = false,
    family_idx: usize = 0,
    em_size: f32 = 12.0,
    style: i32 = 0,
    unit: i32 = 2,
};

const GpStringFormat = struct {
    in_use: bool = false,
    flags: i32 = 0,
    lang: u16 = 0,
};

var g_lock = core.SpinLock{};
var g_alloc_used: [ALLOC_SLOTS]bool = @splat(false);
var g_alloc_pool: [ALLOC_SLOTS][ALLOC_SLOT_BYTES]u8 align(16) = std.mem.zeroes([ALLOC_SLOTS][ALLOC_SLOT_BYTES]u8);

var g_bitmaps: [MAX_BITMAPS]GpBitmap = @splat(.{});
var g_bitmap_pixels: [MAX_BITMAPS][BITMAP_MAX_BYTES]u8 = std.mem.zeroes([MAX_BITMAPS][BITMAP_MAX_BYTES]u8);
var g_graphics: [MAX_GRAPHICS]GpGraphics = @splat(.{});
var g_pens: [MAX_PENS]GpPen = @splat(.{});
var g_brushes: [MAX_BRUSHES]GpBrush = @splat(.{});
var g_matrices: [MAX_MATRICES]GpMatrix = @splat(.{});
var g_paths: [MAX_PATHS]GpPath = @splat(.{});
var g_families: [MAX_FONT_FAMILIES]GpFontFamily = @splat(.{});
var g_fonts: [MAX_FONTS]GpFont = @splat(.{});
var g_formats: [MAX_STR_FORMATS]GpStringFormat = @splat(.{});
var g_token_seq = std.atomic.Value(u32).init(1);

fn bitmapToCanvas(b: *GpBitmap) core.Canvas {
    return .{
        .width = b.width,
        .height = b.height,
        .stride = b.stride,
        .pixels = &g_bitmap_pixels[b.slot_idx],
    };
}

fn syncCanvasToExternal(b: *GpBitmap) void {
    const ext = b.ext_scan0 orelse return;
    const abs_stride: usize = @intCast(@abs(b.ext_stride));
    const core_fmt: core.PixelFormat = switch (b.pixel_format) {
        PixelFormat24bppRGB => .bgr24,
        PixelFormat32bppPARGB => .pbgra32,
        else => .bgra32,
    };
    const dbpp = core_fmt.bytesPerPixel();
    if (abs_stride < @as(usize, b.width) * dbpp) return;
    var y: usize = 0;
    while (y < b.height) : (y += 1) {
        const src_off = y * @as(usize, b.stride);
        const dst_off = y * abs_stride;
        _ = core.convertScanline(.rgba32, g_bitmap_pixels[b.slot_idx][src_off .. src_off + @as(usize, b.width) * 4], core_fmt, ext[dst_off .. dst_off + @as(usize, b.width) * dbpp], b.width);
    }
}

fn graphicsCanvas(g_opt: ?*anyopaque) ?*GpBitmap {
    const g: *GpGraphics = @ptrCast(@alignCast(g_opt orelse return null));
    const bidx = g.bitmap_idx orelse return null;
    if (bidx >= MAX_BITMAPS or !g_bitmaps[bidx].in_use) return null;
    return &g_bitmaps[bidx];
}

// ============================================================================
// Codec Descriptor Tables (BMP & PNG)
// ============================================================================

const CLSID_BMP_CODEC = abi.Guid{ .data1 = 0x557cf400, .data2 = 0x1a04, .data3 = 0x11d3, .data4 = .{ 0x9a, 0x73, 0x00, 0x00, 0xf8, 0x1e, 0xf3, 0x2e } };
const FMT_BMP = abi.Guid{ .data1 = 0xb96b3cab, .data2 = 0x0728, .data3 = 0x11d3, .data4 = .{ 0x9d, 0x7b, 0x00, 0x00, 0xf8, 0x1e, 0xf3, 0x2e } };
const CLSID_PNG_CODEC = abi.Guid{ .data1 = 0x557cf406, .data2 = 0x1a04, .data3 = 0x11d3, .data4 = .{ 0x9a, 0x73, 0x00, 0x00, 0xf8, 0x1e, 0xf3, 0x2e } };
const FMT_PNG = abi.Guid{ .data1 = 0xb96b3caf, .data2 = 0x0728, .data3 = 0x11d3, .data4 = .{ 0x9d, 0x7b, 0x00, 0x00, 0xf8, 0x1e, 0xf3, 0x2e } };

fn comptimeUtf16(comptime s: []const u8) [s.len:0]u16 {
    var out: [s.len:0]u16 = undefined;
    for (s, 0..) |c, i| out[i] = c;
    out[s.len] = 0;
    return out;
}

const W_BMP_NAME = comptimeUtf16("Built-in BMP Codec");
const W_BMP_DESC = comptimeUtf16("BMP");
const W_BMP_EXT = comptimeUtf16("*.BMP;*.DIB;*.RLE");
const W_BMP_MIME = comptimeUtf16("image/bmp");
const W_PNG_NAME = comptimeUtf16("Built-in PNG Codec");
const W_PNG_DESC = comptimeUtf16("PNG");
const W_PNG_EXT = comptimeUtf16("*.PNG");
const W_PNG_MIME = comptimeUtf16("image/png");

const BMP_SIG_PAT = [_]u8{ 'B', 'M' };
const BMP_SIG_MSK = [_]u8{ 0xFF, 0xFF };
const PNG_SIG_PAT = core.PNG_SIGNATURE;
const PNG_SIG_MSK = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };

const BUILTIN_CODECS = [_]ImageCodecInfo{
    .{
        .Clsid = CLSID_BMP_CODEC,
        .FormatID = FMT_BMP,
        .CodecName = &W_BMP_NAME,
        .DllName = null,
        .FormatDescription = &W_BMP_DESC,
        .FilenameExtension = &W_BMP_EXT,
        .MimeType = &W_BMP_MIME,
        .Flags = 0x00010007,
        .Version = 1,
        .SigCount = 1,
        .SigSize = 2,
        .SigPattern = &BMP_SIG_PAT,
        .SigMask = &BMP_SIG_MSK,
    },
    .{
        .Clsid = CLSID_PNG_CODEC,
        .FormatID = FMT_PNG,
        .CodecName = &W_PNG_NAME,
        .DllName = null,
        .FormatDescription = &W_PNG_DESC,
        .FilenameExtension = &W_PNG_EXT,
        .MimeType = &W_PNG_MIME,
        .Flags = 0x00010007,
        .Version = 1,
        .SigCount = 1,
        .SigSize = 8,
        .SigPattern = &PNG_SIG_PAT,
        .SigMask = &PNG_SIG_MSK,
    },
};

// ============================================================================
// Exported GDI+ Flat API Functions (77 exports)
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GdiplusStartup(token: ?*usize, input: ?*const GdiplusStartupInput, output: ?*GdiplusStartupOutput) callconv(win_cc) i32 {
    const t = token orelse return InvalidParameter;
    if (input) |inp| {
        if (inp.GdiplusVersion == 0) return InvalidParameter;
    }
    t.* = g_token_seq.fetchAdd(1, .monotonic);
    if (output) |o| o.* = .{};
    return Ok;
}

pub export fn GdiplusShutdown(_: usize) callconv(win_cc) void {}

pub export fn GdiplusNotificationHook(token: ?*usize) callconv(win_cc) i32 {
    const t = token orelse return InvalidParameter;
    t.* = g_token_seq.fetchAdd(1, .monotonic);
    return Ok;
}

pub export fn GdiplusNotificationUnhook(_: usize) callconv(win_cc) void {}

pub export fn GdipAlloc(size: usize) callconv(win_cc) ?*anyopaque {
    if (size == 0 or size > ALLOC_SLOT_BYTES) return null;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_alloc_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            @memset(g_alloc_pool[i][0..size], 0);
            return &g_alloc_pool[i];
        }
    }
    return null;
}

pub export fn GdipFree(ptr: ?*anyopaque) callconv(win_cc) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_alloc_pool[0]);
    if (addr < base) return;
    const diff = addr - base;
    if (diff % ALLOC_SLOT_BYTES != 0) return;
    const idx = diff / ALLOC_SLOT_BYTES;
    if (idx >= ALLOC_SLOTS) return;
    g_lock.lock();
    defer g_lock.unlock();
    g_alloc_used[idx] = false;
}

// --- Graphics Context ---

fn allocGraphics(bitmap_idx: ?usize) ?*GpGraphics {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_graphics) |*gr| {
        if (!gr.in_use) {
            gr.* = .{ .in_use = true, .bitmap_idx = bitmap_idx, .smoothing_mode = 0 };
            return gr;
        }
    }
    return null;
}

pub export fn GdipCreateFromHDC(_: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    const gr = allocGraphics(null) orelse return OutOfMemory;
    o.* = gr;
    return Ok;
}

pub export fn GdipGetImageGraphicsContext(image: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    const bmp: *GpBitmap = @ptrCast(@alignCast(image orelse return InvalidParameter));
    if (!bmp.in_use) return InvalidParameter;
    const gr = allocGraphics(bmp.slot_idx) orelse return OutOfMemory;
    o.* = gr;
    return Ok;
}

pub export fn GdipDeleteGraphics(graphics: ?*anyopaque) callconv(win_cc) i32 {
    const gr: *GpGraphics = @ptrCast(@alignCast(graphics orelse return InvalidParameter));
    gr.in_use = false;
    gr.bitmap_idx = null;
    return Ok;
}

pub export fn GdipGraphicsClear(graphics: ?*anyopaque, color: u32) callconv(win_cc) i32 {
    if (graphics == null) return InvalidParameter;
    if (graphicsCanvas(graphics)) |bmp| {
        var c = bitmapToCanvas(bmp);
        c.clear(core.Rgba8.fromArgb(color));
        syncCanvasToExternal(bmp);
    }
    return Ok;
}

pub export fn GdipSetSmoothingMode(graphics: ?*anyopaque, mode: i32) callconv(win_cc) i32 {
    const gr: *GpGraphics = @ptrCast(@alignCast(graphics orelse return InvalidParameter));
    gr.smoothing_mode = mode;
    return Ok;
}

pub export fn GdipGetSmoothingMode(graphics: ?*anyopaque, mode_out: ?*i32) callconv(win_cc) i32 {
    const gr: *const GpGraphics = @ptrCast(@alignCast(graphics orelse return InvalidParameter));
    const o = mode_out orelse return InvalidParameter;
    o.* = gr.smoothing_mode;
    return Ok;
}

// --- 2D Drawing Primitives ---

pub export fn GdipDrawLine(graphics: ?*anyopaque, pen: ?*anyopaque, x1: f32, y1: f32, x2: f32, y2: f32) callconv(win_cc) i32 {
    return GdipDrawLineI(graphics, pen, @intFromFloat(@round(x1)), @intFromFloat(@round(y1)), @intFromFloat(@round(x2)), @intFromFloat(@round(y2)));
}

pub export fn GdipDrawLineI(graphics: ?*anyopaque, pen_opt: ?*anyopaque, x1: i32, y1: i32, x2: i32, y2: i32) callconv(win_cc) i32 {
    if (graphics == null or pen_opt == null) return InvalidParameter;
    const pen: *const GpPen = @ptrCast(@alignCast(pen_opt.?));
    if (graphicsCanvas(graphics)) |bmp| {
        var c = bitmapToCanvas(bmp);
        c.drawLine(x1, y1, x2, y2, core.Rgba8.fromArgb(pen.color));
        syncCanvasToExternal(bmp);
    }
    return Ok;
}

pub export fn GdipDrawRectangle(graphics: ?*anyopaque, pen: ?*anyopaque, x: f32, y: f32, w: f32, h: f32) callconv(win_cc) i32 {
    return GdipDrawRectangleI(graphics, pen, @intFromFloat(@round(x)), @intFromFloat(@round(y)), @intFromFloat(@round(w)), @intFromFloat(@round(h)));
}

pub export fn GdipDrawRectangleI(graphics: ?*anyopaque, pen_opt: ?*anyopaque, x: i32, y: i32, w: i32, h: i32) callconv(win_cc) i32 {
    if (graphics == null or pen_opt == null) return InvalidParameter;
    const pen: *const GpPen = @ptrCast(@alignCast(pen_opt.?));
    if (graphicsCanvas(graphics)) |bmp| {
        var c = bitmapToCanvas(bmp);
        c.drawRect(x, y, w, h, core.Rgba8.fromArgb(pen.color));
        syncCanvasToExternal(bmp);
    }
    return Ok;
}

pub export fn GdipFillRectangle(graphics: ?*anyopaque, brush: ?*anyopaque, x: f32, y: f32, w: f32, h: f32) callconv(win_cc) i32 {
    return GdipFillRectangleI(graphics, brush, @intFromFloat(@round(x)), @intFromFloat(@round(y)), @intFromFloat(@round(w)), @intFromFloat(@round(h)));
}

pub export fn GdipFillRectangleI(graphics: ?*anyopaque, brush_opt: ?*anyopaque, x: i32, y: i32, w: i32, h: i32) callconv(win_cc) i32 {
    if (graphics == null or brush_opt == null) return InvalidParameter;
    const br: *const GpBrush = @ptrCast(@alignCast(brush_opt.?));
    if (graphicsCanvas(graphics)) |bmp| {
        var c = bitmapToCanvas(bmp);
        c.fillRect(x, y, w, h, core.Rgba8.fromArgb(br.color));
        syncCanvasToExternal(bmp);
    }
    return Ok;
}

pub export fn GdipDrawEllipse(graphics: ?*anyopaque, pen_opt: ?*anyopaque, x: f32, y: f32, w: f32, h: f32) callconv(win_cc) i32 {
    if (graphics == null or pen_opt == null) return InvalidParameter;
    const pen: *const GpPen = @ptrCast(@alignCast(pen_opt.?));
    if (graphicsCanvas(graphics)) |bmp| {
        var c = bitmapToCanvas(bmp);
        c.drawEllipse(x, y, w, h, core.Rgba8.fromArgb(pen.color));
        syncCanvasToExternal(bmp);
    }
    return Ok;
}

pub export fn GdipDrawEllipseI(graphics: ?*anyopaque, pen: ?*anyopaque, x: i32, y: i32, w: i32, h: i32) callconv(win_cc) i32 {
    return GdipDrawEllipse(graphics, pen, @floatFromInt(x), @floatFromInt(y), @floatFromInt(w), @floatFromInt(h));
}

pub export fn GdipFillEllipse(graphics: ?*anyopaque, brush_opt: ?*anyopaque, x: f32, y: f32, w: f32, h: f32) callconv(win_cc) i32 {
    if (graphics == null or brush_opt == null) return InvalidParameter;
    const br: *const GpBrush = @ptrCast(@alignCast(brush_opt.?));
    if (graphicsCanvas(graphics)) |bmp| {
        var c = bitmapToCanvas(bmp);
        c.fillEllipse(x, y, w, h, core.Rgba8.fromArgb(br.color));
        syncCanvasToExternal(bmp);
    }
    return Ok;
}

pub export fn GdipFillEllipseI(graphics: ?*anyopaque, brush: ?*anyopaque, x: i32, y: i32, w: i32, h: i32) callconv(win_cc) i32 {
    return GdipFillEllipse(graphics, brush, @floatFromInt(x), @floatFromInt(y), @floatFromInt(w), @floatFromInt(h));
}

pub export fn GdipDrawImage(graphics: ?*anyopaque, image: ?*anyopaque, x: f32, y: f32) callconv(win_cc) i32 {
    return GdipDrawImageI(graphics, image, @intFromFloat(@round(x)), @intFromFloat(@round(y)));
}

pub export fn GdipDrawImageI(graphics: ?*anyopaque, image_opt: ?*anyopaque, x: i32, y: i32) callconv(win_cc) i32 {
    const src: *GpBitmap = @ptrCast(@alignCast(image_opt orelse return InvalidParameter));
    return GdipDrawImageRectI(graphics, image_opt, x, y, @intCast(src.width), @intCast(src.height));
}

pub export fn GdipDrawImageRectI(graphics: ?*anyopaque, image_opt: ?*anyopaque, x: i32, y: i32, w: i32, h: i32) callconv(win_cc) i32 {
    if (graphics == null or image_opt == null) return InvalidParameter;
    const src: *GpBitmap = @ptrCast(@alignCast(image_opt.?));
    if (graphicsCanvas(graphics)) |dst| {
        var dc = bitmapToCanvas(dst);
        const sc = bitmapToCanvas(src);
        dc.blitFrom(&sc, x, y, w, h);
        syncCanvasToExternal(dst);
    }
    return Ok;
}

// --- Pens & Solid Brushes ---

pub export fn GdipCreatePen1(color: u32, width: f32, _: i32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_pens) |*p| {
        if (!p.in_use) {
            p.* = .{ .in_use = true, .color = color, .width = width };
            o.* = p;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipDeletePen(pen: ?*anyopaque) callconv(win_cc) i32 {
    const p: *GpPen = @ptrCast(@alignCast(pen orelse return InvalidParameter));
    p.in_use = false;
    return Ok;
}

pub export fn GdipSetPenColor(pen: ?*anyopaque, color: u32) callconv(win_cc) i32 {
    const p: *GpPen = @ptrCast(@alignCast(pen orelse return InvalidParameter));
    p.color = color;
    return Ok;
}

pub export fn GdipGetPenColor(pen: ?*anyopaque, color_out: ?*u32) callconv(win_cc) i32 {
    const p: *const GpPen = @ptrCast(@alignCast(pen orelse return InvalidParameter));
    const o = color_out orelse return InvalidParameter;
    o.* = p.color;
    return Ok;
}

pub export fn GdipSetPenWidth(pen: ?*anyopaque, width: f32) callconv(win_cc) i32 {
    const p: *GpPen = @ptrCast(@alignCast(pen orelse return InvalidParameter));
    p.width = width;
    return Ok;
}

pub export fn GdipCreateSolidFill(color: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_brushes) |*b| {
        if (!b.in_use) {
            b.* = .{ .in_use = true, .color = color };
            o.* = b;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipSetSolidFillColor(brush: ?*anyopaque, color: u32) callconv(win_cc) i32 {
    const b: *GpBrush = @ptrCast(@alignCast(brush orelse return InvalidParameter));
    b.color = color;
    return Ok;
}

pub export fn GdipGetSolidFillColor(brush: ?*anyopaque, color_out: ?*u32) callconv(win_cc) i32 {
    const b: *const GpBrush = @ptrCast(@alignCast(brush orelse return InvalidParameter));
    const o = color_out orelse return InvalidParameter;
    o.* = b.color;
    return Ok;
}

pub export fn GdipDeleteBrush(brush: ?*anyopaque) callconv(win_cc) i32 {
    const b: *GpBrush = @ptrCast(@alignCast(brush orelse return InvalidParameter));
    b.in_use = false;
    return Ok;
}

// --- Bitmaps & Images ---

pub export fn GdipCreateBitmapFromScan0(width: i32, height: i32, stride: i32, format: i32, scan0: ?[*]u8, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    if (width <= 0 or height <= 0) return InvalidParameter;
    const w: u32 = @min(@as(u32, @intCast(width)), BITMAP_MAX_DIM);
    const h: u32 = @min(@as(u32, @intCast(height)), BITMAP_MAX_DIM);
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_bitmaps, 0..) |*b, idx| {
        if (!b.in_use) {
            b.* = .{
                .in_use = true,
                .slot_idx = idx,
                .width = w,
                .height = h,
                .stride = w * 4,
                .pixel_format = if (format != 0) format else PixelFormat32bppARGB,
                .ext_scan0 = scan0,
                .ext_stride = stride,
            };
            @memset(g_bitmap_pixels[idx][0 .. @as(usize, w) * @as(usize, h) * 4], 0);
            if (scan0) |src| {
                const abs_s: usize = @intCast(@abs(stride));
                const sfmt: core.PixelFormat = switch (format) {
                    PixelFormat24bppRGB => .bgr24,
                    PixelFormat32bppPARGB => .pbgra32,
                    else => .bgra32,
                };
                const sbpp = sfmt.bytesPerPixel();
                if (abs_s >= @as(usize, w) * sbpp) {
                    var y: usize = 0;
                    while (y < h) : (y += 1) {
                        const soff = y * abs_s;
                        const doff = y * @as(usize, b.stride);
                        _ = core.convertScanline(sfmt, src[soff .. soff + @as(usize, w) * sbpp], .rgba32, g_bitmap_pixels[idx][doff .. doff + @as(usize, w) * 4], w);
                    }
                }
            }
            o.* = b;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipCreateBitmapFromFile(filename: ?[*:0]const u16, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    if (filename == null or utf16.lenW(filename) == 0) return InvalidParameter;
    o.* = null;
    return FileNotFound;
}

pub export fn GdipBitmapGetPixel(bitmap: ?*anyopaque, x: i32, y: i32, color_out: ?*u32) callconv(win_cc) i32 {
    const b: *GpBitmap = @ptrCast(@alignCast(bitmap orelse return InvalidParameter));
    const o = color_out orelse return InvalidParameter;
    const c = bitmapToCanvas(b);
    const px = c.getPixel(x, y) orelse return InvalidParameter;
    o.* = px.toArgb();
    return Ok;
}

pub export fn GdipBitmapSetPixel(bitmap: ?*anyopaque, x: i32, y: i32, color: u32) callconv(win_cc) i32 {
    const b: *GpBitmap = @ptrCast(@alignCast(bitmap orelse return InvalidParameter));
    if (x < 0 or y < 0 or @as(u32, @intCast(x)) >= b.width or @as(u32, @intCast(y)) >= b.height) return InvalidParameter;
    var c = bitmapToCanvas(b);
    c.setPixel(x, y, core.Rgba8.fromArgb(color));
    syncCanvasToExternal(b);
    return Ok;
}

pub export fn GdipBitmapLockBits(bitmap: ?*anyopaque, rect_opt: ?*const GpRect, _: u32, format: i32, locked_opt: ?*BitmapData) callconv(win_cc) i32 {
    const b: *GpBitmap = @ptrCast(@alignCast(bitmap orelse return InvalidParameter));
    const ld = locked_opt orelse return InvalidParameter;
    const rx: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.X)) else 0;
    const ry: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Y)) else 0;
    const rw: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Width)) else b.width;
    const rh: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Height)) else b.height;
    if (rx + rw > b.width or ry + rh > b.height) return InvalidParameter;
    const off = @as(usize, ry) * @as(usize, b.stride) + @as(usize, rx) * 4;
    ld.* = .{
        .Width = rw,
        .Height = rh,
        .Stride = @intCast(b.stride),
        .PixelFormat = if (format != 0) format else b.pixel_format,
        .Scan0 = &g_bitmap_pixels[b.slot_idx][off],
        .Reserved = 0,
    };
    return Ok;
}

pub export fn GdipBitmapUnlockBits(bitmap: ?*anyopaque, locked: ?*BitmapData) callconv(win_cc) i32 {
    if (bitmap == null or locked == null) return InvalidParameter;
    const b: *GpBitmap = @ptrCast(@alignCast(bitmap.?));
    syncCanvasToExternal(b);
    return Ok;
}

pub export fn GdipGetImageWidth(image: ?*anyopaque, width_out: ?*u32) callconv(win_cc) i32 {
    const b: *const GpBitmap = @ptrCast(@alignCast(image orelse return InvalidParameter));
    const o = width_out orelse return InvalidParameter;
    o.* = b.width;
    return Ok;
}

pub export fn GdipGetImageHeight(image: ?*anyopaque, height_out: ?*u32) callconv(win_cc) i32 {
    const b: *const GpBitmap = @ptrCast(@alignCast(image orelse return InvalidParameter));
    const o = height_out orelse return InvalidParameter;
    o.* = b.height;
    return Ok;
}

pub export fn GdipGetImagePixelFormat(image: ?*anyopaque, fmt_out: ?*i32) callconv(win_cc) i32 {
    const b: *const GpBitmap = @ptrCast(@alignCast(image orelse return InvalidParameter));
    const o = fmt_out orelse return InvalidParameter;
    o.* = b.pixel_format;
    return Ok;
}

pub export fn GdipGetImageType(image: ?*anyopaque, type_out: ?*i32) callconv(win_cc) i32 {
    if (image == null) return InvalidParameter;
    const o = type_out orelse return InvalidParameter;
    o.* = ImageTypeBitmap;
    return Ok;
}

pub export fn GdipDisposeImage(image: ?*anyopaque) callconv(win_cc) i32 {
    const b: *GpBitmap = @ptrCast(@alignCast(image orelse return InvalidParameter));
    b.in_use = false;
    return Ok;
}

pub export fn GdipCloneImage(image: ?*anyopaque, clone_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const src: *const GpBitmap = @ptrCast(@alignCast(image orelse return InvalidParameter));
    const o = clone_out orelse return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_bitmaps, 0..) |*dst, idx| {
        if (!dst.in_use) {
            dst.* = src.*;
            dst.in_use = true;
            dst.slot_idx = idx;
            dst.ext_scan0 = null;
            const n: usize = @as(usize, src.stride) * @as(usize, src.height);
            @memcpy(g_bitmap_pixels[idx][0..n], g_bitmap_pixels[src.slot_idx][0..n]);
            o.* = dst;
            return Ok;
        }
    }
    return OutOfMemory;
}

// --- Matrices ---

pub export fn GdipCreateMatrix(out: ?*?*anyopaque) callconv(win_cc) i32 {
    return GdipCreateMatrix2(1, 0, 0, 1, 0, 0, out);
}

pub export fn GdipCreateMatrix2(m11: f32, m12: f32, m21: f32, m22: f32, dx: f32, dy: f32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_matrices) |*m| {
        if (!m.in_use) {
            m.* = .{
                .in_use = true,
                .mat = .{ .m11 = m11, .m12 = m12, .m21 = m21, .m22 = m22, .dx = dx, .dy = dy },
            };
            o.* = m;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipDeleteMatrix(matrix: ?*anyopaque) callconv(win_cc) i32 {
    const m: *GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    m.in_use = false;
    return Ok;
}

fn applyOrder(cur: core.Matrix3x2F, xform: core.Matrix3x2F, order: i32) core.Matrix3x2F {
    return if (order == MatrixOrderAppend)
        core.Matrix3x2F.multiply(cur, xform)
    else
        core.Matrix3x2F.multiply(xform, cur);
}

pub export fn GdipMultiplyMatrix(matrix: ?*anyopaque, other: ?*anyopaque, order: i32) callconv(win_cc) i32 {
    const a: *GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    const b: *const GpMatrix = @ptrCast(@alignCast(other orelse return InvalidParameter));
    a.mat = applyOrder(a.mat, b.mat, order);
    return Ok;
}

pub export fn GdipRotateMatrix(matrix: ?*anyopaque, angle: f32, order: i32) callconv(win_cc) i32 {
    const m: *GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    m.mat = applyOrder(m.mat, core.Matrix3x2F.rotation(angle, 0, 0), order);
    return Ok;
}

pub export fn GdipScaleMatrix(matrix: ?*anyopaque, sx: f32, sy: f32, order: i32) callconv(win_cc) i32 {
    const m: *GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    m.mat = applyOrder(m.mat, core.Matrix3x2F.scale(sx, sy, 0, 0), order);
    return Ok;
}

pub export fn GdipTranslateMatrix(matrix: ?*anyopaque, dx: f32, dy: f32, order: i32) callconv(win_cc) i32 {
    const m: *GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    m.mat = applyOrder(m.mat, core.Matrix3x2F.translation(dx, dy), order);
    return Ok;
}

pub export fn GdipInvertMatrix(matrix: ?*anyopaque) callconv(win_cc) i32 {
    const m: *GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    if (m.mat.invert()) |inv| {
        m.mat = inv;
        return Ok;
    }
    return InvalidParameter;
}

pub export fn GdipIsMatrixInvertible(matrix: ?*anyopaque, result: ?*i32) callconv(win_cc) i32 {
    const m: *const GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    const r = result orelse return InvalidParameter;
    r.* = if (m.mat.isInvertible()) 1 else 0;
    return Ok;
}

pub export fn GdipGetMatrixElements(matrix: ?*anyopaque, elems: ?[*]f32) callconv(win_cc) i32 {
    const m: *const GpMatrix = @ptrCast(@alignCast(matrix orelse return InvalidParameter));
    const out = elems orelse return InvalidParameter;
    out[0] = m.mat.m11;
    out[1] = m.mat.m12;
    out[2] = m.mat.m21;
    out[3] = m.mat.m22;
    out[4] = m.mat.dx;
    out[5] = m.mat.dy;
    return Ok;
}

// --- GraphicsPath ---

pub export fn GdipCreatePath(fill_mode: i32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_paths) |*p| {
        if (!p.in_use) {
            p.* = .{ .in_use = true, .fill_mode = fill_mode, .count = 0 };
            o.* = p;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipDeletePath(path: ?*anyopaque) callconv(win_cc) i32 {
    const p: *GpPath = @ptrCast(@alignCast(path orelse return InvalidParameter));
    p.in_use = false;
    return Ok;
}

fn pathAddPt(p: *GpPath, x: f32, y: f32) void {
    if (p.count < MAX_PATH_PTS) {
        p.points[p.count] = .{ .x = x, .y = y };
        p.count += 1;
    }
}

pub export fn GdipAddPathLine(path: ?*anyopaque, x1: f32, y1: f32, x2: f32, y2: f32) callconv(win_cc) i32 {
    const p: *GpPath = @ptrCast(@alignCast(path orelse return InvalidParameter));
    pathAddPt(p, x1, y1);
    pathAddPt(p, x2, y2);
    return Ok;
}

pub export fn GdipAddPathRectangle(path: ?*anyopaque, x: f32, y: f32, w: f32, h: f32) callconv(win_cc) i32 {
    const p: *GpPath = @ptrCast(@alignCast(path orelse return InvalidParameter));
    pathAddPt(p, x, y);
    pathAddPt(p, x + w, y);
    pathAddPt(p, x + w, y + h);
    pathAddPt(p, x, y + h);
    return Ok;
}

pub export fn GdipAddPathEllipse(path: ?*anyopaque, x: f32, y: f32, w: f32, h: f32) callconv(win_cc) i32 {
    const p: *GpPath = @ptrCast(@alignCast(path orelse return InvalidParameter));
    // Standard 13-point cubic-bezier ellipse representation in GDI+
    const rx = w * 0.5;
    const ry = h * 0.5;
    const cx = x + rx;
    const cy = y + ry;
    var i: usize = 0;
    while (i < 13) : (i += 1) {
        const theta = (@as(f32, @floatFromInt(i)) / 12.0) * (2.0 * std.math.pi);
        pathAddPt(p, cx + rx * @cos(theta), cy + ry * @sin(theta));
    }
    return Ok;
}

pub export fn GdipGetPointCount(path: ?*anyopaque, count_out: ?*i32) callconv(win_cc) i32 {
    const p: *const GpPath = @ptrCast(@alignCast(path orelse return InvalidParameter));
    const o = count_out orelse return InvalidParameter;
    o.* = @intCast(p.count);
    return Ok;
}

// --- Fonts, StringFormat & Text Measurement ---

pub export fn GdipCreateFontFamilyFromName(name: ?[*:0]const u16, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    const wlen = utf16.lenW(name);
    if (wlen == 0) return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_families) |*f| {
        if (!f.in_use) {
            f.* = .{ .in_use = true };
            const n: usize = @min(wlen, f.name.len - 1);
            @memcpy(f.name[0..n], name.?[0..n]);
            f.name[n] = 0;
            f.name_len = n;
            f.monospace = utf16.eqlUtf16IgnoreCaseAscii(f.name[0..n], "Consolas") or
                utf16.eqlUtf16IgnoreCaseAscii(f.name[0..n], "Courier New");
            o.* = f;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipGetGenericFontFamilySansSerif(out: ?*?*anyopaque) callconv(win_cc) i32 {
    var w: [16]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("Segoe UI", &w);
    return GdipCreateFontFamilyFromName(@ptrCast(&w), null, out);
}

pub export fn GdipDeleteFontFamily(family: ?*anyopaque) callconv(win_cc) i32 {
    const f: *GpFontFamily = @ptrCast(@alignCast(family orelse return InvalidParameter));
    f.in_use = false;
    return Ok;
}

pub export fn GdipCreateFont(family: ?*anyopaque, em_size: f32, style: i32, unit: i32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    const fam: *const GpFontFamily = @ptrCast(@alignCast(family orelse return InvalidParameter));
    if (em_size <= 0.0) return InvalidParameter;
    const fam_idx = (@intFromPtr(fam) - @intFromPtr(&g_families[0])) / @sizeOf(GpFontFamily);
    if (fam_idx >= MAX_FONT_FAMILIES) return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_fonts) |*f| {
        if (!f.in_use) {
            f.* = .{
                .in_use = true,
                .family_idx = fam_idx,
                .em_size = em_size,
                .style = style,
                .unit = unit,
            };
            o.* = f;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipDeleteFont(font: ?*anyopaque) callconv(win_cc) i32 {
    const f: *GpFont = @ptrCast(@alignCast(font orelse return InvalidParameter));
    f.in_use = false;
    return Ok;
}

pub export fn GdipGetFontSize(font: ?*anyopaque, size_out: ?*f32) callconv(win_cc) i32 {
    const f: *const GpFont = @ptrCast(@alignCast(font orelse return InvalidParameter));
    const o = size_out orelse return InvalidParameter;
    o.* = f.em_size;
    return Ok;
}

pub export fn GdipCreateStringFormat(flags: i32, lang: u16, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const o = out orelse return InvalidParameter;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_formats) |*sf| {
        if (!sf.in_use) {
            sf.* = .{ .in_use = true, .flags = flags, .lang = lang };
            o.* = sf;
            return Ok;
        }
    }
    return OutOfMemory;
}

pub export fn GdipDeleteStringFormat(sf: ?*anyopaque) callconv(win_cc) i32 {
    const s: *GpStringFormat = @ptrCast(@alignCast(sf orelse return InvalidParameter));
    s.in_use = false;
    return Ok;
}

pub export fn GdipMeasureString(
    graphics: ?*anyopaque,
    str_opt: ?[*]const u16,
    length: i32,
    font_opt: ?*anyopaque,
    layout_rect: ?*const GpRectF,
    _: ?*anyopaque,
    bounding_box: ?*GpRectF,
    codepoints_fitted: ?*i32,
    lines_filled: ?*i32,
) callconv(win_cc) i32 {
    if (graphics == null or str_opt == null or font_opt == null or bounding_box == null) return InvalidParameter;
    const font: *const GpFont = @ptrCast(@alignCast(font_opt.?));
    const mono = if (font.family_idx < MAX_FONT_FAMILIES) g_families[font.family_idx].monospace else false;
    const len: usize = if (length < 0) utf16.lenW(@ptrCast(str_opt.?)) else @intCast(length);
    const max_w = if (layout_rect) |r| (if (r.Width > 0.0) r.Width else 1.0e9) else 1.0e9;
    const res = core.layoutTextUtf16(str_opt.?[0..len], font.em_size, max_w, mono, max_w < 1.0e8);
    bounding_box.?.* = .{
        .X = if (layout_rect) |r| r.X else 0,
        .Y = if (layout_rect) |r| r.Y else 0,
        .Width = res.width,
        .Height = res.height,
    };
    if (codepoints_fitted) |cf| cf.* = @intCast(len);
    if (lines_filled) |lf| lf.* = @intCast(res.line_count);
    return Ok;
}

pub export fn GdipDrawString(
    graphics: ?*anyopaque,
    str_opt: ?[*]const u16,
    length: i32,
    font_opt: ?*anyopaque,
    layout_rect: ?*const GpRectF,
    _: ?*anyopaque,
    brush_opt: ?*anyopaque,
) callconv(win_cc) i32 {
    if (graphics == null or str_opt == null or font_opt == null or brush_opt == null) return InvalidParameter;
    // Stamp deterministic baseline mark into backing canvas if bound
    const br: *const GpBrush = @ptrCast(@alignCast(brush_opt.?));
    const len: usize = if (length < 0) utf16.lenW(@ptrCast(str_opt.?)) else @intCast(length);
    if (len > 0) {
        if (graphicsCanvas(graphics)) |bmp| {
            const x: i32 = if (layout_rect) |r| @intFromFloat(@round(r.X)) else 0;
            const y: i32 = if (layout_rect) |r| @intFromFloat(@round(r.Y)) else 0;
            var c = bitmapToCanvas(bmp);
            c.setPixel(x, y, core.Rgba8.fromArgb(br.color));
            syncCanvasToExternal(bmp);
        }
    }
    return Ok;
}

// --- Image Decoders & Encoders Enumeration ---

pub export fn GdipGetImageDecodersSize(num_out: ?*u32, size_out: ?*u32) callconv(win_cc) i32 {
    const n = num_out orelse return InvalidParameter;
    const s = size_out orelse return InvalidParameter;
    n.* = BUILTIN_CODECS.len;
    s.* = BUILTIN_CODECS.len * @sizeOf(ImageCodecInfo);
    return Ok;
}

pub export fn GdipGetImageDecoders(num: u32, size: u32, decoders: ?[*]ImageCodecInfo) callconv(win_cc) i32 {
    const dst = decoders orelse return InvalidParameter;
    const need_bytes: u32 = BUILTIN_CODECS.len * @sizeOf(ImageCodecInfo);
    if (num < BUILTIN_CODECS.len or size < need_bytes) return InsufficientBuffer;
    @memcpy(dst[0..BUILTIN_CODECS.len], &BUILTIN_CODECS);
    return Ok;
}

pub export fn GdipGetImageEncodersSize(num_out: ?*u32, size_out: ?*u32) callconv(win_cc) i32 {
    return GdipGetImageDecodersSize(num_out, size_out);
}

pub export fn GdipGetImageEncoders(num: u32, size: u32, encoders: ?[*]ImageCodecInfo) callconv(win_cc) i32 {
    return GdipGetImageDecoders(num, size, encoders);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "gdiplus bitmap canvas drawing, matrix transforms, path points, font measurement, and codecs" {
    var token: usize = 0;
    const inp = GdiplusStartupInput{};
    try std.testing.expectEqual(Ok, GdiplusStartup(&token, &inp, null));
    try std.testing.expect(token != 0);

    // GdipAlloc / GdipFree
    const mem = GdipAlloc(64);
    try std.testing.expect(mem != null);
    GdipFree(mem);

    // Create 32x32 bitmap & graphics context
    var bmp: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipCreateBitmapFromScan0(32, 32, 0, PixelFormat32bppARGB, null, &bmp));
    var w: u32 = 0;
    var h: u32 = 0;
    try std.testing.expectEqual(Ok, GdipGetImageWidth(bmp, &w));
    try std.testing.expectEqual(Ok, GdipGetImageHeight(bmp, &h));
    try std.testing.expectEqual(@as(u32, 32), w);
    try std.testing.expectEqual(@as(u32, 32), h);

    var gr: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipGetImageGraphicsContext(bmp, &gr));
    try std.testing.expectEqual(Ok, GdipGraphicsClear(gr, 0xFF102030));

    var br: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipCreateSolidFill(0xFFFF0000, &br));
    try std.testing.expectEqual(Ok, GdipFillRectangleI(gr, br, 4, 4, 8, 8));

    var pen: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipCreatePen1(0xFF00FF00, 1.0, 2, &pen));
    try std.testing.expectEqual(Ok, GdipDrawLineI(gr, pen, 0, 0, 31, 31));
    try std.testing.expectEqual(Ok, GdipFillEllipseI(gr, br, 16, 16, 10, 10));

    var px: u32 = 0;
    try std.testing.expectEqual(Ok, GdipBitmapGetPixel(bmp, 6, 5, &px));
    try std.testing.expectEqual(@as(u32, 0xFFFF0000), px);
    try std.testing.expectEqual(Ok, GdipBitmapGetPixel(bmp, 0, 0, &px));
    try std.testing.expectEqual(@as(u32, 0xFF00FF00), px);
    try std.testing.expectEqual(Ok, GdipBitmapGetPixel(bmp, 21, 21, &px));
    try std.testing.expectEqual(@as(u32, 0xFFFF0000), px);

    // Matrix operations
    var mat: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipCreateMatrix(&mat));
    try std.testing.expectEqual(Ok, GdipScaleMatrix(mat, 2.0, 4.0, MatrixOrderPrepend));
    try std.testing.expectEqual(Ok, GdipTranslateMatrix(mat, 10.0, 20.0, MatrixOrderAppend));
    var inv_flag: i32 = 0;
    try std.testing.expectEqual(Ok, GdipIsMatrixInvertible(mat, &inv_flag));
    try std.testing.expectEqual(@as(i32, 1), inv_flag);
    try std.testing.expectEqual(Ok, GdipInvertMatrix(mat));
    var elems: [6]f32 = undefined;
    try std.testing.expectEqual(Ok, GdipGetMatrixElements(mat, &elems));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), elems[0], 1e-4);

    // Path point accumulation
    var path: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipCreatePath(0, &path));
    try std.testing.expectEqual(Ok, GdipAddPathLine(path, 0, 0, 10, 10));
    try std.testing.expectEqual(Ok, GdipAddPathRectangle(path, 2, 2, 6, 6));
    var pt_count: i32 = 0;
    try std.testing.expectEqual(Ok, GdipGetPointCount(path, &pt_count));
    try std.testing.expectEqual(@as(i32, 6), pt_count);

    // Font & GdipMeasureString (with subtle Twin Peaks Diner nod)
    var fam: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipGetGenericFontFamilySansSerif(&fam));
    var font: ?*anyopaque = null;
    try std.testing.expectEqual(Ok, GdipCreateFont(fam, 16.0, 0, 2, &font));
    var text_w: [32]u16 = undefined;
    const tlen = utf16.asciiToUtf16Buf("Double R Cherry Pie", &text_w);
    const layout = GpRectF{ .X = 0, .Y = 0, .Width = 80.0, .Height = 100.0 };
    var bbox = GpRectF{};
    var lines: i32 = 0;
    try std.testing.expectEqual(Ok, GdipMeasureString(gr, &text_w, @intCast(tlen), font, &layout, null, &bbox, null, &lines));
    try std.testing.expect(lines >= 2);
    try std.testing.expect(bbox.Width > 0.0 and bbox.Height > 20.0);

    // Codecs enumeration
    var n_cod: u32 = 0;
    var sz_cod: u32 = 0;
    try std.testing.expectEqual(Ok, GdipGetImageDecodersSize(&n_cod, &sz_cod));
    try std.testing.expectEqual(@as(u32, 2), n_cod);
    var codecs: [2]ImageCodecInfo = undefined;
    try std.testing.expectEqual(Ok, GdipGetImageDecoders(n_cod, sz_cod, &codecs));
    try std.testing.expect(codecs[0].FormatID.eql(FMT_BMP));
    try std.testing.expect(codecs[1].FormatID.eql(FMT_PNG));

    try std.testing.expectEqual(Ok, GdipDeleteFont(font));
    try std.testing.expectEqual(Ok, GdipDeleteFontFamily(fam));
    try std.testing.expectEqual(Ok, GdipDeletePath(path));
    try std.testing.expectEqual(Ok, GdipDeleteMatrix(mat));
    try std.testing.expectEqual(Ok, GdipDeletePen(pen));
    try std.testing.expectEqual(Ok, GdipDeleteBrush(br));
    try std.testing.expectEqual(Ok, GdipDeleteGraphics(gr));
    try std.testing.expectEqual(Ok, GdipDisposeImage(bmp));
    GdiplusShutdown(token);
}
