// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Shared from-scratch 2D vector math, image codecs (BMP/PNG/TGA/ICO/DDS),
// pixel conversion, TrueType/OpenType (sfnt) font metrics & text layout,
// software 2D canvas rasterizer, and ICC v2/v4 color management engine.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");

pub const abi = common.pe_abi;
pub const com = common.com_base;
pub const utf16 = common.utf16;
pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;

pub fn dllTrue() DllBool {
    return abi.dllTrue();
}

pub fn dllFalse() DllBool {
    return abi.dllFalse();
}

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

// ============================================================================
// Basic Geometry & Color Types
// ============================================================================

pub const Point2F = extern struct {
    x: f32 = 0,
    y: f32 = 0,
};

pub const Point2U = extern struct {
    x: u32 = 0,
    y: u32 = 0,
};

pub const SizeF = extern struct {
    width: f32 = 0,
    height: f32 = 0,
};

pub const SizeU = extern struct {
    width: u32 = 0,
    height: u32 = 0,
};

pub const RectF = extern struct {
    left: f32 = 0,
    top: f32 = 0,
    right: f32 = 0,
    bottom: f32 = 0,
};

pub const RectU = extern struct {
    left: u32 = 0,
    top: u32 = 0,
    right: u32 = 0,
    bottom: u32 = 0,
};

pub const ColorF = extern struct {
    r: f32 = 0,
    g: f32 = 0,
    b: f32 = 0,
    a: f32 = 1,

    pub fn toRgba8(self: ColorF) Rgba8 {
        return .{
            .r = floatToByte(self.r),
            .g = floatToByte(self.g),
            .b = floatToByte(self.b),
            .a = floatToByte(self.a),
        };
    }

    pub fn fromRgba8(c: Rgba8) ColorF {
        return .{
            .r = @as(f32, @floatFromInt(c.r)) / 255.0,
            .g = @as(f32, @floatFromInt(c.g)) / 255.0,
            .b = @as(f32, @floatFromInt(c.b)) / 255.0,
            .a = @as(f32, @floatFromInt(c.a)) / 255.0,
        };
    }
};

pub const Rgba8 = extern struct {
    r: u8 = 0,
    g: u8 = 0,
    b: u8 = 0,
    a: u8 = 255,

    pub fn fromArgb(argb: u32) Rgba8 {
        return .{
            .a = @truncate((argb >> 24) & 0xFF),
            .r = @truncate((argb >> 16) & 0xFF),
            .g = @truncate((argb >> 8) & 0xFF),
            .b = @truncate(argb & 0xFF),
        };
    }

    pub fn toArgb(self: Rgba8) u32 {
        return (@as(u32, self.a) << 24) |
            (@as(u32, self.r) << 16) |
            (@as(u32, self.g) << 8) |
            @as(u32, self.b);
    }
};

pub fn clampF32(v: f32, lo: f32, hi: f32) f32 {
    if (std.math.isNan(v)) return lo;
    return @min(hi, @max(lo, v));
}

pub fn floatToByte(v: f32) u8 {
    const c = clampF32(v, 0.0, 1.0);
    return @intFromFloat(@round(c * 255.0));
}

// ============================================================================
// 2D Affine Matrix Math (Matrix3x2F)
// ============================================================================

pub const Matrix3x2F = extern struct {
    m11: f32 = 1.0,
    m12: f32 = 0.0,
    m21: f32 = 0.0,
    m22: f32 = 1.0,
    dx: f32 = 0.0,
    dy: f32 = 0.0,

    pub fn identity() Matrix3x2F {
        return .{ .m11 = 1, .m12 = 0, .m21 = 0, .m22 = 1, .dx = 0, .dy = 0 };
    }

    pub fn translation(x: f32, y: f32) Matrix3x2F {
        return .{ .m11 = 1, .m12 = 0, .m21 = 0, .m22 = 1, .dx = x, .dy = y };
    }

    pub fn scale(sx: f32, sy: f32, cx: f32, cy: f32) Matrix3x2F {
        return .{
            .m11 = sx,
            .m12 = 0,
            .m21 = 0,
            .m22 = sy,
            .dx = cx - sx * cx,
            .dy = cy - sy * cy,
        };
    }

    pub fn rotation(angle_deg: f32, cx: f32, cy: f32) Matrix3x2F {
        const rad = angle_deg * (std.math.pi / 180.0);
        const s = @sin(rad);
        const c = @cos(rad);
        return .{
            .m11 = c,
            .m12 = s,
            .m21 = -s,
            .m22 = c,
            .dx = cx - c * cx + s * cy,
            .dy = cy - s * cx - c * cy,
        };
    }

    pub fn skew(angle_x_deg: f32, angle_y_deg: f32, cx: f32, cy: f32) Matrix3x2F {
        const tx = @tan(angle_x_deg * (std.math.pi / 180.0));
        const ty = @tan(angle_y_deg * (std.math.pi / 180.0));
        return .{
            .m11 = 1.0,
            .m12 = ty,
            .m21 = tx,
            .m22 = 1.0,
            .dx = -cy * tx,
            .dy = -cx * ty,
        };
    }

    pub fn multiply(a: Matrix3x2F, b: Matrix3x2F) Matrix3x2F {
        return .{
            .m11 = a.m11 * b.m11 + a.m12 * b.m21,
            .m12 = a.m11 * b.m12 + a.m12 * b.m22,
            .m21 = a.m21 * b.m11 + a.m22 * b.m21,
            .m22 = a.m21 * b.m12 + a.m22 * b.m22,
            .dx = a.dx * b.m11 + a.dy * b.m21 + b.dx,
            .dy = a.dx * b.m12 + a.dy * b.m22 + b.dy,
        };
    }

    pub fn determinant(self: Matrix3x2F) f32 {
        return self.m11 * self.m22 - self.m12 * self.m21;
    }

    pub fn isInvertible(self: Matrix3x2F) bool {
        const det = self.determinant();
        return std.math.isFinite(det) and @abs(det) > 1e-12;
    }

    pub fn invert(self: Matrix3x2F) ?Matrix3x2F {
        const det = self.determinant();
        if (!std.math.isFinite(det) or @abs(det) <= 1e-12) return null;
        const inv = 1.0 / det;
        const m11 = self.m22 * inv;
        const m12 = -self.m12 * inv;
        const m21 = -self.m21 * inv;
        const m22 = self.m11 * inv;
        return .{
            .m11 = m11,
            .m12 = m12,
            .m21 = m21,
            .m22 = m22,
            .dx = -(self.dx * m11 + self.dy * m21),
            .dy = -(self.dx * m12 + self.dy * m22),
        };
    }

    pub fn transformPoint(self: Matrix3x2F, pt: Point2F) Point2F {
        return .{
            .x = pt.x * self.m11 + pt.y * self.m21 + self.dx,
            .y = pt.x * self.m12 + pt.y * self.m22 + self.dy,
        };
    }

    /// Computes the maximum singular value of the 2x2 linear part (Direct2D ComputeMaximumScaleFactor).
    pub fn computeMaximumScaleFactor(self: Matrix3x2F) f32 {
        const a = self.m11;
        const b = self.m12;
        const c = self.m21;
        const d = self.m22;
        const sum_sq = a * a + b * b + c * c + d * d;
        const diff = (a * a + b * b) - (c * c + d * d);
        const cross = 2.0 * (a * c + b * d);
        const disc = @sqrt(diff * diff + cross * cross);
        const max_eig = 0.5 * (sum_sq + disc);
        return if (max_eig > 0.0) @sqrt(max_eig) else 0.0;
    }
};

// ============================================================================
// Pixel Formats & Pixel Conversion Engine
// ============================================================================

pub const PixelFormat = enum(u8) {
    bgra32,
    rgba32,
    pbgra32,
    prgba32,
    bgr24,
    rgb24,
    gray8,
    bgr32,

    pub fn bytesPerPixel(self: PixelFormat) usize {
        return switch (self) {
            .bgra32, .rgba32, .pbgra32, .prgba32, .bgr32 => 4,
            .bgr24, .rgb24 => 3,
            .gray8 => 1,
        };
    }
};

pub fn premultiplyChannel(c: u8, a: u8) u8 {
    return @intCast((@as(u16, c) * @as(u16, a) + 127) / 255);
}

pub fn unpremultiplyChannel(c: u8, a: u8) u8 {
    if (a == 0) return 0;
    const v = (@as(u32, c) * 255 + @as(u32, a) / 2) / @as(u32, a);
    return @intCast(@min(@as(u32, 255), v));
}

pub fn premultiplyRgba(px: Rgba8) Rgba8 {
    return .{
        .r = premultiplyChannel(px.r, px.a),
        .g = premultiplyChannel(px.g, px.a),
        .b = premultiplyChannel(px.b, px.a),
        .a = px.a,
    };
}

pub fn unpremultiplyRgba(px: Rgba8) Rgba8 {
    return .{
        .r = unpremultiplyChannel(px.r, px.a),
        .g = unpremultiplyChannel(px.g, px.a),
        .b = unpremultiplyChannel(px.b, px.a),
        .a = px.a,
    };
}

fn readPixelAsStraightRgba(fmt: PixelFormat, bytes: []const u8) Rgba8 {
    return switch (fmt) {
        .bgra32 => .{ .r = bytes[2], .g = bytes[1], .b = bytes[0], .a = bytes[3] },
        .rgba32 => .{ .r = bytes[0], .g = bytes[1], .b = bytes[2], .a = bytes[3] },
        .pbgra32 => unpremultiplyRgba(.{ .r = bytes[2], .g = bytes[1], .b = bytes[0], .a = bytes[3] }),
        .prgba32 => unpremultiplyRgba(.{ .r = bytes[0], .g = bytes[1], .b = bytes[2], .a = bytes[3] }),
        .bgr32 => .{ .r = bytes[2], .g = bytes[1], .b = bytes[0], .a = 255 },
        .bgr24 => .{ .r = bytes[2], .g = bytes[1], .b = bytes[0], .a = 255 },
        .rgb24 => .{ .r = bytes[0], .g = bytes[1], .b = bytes[2], .a = 255 },
        .gray8 => .{ .r = bytes[0], .g = bytes[0], .b = bytes[0], .a = 255 },
    };
}

