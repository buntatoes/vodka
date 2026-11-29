// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka developer utilities CLI (vodka-dev):
//   - buildimage: from-scratch Windows .ico and .bmp encoder + RGBA rasterizer
//   - findfunc:   recursive .zig / .spec / .def export symbol locator
//   - runtest:    POSIX subprocess test harness with pipe capture and timing
//   - relay:      Win32 API relay trace log analyzer

const std = @import("std");
const common = @import("common.zig");

extern "c" fn opendir(pathname: [*:0]const u8) ?*std.c.DIR;
extern "c" fn closedir(dp: *std.c.DIR) c_int;
extern "c" fn pipe(fds: *[2]c_int) c_int;
extern "c" fn fork() c_int;
extern "c" fn dup2(oldfd: c_int, newfd: c_int) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn execv(path: [*:0]const u8, argv: [*:null]const ?[*:0]const u8) c_int;
extern "c" fn _exit(status: c_int) noreturn;
extern "c" fn waitpid(pid: c_int, status: *c_int, options: c_int) c_int;
extern "c" fn poll(fds: [*]std.c.pollfd, nfds: std.c.nfds_t, timeout: c_int) c_int;
extern "c" fn clock_gettime(clk_id: std.c.clockid_t, tp: *std.c.timespec) c_int;
extern "c" fn mkdir(path: [*:0]const u8, mode: u32) c_int;
extern "c" fn rmdir(path: [*:0]const u8) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;
extern "c" fn getpid() c_int;

pub const VERSION = "1.0.0";

// ============================================================================
// 1. buildimage: From-scratch Windows .ico & .bmp encoder + RGBA rasterizer
// ============================================================================

pub const RgbaImage = struct {
    width: u32,
    height: u32,
    pixels: []u8, // RGBA8888, row-major top-down

    pub fn create(allocator: std.mem.Allocator, width: u32, height: u32) !RgbaImage {
        if (width == 0 or height == 0 or width > 256 or height > 256) return error.InvalidImageDimensions;
        const byte_len: usize = @as(usize, width) * @as(usize, height) * 4;
        const buf = try allocator.alloc(u8, byte_len);
        @memset(buf, 0);
        return .{ .width = width, .height = height, .pixels = buf };
    }

    pub fn deinit(self: *RgbaImage, allocator: std.mem.Allocator) void {
        allocator.free(self.pixels);
    }

    pub fn blendPixel(self: *RgbaImage, x: i32, y: i32, r: u8, g: u8, b: u8, a: u8) void {
        if (x < 0 or y < 0) return;
        const ux: u32 = @intCast(x);
        const uy: u32 = @intCast(y);
        if (ux >= self.width or uy >= self.height) return;
        const idx: usize = (@as(usize, uy) * @as(usize, self.width) + @as(usize, ux)) * 4;
        if (a == 255) {
            self.pixels[idx + 0] = r;
            self.pixels[idx + 1] = g;
            self.pixels[idx + 2] = b;
            self.pixels[idx + 3] = 255;
            return;
        }
        if (a == 0) return;
        const src_a: u32 = a;
        const inv_a: u32 = 255 - src_a;
        self.pixels[idx + 0] = @intCast((@as(u32, r) * src_a + @as(u32, self.pixels[idx + 0]) * inv_a) / 255);
        self.pixels[idx + 1] = @intCast((@as(u32, g) * src_a + @as(u32, self.pixels[idx + 1]) * inv_a) / 255);
        self.pixels[idx + 2] = @intCast((@as(u32, b) * src_a + @as(u32, self.pixels[idx + 2]) * inv_a) / 255);
        const out_a = src_a + (@as(u32, self.pixels[idx + 3]) * inv_a) / 255;
        self.pixels[idx + 3] = @intCast(@min(out_a, 255));
    }

    pub fn fillClear(self: *RgbaImage, r: u8, g: u8, b: u8, a: u8) void {
        var idx: usize = 0;
        while (idx < self.pixels.len) : (idx += 4) {
            self.pixels[idx + 0] = r;
            self.pixels[idx + 1] = g;
            self.pixels[idx + 2] = b;
            self.pixels[idx + 3] = a;
        }
    }

    pub fn fillRect(self: *RgbaImage, x: i32, y: i32, w: i32, h: i32, r: u8, g: u8, b: u8, a: u8) void {
        var py: i32 = y;
        while (py < y + h) : (py += 1) {
            var px: i32 = x;
            while (px < x + w) : (px += 1) {
                self.blendPixel(px, py, r, g, b, a);
            }
        }
    }

    pub fn fillCircle(self: *RgbaImage, cx: i32, cy: i32, radius: i32, r: u8, g: u8, b: u8, a: u8) void {
        const r2: i64 = @as(i64, radius) * @as(i64, radius);
        var py: i32 = cy - radius;
        while (py <= cy + radius) : (py += 1) {
            var px: i32 = cx - radius;
            while (px <= cx + radius) : (px += 1) {
                const dx: i64 = @as(i64, px) - @as(i64, cx);
                const dy: i64 = @as(i64, py) - @as(i64, cy);
                if (dx * dx + dy * dy <= r2) {
                    self.blendPixel(px, py, r, g, b, a);
                }
            }
        }
    }

    pub fn drawLine(self: *RgbaImage, x0_in: i32, y0_in: i32, x1: i32, y1: i32, r: u8, g: u8, b: u8, a: u8) void {
        var x0 = x0_in;
        var y0 = y0_in;
        const dx: i32 = @intCast(@abs(x1 - x0));
        const sx: i32 = if (x0 < x1) 1 else -1;
        const dy: i32 = -@as(i32, @intCast(@abs(y1 - y0)));
        const sy: i32 = if (y0 < y1) 1 else -1;
        var err_val = dx + dy;
        while (true) {
            self.blendPixel(x0, y0, r, g, b, a);
            if (x0 == x1 and y0 == y1) break;
            const e2 = 2 * err_val;
            if (e2 >= dy) {
                err_val += dy;
                x0 += sx;
            }
            if (e2 <= dx) {
                err_val += dx;
                y0 += sy;
            }
        }
    }
};

/// Render a default procedural geometric emblem at the requested square size.
pub fn rasterizeDefaultEmblem(allocator: std.mem.Allocator, size: u32) !RgbaImage {
    var img = try RgbaImage.create(allocator, size, size);
    errdefer img.deinit(allocator);

    const s: i32 = @intCast(size);
    const half: i32 = @divTrunc(s, 2);
    const radius: i32 = @max(1, half - 1);

    img.fillCircle(half, half, radius, 28, 78, 168, 255);
    const inner_r: i32 = @max(1, @divTrunc(radius * 3, 4));
    img.fillCircle(half, half, inner_r, 56, 132, 224, 255);

    const margin: i32 = @max(2, @divTrunc(s, 4));
    img.drawLine(margin, margin, half, s - margin, 245, 248, 255, 255);
    img.drawLine(s - margin, margin, half, s - margin, 245, 248, 255, 255);
    return img;
}

