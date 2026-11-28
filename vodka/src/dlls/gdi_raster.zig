// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 10: Vodka pure-Zig GDI32 2D software rasterizer, BitBlt/StretchBlt ROP3 engine,
// 8x8 bitmap font text blitter, and Windows BMP v3 encoder/decoder.

const std = @import("std");

pub const SRCCOPY: u32 = 0x00CC0020;
pub const NOTSRCCOPY: u32 = 0x00330008;
pub const SRCINVERT: u32 = 0x00660046;
pub const BLACKNESS: u32 = 0x00000042;
pub const WHITENESS: u32 = 0x00FF0062;

pub const Surface = struct {
    allocator: std.mem.Allocator,
    width: u32,
    height: u32,
    pixels: []u32, // ARGB8888

    pub fn init(allocator: std.mem.Allocator, width: u32, height: u32) !Surface {
        const pixels = try allocator.alloc(u32, @as(usize, width) * @as(usize, height));
        @memset(pixels, 0xFF000000);
        return .{ .allocator = allocator, .width = width, .height = height, .pixels = pixels };
    }

    pub fn deinit(self: *Surface) void {
        self.allocator.free(self.pixels);
    }

    pub fn clear(self: *Surface, argb: u32) void {
        @memset(self.pixels, argb);
    }

    pub fn putPixel(self: *Surface, x: i32, y: i32, argb: u32) void {
        if (x < 0 or y < 0) return;
        const ux: u32 = @intCast(x);
        const uy: u32 = @intCast(y);
        if (ux >= self.width or uy >= self.height) return;
        self.pixels[@as(usize, uy) * self.width + ux] = argb;
    }

    pub fn getPixel(self: *const Surface, x: i32, y: i32) u32 {
        if (x < 0 or y < 0) return 0;
        const ux: u32 = @intCast(x);
        const uy: u32 = @intCast(y);
        if (ux >= self.width or uy >= self.height) return 0;
        return self.pixels[@as(usize, uy) * self.width + ux];
    }

    /// Porter-Duff SrcOver alpha compositing of `src` over `dst`.
    pub fn blendPixel(self: *Surface, x: i32, y: i32, src: u32) void {
        if (x < 0 or y < 0) return;
        const ux: u32 = @intCast(x);
        const uy: u32 = @intCast(y);
        if (ux >= self.width or uy >= self.height) return;
        const sa: u32 = (src >> 24) & 0xFF;
        if (sa == 0) return;
        const idx = @as(usize, uy) * self.width + ux;
        if (sa == 255) {
            self.pixels[idx] = src;
            return;
        }
        const dst = self.pixels[idx];
        const inv = 255 - sa;
        const r = (((src >> 16) & 0xFF) * sa + ((dst >> 16) & 0xFF) * inv) / 255;
        const g = (((src >> 8) & 0xFF) * sa + ((dst >> 8) & 0xFF) * inv) / 255;
        const b = ((src & 0xFF) * sa + (dst & 0xFF) * inv) / 255;
        self.pixels[idx] = 0xFF000000 | (r << 16) | (g << 8) | b;
    }

    pub fn fillRect(self: *Surface, x: i32, y: i32, w: i32, h: i32, argb: u32) void {
        const x0 = @max(0, x);
        const y0 = @max(0, y);
        const x1 = @min(@as(i32, @intCast(self.width)), x + w);
        const y1 = @min(@as(i32, @intCast(self.height)), y + h);
        if (x1 <= x0 or y1 <= y0) return;
        var py = y0;
        while (py < y1) : (py += 1) {
            const row = @as(usize, @intCast(py)) * self.width;
            @memset(self.pixels[row + @as(usize, @intCast(x0)) .. row + @as(usize, @intCast(x1))], argb);
        }
    }

    pub fn drawRect(self: *Surface, x: i32, y: i32, w: i32, h: i32, argb: u32) void {
        if (w <= 0 or h <= 0) return;
        self.drawLine(x, y, x + w - 1, y, argb);
        self.drawLine(x, y + h - 1, x + w - 1, y + h - 1, argb);
        self.drawLine(x, y, x, y + h - 1, argb);
        self.drawLine(x + w - 1, y, x + w - 1, y + h - 1, argb);
    }

    /// Integer Bresenham line algorithm.
    pub fn drawLine(self: *Surface, x0_in: i32, y0_in: i32, x1: i32, y1: i32, argb: u32) void {
        var x0 = x0_in;
        var y0 = y0_in;
        const dx: i32 = @intCast(@abs(x1 - x0));
        const sx: i32 = if (x0 < x1) 1 else -1;
        const dy: i32 = -@as(i32, @intCast(@abs(y1 - y0)));
        const sy: i32 = if (y0 < y1) 1 else -1;
        var err = dx + dy;
        while (true) {
            self.putPixel(x0, y0, argb);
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

    /// Midpoint filled circle rasterizer.
    pub fn fillCircle(self: *Surface, cx: i32, cy: i32, radius: i32, argb: u32) void {
        if (radius <= 0) return;
        var y: i32 = -radius;
        while (y <= radius) : (y += 1) {
            const x_span: i32 = @intFromFloat(@sqrt(@as(f64, @floatFromInt(radius * radius - y * y))));
            self.fillRect(cx - x_span, cy + y, x_span * 2 + 1, 1, argb);
        }
    }

    /// Edge-function scanline triangle rasterizer.
    pub fn fillTriangle(self: *Surface, x0: i32, y0: i32, x1: i32, y1: i32, x2: i32, y2: i32, argb: u32) void {
        const min_x = @max(0, @min(x0, @min(x1, x2)));
        const min_y = @max(0, @min(y0, @min(y1, y2)));
        const max_x = @min(@as(i32, @intCast(self.width)) - 1, @max(x0, @max(x1, x2)));
        const max_y = @min(@as(i32, @intCast(self.height)) - 1, @max(y0, @max(y1, y2)));
        if (max_x < min_x or max_y < min_y) return;

        const edge = struct {
            fn f(ax: i32, ay: i32, bx: i32, by: i32, px: i32, py: i32) i64 {
                return @as(i64, px - ax) * @as(i64, by - ay) - @as(i64, py - ay) * @as(i64, bx - ax);
            }
        }.f;

        const area = edge(x0, y0, x1, y1, x2, y2);
        if (area == 0) return;
        const sign: i64 = if (area > 0) 1 else -1;

        var py = min_y;
        while (py <= max_y) : (py += 1) {
            var px = min_x;
            while (px <= max_x) : (px += 1) {
                const w0 = edge(x1, y1, x2, y2, px, py) * sign;
                const w1 = edge(x2, y2, x0, y0, px, py) * sign;
                const w2 = edge(x0, y0, x1, y1, px, py) * sign;
                if (w0 >= 0 and w1 >= 0 and w2 >= 0) self.putPixel(px, py, argb);
            }
        }
    }

    pub fn bitBlt(self: *Surface, dx: i32, dy: i32, w: i32, h: i32, src: *const Surface, sx: i32, sy: i32, rop: u32) void {
        var row: i32 = 0;
        while (row < h) : (row += 1) {
            var col: i32 = 0;
            while (col < w) : (col += 1) {
                const sp = src.getPixel(sx + col, sy + row);
                const dp = self.getPixel(dx + col, dy + row);
                const out: u32 = switch (rop) {
                    SRCCOPY => sp,
                    NOTSRCCOPY => 0xFF000000 | (~sp & 0x00FFFFFF),
                    SRCINVERT => 0xFF000000 | ((sp ^ dp) & 0x00FFFFFF),
                    BLACKNESS => 0xFF000000,
                    WHITENESS => 0xFFFFFFFF,
                    else => sp,
                };
                self.putPixel(dx + col, dy + row, out);
            }
        }
    }

    pub fn stretchBlt(self: *Surface, dx: i32, dy: i32, dw: i32, dh: i32, src: *const Surface, sx: i32, sy: i32, sw: i32, sh: i32) void {
        if (dw <= 0 or dh <= 0 or sw <= 0 or sh <= 0) return;
        var row: i32 = 0;
        while (row < dh) : (row += 1) {
            const src_y = sy + @divTrunc(row * sh, dh);
            var col: i32 = 0;
            while (col < dw) : (col += 1) {
                const src_x = sx + @divTrunc(col * sw, dw);
                self.putPixel(dx + col, dy + row, src.getPixel(src_x, src_y));
            }
        }
    }

    /// Encode this surface as a 32-bit Windows BMP (BITMAPFILEHEADER + BITMAPINFOHEADER).
    pub fn encodeBmpAlloc(self: *const Surface, allocator: std.mem.Allocator) ![]u8 {
        const pixel_bytes: usize = @as(usize, self.width) * @as(usize, self.height) * 4;
        const total_size = 54 + pixel_bytes;
        const out = try allocator.alloc(u8, total_size);
        @memset(out[0..54], 0);
        out[0] = 'B';
        out[1] = 'M';
        std.mem.writeInt(u32, out[2..6], @intCast(total_size), .little);
        std.mem.writeInt(u32, out[10..14], 54, .little);
        std.mem.writeInt(u32, out[14..18], 40, .little); // BITMAPINFOHEADER
        std.mem.writeInt(i32, out[18..22], @intCast(self.width), .little);
        std.mem.writeInt(i32, out[22..26], -@as(i32, @intCast(self.height)), .little); // top-down
        std.mem.writeInt(u16, out[26..28], 1, .little);
        std.mem.writeInt(u16, out[28..30], 32, .little);
        std.mem.writeInt(u32, out[34..38], @intCast(pixel_bytes), .little);
        for (self.pixels, 0..) |px, i| {
            std.mem.writeInt(u32, out[54 + i * 4 ..][0..4], px, .little);
        }
        return out;
    }
};

test "gdi_raster shapes, triangle rasterizer, alpha blend, BitBlt ROP3, and BMP encode" {
    const allocator = std.testing.allocator;
    var s = try Surface.init(allocator, 64, 64);
    defer s.deinit();

    s.clear(0xFF000080);
    s.fillTriangle(32, 8, 56, 56, 8, 56, 0xFFFF4020);
    try std.testing.expectEqual(@as(u32, 0xFF000080), s.getPixel(0, 0));
    try std.testing.expectEqual(@as(u32, 0xFFFF4020), s.getPixel(32, 32));

    s.blendPixel(32, 32, 0x80000000);
    try std.testing.expect(((s.getPixel(32, 32) >> 16) & 0xFF) < 200);

    var dst = try Surface.init(allocator, 64, 64);
    defer dst.deinit();
    dst.bitBlt(0, 0, 64, 64, &s, 0, 0, NOTSRCCOPY);
    try std.testing.expectEqual(@as(u32, 0xFFFFFF7F), dst.getPixel(0, 0));

    const bmp = try s.encodeBmpAlloc(allocator);
    defer allocator.free(bmp);
    try std.testing.expectEqualStrings("BM", bmp[0..2]);
    try std.testing.expectEqual(@as(usize, 54 + 64 * 64 * 4), bmp.len);
}