fn writeStraightRgbaToFormat(fmt: PixelFormat, px: Rgba8, out: []u8) void {
    switch (fmt) {
        .bgra32 => {
            out[0] = px.b;
            out[1] = px.g;
            out[2] = px.r;
            out[3] = px.a;
        },
        .rgba32 => {
            out[0] = px.r;
            out[1] = px.g;
            out[2] = px.b;
            out[3] = px.a;
        },
        .pbgra32 => {
            const p = premultiplyRgba(px);
            out[0] = p.b;
            out[1] = p.g;
            out[2] = p.r;
            out[3] = p.a;
        },
        .prgba32 => {
            const p = premultiplyRgba(px);
            out[0] = p.r;
            out[1] = p.g;
            out[2] = p.b;
            out[3] = p.a;
        },
        .bgr32 => {
            out[0] = px.b;
            out[1] = px.g;
            out[2] = px.r;
            out[3] = 255;
        },
        .bgr24 => {
            out[0] = px.b;
            out[1] = px.g;
            out[2] = px.r;
        },
        .rgb24 => {
            out[0] = px.r;
            out[1] = px.g;
            out[2] = px.b;
        },
        .gray8 => {
            // BT.709 integer luma approximation
            const y: u32 = (@as(u32, px.r) * 54 + @as(u32, px.g) * 183 + @as(u32, px.b) * 19) >> 8;
            out[0] = @intCast(@min(@as(u32, 255), y));
        },
    }
}

pub fn convertScanline(
    src_fmt: PixelFormat,
    src: []const u8,
    dst_fmt: PixelFormat,
    dst: []u8,
    width: usize,
) bool {
    const sbpp = src_fmt.bytesPerPixel();
    const dbpp = dst_fmt.bytesPerPixel();
    if (src.len < width * sbpp or dst.len < width * dbpp) return false;
    if (src_fmt == dst_fmt) {
        const n: usize = width * sbpp;
        @memcpy(dst[0..n], src[0..n]);
        return true;
    }
    var i: usize = 0;
    while (i < width) : (i += 1) {
        const px = readPixelAsStraightRgba(src_fmt, src[i * sbpp .. (i + 1) * sbpp]);
        writeStraightRgbaToFormat(dst_fmt, px, dst[i * dbpp .. (i + 1) * dbpp]);
    }
    return true;
}

// ============================================================================
// Binary Helpers, IEEE CRC-32 & Adler-32
// ============================================================================

pub fn readLeU16(data: []const u8, off: usize) u16 {
    return @as(u16, data[off]) | (@as(u16, data[off + 1]) << 8);
}

pub fn readLeU32(data: []const u8, off: usize) u32 {
    return @as(u32, data[off]) |
        (@as(u32, data[off + 1]) << 8) |
        (@as(u32, data[off + 2]) << 16) |
        (@as(u32, data[off + 3]) << 24);
}

pub fn readLeI32(data: []const u8, off: usize) i32 {
    return @bitCast(readLeU32(data, off));
}

pub fn writeLeU16(dst: []u8, off: usize, v: u16) void {
    dst[off] = @truncate(v & 0xFF);
    dst[off + 1] = @truncate((v >> 8) & 0xFF);
}

pub fn writeLeU32(dst: []u8, off: usize, v: u32) void {
    dst[off] = @truncate(v & 0xFF);
    dst[off + 1] = @truncate((v >> 8) & 0xFF);
    dst[off + 2] = @truncate((v >> 16) & 0xFF);
    dst[off + 3] = @truncate((v >> 24) & 0xFF);
}

pub fn readBeU16(data: []const u8, off: usize) u16 {
    return (@as(u16, data[off]) << 8) | @as(u16, data[off + 1]);
}

pub fn readBeI16(data: []const u8, off: usize) i16 {
    return @bitCast(readBeU16(data, off));
}

pub fn readBeU32(data: []const u8, off: usize) u32 {
    return (@as(u32, data[off]) << 24) |
        (@as(u32, data[off + 1]) << 16) |
        (@as(u32, data[off + 2]) << 8) |
        @as(u32, data[off + 3]);
}

pub fn readBeI32(data: []const u8, off: usize) i32 {
    return @bitCast(readBeU32(data, off));
}

pub fn writeBeU32(dst: []u8, off: usize, v: u32) void {
    dst[off] = @truncate((v >> 24) & 0xFF);
    dst[off + 1] = @truncate((v >> 16) & 0xFF);
    dst[off + 2] = @truncate((v >> 8) & 0xFF);
    dst[off + 3] = @truncate(v & 0xFF);
}

pub fn crc32Update(initial: u32, data: []const u8) u32 {
    var crc: u32 = initial;
    for (data) |byte| {
        crc ^= byte;
        var bit: u32 = 0;
        while (bit < 8) : (bit += 1) {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ 0xEDB88320;
            } else {
                crc >>= 1;
            }
        }
    }
    return crc;
}

pub fn crc32(data: []const u8) u32 {
    return crc32Update(0xFFFF_FFFF, data) ^ 0xFFFF_FFFF;
}