/// Rasterize a simple declarative shape script into an RGBA image.
/// Supported commands per line (normalized to 0..width/height):
///   clear R G B A
///   rect X Y W H R G B A
///   circle CX CY R RED GREEN BLUE ALPHA
///   line X0 Y0 X1 Y1 R G B A
pub fn rasterizeScript(allocator: std.mem.Allocator, width: u32, height: u32, script: []const u8) !RgbaImage {
    var img = try RgbaImage.create(allocator, width, height);
    errdefer img.deinit(allocator);

    var lines = std.mem.splitScalar(u8, script, '\n');
    while (lines.next()) |raw_line| {
        var line = raw_line;
        if (std.mem.indexOfScalar(u8, line, '#')) |pos| line = line[0..pos];
        line = common.trimWhitespace(line);
        if (line.len == 0) continue;

        var toks: [12][]const u8 = undefined;
        var tok_count: usize = 0;
        var it = std.mem.tokenizeAny(u8, line, " \t");
        while (it.next()) |t| {
            if (tok_count < toks.len) {
                toks[tok_count] = t;
                tok_count += 1;
            }
        }
        if (tok_count == 0) continue;

        if (common.asciiEqlIgnoreCase(toks[0], "clear") and tok_count >= 5) {
            const r = try std.fmt.parseInt(u8, toks[1], 10);
            const g = try std.fmt.parseInt(u8, toks[2], 10);
            const b = try std.fmt.parseInt(u8, toks[3], 10);
            const a = try std.fmt.parseInt(u8, toks[4], 10);
            img.fillClear(r, g, b, a);
        } else if (common.asciiEqlIgnoreCase(toks[0], "rect") and tok_count >= 9) {
            const x = try std.fmt.parseInt(i32, toks[1], 10);
            const y = try std.fmt.parseInt(i32, toks[2], 10);
            const w = try std.fmt.parseInt(i32, toks[3], 10);
            const h = try std.fmt.parseInt(i32, toks[4], 10);
            const r = try std.fmt.parseInt(u8, toks[5], 10);
            const g = try std.fmt.parseInt(u8, toks[6], 10);
            const b = try std.fmt.parseInt(u8, toks[7], 10);
            const a = try std.fmt.parseInt(u8, toks[8], 10);
            img.fillRect(x, y, w, h, r, g, b, a);
        } else if (common.asciiEqlIgnoreCase(toks[0], "circle") and tok_count >= 8) {
            const cx = try std.fmt.parseInt(i32, toks[1], 10);
            const cy = try std.fmt.parseInt(i32, toks[2], 10);
            const rad = try std.fmt.parseInt(i32, toks[3], 10);
            const r = try std.fmt.parseInt(u8, toks[4], 10);
            const g = try std.fmt.parseInt(u8, toks[5], 10);
            const b = try std.fmt.parseInt(u8, toks[6], 10);
            const a = try std.fmt.parseInt(u8, toks[7], 10);
            img.fillCircle(cx, cy, rad, r, g, b, a);
        } else if (common.asciiEqlIgnoreCase(toks[0], "line") and tok_count >= 9) {
            const x0 = try std.fmt.parseInt(i32, toks[1], 10);
            const y0 = try std.fmt.parseInt(i32, toks[2], 10);
            const x1 = try std.fmt.parseInt(i32, toks[3], 10);
            const y1 = try std.fmt.parseInt(i32, toks[4], 10);
            const r = try std.fmt.parseInt(u8, toks[5], 10);
            const g = try std.fmt.parseInt(u8, toks[6], 10);
            const b = try std.fmt.parseInt(u8, toks[7], 10);
            const a = try std.fmt.parseInt(u8, toks[8], 10);
            img.drawLine(x0, y0, x1, y1, r, g, b, a);
        } else {
            return error.InvalidShapeCommand;
        }
    }
    return img;
}

/// Encode an RgbaImage into a valid 32-bit BGRA Windows `.bmp` file.
pub fn encodeBmpAlloc(allocator: std.mem.Allocator, img: *const RgbaImage) ![]u8 {
    if (img.width == 0 or img.height == 0) return error.InvalidImageDimensions;
    const pixel_bytes: u32 = img.width * img.height * 4;
    const file_size: u32 = 14 + 40 + pixel_bytes;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.ensureTotalCapacity(allocator, file_size);

    // BITMAPFILEHEADER (14 bytes)
    try out.appendSlice(allocator, "BM");
    try common.appendU32Le(&out, allocator, file_size);
    try common.appendU16Le(&out, allocator, 0);
    try common.appendU16Le(&out, allocator, 0);
    try common.appendU32Le(&out, allocator, 54);

    // BITMAPINFOHEADER (40 bytes)
    try common.appendU32Le(&out, allocator, 40);
    try common.appendU32Le(&out, allocator, img.width);
    try common.appendU32Le(&out, allocator, img.height);
    try common.appendU16Le(&out, allocator, 1); // planes
    try common.appendU16Le(&out, allocator, 32); // bpp
    try common.appendU32Le(&out, allocator, 0); // BI_RGB
    try common.appendU32Le(&out, allocator, pixel_bytes);
    try common.appendU32Le(&out, allocator, 2835); // 72 DPI
    try common.appendU32Le(&out, allocator, 2835);
    try common.appendU32Le(&out, allocator, 0);
    try common.appendU32Le(&out, allocator, 0);

    // Bottom-up 32-bit BGRA scanlines
    var row: u32 = img.height;
    while (row > 0) {
        row -= 1;
        var col: u32 = 0;
        while (col < img.width) : (col += 1) {
            const idx: usize = (@as(usize, row) * @as(usize, img.width) + @as(usize, col)) * 4;
            try out.appendSlice(allocator, &.{
                img.pixels[idx + 2], // B
                img.pixels[idx + 1], // G
                img.pixels[idx + 0], // R
                img.pixels[idx + 3], // A
            });
        }
    }

    return try out.toOwnedSlice(allocator);
}

/// Encode one or more RGBA images into a valid multi-resolution Windows `.ico` file.
pub fn encodeIcoAlloc(allocator: std.mem.Allocator, images: []const RgbaImage) ![]u8 {
    if (images.len == 0 or images.len > 64) return error.InvalidIconCount;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    // ICONDIR (6 bytes)
    try common.appendU16Le(&out, allocator, 0); // reserved
    try common.appendU16Le(&out, allocator, 1); // type = ICO
    try common.appendU16Le(&out, allocator, @intCast(images.len));

    var data_offset: u32 = @intCast(6 + images.len * 16);

    // ICONDIRENTRY array (16 bytes each)
    for (images) |img| {
        if (img.width == 0 or img.height == 0 or img.width > 256 or img.height > 256) {
            return error.InvalidImageDimensions;
        }
        const xor_bytes: u32 = img.width * img.height * 4;
        const and_stride: u32 = ((img.width + 31) / 32) * 4;
        const and_bytes: u32 = and_stride * img.height;
        const res_bytes: u32 = 40 + xor_bytes + and_bytes;

        const w_byte: u8 = if (img.width == 256) 0 else @intCast(img.width);
        const h_byte: u8 = if (img.height == 256) 0 else @intCast(img.height);

        try out.append(allocator, w_byte);
        try out.append(allocator, h_byte);
        try out.append(allocator, 0); // color count
        try out.append(allocator, 0); // reserved
        try common.appendU16Le(&out, allocator, 1); // planes
        try common.appendU16Le(&out, allocator, 32); // bit count
        try common.appendU32Le(&out, allocator, res_bytes);
        try common.appendU32Le(&out, allocator, data_offset);
        data_offset += res_bytes;
    }

    // Payloads: BITMAPINFOHEADER + bottom-up 32-bit BGRA XOR mask + 1-bpp AND mask
    for (images) |img| {
        const xor_bytes: u32 = img.width * img.height * 4;
        const and_stride: u32 = ((img.width + 31) / 32) * 4;
        const and_bytes: u32 = and_stride * img.height;

        // BITMAPINFOHEADER (40 bytes; biHeight = height * 2 for XOR + AND)
        try common.appendU32Le(&out, allocator, 40);
        try common.appendU32Le(&out, allocator, img.width);
        try common.appendU32Le(&out, allocator, img.height * 2);
        try common.appendU16Le(&out, allocator, 1);
        try common.appendU16Le(&out, allocator, 32);
        try common.appendU32Le(&out, allocator, 0);
        try common.appendU32Le(&out, allocator, xor_bytes + and_bytes);
        try common.appendU32Le(&out, allocator, 0);
        try common.appendU32Le(&out, allocator, 0);
        try common.appendU32Le(&out, allocator, 0);
        try common.appendU32Le(&out, allocator, 0);

        // XOR bitmap (bottom-up BGRA)
        var row: u32 = img.height;
        while (row > 0) {
            row -= 1;
            var col: u32 = 0;
            while (col < img.width) : (col += 1) {
                const idx: usize = (@as(usize, row) * @as(usize, img.width) + @as(usize, col)) * 4;
                try out.appendSlice(allocator, &.{
                    img.pixels[idx + 2],
                    img.pixels[idx + 1],
                    img.pixels[idx + 0],
                    img.pixels[idx + 3],
                });
            }
        }

        // 1-bpp AND mask (bottom-up, MSB first, 4-byte aligned per row)
        var mask_row = try allocator.alloc(u8, and_stride);
        defer allocator.free(mask_row);
        row = img.height;
        while (row > 0) {
            row -= 1;
            @memset(mask_row, 0);
            var col: u32 = 0;
            while (col < img.width) : (col += 1) {
                const idx: usize = (@as(usize, row) * @as(usize, img.width) + @as(usize, col)) * 4;
                const alpha = img.pixels[idx + 3];
                if (alpha == 0) {
                    const byte_idx: usize = col / 8;
                    const bit_shift: u3 = @intCast(7 - (col % 8));
                    mask_row[byte_idx] |= (@as(u8, 1) << bit_shift);
                }
            }
            try out.appendSlice(allocator, mask_row);
        }
    }

    return try out.toOwnedSlice(allocator);
}

pub const IcoHeaderInfo = struct {
    count: u16,
    widths: [64]u16 = @splat(0),
    heights: [64]u16 = @splat(0),
    bpps: [64]u16 = @splat(0),
};

/// Validate a Windows `.ico` binary buffer and extract its directory metadata.
pub fn validateIco(data: []const u8) !IcoHeaderInfo {
    if (data.len < 6) return error.TruncatedIco;
    const reserved = try common.getU16Le(data, 0);
    const ico_type = try common.getU16Le(data, 2);
    const count = try common.getU16Le(data, 4);
    if (reserved != 0 or ico_type != 1 or count == 0 or count > 64) return error.InvalidIcoHeader;

    const dir_end: usize = 6 + @as(usize, count) * 16;
    if (dir_end > data.len) return error.TruncatedIco;

    var info = IcoHeaderInfo{ .count = count };
    for (0..count) |idx| {
        const off = 6 + idx * 16;
        const w: u16 = if (data[off] == 0) 256 else data[off];
        const h: u16 = if (data[off + 1] == 0) 256 else data[off + 1];
        const bpp = try common.getU16Le(data, off + 6);
        const res_size = try common.getU32Le(data, off + 8);
        const img_off = try common.getU32Le(data, off + 12);

        if (@as(usize, img_off) + @as(usize, res_size) > data.len) return error.TruncatedIcoPayload;
        if (res_size < 40) return error.InvalidBitmapHeader;

        const dib_size = try common.getU32Le(data, img_off);
        const dib_w = try common.getU32Le(data, img_off + 4);
        const dib_h = try common.getU32Le(data, img_off + 8);
        if (dib_size != 40 or dib_w != w or dib_h != @as(u32, h) * 2) return error.InvalidBitmapHeader;

        info.widths[idx] = w;
        info.heights[idx] = h;
        info.bpps[idx] = bpp;
    }

    return info;
}

// ============================================================================
// 2. findfunc: Recursive .zig / .spec / .def export symbol locator
// ============================================================================

pub const MatchKind = enum {
    zig_export,
    spec_export,
    def_export,

    pub fn label(self: MatchKind) []const u8 {
        return switch (self) {
            .zig_export => "zig",
            .spec_export => "spec",
            .def_export => "def",
        };
    }
};

pub const FuncMatch = struct {
    path: []u8,
    line_number: usize,
    kind: MatchKind,
    line_text: []u8,

    pub fn deinit(self: *FuncMatch, allocator: std.mem.Allocator) void {
        allocator.free(self.path);
        allocator.free(self.line_text);
    }
};

fn isIdentChar(ch: u8) bool {
    return std.ascii.isAlphanumeric(ch) or ch == '_';
}

fn matchZigExportLine(line: []const u8, sym: []const u8) bool {
    const trimmed = common.trimWhitespace(line);
    if (std.mem.startsWith(u8, trimmed, "//")) return false;

    const prefixes = [_][]const u8{
        "pub export fn ",
        "export fn ",
    };
    for (prefixes) |pref| {
        if (std.mem.indexOf(u8, trimmed, pref)) |pos| {
            const after = common.trimWhitespace(trimmed[pos + pref.len ..]);
            if (std.mem.startsWith(u8, after, sym)) {
                if (after.len == sym.len or !isIdentChar(after[sym.len])) return true;
            }
        }
    }
    return false;
}