pub fn adler32Update(initial: u32, data: []const u8) u32 {
    var s1: u32 = initial & 0xFFFF;
    var s2: u32 = (initial >> 16) & 0xFFFF;
    for (data) |b| {
        s1 = (s1 + b) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    return (s2 << 16) | s1;
}

pub fn adler32(data: []const u8) u32 {
    return adler32Update(1, data);
}

// ============================================================================
// Pure-Zig Image Codecs (BMP, PNG, TGA, ICO, DDS)
// ============================================================================

pub const CodecError = error{
    TooSmall,
    InvalidSignature,
    UnsupportedFormat,
    InvalidHeader,
    CrcMismatch,
    BufferTooSmall,
    CorruptData,
};

pub const ContainerFormat = enum(u8) {
    unknown,
    bmp,
    png,
    tga,
    ico,
    dds,
};

pub const ImageDims = struct {
    width: u32,
    height: u32,
};

pub fn detectImageFormat(data: []const u8) ContainerFormat {
    if (data.len >= 8 and std.mem.eql(u8, data[0..8], "\x89PNG\r\n\x1a\n")) return .png;
    if (data.len >= 2 and data[0] == 'B' and data[1] == 'M') return .bmp;
    if (data.len >= 4 and std.mem.eql(u8, data[0..4], "DDS ")) return .dds;
    if (data.len >= 6 and readLeU16(data, 0) == 0 and (readLeU16(data, 2) == 1 or readLeU16(data, 2) == 2) and readLeU16(data, 4) > 0) return .ico;
    if (data.len >= 18 and (data[2] == 2 or data[2] == 3 or data[2] == 10)) return .tga;
    return .unknown;
}

// --- BMP Codec ---

pub const BmpInfo = struct {
    width: u32,
    height: u32,
    top_down: bool,
    bpp: u16,
    compression: u32,
    pixel_offset: u32,
    image_size: u32,
};

pub fn inspectBmp(data: []const u8) CodecError!BmpInfo {
    if (data.len < 54) return error.TooSmall;
    if (data[0] != 'B' or data[1] != 'M') return error.InvalidSignature;
    const pixel_offset = readLeU32(data, 10);
    const dib_size = readLeU32(data, 14);
    if (dib_size < 40 or data.len < 14 + dib_size) return error.InvalidHeader;
    const raw_w = readLeI32(data, 18);
    const raw_h = readLeI32(data, 22);
    if (raw_w <= 0 or raw_h == 0) return error.InvalidHeader;
    const planes = readLeU16(data, 26);
    const bpp = readLeU16(data, 28);
    const compression = readLeU32(data, 30);
    const img_size = readLeU32(data, 34);
    if (planes != 1) return error.InvalidHeader;
    if (bpp != 24 and bpp != 32) return error.UnsupportedFormat;
    if (compression != 0 and compression != 3) return error.UnsupportedFormat;
    const top_down = raw_h < 0;
    const height: u32 = @intCast(if (top_down) -raw_h else raw_h);
    return .{
        .width = @intCast(raw_w),
        .height = height,
        .top_down = top_down,
        .bpp = bpp,
        .compression = compression,
        .pixel_offset = pixel_offset,
        .image_size = img_size,
    };
}

pub fn decodeBmpToRgba(data: []const u8, dst_rgba: []u8) CodecError!ImageDims {
    const info = try inspectBmp(data);
    const pixel_count: usize = @as(usize, info.width) * @as(usize, info.height);
    if (dst_rgba.len < pixel_count * 4) return error.BufferTooSmall;
    const src_bpp: usize = info.bpp / 8;
    const raw_row: usize = @as(usize, info.width) * src_bpp;
    const row_stride: usize = (raw_row + 3) & ~@as(usize, 3);
    const needed_end: usize = @as(usize, info.pixel_offset) + row_stride * @as(usize, info.height);
    if (data.len < needed_end) return error.CorruptData;

    var y: usize = 0;
    while (y < info.height) : (y += 1) {
        const src_y: usize = if (info.top_down) y else (info.height - 1 - y);
        const src_row_off = @as(usize, info.pixel_offset) + src_y * row_stride;
        const dst_row_off = y * @as(usize, info.width) * 4;
        var x: usize = 0;
        while (x < info.width) : (x += 1) {
            const sp = src_row_off + x * src_bpp;
            const dp = dst_row_off + x * 4;
            dst_rgba[dp + 0] = data[sp + 2]; // R
            dst_rgba[dp + 1] = data[sp + 1]; // G
            dst_rgba[dp + 2] = data[sp + 0]; // B
            dst_rgba[dp + 3] = if (src_bpp == 4) data[sp + 3] else 255;
        }
    }
    return .{ .width = info.width, .height = info.height };
}

pub fn encodeBmpFromRgba(width: u32, height: u32, src_rgba: []const u8, bpp: u16, dst_buf: []u8) CodecError!usize {
    if (width == 0 or height == 0) return error.InvalidHeader;
    if (bpp != 24 and bpp != 32) return error.UnsupportedFormat;
    const need_src: usize = @as(usize, width) * @as(usize, height) * 4;
    if (src_rgba.len < need_src) return error.TooSmall;
    const dst_bpp: usize = bpp / 8;
    const raw_row: usize = @as(usize, width) * dst_bpp;
    const row_stride: usize = (raw_row + 3) & ~@as(usize, 3);
    const pixel_bytes: usize = row_stride * @as(usize, height);
    const total_size: usize = 54 + pixel_bytes;
    if (dst_buf.len < total_size) return error.BufferTooSmall;

    @memset(dst_buf[0..total_size], 0);
    // BITMAPFILEHEADER (14 bytes)
    dst_buf[0] = 'B';
    dst_buf[1] = 'M';
    writeLeU32(dst_buf, 2, @intCast(total_size));
    writeLeU32(dst_buf, 10, 54);
    // BITMAPINFOHEADER (40 bytes)
    writeLeU32(dst_buf, 14, 40);
    writeLeU32(dst_buf, 18, width);
    writeLeU32(dst_buf, 22, height); // bottom-up
    writeLeU16(dst_buf, 26, 1); // planes
    writeLeU16(dst_buf, 28, bpp);
    writeLeU32(dst_buf, 30, 0); // BI_RGB
    writeLeU32(dst_buf, 34, @intCast(pixel_bytes));
    writeLeU32(dst_buf, 38, 2835); // 72 DPI
    writeLeU32(dst_buf, 42, 2835);

    var y: usize = 0;
    while (y < height) : (y += 1) {
        const dst_y: usize = height - 1 - y;
        const dst_row = 54 + dst_y * row_stride;
        const src_row = y * @as(usize, width) * 4;
        var x: usize = 0;
        while (x < width) : (x += 1) {
            const sp = src_row + x * 4;
            const dp = dst_row + x * dst_bpp;
            dst_buf[dp + 0] = src_rgba[sp + 2]; // B
            dst_buf[dp + 1] = src_rgba[sp + 1]; // G
            dst_buf[dp + 2] = src_rgba[sp + 0]; // R
            if (dst_bpp == 4) dst_buf[dp + 3] = src_rgba[sp + 3];
        }
    }
    return total_size;
}

// --- PNG Parser, Decoder & Uncompressed-Deflate Encoder ---

pub const PNG_SIGNATURE = "\x89PNG\r\n\x1a\n".*;

pub const PngInfo = struct {
    width: u32 = 0,
    height: u32 = 0,
    bit_depth: u8 = 0,
    color_type: u8 = 0,
    compression: u8 = 0,
    filter: u8 = 0,
    interlace: u8 = 0,
    has_ihdr: bool = false,
    has_plte: bool = false,
    has_iend: bool = false,
    idat_chunk_count: u32 = 0,
    idat_total_len: usize = 0,
    plte_count: usize = 0,
    plte_entries: [256][3]u8 = std.mem.zeroes([256][3]u8),
};

pub fn inspectPng(data: []const u8) CodecError!PngInfo {
    if (data.len < 8 + 12 + 13 + 12) return error.TooSmall;
    if (!std.mem.eql(u8, data[0..8], &PNG_SIGNATURE)) return error.InvalidSignature;

    var info = PngInfo{};
    var pos: usize = 8;
    while (pos + 12 <= data.len) {
        const chunk_len: usize = readBeU32(data, pos);
        const chunk_type = data[pos + 4 .. pos + 8];
        if (pos + 12 + chunk_len > data.len) return error.CorruptData;
        const payload = data[pos + 8 .. pos + 8 + chunk_len];
        const expected_crc = readBeU32(data, pos + 8 + chunk_len);
        const calc_crc = crc32(data[pos + 4 .. pos + 8 + chunk_len]);
        if (calc_crc != expected_crc) return error.CrcMismatch;

        if (std.mem.eql(u8, chunk_type, "IHDR")) {
            if (chunk_len != 13) return error.InvalidHeader;
            info.width = readBeU32(payload, 0);
            info.height = readBeU32(payload, 4);
            info.bit_depth = payload[8];
            info.color_type = payload[9];
            info.compression = payload[10];
            info.filter = payload[11];
            info.interlace = payload[12];
            info.has_ihdr = true;
            if (info.width == 0 or info.height == 0) return error.InvalidHeader;
        } else if (std.mem.eql(u8, chunk_type, "PLTE")) {
            if (chunk_len % 3 != 0) return error.CorruptData;
            info.has_plte = true;
            const entries: usize = @min(@as(usize, 256), chunk_len / 3);
            info.plte_count = entries;
            var i: usize = 0;
            while (i < entries) : (i += 1) {
                info.plte_entries[i] = .{ payload[i * 3], payload[i * 3 + 1], payload[i * 3 + 2] };
            }
        } else if (std.mem.eql(u8, chunk_type, "IDAT")) {
            info.idat_chunk_count += 1;
            info.idat_total_len += chunk_len;
        } else if (std.mem.eql(u8, chunk_type, "IEND")) {
            info.has_iend = true;
            break;
        }
        pos += 12 + chunk_len;
    }
    if (!info.has_ihdr or !info.has_iend) return error.InvalidHeader;
    return info;
}

fn paethPredictor(a: u8, b: u8, c: u8) u8 {
    const ia: i32 = a;
    const ib: i32 = b;
    const ic: i32 = c;
    const p = ia + ib - ic;
    const pa = @abs(p - ia);
    const pb = @abs(p - ib);
    const pc = @abs(p - ic);
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

fn writePngChunk(dst: []u8, pos: usize, tag: *const [4]u8, payload: []const u8) CodecError!usize {
    const need = 12 + payload.len;
    if (pos + need > dst.len) return error.BufferTooSmall;
    writeBeU32(dst, pos, @intCast(payload.len));
    @memcpy(dst[pos + 4 .. pos + 8], tag);
    if (payload.len > 0) @memcpy(dst[pos + 8 .. pos + 8 + payload.len], payload);
    const c = crc32(dst[pos + 4 .. pos + 8 + payload.len]);
    writeBeU32(dst, pos + 8 + payload.len, c);
    return pos + need;
}

/// Encodes RGBA8 pixels into a valid standard PNG using RFC 1950 zlib + RFC 1951 stored deflate blocks.
pub fn encodePngFromRgba(width: u32, height: u32, src_rgba: []const u8, dst_buf: []u8) CodecError!usize {
    if (width == 0 or height == 0) return error.InvalidHeader;
    const row_bytes: usize = @as(usize, width) * 4;
    if (src_rgba.len < row_bytes * @as(usize, height)) return error.TooSmall;
    const raw_len: usize = (1 + row_bytes) * @as(usize, height);
    const max_block: usize = 65535;
    const num_blocks: usize = (raw_len + max_block - 1) / max_block;
    const zlib_len: usize = 2 + raw_len + num_blocks * 5 + 4;
    const total_need: usize = 8 + (12 + 13) + (12 + zlib_len) + 12;
    if (dst_buf.len < total_need) return error.BufferTooSmall;

    // 1. Signature
    @memcpy(dst_buf[0..8], &PNG_SIGNATURE);
    var pos: usize = 8;

    // 2. IHDR (8-bit RGBA, color_type=6)
    var ihdr: [13]u8 = undefined;
    writeBeU32(&ihdr, 0, width);
    writeBeU32(&ihdr, 4, height);
    ihdr[8] = 8; // bit depth
    ihdr[9] = 6; // RGBA
    ihdr[10] = 0; // deflate
    ihdr[11] = 0; // adaptive filter
    ihdr[12] = 0; // non-interlaced
    pos = try writePngChunk(dst_buf, pos, "IHDR", &ihdr);

    // 3. IDAT (zlib header + stored deflate blocks + Adler-32)
    const idat_len_pos = pos;
    writeBeU32(dst_buf, idat_len_pos, @intCast(zlib_len));
    @memcpy(dst_buf[pos + 4 .. pos + 8], "IDAT");
    var zpos: usize = pos + 8;
    // Zlib header: CMF=0x78 (deflate, 32K window), FLG=0x01 (FCHECK makes 0x7801 % 31 == 0)
    dst_buf[zpos] = 0x78;
    dst_buf[zpos + 1] = 0x01;
    zpos += 2;

    var adler: u32 = 1;
    var raw_remaining: usize = raw_len;
    var cur_y: usize = 0;
    var cur_in_row: usize = 0; // 0 = filter byte, 1..1+row_bytes = pixel byte
    const row_span: usize = 1 + row_bytes;

    while (raw_remaining > 0) {
        const blk_len: usize = @min(raw_remaining, max_block);
        const is_final: u8 = if (blk_len == raw_remaining) 1 else 0;
        dst_buf[zpos] = is_final; // BFINAL | BTYPE=00 (stored)
        const len16: u16 = @intCast(blk_len);
        const nlen16: u16 = ~len16;
        writeLeU16(dst_buf, zpos + 1, len16);
        writeLeU16(dst_buf, zpos + 3, nlen16);
        zpos += 5;

        const block_start = zpos;
        var written: usize = 0;
        while (written < blk_len) {
            if (cur_in_row == 0) {
                dst_buf[zpos] = 0; // Filter type 0 (None)
                zpos += 1;
                written += 1;
                cur_in_row = 1;
            } else {
                const avail_row = row_span - cur_in_row;
                const avail_blk = blk_len - written;
                const take: usize = @min(avail_row, avail_blk);
                const src_off = cur_y * row_bytes + (cur_in_row - 1);
                @memcpy(dst_buf[zpos .. zpos + take], src_rgba[src_off .. src_off + take]);
                zpos += take;
                written += take;
                cur_in_row += take;
                if (cur_in_row >= row_span) {
                    cur_in_row = 0;
                    cur_y += 1;
                }
            }
        }
        adler = adler32Update(adler, dst_buf[block_start..zpos]);
        raw_remaining -= blk_len;
    }

    writeBeU32(dst_buf, zpos, adler);
    zpos += 4;
    const idat_crc = crc32(dst_buf[idat_len_pos + 4 .. zpos]);
    writeBeU32(dst_buf, zpos, idat_crc);
    pos = zpos + 4;

    // 4. IEND
    pos = try writePngChunk(dst_buf, pos, "IEND", &.{});
    return pos;
}

/// Decodes a PNG whose IDAT stream uses RFC 1951 stored deflate blocks (BTYPE=00),
/// supporting all 5 PNG scanline filters (None, Sub, Up, Average, Paeth) and
/// 8-bit Grayscale, RGB, Indexed (PLTE), Grayscale+Alpha, and RGBA color types.
pub fn decodeStoredPngToRgba(data: []const u8, dst_rgba: []u8, scratch: []u8) CodecError!ImageDims {
    const info = try inspectPng(data);
    if (info.bit_depth != 8 or info.interlace != 0) return error.UnsupportedFormat;
    const channels: usize = switch (info.color_type) {
        0, 3 => 1,
        2 => 3,
        4 => 2,
        6 => 4,
        else => return error.UnsupportedFormat,
    };
    const pixel_count: usize = @as(usize, info.width) * @as(usize, info.height);
    if (dst_rgba.len < pixel_count * 4) return error.BufferTooSmall;
    const row_bytes: usize = @as(usize, info.width) * channels;
    const raw_need: usize = (1 + row_bytes) * @as(usize, info.height);
    if (scratch.len < info.idat_total_len + raw_need) return error.BufferTooSmall;

    // Concatenate IDAT chunks into scratch[0..idat_len]
    const zbuf = scratch[0..info.idat_total_len];
    var zoff: usize = 0;
    var pos: usize = 8;
    while (pos + 12 <= data.len) {
        const chunk_len: usize = readBeU32(data, pos);
        const chunk_type = data[pos + 4 .. pos + 8];
        if (std.mem.eql(u8, chunk_type, "IDAT")) {
            @memcpy(zbuf[zoff .. zoff + chunk_len], data[pos + 8 .. pos + 8 + chunk_len]);
            zoff += chunk_len;
        } else if (std.mem.eql(u8, chunk_type, "IEND")) {
            break;
        }
        pos += 12 + chunk_len;
    }
    if (zoff < 6) return error.CorruptData;
    // Validate zlib header check bits
    const cmf_flg: u16 = (@as(u16, zbuf[0]) << 8) | zbuf[1];
    if ((zbuf[0] & 0x0F) != 8 or (cmf_flg % 31) != 0) return error.CorruptData;

    // Inflate stored blocks into scratch[idat_len .. idat_len + raw_need]
    const raw = scratch[info.idat_total_len .. info.idat_total_len + raw_need];
    var zi: usize = 2;
    var ro: usize = 0;
    while (zi < zoff - 4) {
        const hdr = zbuf[zi];
        zi += 1;
        const bfinal = (hdr & 1) != 0;
        const btype = (hdr >> 1) & 3;
        if (btype != 0) return error.UnsupportedFormat;
        if (zi + 4 > zoff - 4) return error.CorruptData;
        const blk_len: usize = readLeU16(zbuf, zi);
        const blk_nlen: u16 = readLeU16(zbuf, zi + 2);
        zi += 4;
        if (@as(u16, @truncate(blk_len)) != ~blk_nlen) return error.CorruptData;
        if (zi + blk_len > zoff - 4 or ro + blk_len > raw.len) return error.CorruptData;
        @memcpy(raw[ro .. ro + blk_len], zbuf[zi .. zi + blk_len]);
        zi += blk_len;
        ro += blk_len;
        if (bfinal) break;
    }
    if (ro < raw_need) return error.CorruptData;

    // Verify Adler-32
    const expected_adler = readBeU32(zbuf, zoff - 4);
    if (adler32(raw[0..ro]) != expected_adler) return error.CrcMismatch;

    // Unfilter scanlines in-place and convert to RGBA8
    var y: usize = 0;
    while (y < info.height) : (y += 1) {
        const row_off = y * (1 + row_bytes);
        const filter_type = raw[row_off];
        const cur = raw[row_off + 1 .. row_off + 1 + row_bytes];
        const prev: ?[]const u8 = if (y > 0) raw[(y - 1) * (1 + row_bytes) + 1 .. (y - 1) * (1 + row_bytes) + 1 + row_bytes] else null;

        var i: usize = 0;
        while (i < row_bytes) : (i += 1) {
            const left: u8 = if (i >= channels) cur[i - channels] else 0;
            const up: u8 = if (prev) |p| p[i] else 0;
            const up_left: u8 = if (prev) |p| (if (i >= channels) p[i - channels] else 0) else 0;
            cur[i] = switch (filter_type) {
                0 => cur[i],
                1 => cur[i] +% left,
                2 => cur[i] +% up,
                3 => cur[i] +% @as(u8, @truncate((@as(u16, left) + @as(u16, up)) >> 1)),
                4 => cur[i] +% paethPredictor(left, up, up_left),
                else => return error.CorruptData,
            };
        }

        const dst_row = y * @as(usize, info.width) * 4;
        var x: usize = 0;
        while (x < info.width) : (x += 1) {
            const dp = dst_row + x * 4;
            switch (info.color_type) {
                0 => {
                    const g = cur[x];
                    dst_rgba[dp + 0] = g;
                    dst_rgba[dp + 1] = g;
                    dst_rgba[dp + 2] = g;
                    dst_rgba[dp + 3] = 255;
                },
                2 => {
                    dst_rgba[dp + 0] = cur[x * 3 + 0];
                    dst_rgba[dp + 1] = cur[x * 3 + 1];
                    dst_rgba[dp + 2] = cur[x * 3 + 2];
                    dst_rgba[dp + 3] = 255;
                },
                3 => {
                    const idx = cur[x];
                    const pal = if (idx < info.plte_count) info.plte_entries[idx] else [3]u8{ 0, 0, 0 };
                    dst_rgba[dp + 0] = pal[0];
                    dst_rgba[dp + 1] = pal[1];
                    dst_rgba[dp + 2] = pal[2];
                    dst_rgba[dp + 3] = 255;
                },
                4 => {
                    const g = cur[x * 2 + 0];
                    dst_rgba[dp + 0] = g;
                    dst_rgba[dp + 1] = g;
                    dst_rgba[dp + 2] = g;
                    dst_rgba[dp + 3] = cur[x * 2 + 1];
                },
                6 => {
                    dst_rgba[dp + 0] = cur[x * 4 + 0];
                    dst_rgba[dp + 1] = cur[x * 4 + 1];
                    dst_rgba[dp + 2] = cur[x * 4 + 2];
                    dst_rgba[dp + 3] = cur[x * 4 + 3];
                },
                else => unreachable,
            }
        }
    }
    return .{ .width = info.width, .height = info.height };
}

// --- TGA, ICO, DDS Inspectors ---

pub const TgaInfo = struct {
    id_length: u8,
    color_map_type: u8,
    image_type: u8,
    width: u16,
    height: u16,
    pixel_depth: u8,
    descriptor: u8,
};

pub fn inspectTga(data: []const u8) CodecError!TgaInfo {
    if (data.len < 18) return error.TooSmall;
    const width = readLeU16(data, 12);
    const height = readLeU16(data, 14);
    const bpp = data[16];
    if (width == 0 or height == 0 or (bpp != 8 and bpp != 16 and bpp != 24 and bpp != 32)) {
        return error.InvalidHeader;
    }
    return .{
        .id_length = data[0],
        .color_map_type = data[1],
        .image_type = data[2],
        .width = width,
        .height = height,
        .pixel_depth = bpp,
        .descriptor = data[17],
    };
}

pub const IcoInfo = struct {
    resource_type: u16, // 1 = ICO, 2 = CUR
    image_count: u16,
    first_width: u32,
    first_height: u32,
    first_bpp: u16,
};

pub fn inspectIco(data: []const u8) CodecError!IcoInfo {
    if (data.len < 22) return error.TooSmall;
    const reserved = readLeU16(data, 0);
    const res_type = readLeU16(data, 2);
    const count = readLeU16(data, 4);
    if (reserved != 0 or (res_type != 1 and res_type != 2) or count == 0) {
        return error.InvalidSignature;
    }
    const w: u32 = if (data[6] == 0) 256 else data[6];
    const h: u32 = if (data[7] == 0) 256 else data[7];
    const bpp = readLeU16(data, 12);
    return .{
        .resource_type = res_type,
        .image_count = count,
        .first_width = w,
        .first_height = h,
        .first_bpp = bpp,
    };
}

pub const DdsInfo = struct {
    width: u32,
    height: u32,
    depth: u32,
    mipmap_count: u32,
    flags: u32,
    pf_flags: u32,
    fourcc: [4]u8,
    rgb_bit_count: u32,
};

pub fn inspectDds(data: []const u8) CodecError!DdsInfo {
    if (data.len < 128) return error.TooSmall;
    if (!std.mem.eql(u8, data[0..4], "DDS ")) return error.InvalidSignature;
    const hdr_size = readLeU32(data, 4);
    if (hdr_size != 124) return error.InvalidHeader;
    const flags = readLeU32(data, 8);
    const height = readLeU32(data, 12);
    const width = readLeU32(data, 16);
    const depth = readLeU32(data, 24);
    const mipmap_count = readLeU32(data, 28);
    const pf_size = readLeU32(data, 76);
    if (pf_size != 32) return error.InvalidHeader;
    const pf_flags = readLeU32(data, 80);
    const fourcc = [4]u8{ data[84], data[85], data[86], data[87] };
    const rgb_bit_count = readLeU32(data, 88);
    return .{
        .width = width,
        .height = height,
        .depth = depth,
        .mipmap_count = mipmap_count,
        .flags = flags,
        .pf_flags = pf_flags,
        .fourcc = fourcc,
        .rgb_bit_count = rgb_bit_count,
    };
}

// ============================================================================
// Pure-Zig TrueType/OpenType (sfnt) Parser & Deterministic Glyph Metrics
// ============================================================================

pub const SfntError = error{
    TooSmall,
    InvalidSfnt,
    TableNotFound,
    CorruptTable,
};

pub const SfntTableRecord = struct {
    tag: [4]u8,
    checksum: u32,
    offset: u32,
    length: u32,
};

pub const SfntHead = struct {
    units_per_em: u16,
    x_min: i16,
    y_min: i16,
    x_max: i16,
    y_max: i16,
    mac_style: u16,
};

pub const SfntHhea = struct {
    ascent: i16,
    descent: i16,
    line_gap: i16,
    advance_width_max: u16,
    number_of_hmetrics: u16,
};

pub const SfntGlyphMetric = struct {
    advance_width: u16,
    lsb: i16,
};

pub const SfntFontInfo = struct {
    sfnt_version: u32,
    num_tables: u16,
    head: SfntHead,
    hhea: SfntHhea,
    num_glyphs: u16,
};

pub fn sfntFindTable(data: []const u8, tag: *const [4]u8) ?[]const u8 {
    if (data.len < 12) return null;
    const ver = readBeU32(data, 0);
    if (ver != 0x00010000 and ver != 0x4F54544F and ver != 0x74727565) return null;
    const num_tables: usize = readBeU16(data, 4);
    if (data.len < 12 + num_tables * 16) return null;
    var i: usize = 0;
    while (i < num_tables) : (i += 1) {
        const off = 12 + i * 16;
        if (std.mem.eql(u8, data[off .. off + 4], tag)) {
            const t_off: usize = readBeU32(data, off + 8);
            const t_len: usize = readBeU32(data, off + 12);
            if (t_off + t_len > data.len) return null;
            return data[t_off .. t_off + t_len];
        }
    }
    return null;
}

pub fn sfntParseFontInfo(data: []const u8) SfntError!SfntFontInfo {
    if (data.len < 12) return error.TooSmall;
    const ver = readBeU32(data, 0);
    if (ver != 0x00010000 and ver != 0x4F54544F and ver != 0x74727565) return error.InvalidSfnt;
    const num_tables = readBeU16(data, 4);
    if (data.len < 12 + @as(usize, num_tables) * 16) return error.TooSmall;

    const head_tbl = sfntFindTable(data, "head") orelse return error.TableNotFound;
    if (head_tbl.len < 54) return error.CorruptTable;
    const head = SfntHead{
        .units_per_em = readBeU16(head_tbl, 18),
        .x_min = readBeI16(head_tbl, 36),
        .y_min = readBeI16(head_tbl, 38),
        .x_max = readBeI16(head_tbl, 40),
        .y_max = readBeI16(head_tbl, 42),
        .mac_style = readBeU16(head_tbl, 44),
    };

    const hhea_tbl = sfntFindTable(data, "hhea") orelse return error.TableNotFound;
    if (hhea_tbl.len < 36) return error.CorruptTable;
    const hhea = SfntHhea{
        .ascent = readBeI16(hhea_tbl, 4),
        .descent = readBeI16(hhea_tbl, 6),
        .line_gap = readBeI16(hhea_tbl, 8),
        .advance_width_max = readBeU16(hhea_tbl, 10),
        .number_of_hmetrics = readBeU16(hhea_tbl, 34),
    };

    const maxp_tbl = sfntFindTable(data, "maxp") orelse return error.TableNotFound;
    if (maxp_tbl.len < 6) return error.CorruptTable;
    const num_glyphs = readBeU16(maxp_tbl, 4);

    return .{
        .sfnt_version = ver,
        .num_tables = num_tables,
        .head = head,
        .hhea = hhea,
        .num_glyphs = num_glyphs,
    };
}

pub fn sfntGetGlyphMetric(data: []const u8, info: SfntFontInfo, glyph_id: u16) SfntGlyphMetric {
    const hmtx = sfntFindTable(data, "hmtx") orelse return .{ .advance_width = info.head.units_per_em / 2, .lsb = 0 };
    const nhm: usize = info.hhea.number_of_hmetrics;
    if (nhm == 0) return .{ .advance_width = info.head.units_per_em / 2, .lsb = 0 };
    if (glyph_id < nhm) {
        const off = @as(usize, glyph_id) * 4;
        if (off + 4 <= hmtx.len) {
            return .{
                .advance_width = readBeU16(hmtx, off),
                .lsb = readBeI16(hmtx, off + 2),
            };
        }
    } else {
        const last_off = (nhm - 1) * 4;
        const adv = if (last_off + 2 <= hmtx.len) readBeU16(hmtx, last_off) else info.head.units_per_em / 2;
        const lsb_off = nhm * 4 + (@as(usize, glyph_id) - nhm) * 2;
        const lsb = if (lsb_off + 2 <= hmtx.len) readBeI16(hmtx, lsb_off) else 0;
        return .{ .advance_width = adv, .lsb = lsb };
    }
    return .{ .advance_width = info.head.units_per_em / 2, .lsb = 0 };
}

/// Maps a Unicode BMP codepoint using an sfnt `cmap` format 4 subtable.
pub fn sfntCmapFormat4Lookup(data: []const u8, codepoint: u32) u16 {
    if (codepoint > 0xFFFF) return 0;
    const cp: u16 = @intCast(codepoint);
    const cmap = sfntFindTable(data, "cmap") orelse return 0;
    if (cmap.len < 4) return 0;
    const num_subtables: usize = readBeU16(cmap, 2);
    if (cmap.len < 4 + num_subtables * 8) return 0;

    var sub_off: ?usize = null;
    var i: usize = 0;
    while (i < num_subtables) : (i += 1) {
        const rec = 4 + i * 8;
        const plat = readBeU16(cmap, rec);
        const enc = readBeU16(cmap, rec + 2);
        const off: usize = readBeU32(cmap, rec + 4);
        if ((plat == 3 and (enc == 1 or enc == 0)) or (plat == 0)) {
            if (off + 14 <= cmap.len and readBeU16(cmap, off) == 4) {
                sub_off = off;
                break;
            }
        }
    }
    const base = sub_off orelse return 0;
    const seg_count_x2: usize = readBeU16(cmap, base + 6);
    const seg_count: usize = seg_count_x2 / 2;
    const end_code_off = base + 14;
    const start_code_off = end_code_off + seg_count_x2 + 2;
    const id_delta_off = start_code_off + seg_count_x2;
    const id_range_off = id_delta_off + seg_count_x2;
    if (id_range_off + seg_count_x2 > cmap.len) return 0;

    var seg: usize = 0;
    while (seg < seg_count) : (seg += 1) {
        const end_c = readBeU16(cmap, end_code_off + seg * 2);
        const start_c = readBeU16(cmap, start_code_off + seg * 2);
        if (cp >= start_c and cp <= end_c) {
            const delta = readBeI16(cmap, id_delta_off + seg * 2);
            const range_off_pos = id_range_off + seg * 2;
            const range_off = readBeU16(cmap, range_off_pos);
            if (range_off == 0) {
                return @intCast(@as(u16, @bitCast(@as(i16, @bitCast(cp)) +% delta)));
            } else {
                const glyph_pos = range_off_pos + @as(usize, range_off) + @as(usize, cp - start_c) * 2;
                if (glyph_pos + 2 > cmap.len) return 0;
                const raw_gid = readBeU16(cmap, glyph_pos);
                if (raw_gid == 0) return 0;
                return @intCast(@as(u16, @bitCast(@as(i16, @bitCast(raw_gid)) +% delta)));
            }
        }
    }
    return 0;
}

/// Extracts a string from the sfnt `name` table (e.g., name_id = 1 for Family, 4 for Full Name).
pub fn sfntGetNameUtf8(data: []const u8, name_id: u16, out: []u8) usize {
    if (out.len == 0) return 0;
    const tbl = sfntFindTable(data, "name") orelse return 0;
    if (tbl.len < 6) return 0;
    const count: usize = readBeU16(tbl, 2);
    const str_storage: usize = readBeU16(tbl, 4);
    if (tbl.len < 6 + count * 12 or str_storage > tbl.len) return 0;

    var i: usize = 0;
    while (i < count) : (i += 1) {
        const rec = 6 + i * 12;
        const plat = readBeU16(tbl, rec);
        const nid = readBeU16(tbl, rec + 6);
        const slen: usize = readBeU16(tbl, rec + 8);
        const soff: usize = str_storage + readBeU16(tbl, rec + 10);
        if (nid != name_id or soff + slen > tbl.len) continue;
        if (plat == 3 or plat == 0) {
            // UTF-16BE
            const chars: usize = @min(slen / 2, out.len);
            var c: usize = 0;
            while (c < chars) : (c += 1) {
                const code = readBeU16(tbl, soff + c * 2);
                out[c] = if (code < 0x80) @truncate(code) else '?';
            }
            return chars;
        } else if (plat == 1) {
            // Mac Roman / ASCII
            const chars: usize = @min(slen, out.len);
            @memcpy(out[0..chars], tbl[soff .. soff + chars]);
            return chars;
        }
    }
    return 0;
}

// --- Built-in Deterministic Latin Fallback Font Metrics (2048 UPEM) ---

pub const FALLBACK_UPEM: u16 = 2048;
pub const FALLBACK_ASCENT: u16 = 1854;
pub const FALLBACK_DESCENT: u16 = 434;
pub const FALLBACK_LINE_GAP: i16 = 67;
pub const FALLBACK_CAP_HEIGHT: u16 = 1466;
pub const FALLBACK_X_HEIGHT: u16 = 1062;
pub const FALLBACK_MONO_ADVANCE: u16 = 1126; // ~0.55 em

/// Proportional advance widths in 2048-UPEM design units for ASCII 0x20 (' ') .. 0x7E ('~').
pub const FALLBACK_PROP_ADVANCES = [95]u16{
    569,  569,  727,  1139, 1139, 1821, 1366, 391,  682,  682,  797,  1196, 569,  682,  569,  569, // ' '..'/'
    1139, 1139, 1139, 1139, 1139, 1139, 1139, 1139, 1139, 1139, 569,  569,  1196, 1196, 1196, 1139, // '0'..'?'
    2079, 1366, 1366, 1479, 1479, 1366, 1251, 1593, 1479, 569,  1024, 1366, 1139, 1706, 1479, 1593, // '@'..'O'
    1366, 1593, 1479, 1366, 1251, 1479, 1366, 1933, 1366, 1366, 1251, 569,  569,  569,  961,  1139, // 'P'..'_'
    682,  1139, 1139, 1024, 1139, 1139, 569,  1139, 1139, 455,  455,  1024, 455,  1706, 1139, 1139, // '`'..'o'
    1139, 1139, 682,  1024, 569,  1139, 1024, 1479, 1024, 1024, 1024, 684,  532,  684,  1196, // 'p'..'~'
};

pub fn fallbackGlyphAdvanceDesign(codepoint: u32, is_monospace: bool) u16 {
    if (is_monospace) return FALLBACK_MONO_ADVANCE;
    if (codepoint == '\t') return 569 * 4;
    if (codepoint >= 0x20 and codepoint <= 0x7E) {
        return FALLBACK_PROP_ADVANCES[codepoint - 0x20];
    }
    return 1139;
}

pub fn glyphAdvancePx(codepoint: u32, font_size: f32, is_monospace: bool) f32 {
    const adv_du = fallbackGlyphAdvanceDesign(codepoint, is_monospace);
    return font_size * (@as(f32, @floatFromInt(adv_du)) / @as(f32, @floatFromInt(FALLBACK_UPEM)));
}

pub const LineMetricInfo = struct {
    start_index: u32 = 0,
    length: u32 = 0,
    trailing_ws_length: u32 = 0,
    newline_length: u32 = 0,
    width: f32 = 0,
    width_including_ws: f32 = 0,
    height: f32 = 0,
    baseline: f32 = 0,
};

pub const TextLayoutResult = struct {
    left: f32 = 0,
    top: f32 = 0,
    width: f32 = 0,
    width_including_trailing_ws: f32 = 0,
    height: f32 = 0,
    line_count: u32 = 0,
    lines: [64]LineMetricInfo = std.mem.zeroes([64]LineMetricInfo),
};

/// Deterministic UTF-16 word-wrapping text layout engine backing DirectWrite and GDI+.
pub fn layoutTextUtf16(
    text: []const u16,
    font_size: f32,
    max_width: f32,
    is_monospace: bool,
    word_wrap: bool,
) TextLayoutResult {
    var res = TextLayoutResult{};
    const eff_size = if (font_size > 0.0) font_size else 12.0;
    const line_height = eff_size * (@as(f32, @floatFromInt(FALLBACK_ASCENT + FALLBACK_DESCENT + @as(u16, @intCast(FALLBACK_LINE_GAP)))) / @as(f32, @floatFromInt(FALLBACK_UPEM)));
    const baseline = eff_size * (@as(f32, @floatFromInt(FALLBACK_ASCENT)) / @as(f32, @floatFromInt(FALLBACK_UPEM)));
    const wrap_limit = if (word_wrap and max_width > 0.0 and std.math.isFinite(max_width)) max_width else 1.0e9;

    if (text.len == 0) {
        res.line_count = 1;
        res.height = line_height;
        res.lines[0] = .{
            .start_index = 0,
            .length = 0,
            .height = line_height,
            .baseline = baseline,
        };
        return res;
    }

    var idx: usize = 0;
    while (idx < text.len and res.line_count < res.lines.len) {
        const line_start = idx;
        var cur_w: f32 = 0;
        var last_break_idx: ?usize = null;
        var last_break_w: f32 = 0;
        var nl_len: u32 = 0;

        while (idx < text.len) {
            const ch = text[idx];
            if (ch == '\r') {
                nl_len = if (idx + 1 < text.len and text[idx + 1] == '\n') 2 else 1;
                idx += nl_len;
                break;
            }
            if (ch == '\n') {
                nl_len = 1;
                idx += 1;
                break;
            }
            const cw = glyphAdvancePx(ch, eff_size, is_monospace);
            if (cur_w + cw > wrap_limit and idx > line_start) {
                if (last_break_idx) |bidx| {
                    idx = bidx;
                    cur_w = last_break_w;
                }
                break;
            }
            cur_w += cw;
            idx += 1;
            if (ch == ' ' or ch == '\t') {
                last_break_idx = idx;
                last_break_w = cur_w;
            }
        }

        const total_len: usize = idx - line_start;
        const content_end: usize = idx - nl_len;
        var trail_ws: usize = 0;
        var w_no_ws: f32 = cur_w;
        var scan = content_end;
        while (scan > line_start) {
            const prev_ch = text[scan - 1];
            if (prev_ch == ' ' or prev_ch == '\t') {
                trail_ws += 1;
                w_no_ws -= glyphAdvancePx(prev_ch, eff_size, is_monospace);
                scan -= 1;
            } else {
                break;
            }
        }
        if (w_no_ws < 0) w_no_ws = 0;

        res.lines[res.line_count] = .{
            .start_index = @intCast(line_start),
            .length = @intCast(total_len),
            .trailing_ws_length = @intCast(trail_ws),
            .newline_length = nl_len,
            .width = w_no_ws,
            .width_including_ws = cur_w,
            .height = line_height,
            .baseline = baseline,
        };
        res.line_count += 1;
        if (w_no_ws > res.width) res.width = w_no_ws;
        if (cur_w > res.width_including_trailing_ws) res.width_including_trailing_ws = cur_w;
    }

    res.height = @as(f32, @floatFromInt(res.line_count)) * line_height;
    return res;
}

// ============================================================================
// Software 2D Canvas Rasterizer (RGBA8 Backing)
// ============================================================================

pub const Canvas = struct {
    width: u32,
    height: u32,
    stride: u32, // bytes per row (>= width * 4)
    pixels: []u8,

    pub fn clear(self: *Canvas, color: Rgba8) void {
        var y: u32 = 0;
        while (y < self.height) : (y += 1) {
            const row = @as(usize, y) * @as(usize, self.stride);
            var x: u32 = 0;
            while (x < self.width) : (x += 1) {
                const off = row + @as(usize, x) * 4;
                if (off + 4 <= self.pixels.len) {
                    self.pixels[off + 0] = color.r;
                    self.pixels[off + 1] = color.g;
                    self.pixels[off + 2] = color.b;
                    self.pixels[off + 3] = color.a;
                }
            }
        }
    }

    pub fn setPixel(self: *Canvas, x: i32, y: i32, color: Rgba8) void {
        if (x < 0 or y < 0) return;
        const ux: u32 = @intCast(x);
        const uy: u32 = @intCast(y);
        if (ux >= self.width or uy >= self.height) return;
        const off = @as(usize, uy) * @as(usize, self.stride) + @as(usize, ux) * 4;
        if (off + 4 > self.pixels.len) return;
        self.pixels[off + 0] = color.r;
        self.pixels[off + 1] = color.g;
        self.pixels[off + 2] = color.b;
        self.pixels[off + 3] = color.a;
    }

    pub fn getPixel(self: *const Canvas, x: i32, y: i32) ?Rgba8 {
        if (x < 0 or y < 0) return null;
        const ux: u32 = @intCast(x);
        const uy: u32 = @intCast(y);
        if (ux >= self.width or uy >= self.height) return null;
        const off = @as(usize, uy) * @as(usize, self.stride) + @as(usize, ux) * 4;
        if (off + 4 > self.pixels.len) return null;
        return .{
            .r = self.pixels[off + 0],
            .g = self.pixels[off + 1],
            .b = self.pixels[off + 2],
            .a = self.pixels[off + 3],
        };
    }

    pub fn blendPixel(self: *Canvas, x: i32, y: i32, src: Rgba8) void {
        if (src.a == 0) return;
        if (src.a == 255) {
            self.setPixel(x, y, src);
            return;
        }
        const dst = self.getPixel(x, y) orelse return;
        const sa: u32 = src.a;
        const inv_a: u32 = 255 - sa;
        const out = Rgba8{
            .r = @intCast((@as(u32, src.r) * sa + @as(u32, dst.r) * inv_a + 127) / 255),
            .g = @intCast((@as(u32, src.g) * sa + @as(u32, dst.g) * inv_a + 127) / 255),
            .b = @intCast((@as(u32, src.b) * sa + @as(u32, dst.b) * inv_a + 127) / 255),
            .a = @intCast(@min(@as(u32, 255), sa + (@as(u32, dst.a) * inv_a + 127) / 255)),
        };
        self.setPixel(x, y, out);
    }

    pub fn fillRect(self: *Canvas, x: i32, y: i32, w: i32, h: i32, color: Rgba8) void {
        if (w <= 0 or h <= 0) return;
        const x0 = @max(@as(i32, 0), x);
        const y0 = @max(@as(i32, 0), y);
        const x1 = @min(@as(i32, @intCast(self.width)), x + w);
        const y1 = @min(@as(i32, @intCast(self.height)), y + h);
        var py = y0;
        while (py < y1) : (py += 1) {
            var px = x0;
            while (px < x1) : (px += 1) {
                self.blendPixel(px, py, color);
            }
        }
    }

    pub fn drawRect(self: *Canvas, x: i32, y: i32, w: i32, h: i32, color: Rgba8) void {
        if (w <= 0 or h <= 0) return;
        self.drawLine(x, y, x + w - 1, y, color);
        self.drawLine(x, y + h - 1, x + w - 1, y + h - 1, color);
        self.drawLine(x, y, x, y + h - 1, color);
        self.drawLine(x + w - 1, y, x + w - 1, y + h - 1, color);
    }

    /// Integer Bresenham line rasterizer.
    pub fn drawLine(self: *Canvas, x0_in: i32, y0_in: i32, x1: i32, y1: i32, color: Rgba8) void {
        var x0 = x0_in;
        var y0 = y0_in;
        const dx: i32 = @intCast(@abs(x1 - x0));
        const dy: i32 = -@as(i32, @intCast(@abs(y1 - y0)));
        const sx: i32 = if (x0 < x1) 1 else -1;
        const sy: i32 = if (y0 < y1) 1 else -1;
        var err = dx + dy;
        while (true) {
            self.blendPixel(x0, y0, color);
            if (x0 == x1 and y0 == y1) break;
            const e2 = 2 * err;
            if (e2 >= dy) {
                err += dy;
                x0 += sx;
            }
            if (e2 <= dx) {
                err += dx;
                y0 += sy;
            }
        }
    }

    pub fn fillEllipse(self: *Canvas, x: f32, y: f32, w: f32, h: f32, color: Rgba8) void {
        if (w <= 0.0 or h <= 0.0) return;
        const rx = w * 0.5;
        const ry = h * 0.5;
        const cx = x + rx;
        const cy = y + ry;
        const inv_rx2 = 1.0 / (rx * rx);
        const inv_ry2 = 1.0 / (ry * ry);

        const x0: i32 = @max(@as(i32, 0), @as(i32, @intFromFloat(@floor(x))));
        const y0: i32 = @max(@as(i32, 0), @as(i32, @intFromFloat(@floor(y))));
        const x1: i32 = @min(@as(i32, @intCast(self.width)), @as(i32, @intFromFloat(@ceil(x + w))));
        const y1: i32 = @min(@as(i32, @intCast(self.height)), @as(i32, @intFromFloat(@ceil(y + h))));

        var py = y0;
        while (py < y1) : (py += 1) {
            const dy = (@as(f32, @floatFromInt(py)) + 0.5) - cy;
            const dy2 = dy * dy * inv_ry2;
            var px = x0;
            while (px < x1) : (px += 1) {
                const dx = (@as(f32, @floatFromInt(px)) + 0.5) - cx;
                if (dx * dx * inv_rx2 + dy2 <= 1.0) {
                    self.blendPixel(px, py, color);
                }
            }
        }
    }

    pub fn drawEllipse(self: *Canvas, x: f32, y: f32, w: f32, h: f32, color: Rgba8) void {
        if (w <= 0.0 or h <= 0.0) return;
        const rx = w * 0.5;
        const ry = h * 0.5;
        const cx = x + rx;
        const cy = y + ry;
        const steps: usize = @max(@as(usize, 24), @as(usize, @intFromFloat(@ceil((rx + ry) * 4.0))));
        const max_steps: usize = @min(steps, 1024);
        var i: usize = 0;
        while (i < max_steps) : (i += 1) {
            const theta = (@as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(max_steps))) * (2.0 * std.math.pi);
            const px: i32 = @intFromFloat(@round(cx + rx * @cos(theta)));
            const py: i32 = @intFromFloat(@round(cy + ry * @sin(theta)));
            self.blendPixel(px, py, color);
        }
    }

    pub fn blitFrom(self: *Canvas, src: *const Canvas, dx: i32, dy: i32, dw: i32, dh: i32) void {
        if (dw <= 0 or dh <= 0 or src.width == 0 or src.height == 0) return;
        var y: i32 = 0;
        while (y < dh) : (y += 1) {
            const sy: i32 = @intCast((@as(usize, @intCast(y)) * @as(usize, src.height)) / @as(usize, @intCast(dh)));
            var x: i32 = 0;
            while (x < dw) : (x += 1) {
                const sx: i32 = @intCast((@as(usize, @intCast(x)) * @as(usize, src.width)) / @as(usize, @intCast(dw)));
                if (src.getPixel(sx, sy)) |px| {
                    self.blendPixel(dx + x, dy + y, px);
                }
            }
        }
    }
};

// ============================================================================
// ICC v2/v4 Color Management Engine (sRGB <-> Linear <-> CIE XYZ D65 <-> Lab)
// ============================================================================

pub const ICC_MAGIC_ACSP: u32 = 0x61637370; // "acsp"

pub const Vec3F = struct {
    x: f32,
    y: f32,
    z: f32,
};

pub const CmykF = struct {
    c: f32,
    m: f32,
    y: f32,
    k: f32,
};

pub fn srgbToLinear(c_in: f32) f32 {
    const c = clampF32(c_in, 0.0, 1.0);
    if (c <= 0.04045) {
        return c / 12.92;
    }
    return std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
}

pub fn linearToSrgb(c_in: f32) f32 {
    const c = clampF32(c_in, 0.0, 1.0);
    if (c <= 0.0031308) {
        return c * 12.92;
    }
    return 1.055 * std.math.pow(f32, c, 1.0 / 2.4) - 0.055;
}

pub fn srgbToXyzD65(r: f32, g: f32, b: f32) Vec3F {
    const lr = srgbToLinear(r);
    const lg = srgbToLinear(g);
    const lb = srgbToLinear(b);
    return .{
        .x = 0.4124564 * lr + 0.3575761 * lg + 0.1804375 * lb,
        .y = 0.2126729 * lr + 0.7151522 * lg + 0.0721750 * lb,
        .z = 0.0193339 * lr + 0.1191920 * lg + 0.9503041 * lb,
    };
}

pub fn xyzD65ToSrgb(x: f32, y: f32, z: f32) Vec3F {
    const lr = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z;
    const lg = -0.9692660 * x + 1.8760108 * y + 0.0415560 * z;
    const lb = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z;
    return .{
        .x = linearToSrgb(lr),
        .y = linearToSrgb(lg),
        .z = linearToSrgb(lb),
    };
}

const D65_XN: f32 = 0.95047;
const D65_YN: f32 = 1.00000;
const D65_ZN: f32 = 1.08883;

fn labF(t: f32) f32 {
    const delta: f32 = 6.0 / 29.0;
    const delta3: f32 = delta * delta * delta;
    if (t > delta3) {
        return std.math.cbrt(t);
    }
    return t / (3.0 * delta * delta) + (4.0 / 29.0);
}

fn labFInv(t: f32) f32 {
    const delta: f32 = 6.0 / 29.0;
    if (t > delta) {
        return t * t * t;
    }
    return 3.0 * delta * delta * (t - 4.0 / 29.0);
}

pub fn xyzD65ToLab(x: f32, y: f32, z: f32) Vec3F {
    const fx = labF(x / D65_XN);
    const fy = labF(y / D65_YN);
    const fz = labF(z / D65_ZN);
    return .{
        .x = 116.0 * fy - 16.0, // L* [0..100]
        .y = 500.0 * (fx - fy), // a*
        .z = 200.0 * (fy - fz), // b*
    };
}

pub fn labToXyzD65(l_star: f32, a_star: f32, b_star: f32) Vec3F {
    const fy = (l_star + 16.0) / 116.0;
    const fx = fy + (a_star / 500.0);
    const fz = fy - (b_star / 200.0);
    return .{
        .x = D65_XN * labFInv(fx),
        .y = D65_YN * labFInv(fy),
        .z = D65_ZN * labFInv(fz),
    };
}

pub fn srgbToLab(r: f32, g: f32, b: f32) Vec3F {
    const xyz = srgbToXyzD65(r, g, b);
    return xyzD65ToLab(xyz.x, xyz.y, xyz.z);
}

pub fn labToSrgb(l_star: f32, a_star: f32, b_star: f32) Vec3F {
    const xyz = labToXyzD65(l_star, a_star, b_star);
    return xyzD65ToSrgb(xyz.x, xyz.y, xyz.z);
}

pub fn rgbToCmyk(r_in: f32, g_in: f32, b_in: f32) CmykF {
    const r = clampF32(r_in, 0.0, 1.0);
    const g = clampF32(g_in, 0.0, 1.0);
    const b = clampF32(b_in, 0.0, 1.0);
    const k = 1.0 - @max(r, @max(g, b));
    if (k >= 1.0 - 1e-6) return .{ .c = 0, .m = 0, .y = 0, .k = 1.0 };
    const inv = 1.0 / (1.0 - k);
    return .{
        .c = (1.0 - r - k) * inv,
        .m = (1.0 - g - k) * inv,
        .y = (1.0 - b - k) * inv,
        .k = k,
    };
}

pub fn cmykToRgb(c: f32, m: f32, y: f32, k: f32) Vec3F {
    const inv_k = 1.0 - clampF32(k, 0.0, 1.0);
    return .{
        .x = (1.0 - clampF32(c, 0.0, 1.0)) * inv_k,
        .y = (1.0 - clampF32(m, 0.0, 1.0)) * inv_k,
        .z = (1.0 - clampF32(y, 0.0, 1.0)) * inv_k,
    };
}

// --- ICC v2/v4 Profile Header & Tag Parser ---

pub const IccHeader = struct {
    profile_size: u32,
    preferred_cmm: u32,
    version: u32,
    device_class: u32,
    color_space: u32,
    pcs: u32,
    signature: u32,
    platform: u32,
    flags: u32,
    manufacturer: u32,
    model: u32,
    rendering_intent: u32,
    illuminant_x: i32,
    illuminant_y: i32,
    illuminant_z: i32,
    creator: u32,
};

pub const IccTagEntry = struct {
    sig: u32,
    offset: u32,
    size: u32,
};

pub fn parseIccHeader(data: []const u8) CodecError!IccHeader {
    if (data.len < 128) return error.TooSmall;
    const sig = readBeU32(data, 36);
    if (sig != ICC_MAGIC_ACSP) return error.InvalidSignature;
    const size = readBeU32(data, 0);
    if (size < 128) return error.InvalidHeader;
    return .{
        .profile_size = size,
        .preferred_cmm = readBeU32(data, 4),
        .version = readBeU32(data, 8),
        .device_class = readBeU32(data, 12),
        .color_space = readBeU32(data, 16),
        .pcs = readBeU32(data, 20),
        .signature = sig,
        .platform = readBeU32(data, 40),
        .flags = readBeU32(data, 44),
        .manufacturer = readBeU32(data, 48),
        .model = readBeU32(data, 52),
        .rendering_intent = readBeU32(data, 64),
        .illuminant_x = readBeI32(data, 68),
        .illuminant_y = readBeI32(data, 72),
        .illuminant_z = readBeI32(data, 76),
        .creator = readBeU32(data, 80),
    };
}

pub fn isValidIccProfile(data: []const u8) bool {
    const hdr = parseIccHeader(data) catch return false;
    return hdr.profile_size <= data.len;
}

pub fn getIccTagCount(data: []const u8) CodecError!u32 {
    _ = try parseIccHeader(data);
    if (data.len < 132) return 0;
    const count = readBeU32(data, 128);
    if (132 + @as(usize, count) * 12 > data.len) return error.CorruptData;
    return count;
}

pub fn getIccTagByIndex(data: []const u8, index: u32) CodecError!IccTagEntry {
    const count = try getIccTagCount(data);
    if (index >= count) return error.InvalidHeader;
    const off = 132 + @as(usize, index) * 12;
    return .{
        .sig = readBeU32(data, off),
        .offset = readBeU32(data, off + 4),
        .size = readBeU32(data, off + 8),
    };
}

pub fn findIccTag(data: []const u8, sig: u32) ?IccTagEntry {
    const count = getIccTagCount(data) catch return null;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const entry = getIccTagByIndex(data, i) catch return null;
        if (entry.sig == sig) return entry;
    }
    return null;
}