fn matchSpecExportLine(line: []const u8, sym: []const u8) bool {
    var work = line;
    if (std.mem.indexOfScalar(u8, work, '#')) |hash| work = work[0..hash];
    work = common.trimWhitespace(work);
    if (work.len == 0) return false;

    var it = std.mem.tokenizeAny(u8, work, " \t");
    _ = it.next() orelse return false; // ordinal or '@'
    _ = it.next() orelse return false; // calling convention
    while (it.next()) |tok| {
        if (tok.len > 1 and tok[0] == '-') continue;
        const name_part = if (std.mem.indexOfScalar(u8, tok, '(')) |lp| tok[0..lp] else tok;
        return std.mem.eql(u8, name_part, sym);
    }
    return false;
}

fn matchDefExportLine(line: []const u8, sym: []const u8) bool {
    var work = line;
    if (std.mem.indexOfScalar(u8, work, ';')) |semi| work = work[0..semi];
    work = common.trimWhitespace(work);
    if (work.len == 0) return false;
    if (common.asciiStartsWithIgnoreCase(work, "EXPORTS") or
        common.asciiStartsWithIgnoreCase(work, "LIBRARY") or
        common.asciiStartsWithIgnoreCase(work, "SECTIONS"))
    {
        return false;
    }
    var it = std.mem.tokenizeAny(u8, work, " \t=@");
    const first = it.next() orelse return false;
    return std.mem.eql(u8, first, sym);
}

fn shouldSkipSearchDir(name: []const u8) bool {
    return std.mem.eql(u8, name, ".") or
        std.mem.eql(u8, name, "..") or
        std.mem.eql(u8, name, ".git") or
        std.mem.eql(u8, name, "zig-out") or
        std.mem.eql(u8, name, ".zig-cache");
}

fn direntName(ent: *std.c.dirent) []const u8 {
    const raw: []const u8 = &ent.name;
    for (raw, 0..) |ch, idx| {
        if (ch == 0) return raw[0..idx];
    }
    return raw;
}

fn scanFileForFunc(
    allocator: std.mem.Allocator,
    path: []const u8,
    symbol: []const u8,
    kind: MatchKind,
    matches: *std.ArrayList(FuncMatch),
) !void {
    const content = common.readFileAlloc(allocator, path) catch return;
    defer allocator.free(content);

    var line_num: usize = 0;
    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |line| {
        line_num += 1;
        const hit = switch (kind) {
            .zig_export => matchZigExportLine(line, symbol),
            .spec_export => matchSpecExportLine(line, symbol),
            .def_export => matchDefExportLine(line, symbol),
        };
        if (hit) {
            const p_copy = try allocator.dupe(u8, path);
            errdefer allocator.free(p_copy);
            const l_copy = try allocator.dupe(u8, common.trimWhitespace(line));
            errdefer allocator.free(l_copy);
            try matches.append(allocator, FuncMatch{
                .path = p_copy,
                .line_number = line_num,
                .kind = kind,
                .line_text = l_copy,
            });
        }
    }
}

fn findFuncWalk(
    allocator: std.mem.Allocator,
    dir_path: []const u8,
    symbol: []const u8,
    matches: *std.ArrayList(FuncMatch),
) !void {
    const dir_z = try allocator.dupeSentinel(u8, dir_path, 0);
    defer allocator.free(dir_z);

    const dp = opendir(dir_z.ptr) orelse return error.DirOpenFailed;
    defer _ = closedir(dp);

    while (std.c.readdir(dp)) |ent| {
        const name = direntName(ent);
        if (shouldSkipSearchDir(name)) continue;

        const full = try common.joinPathAlloc(allocator, dir_path, name);
        defer allocator.free(full);

        if (common.isDirectory(allocator, full)) {
            try findFuncWalk(allocator, full, symbol, matches);
        } else {
            const ext = common.extensionOf(name);
            if (common.asciiEqlIgnoreCase(ext, ".zig")) {
                try scanFileForFunc(allocator, full, symbol, .zig_export, matches);
            } else if (common.asciiEqlIgnoreCase(ext, ".spec")) {
                try scanFileForFunc(allocator, full, symbol, .spec_export, matches);
            } else if (common.asciiEqlIgnoreCase(ext, ".def")) {
                try scanFileForFunc(allocator, full, symbol, .def_export, matches);
            }
        }
    }
}

fn funcMatchLessThan(_: void, a: FuncMatch, b: FuncMatch) bool {
    const ord = std.mem.order(u8, a.path, b.path);
    if (ord != .eq) return ord == .lt;
    return a.line_number < b.line_number;
}

/// Recursively find export definitions for `symbol` across `.zig`, `.spec`, and `.def` files.
pub fn findFuncInDir(allocator: std.mem.Allocator, symbol: []const u8, root_dir: []const u8) !std.ArrayList(FuncMatch) {
    var matches: std.ArrayList(FuncMatch) = .empty;
    errdefer {
        for (matches.items) |*m| m.deinit(allocator);
        matches.deinit(allocator);
    }
    try findFuncWalk(allocator, root_dir, symbol, &matches);
    std.mem.sort(FuncMatch, matches.items, {}, funcMatchLessThan);
    return matches;
}

// ============================================================================
// 3. runtest: Subprocess test harness with pipe capture and timing
// ============================================================================

pub const RunResult = struct {
    passed: bool,
    exit_code: i32,
    term_signal: i32,
    elapsed_ms: u64,
    stdout: []u8,
    stderr: []u8,

    pub fn deinit(self: *RunResult, allocator: std.mem.Allocator) void {
        allocator.free(self.stdout);
        allocator.free(self.stderr);
    }
};

fn monotonicNs() u64 {
    var ts: std.c.timespec = .{ .sec = 0, .nsec = 0 };
    _ = clock_gettime(std.c.CLOCK.MONOTONIC, &ts);
    if (ts.sec < 0 or ts.nsec < 0) return 0;
    return @as(u64, @intCast(ts.sec)) * 1_000_000_000 + @as(u64, @intCast(ts.nsec));
}

/// Execute a target test binary via fork/execv/waitpid, capturing stdout/stderr and duration.
pub fn runTestBinary(
    allocator: std.mem.Allocator,
    bin_path: []const u8,
    extra_args: []const []const u8,
) !RunResult {
    var out_pipe: [2]c_int = .{ -1, -1 };
    var err_pipe: [2]c_int = .{ -1, -1 };
    if (pipe(&out_pipe) != 0) return error.PipeFailed;
    errdefer {
        if (out_pipe[0] >= 0) _ = close(out_pipe[0]);
        if (out_pipe[1] >= 0) _ = close(out_pipe[1]);
    }
    if (pipe(&err_pipe) != 0) return error.PipeFailed;
    errdefer {
        if (err_pipe[0] >= 0) _ = close(err_pipe[0]);
        if (err_pipe[1] >= 0) _ = close(err_pipe[1]);
    }

    var arg_strings = try allocator.alloc([:0]u8, 1 + extra_args.len);
    var allocated_args: usize = 0;
    defer {
        for (arg_strings[0..allocated_args]) |s| allocator.free(s);
        allocator.free(arg_strings);
    }

    arg_strings[0] = try allocator.dupeSentinel(u8, bin_path, 0);
    allocated_args = 1;
    for (extra_args, 0..) |ea, idx| {
        arg_strings[1 + idx] = try allocator.dupeSentinel(u8, ea, 0);
        allocated_args += 1;
    }

    var argv_ptrs = try allocator.allocSentinel(?[*:0]const u8, arg_strings.len, null);
    defer allocator.free(argv_ptrs);
    for (arg_strings, 0..) |s, idx| {
        argv_ptrs[idx] = s.ptr;
    }

    const start_ns = monotonicNs();
    const pid = fork();
    if (pid < 0) return error.ForkFailed;

    if (pid == 0) {
        _ = close(out_pipe[0]);
        _ = close(err_pipe[0]);
        _ = dup2(out_pipe[1], 1);
        _ = dup2(err_pipe[1], 2);
        _ = close(out_pipe[1]);
        _ = close(err_pipe[1]);
        _ = execv(arg_strings[0].ptr, argv_ptrs.ptr);
        _exit(127);
    }

    _ = close(out_pipe[1]);
    out_pipe[1] = -1;
    _ = close(err_pipe[1]);
    err_pipe[1] = -1;

    var stdout_buf: std.ArrayList(u8) = .empty;
    errdefer stdout_buf.deinit(allocator);
    var stderr_buf: std.ArrayList(u8) = .empty;
    errdefer stderr_buf.deinit(allocator);

    var open_out = true;
    var open_err = true;
    var chunk: [4096]u8 = undefined;

    while (open_out or open_err) {
        var pfds: [2]std.c.pollfd = .{
            .{ .fd = if (open_out) out_pipe[0] else -1, .events = std.c.POLL.IN, .revents = 0 },
            .{ .fd = if (open_err) err_pipe[0] else -1, .events = std.c.POLL.IN, .revents = 0 },
        };
        const pr = poll(&pfds, 2, -1);
        if (pr < 0) break;

        if (open_out and pfds[0].revents != 0) {
            const n = read(out_pipe[0], &chunk, chunk.len);
            if (n > 0) {
                try stdout_buf.appendSlice(allocator, chunk[0..@intCast(n)]);
            } else {
                open_out = false;
            }
        }
        if (open_err and pfds[1].revents != 0) {
            const n = read(err_pipe[0], &chunk, chunk.len);
            if (n > 0) {
                try stderr_buf.appendSlice(allocator, chunk[0..@intCast(n)]);
            } else {
                open_err = false;
            }
        }
    }

    _ = close(out_pipe[0]);
    out_pipe[0] = -1;
    _ = close(err_pipe[0]);
    err_pipe[0] = -1;

    var raw_status: c_int = 0;
    _ = waitpid(pid, &raw_status, 0);
    const end_ns = monotonicNs();

    const sig = raw_status & 0x7F;
    const exited = (sig == 0);
    const exit_code: i32 = if (exited) ((raw_status >> 8) & 0xFF) else -1;
    const term_signal: i32 = if (!exited) sig else 0;

    return RunResult{
        .passed = exited and exit_code == 0,
        .exit_code = exit_code,
        .term_signal = term_signal,
        .elapsed_ms = (end_ns -| start_ns) / 1_000_000,
        .stdout = try stdout_buf.toOwnedSlice(allocator),
        .stderr = try stderr_buf.toOwnedSlice(allocator),
    };
}

// ============================================================================
// 4. relay: Structured Win32 API relay trace log analyzer
// ============================================================================

pub const FuncStat = struct {
    name: []u8,
    calls: u64 = 0,
    returns: u64 = 0,
    errors: u64 = 0,
};

pub const ThreadDepth = struct {
    tid: []u8,
    current_depth: usize = 0,
    max_depth: usize = 0,
    calls: u64 = 0,
    returns: u64 = 0,
};

pub const RelayStats = struct {
    total_calls: u64 = 0,
    total_returns: u64 = 0,
    total_errors: u64 = 0,
    max_depth: usize = 0,
    funcs: std.ArrayList(FuncStat) = .empty,
    threads: std.ArrayList(ThreadDepth) = .empty,

    pub fn deinit(self: *RelayStats, allocator: std.mem.Allocator) void {
        for (self.funcs.items) |f| allocator.free(f.name);
        self.funcs.deinit(allocator);
        for (self.threads.items) |t| allocator.free(t.tid);
        self.threads.deinit(allocator);
    }
};

fn isErrorRetval(val: u64) bool {
    if (val > 0xFFFFFFFF) return false;
    const hi_nibble = val & 0xF0000000;
    return hi_nibble == 0x80000000 or hi_nibble == 0xC0000000;
}

fn funcStatHotOrder(_: void, a: FuncStat, b: FuncStat) bool {
    if (a.calls != b.calls) return a.calls > b.calls;
    return std.mem.order(u8, a.name, b.name) == .lt;
}

fn threadOrder(_: void, a: ThreadDepth, b: ThreadDepth) bool {
    return std.mem.order(u8, a.tid, b.tid) == .lt;
}