/// Builds a minimal valid ICC v2.1 sRGB profile (with "acsp" signature and standard wtpt/rXYZ/gXYZ/bXYZ/desc tags).
pub fn buildMinimalSrgbIccProfile(dst: []u8) usize {
    const total_size: usize = 320;
    if (dst.len < total_size) return 0;
    @memset(dst[0..total_size], 0);

    // Header (128 bytes)
    writeBeU32(dst, 0, total_size);
    @memcpy(dst[4..8], "VDKA"); // preferred CMM
    writeBeU32(dst, 8, 0x02100000); // ICC v2.1.0
    @memcpy(dst[12..16], "mntr"); // Display device
    @memcpy(dst[16..20], "RGB "); // Color space
    @memcpy(dst[20..24], "XYZ "); // PCS
    @memcpy(dst[36..40], "acsp"); // Mandatory ICC signature at offset 36
    @memcpy(dst[40..44], "MSFT"); // Primary platform
    writeBeU32(dst, 64, 0); // Perceptual intent
    // PCS D50 illuminant (s15Fixed16Number: 0.9642, 1.0, 0.8249)
    writeBeU32(dst, 68, 0x0000F6D6);
    writeBeU32(dst, 72, 0x00010000);
    writeBeU32(dst, 76, 0x0000D32D);
    @memcpy(dst[80..84], "VDKA");

    // Tag table: 5 tags (128 + 4 + 5*12 = 192)
    writeBeU32(dst, 128, 5);
    const TagSpec = struct { tag: *const [4]u8, off: u32, sz: u32 };
    const tags = [_]TagSpec{
        .{ .tag = "desc", .off = 192, .sz = 48 },
        .{ .tag = "wtpt", .off = 240, .sz = 20 },
        .{ .tag = "rXYZ", .off = 260, .sz = 20 },
        .{ .tag = "gXYZ", .off = 280, .sz = 20 },
        .{ .tag = "bXYZ", .off = 300, .sz = 20 },
    };
    for (tags, 0..) |t, i| {
        const p = 132 + i * 12;
        @memcpy(dst[p .. p + 4], t.tag);
        writeBeU32(dst, p + 4, t.off);
        writeBeU32(dst, p + 8, t.sz);
    }

    // desc tag payload ("sRGB IEC61966-2.1")
    @memcpy(dst[192..196], "desc");
    const label = "sRGB IEC61966-2.1";
    writeBeU32(dst, 200, @intCast(label.len + 1));
    @memcpy(dst[204 .. 204 + label.len], label);

    // XYZ tags (D65 white point & D50-adapted sRGB primaries)
    const xyz_vals = [_]struct { off: usize, x: u32, y: u32, z: u32 }{
        .{ .off = 240, .x = 0x0000F351, .y = 0x00010000, .z = 0x000116CC }, // wtpt D65
        .{ .off = 260, .x = 0x00006FA2, .y = 0x000038F5, .z = 0x00000390 }, // rXYZ
        .{ .off = 280, .x = 0x00006299, .y = 0x0000B785, .z = 0x000018DA }, // gXYZ
        .{ .off = 300, .x = 0x000024A0, .y = 0x00000F84, .z = 0x0000B6CF }, // bXYZ
    };
    for (xyz_vals) |v| {
        @memcpy(dst[v.off .. v.off + 4], "XYZ ");
        writeBeU32(dst, v.off + 8, v.x);
        writeBeU32(dst, v.off + 12, v.y);
        writeBeU32(dst, v.off + 16, v.z);
    }

    return total_size;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "imaging_core Matrix3x2F affine transforms and inverse" {
    const t = Matrix3x2F.translation(10.0, 20.0);
    const s = Matrix3x2F.scale(2.0, 3.0, 0.0, 0.0);
    const r = Matrix3x2F.rotation(90.0, 0.0, 0.0);
    const m = Matrix3x2F.multiply(s, Matrix3x2F.multiply(r, t));
    try std.testing.expect(m.isInvertible());
    try std.testing.expectApproxEqAbs(@as(f32, 6.0), m.determinant(), 1e-4);

    const p = Point2F{ .x = 3.0, .y = 4.0 };
    const tp = m.transformPoint(p);
    const inv = m.invert().?;
    const roundtrip = inv.transformPoint(tp);
    try std.testing.expectApproxEqAbs(p.x, roundtrip.x, 1e-4);
    try std.testing.expectApproxEqAbs(p.y, roundtrip.y, 1e-4);

    try std.testing.expectApproxEqAbs(@as(f32, 3.0), s.computeMaximumScaleFactor(), 1e-4);
}

test "imaging_core BMP and PNG encode/decode roundtrip + TGA/ICO/DDS inspectors" {
    // 2x2 RGBA test pattern
    const rgba = [_]u8{
        255, 0,   0,   255, 0,   255, 0,   200,
        0,   0,   255, 128, 255, 255, 255, 255,
    };

    // BMP 32-bit roundtrip
    var bmp_buf: [256]u8 = undefined;
    const bmp_len = try encodeBmpFromRgba(2, 2, &rgba, 32, &bmp_buf);
    try std.testing.expectEqual(ContainerFormat.bmp, detectImageFormat(bmp_buf[0..bmp_len]));
    var decoded_bmp: [16]u8 = undefined;
    const bmp_dims = try decodeBmpToRgba(bmp_buf[0..bmp_len], &decoded_bmp);
    try std.testing.expectEqual(@as(u32, 2), bmp_dims.width);
    try std.testing.expectEqual(@as(u32, 2), bmp_dims.height);
    try std.testing.expectEqualSlices(u8, &rgba, &decoded_bmp);

    // PNG stored-deflate roundtrip with IEEE CRC-32 + Adler-32 validation
    var png_buf: [256]u8 = undefined;
    const png_len = try encodePngFromRgba(2, 2, &rgba, &png_buf);
    try std.testing.expectEqual(ContainerFormat.png, detectImageFormat(png_buf[0..png_len]));
    const png_info = try inspectPng(png_buf[0..png_len]);
    try std.testing.expectEqual(@as(u32, 2), png_info.width);
    try std.testing.expectEqual(@as(u32, 2), png_info.height);
    try std.testing.expectEqual(@as(u8, 6), png_info.color_type);

    var decoded_png: [16]u8 = undefined;
    var scratch: [256]u8 = undefined;
    const png_dims = try decodeStoredPngToRgba(png_buf[0..png_len], &decoded_png, &scratch);
    try std.testing.expectEqual(@as(u32, 2), png_dims.width);
    try std.testing.expectEqualSlices(u8, &rgba, &decoded_png);

    // TGA, ICO, DDS header inspectors
    var tga = std.mem.zeroes([18]u8);
    tga[2] = 2;
    writeLeU16(&tga, 12, 64);
    writeLeU16(&tga, 14, 32);
    tga[16] = 32;
    const ti = try inspectTga(&tga);
    try std.testing.expectEqual(@as(u16, 64), ti.width);

    var ico = std.mem.zeroes([22]u8);
    writeLeU16(&ico, 2, 1);
    writeLeU16(&ico, 4, 1);
    ico[6] = 32;
    ico[7] = 32;
    writeLeU16(&ico, 12, 32);
    const ii = try inspectIco(&ico);
    try std.testing.expectEqual(@as(u32, 32), ii.first_width);

    var dds = std.mem.zeroes([128]u8);
    @memcpy(dds[0..4], "DDS ");
    writeLeU32(&dds, 4, 124);
    writeLeU32(&dds, 12, 128);
    writeLeU32(&dds, 16, 256);
    writeLeU32(&dds, 76, 32);
    @memcpy(dds[84..88], "DXT5");
    const di = try inspectDds(&dds);
    try std.testing.expectEqual(@as(u32, 256), di.width);
    try std.testing.expectEqualStrings("DXT5", &di.fourcc);
}

test "imaging_core pixel conversion, canvas rasterizer, sfnt parser, and ICC color engine" {
    // Pixel conversion + premultiply/unpremultiply
    const src_bgra = [_]u8{ 0, 128, 255, 128 }; // B=0, G=128, R=255, A=128
    var dst_prgba: [4]u8 = undefined;
    try std.testing.expect(convertScanline(.bgra32, &src_bgra, .prgba32, &dst_prgba, 1));
    try std.testing.expectEqual(@as(u8, 128), dst_prgba[0]); // R premultiplied
    try std.testing.expectEqual(@as(u8, 64), dst_prgba[1]); // G premultiplied
    var dst_gray: [1]u8 = undefined;
    try std.testing.expect(convertScanline(.prgba32, &dst_prgba, .gray8, &dst_gray, 1));
    try std.testing.expect(dst_gray[0] > 100);

    // Software 2D canvas
    var buf = std.mem.zeroes([16 * 16 * 4]u8);
    var canvas = Canvas{ .width = 16, .height = 16, .stride = 64, .pixels = &buf };
    canvas.clear(.{ .r = 10, .g = 20, .b = 30, .a = 255 });
    canvas.fillRect(2, 2, 4, 4, .{ .r = 200, .g = 100, .b = 50, .a = 255 });
    canvas.drawLine(0, 0, 15, 15, .{ .r = 255, .g = 255, .b = 0, .a = 255 });
    canvas.fillEllipse(8.0, 8.0, 6.0, 6.0, .{ .r = 0, .g = 255, .b = 128, .a = 255 });
    try std.testing.expectEqual(@as(u8, 255), canvas.getPixel(0, 0).?.r);
    try std.testing.expectEqual(@as(u8, 200), canvas.getPixel(3, 2).?.r);
    try std.testing.expectEqual(@as(u8, 255), canvas.getPixel(11, 11).?.g);

    // Deterministic text layout wrapping
    const sample = [_]u16{ 'H', 'e', 'l', 'l', 'o', ' ', 'W', 'o', 'r', 'l', 'd', ' ', 'V', 'o', 'd', 'k', 'a' };
    const layout = layoutTextUtf16(&sample, 16.0, 60.0, false, true);
    try std.testing.expect(layout.line_count >= 2);
    try std.testing.expect(layout.height > 20.0);

    // Minimal sfnt TrueType parser test (in-memory synthetic sfnt with head, hhea, maxp, hmtx, cmap)
    var sfnt = std.mem.zeroes([256]u8);
    writeBeU32(&sfnt, 0, 0x00010000);
    sfnt[5] = 4; // 4 tables: head, hhea, maxp, hmtx
    // Table directory at offset 12 (4 * 16 = 64 bytes -> ends at 76)
    @memcpy(sfnt[12..16], "head");
    writeBeU32(&sfnt, 20, 80);
    writeBeU32(&sfnt, 24, 54);
    @memcpy(sfnt[28..32], "hhea");
    writeBeU32(&sfnt, 36, 136);
    writeBeU32(&sfnt, 40, 36);
    @memcpy(sfnt[44..48], "maxp");
    writeBeU32(&sfnt, 52, 176);
    writeBeU32(&sfnt, 56, 6);
    @memcpy(sfnt[60..64], "hmtx");
    writeBeU32(&sfnt, 68, 184);
    writeBeU32(&sfnt, 72, 8);
    // head: unitsPerEm = 2048 at offset 80+18
    sfnt[80 + 18] = 0x08;
    sfnt[80 + 19] = 0x00;
    // hhea: ascent=1800, descent=-400, numberOfHMetrics=2
    sfnt[136 + 4] = 0x07;
    sfnt[136 + 5] = 0x08;
    sfnt[136 + 34] = 0x00;
    sfnt[136 + 35] = 0x02;
    // maxp: numGlyphs=2
    sfnt[176 + 4] = 0x00;
    sfnt[176 + 5] = 0x02;
    // hmtx: glyph 1 advance = 1024
    sfnt[184 + 4] = 0x04;
    sfnt[184 + 5] = 0x00;

    const fi = try sfntParseFontInfo(&sfnt);
    try std.testing.expectEqual(@as(u16, 2048), fi.head.units_per_em);
    try std.testing.expectEqual(@as(u16, 1024), sfntGetGlyphMetric(&sfnt, fi, 1).advance_width);

    // ICC v2 profile + sRGB <-> XYZ <-> Lab roundtrip
    var icc: [320]u8 = undefined;
    const icc_len = buildMinimalSrgbIccProfile(&icc);
    try std.testing.expectEqual(@as(usize, 320), icc_len);
    try std.testing.expect(isValidIccProfile(icc[0..icc_len]));
    try std.testing.expectEqual(@as(u32, 5), try getIccTagCount(icc[0..icc_len]));

    const lab = srgbToLab(0.25, 0.5, 0.75);
    const back = labToSrgb(lab.x, lab.y, lab.z);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), back.x, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), back.y, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), back.z, 1e-3);
}