fn parseRelayLine(line: []const u8) ?struct {
    tid: []const u8,
    is_call: bool,
    func_name: []const u8,
    retval: ?u64,
} {
    const trimmed = common.trimWhitespace(line);
    if (trimmed.len == 0) return null;

    var marker_pos: ?usize = null;
    var is_call = false;
    var after_marker: []const u8 = "";

    if (std.mem.indexOf(u8, trimmed, ":Call ")) |pos| {
        marker_pos = pos;
        is_call = true;
        after_marker = trimmed[pos + 6 ..];
    } else if (std.mem.indexOf(u8, trimmed, ":Ret ")) |pos| {
        marker_pos = pos;
        is_call = false;
        after_marker = trimmed[pos + 5 ..];
    } else {
        return null;
    }

    const prefix = trimmed[0..marker_pos.?];
    const tid = if (std.mem.lastIndexOfScalar(u8, prefix, ':')) |colon|
        common.trimWhitespace(prefix[colon + 1 ..])
    else
        common.trimWhitespace(prefix);
    if (tid.len == 0) return null;

    const rest = common.trimWhitespace(after_marker);
    const lparen = std.mem.indexOfScalar(u8, rest, '(') orelse return null;
    const func_name = common.trimWhitespace(rest[0..lparen]);
    if (func_name.len == 0) return null;

    var retval: ?u64 = null;
    if (!is_call) {
        if (std.mem.indexOf(u8, rest, "retval=")) |rv_pos| {
            var rv_str = rest[rv_pos + 7 ..];
            var end: usize = 0;
            while (end < rv_str.len and rv_str[end] != ' ' and rv_str[end] != '\t' and rv_str[end] != '\r') : (end += 1) {}
            rv_str = rv_str[0..end];
            if (std.mem.startsWith(u8, rv_str, "0x") or std.mem.startsWith(u8, rv_str, "0X")) {
                retval = std.fmt.parseInt(u64, rv_str[2..], 16) catch null;
            } else {
                retval = std.fmt.parseInt(u64, rv_str, 16) catch null;
            }
        }
    }

    return .{
        .tid = tid,
        .is_call = is_call,
        .func_name = func_name,
        .retval = retval,
    };
}

/// Analyze a Win32 API relay trace log for per-thread call depth, errors, and hot calls.
pub fn analyzeRelayLog(allocator: std.mem.Allocator, text: []const u8) !RelayStats {
    var stats = RelayStats{};
    errdefer stats.deinit(allocator);

    var func_index: std.StringHashMapUnmanaged(usize) = .{};
    defer func_index.deinit(allocator);

    var thread_index: std.StringHashMapUnmanaged(usize) = .{};
    defer thread_index.deinit(allocator);

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const parsed = parseRelayLine(line) orelse continue;

        const t_idx = if (thread_index.get(parsed.tid)) |idx|
            idx
        else blk: {
            const tid_copy = try allocator.dupe(u8, parsed.tid);
            errdefer allocator.free(tid_copy);
            const idx = stats.threads.items.len;
            try stats.threads.append(allocator, .{ .tid = tid_copy });
            try thread_index.put(allocator, tid_copy, idx);
            break :blk idx;
        };

        const f_idx = if (func_index.get(parsed.func_name)) |idx|
            idx
        else blk: {
            const fn_copy = try allocator.dupe(u8, parsed.func_name);
            errdefer allocator.free(fn_copy);
            const idx = stats.funcs.items.len;
            try stats.funcs.append(allocator, .{ .name = fn_copy });
            try func_index.put(allocator, fn_copy, idx);
            break :blk idx;
        };

        if (parsed.is_call) {
            stats.total_calls += 1;
            stats.funcs.items[f_idx].calls += 1;
            stats.threads.items[t_idx].calls += 1;
            stats.threads.items[t_idx].current_depth += 1;
            if (stats.threads.items[t_idx].current_depth > stats.threads.items[t_idx].max_depth) {
                stats.threads.items[t_idx].max_depth = stats.threads.items[t_idx].current_depth;
            }
            if (stats.threads.items[t_idx].max_depth > stats.max_depth) {
                stats.max_depth = stats.threads.items[t_idx].max_depth;
            }
        } else {
            stats.total_returns += 1;
            stats.funcs.items[f_idx].returns += 1;
            stats.threads.items[t_idx].returns += 1;
            if (stats.threads.items[t_idx].current_depth > 0) {
                stats.threads.items[t_idx].current_depth -= 1;
            }
            if (parsed.retval) |rv| {
                if (isErrorRetval(rv)) {
                    stats.total_errors += 1;
                    stats.funcs.items[f_idx].errors += 1;
                }
            }
        }
    }

    std.mem.sort(FuncStat, stats.funcs.items, {}, funcStatHotOrder);
    std.mem.sort(ThreadDepth, stats.threads.items, {}, threadOrder);
    return stats;
}

/// Format relay trace analysis into a concise report.
pub fn formatRelayReport(allocator: std.mem.Allocator, stats: *const RelayStats, top_n: usize) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const summary = try std.fmt.allocPrint(
        allocator,
        "Relay Summary: calls={d} returns={d} errors={d} threads={d} max_depth={d}\n",
        .{ stats.total_calls, stats.total_returns, stats.total_errors, stats.threads.items.len, stats.max_depth },
    );
    defer allocator.free(summary);
    try out.appendSlice(allocator, summary);

    if (stats.threads.items.len > 0) {
        try out.appendSlice(allocator, "\nThreads:\n");
        for (stats.threads.items) |th| {
            const line = try std.fmt.allocPrint(
                allocator,
                "  tid={s} calls={d} returns={d} max_depth={d}\n",
                .{ th.tid, th.calls, th.returns, th.max_depth },
            );
            defer allocator.free(line);
            try out.appendSlice(allocator, line);
        }
    }

    const limit = @min(top_n, stats.funcs.items.len);
    if (limit > 0) {
        try out.appendSlice(allocator, "\nHot Functions:\n");
        for (stats.funcs.items[0..limit]) |fn_stat| {
            const line = try std.fmt.allocPrint(
                allocator,
                "  {s}: calls={d} returns={d} errors={d}\n",
                .{ fn_stat.name, fn_stat.calls, fn_stat.returns, fn_stat.errors },
            );
            defer allocator.free(line);
            try out.appendSlice(allocator, line);
        }
    }

    return try out.toOwnedSlice(allocator);
}

// ============================================================================
// CLI Entry Point
// ============================================================================

fn printHelp() void {
    common.writeFd(1,
        \\Usage: vodka-dev <command> [args...]
        \\
        \\Commands:
        \\  buildimage -o <file.ico|file.bmp> [--sizes 16,32,48] [--script <file>] [--bmp]
        \\      Generate a Windows .ico or .bmp image from a shape script or emblem
        \\  findfunc <symbol> <dir>
        \\      Search .zig, .spec, and .def files for export definitions of <symbol>
        \\  runtest <binary> [args...]
        \\      Execute a test binary, capture output, and report PASS/FAIL status
        \\  relay <file|-> [--top N]
        \\      Analyze Win32 API relay trace logs for call depth, errors, and hot calls
        \\  --version    Display version information and exit
        \\  --help       Display this help message and exit
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    if (raw_args.len <= 1) {
        printHelp();
        return 1;
    }

    const cmd = std.mem.span(raw_args[1]);
    if (std.mem.eql(u8, cmd, "-h") or std.mem.eql(u8, cmd, "--help")) {
        printHelp();
        return 0;
    }
    if (std.mem.eql(u8, cmd, "-v") or std.mem.eql(u8, cmd, "--version")) {
        common.writeFd(1, "vodka-dev " ++ VERSION ++ "\n");
        return 0;
    }

    if (std.mem.eql(u8, cmd, "buildimage")) {
        var out_path: ?[]const u8 = null;
        var script_path: ?[]const u8 = null;
        var sizes_arg: []const u8 = "16,32,48";
        var force_bmp = false;

        var i: usize = 2;
        while (i < raw_args.len) : (i += 1) {
            const arg = std.mem.span(raw_args[i]);
            if (std.mem.eql(u8, arg, "-o") and i + 1 < raw_args.len) {
                i += 1;
                out_path = std.mem.span(raw_args[i]);
            } else if (std.mem.eql(u8, arg, "--script") and i + 1 < raw_args.len) {
                i += 1;
                script_path = std.mem.span(raw_args[i]);
            } else if (std.mem.eql(u8, arg, "--sizes") and i + 1 < raw_args.len) {
                i += 1;
                sizes_arg = std.mem.span(raw_args[i]);
            } else if (std.mem.eql(u8, arg, "--bmp")) {
                force_bmp = true;
            }
        }

        const dest = out_path orelse {
            common.writeFd(2, "vodka-dev: buildimage requires -o <output>\n");
            return 2;
        };

        var script_buf: ?[]u8 = null;
        defer if (script_buf) |sb| allocator.free(sb);
        if (script_path) |sp| {
            script_buf = common.readFileAlloc(allocator, sp) catch {
                common.writeFd(2, "vodka-dev: failed to read shape script\n");
                return 1;
            };
        }

        const is_bmp = force_bmp or common.asciiEqlIgnoreCase(common.extensionOf(dest), ".bmp");
        if (is_bmp) {
            var size_iter = std.mem.splitScalar(u8, sizes_arg, ',');
            const first_sz = size_iter.next() orelse "32";
            const dim = std.fmt.parseInt(u32, common.trimWhitespace(first_sz), 10) catch 32;
            var img = if (script_buf) |sb|
                try rasterizeScript(allocator, dim, dim, sb)
            else
                try rasterizeDefaultEmblem(allocator, dim);
            defer img.deinit(allocator);

            const bmp = try encodeBmpAlloc(allocator, &img);
            defer allocator.free(bmp);
            try common.writeFileAtomic(allocator, dest, bmp);
            return 0;
        }

        var imgs: std.ArrayList(RgbaImage) = .empty;
        defer {
            for (imgs.items) |*im| im.deinit(allocator);
            imgs.deinit(allocator);
        }

        var size_iter = std.mem.splitScalar(u8, sizes_arg, ',');
        while (size_iter.next()) |s_tok| {
            const dim = std.fmt.parseInt(u32, common.trimWhitespace(s_tok), 10) catch continue;
            const img = if (script_buf) |sb|
                try rasterizeScript(allocator, dim, dim, sb)
            else
                try rasterizeDefaultEmblem(allocator, dim);
            try imgs.append(allocator, img);
        }
        if (imgs.items.len == 0) {
            common.writeFd(2, "vodka-dev: no valid icon sizes specified\n");
            return 2;
        }

        const ico = try encodeIcoAlloc(allocator, imgs.items);
        defer allocator.free(ico);
        _ = try validateIco(ico);
        try common.writeFileAtomic(allocator, dest, ico);
        return 0;
    }

    if (std.mem.eql(u8, cmd, "findfunc")) {
        if (raw_args.len < 4) {
            common.writeFd(2, "vodka-dev: findfunc requires <symbol> <dir>\n");
            return 2;
        }
        const sym = std.mem.span(raw_args[2]);
        const dir = std.mem.span(raw_args[3]);
        var matches = findFuncInDir(allocator, sym, dir) catch {
            common.writeFd(2, "vodka-dev: failed to scan directory\n");
            return 1;
        };
        defer {
            for (matches.items) |*m| m.deinit(allocator);
            matches.deinit(allocator);
        }

        for (matches.items) |m| {
            const line = try std.fmt.allocPrint(allocator, "{s}:{d}: [{s}] {s}\n", .{
                m.path,
                m.line_number,
                m.kind.label(),
                m.line_text,
            });
            defer allocator.free(line);
            common.writeFd(1, line);
        }
        return if (matches.items.len > 0) 0 else 1;
    }

    if (std.mem.eql(u8, cmd, "runtest")) {
        if (raw_args.len < 3) {
            common.writeFd(2, "vodka-dev: runtest requires <binary> [args...]\n");
            return 2;
        }
        const bin = std.mem.span(raw_args[2]);
        var extra: std.ArrayList([]const u8) = .empty;
        defer extra.deinit(allocator);
        var i: usize = 3;
        while (i < raw_args.len) : (i += 1) {
            try extra.append(allocator, std.mem.span(raw_args[i]));
        }

        var res = runTestBinary(allocator, bin, extra.items) catch {
            common.writeFd(2, "vodka-dev: failed to launch test binary\n");
            return 1;
        };
        defer res.deinit(allocator);

        if (res.stdout.len > 0) common.writeFd(1, res.stdout);
        if (res.stderr.len > 0) common.writeFd(2, res.stderr);

        const status_line = try std.fmt.allocPrint(allocator, "{s} {s} (exit={d}, signal={d}, elapsed={d}ms)\n", .{
            if (res.passed) "PASS" else "FAIL",
            bin,
            res.exit_code,
            res.term_signal,
            res.elapsed_ms,
        });
        defer allocator.free(status_line);
        common.writeFd(1, status_line);
        return if (res.passed) 0 else 1;
    }

    if (std.mem.eql(u8, cmd, "relay")) {
        if (raw_args.len < 3) {
            common.writeFd(2, "vodka-dev: relay requires <file|->\n");
            return 2;
        }
        const source = std.mem.span(raw_args[2]);
        var top_n: usize = 20;
        var i: usize = 3;
        while (i < raw_args.len) : (i += 1) {
            const arg = std.mem.span(raw_args[i]);
            if (std.mem.eql(u8, arg, "--top") and i + 1 < raw_args.len) {
                i += 1;
                top_n = std.fmt.parseInt(usize, std.mem.span(raw_args[i]), 10) catch 20;
            }
        }

        const log_data = if (std.mem.eql(u8, source, "-"))
            common.readFdAlloc(allocator, 0) catch {
                common.writeFd(2, "vodka-dev: failed to read stdin\n");
                return 1;
            }
        else
            common.readFileAlloc(allocator, source) catch {
                common.writeFd(2, "vodka-dev: failed to read relay log\n");
                return 1;
            };
        defer allocator.free(log_data);

        var stats = try analyzeRelayLog(allocator, log_data);
        defer stats.deinit(allocator);

        const report = try formatRelayReport(allocator, &stats, top_n);
        defer allocator.free(report);
        common.writeFd(1, report);
        return 0;
    }

    common.writeFd(2, "vodka-dev: unknown command\n");
    return 2;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "buildimage encodes valid multi-resolution ICO and BMP" {
    const allocator = std.testing.allocator;

    var img16 = try rasterizeDefaultEmblem(allocator, 16);
    defer img16.deinit(allocator);
    var img32 = try rasterizeDefaultEmblem(allocator, 32);
    defer img32.deinit(allocator);
    var img48 = try rasterizeScript(allocator, 48, 48,
        \\# Procedural test icon
        \\clear 10 20 30 0
        \\rect 4 4 40 40 50 120 200 255
        \\circle 24 24 12 240 240 255 255
        \\line 8 8 40 40 255 0 0 255
    );
    defer img48.deinit(allocator);

    const images = [_]RgbaImage{ img16, img32, img48 };
    const ico = try encodeIcoAlloc(allocator, &images);
    defer allocator.free(ico);

    const info = try validateIco(ico);
    try std.testing.expectEqual(@as(u16, 3), info.count);
    try std.testing.expectEqual(@as(u16, 16), info.widths[0]);
    try std.testing.expectEqual(@as(u16, 32), info.widths[1]);
    try std.testing.expectEqual(@as(u16, 48), info.widths[2]);
    try std.testing.expectEqual(@as(u16, 32), info.bpps[2]);

    const bmp = try encodeBmpAlloc(allocator, &img32);
    defer allocator.free(bmp);
    try std.testing.expectEqualStrings("BM", bmp[0..2]);
    try std.testing.expectEqual(@as(u32, 54 + 32 * 32 * 4), try common.getU32Le(bmp, 2));
    try std.testing.expectEqual(@as(u32, 40), try common.getU32Le(bmp, 14));
}

test "findfunc locates exports across .zig, .spec, and .def files" {
    const allocator = std.testing.allocator;
    const pid = getpid();
    const root = try std.fmt.allocPrint(allocator, "/tmp/vodka-dev-findfunc-{d}", .{pid});
    defer allocator.free(root);
    const root_z = try allocator.dupeSentinel(u8, root, 0);
    defer allocator.free(root_z);
    _ = mkdir(root_z.ptr, 0o755);

    const f_zig = try common.joinPathAlloc(allocator, root, "kernel.zig");
    defer allocator.free(f_zig);
    const f_spec = try common.joinPathAlloc(allocator, root, "kernel.spec");
    defer allocator.free(f_spec);
    const f_def = try common.joinPathAlloc(allocator, root, "kernel.def");
    defer allocator.free(f_def);

    const f_zig_z = try allocator.dupeSentinel(u8, f_zig, 0);
    defer allocator.free(f_zig_z);
    const f_spec_z = try allocator.dupeSentinel(u8, f_spec, 0);
    defer allocator.free(f_spec_z);
    const f_def_z = try allocator.dupeSentinel(u8, f_def, 0);
    defer allocator.free(f_def_z);

    defer {
        _ = unlink(f_zig_z.ptr);
        _ = unlink(f_spec_z.ptr);
        _ = unlink(f_def_z.ptr);
        _ = rmdir(root_z.ptr);
    }

    try common.writeFileAtomic(allocator, f_zig,
        \\// pub export fn CloseHandle() void {}
        \\pub export fn CloseHandle(h: usize) i32 { return 1; }
        \\pub export fn CloseHandleEx(h: usize) i32 { return 1; }
        \\
    );
    try common.writeFileAtomic(allocator, f_spec,
        \\@ stdcall CloseHandle(ptr)
        \\@ stdcall CloseHandleEx(ptr)
        \\
    );
    try common.writeFileAtomic(allocator, f_def,
        \\EXPORTS
        \\    CloseHandle @1
        \\
    );

    var matches = try findFuncInDir(allocator, "CloseHandle", root);
    defer {
        for (matches.items) |*m| m.deinit(allocator);
        matches.deinit(allocator);
    }

    try std.testing.expectEqual(@as(usize, 3), matches.items.len);
    try std.testing.expectEqual(MatchKind.def_export, matches.items[0].kind);
    try std.testing.expectEqual(MatchKind.spec_export, matches.items[1].kind);
    try std.testing.expectEqual(MatchKind.zig_export, matches.items[2].kind);
    try std.testing.expectEqual(@as(usize, 2), matches.items[2].line_number);
}

test "runtest executes binaries and captures exit code and output" {
    const allocator = std.testing.allocator;

    var ok_res = try runTestBinary(allocator, "/bin/echo", &.{"vodka-ok"});
    defer ok_res.deinit(allocator);
    try std.testing.expect(ok_res.passed);
    try std.testing.expectEqual(@as(i32, 0), ok_res.exit_code);
    try std.testing.expectEqualStrings("vodka-ok\n", ok_res.stdout);

    var fail_res = try runTestBinary(allocator, "/bin/false", &.{});
    defer fail_res.deinit(allocator);
    try std.testing.expect(!fail_res.passed);
    try std.testing.expect(fail_res.exit_code != 0);
}

test "relay analyzes call depth, NTSTATUS/HRESULT errors, and hot functions" {
    const allocator = std.testing.allocator;
    const sample =
        \\0024:Call kernel32.CreateFileW(L"a.txt", 0x80000000)
        \\0024:Call ntdll.NtCreateFile(0x1000)
        \\0024:Ret  ntdll.NtCreateFile() retval=0xc0000034 ret=7b010000
        \\0024:Ret  kernel32.CreateFileW() retval=0x80004005 ret=00401000
        \\0028:Call ntdll.NtCreateFile(0x2000)
        \\0028:Ret  ntdll.NtCreateFile() retval=0x00000000 ret=7b010000
        \\0028:Call ntdll.NtCreateFile(0x3000)
        \\0028:Ret  ntdll.NtCreateFile() retval=0x00000000 ret=7b010000
        \\
    ;

    var stats = try analyzeRelayLog(allocator, sample);
    defer stats.deinit(allocator);

    try std.testing.expectEqual(@as(u64, 4), stats.total_calls);
    try std.testing.expectEqual(@as(u64, 4), stats.total_returns);
    try std.testing.expectEqual(@as(u64, 2), stats.total_errors);
    try std.testing.expectEqual(@as(usize, 2), stats.max_depth);
    try std.testing.expectEqual(@as(usize, 2), stats.threads.items.len);

    // Hot function should be ntdll.NtCreateFile (3 calls)
    try std.testing.expectEqualStrings("ntdll.NtCreateFile", stats.funcs.items[0].name);
    try std.testing.expectEqual(@as(u64, 3), stats.funcs.items[0].calls);
    try std.testing.expectEqual(@as(u64, 1), stats.funcs.items[0].errors);

    const report = try formatRelayReport(allocator, &stats, 10);
    defer allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "max_depth=2") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "ntdll.NtCreateFile: calls=3") != null);
}
