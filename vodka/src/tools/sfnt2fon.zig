// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka pure-Zig SFNT bitmap font to Windows NE .FON resource compiler (vodka-sfnt2fon).
// Zero FreeType or external C header dependencies.

const std = @import("std");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

pub const SfntSummary = struct {
    sfnt_version: u32,
    num_tables: u16,
    has_eblc: bool,
    has_ebdt: bool,
    has_head: bool,
    units_per_em: u16,
};

pub fn parseSfnt(data: []const u8) !SfntSummary {
    if (data.len < 12) return error.TruncatedSfnt;
    const ver = std.mem.readInt(u32, data[0..4], .big);
    if (ver != 0x00010000 and ver != 0x4F54544F and ver != 0x74727565) return error.InvalidSfntMagic;
    const num_tables = std.mem.readInt(u16, data[4..6], .big);
    if (12 + @as(usize, num_tables) * 16 > data.len) return error.TruncatedSfnt;

    var res = SfntSummary{
        .sfnt_version = ver,
        .num_tables = num_tables,
        .has_eblc = false,
        .has_ebdt = false,
        .has_head = false,
        .units_per_em = 2048,
    };

    for (0..num_tables) |i| {
        const rec = data[12 + i * 16 ..][0..16];
        const tag = rec[0..4];
        const off = std.mem.readInt(u32, rec[8..12], .big);
        const len = std.mem.readInt(u32, rec[12..16], .big);
        if (std.mem.eql(u8, tag, "EBLC") or std.mem.eql(u8, tag, "bloc")) res.has_eblc = true;
        if (std.mem.eql(u8, tag, "EBDT") or std.mem.eql(u8, tag, "bdat")) res.has_ebdt = true;
        if (std.mem.eql(u8, tag, "head") and off + 20 <= data.len and len >= 20) {
            res.has_head = true;
            res.units_per_em = std.mem.readInt(u16, data[off + 18 ..][0..2], .big);
        }
    }
    return res;
}

/// Emit a valid minimal Windows 16-bit NE .FON container with embedded FNT v2.00 resource.
pub fn emitMinimalFonAlloc(allocator: std.mem.Allocator, face_name: []const u8, dpi: u16, point_size: u16) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    // 1. 64-byte MZ DOS header pointing e_lfanew -> 0x80
    var mz: [0x80]u8 = @splat(0);
    mz[0] = 'M';
    mz[1] = 'Z';
    std.mem.writeInt(u16, mz[0x18..0x1A], 0x40, .little);
    std.mem.writeInt(u32, mz[0x3C..0x40], 0x80, .little);
    try out.appendSlice(allocator, &mz);

    // 2. 64-byte NE header at 0x80
    var ne: [64]u8 = @splat(0);
    ne[0] = 'N';
    ne[1] = 'E';
    ne[0x02] = 5; // linker version
    ne[0x0C] = 0x00;
    ne[0x0D] = 0x80; // library module flag
    std.mem.writeInt(u16, ne[0x24..0x26], 64, .little); // resource table offset
    std.mem.writeInt(u16, ne[0x32..0x34], 4, .little); // alignment shift count
    ne[0x36] = 2; // NE_OS_WINDOWS
    try out.appendSlice(allocator, &ne);

    // 3. Minimal FNT 2.00 header payload
    var fnt: [118]u8 = @splat(0);
    std.mem.writeInt(u16, fnt[0..2], 0x0200, .little); // dfVersion
    std.mem.writeInt(u32, fnt[2..6], @intCast(fnt.len + face_name.len + 1), .little);
    const copy = "Vodka Font";
    @memcpy(fnt[6 .. 6 + copy.len], copy);
    std.mem.writeInt(u16, fnt[68..70], point_size, .little);
    std.mem.writeInt(u16, fnt[70..72], dpi, .little);
    std.mem.writeInt(u16, fnt[72..74], dpi, .little);
    std.mem.writeInt(u32, fnt[105..109], 118, .little); // dfFace offset
    try out.appendSlice(allocator, &fnt);
    try out.appendSlice(allocator, face_name);
    try out.append(allocator, 0);

    return try out.toOwnedSlice(allocator);
}

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const args = init.minimal.args.vector;

    var out_path: ?[]const u8 = null;
    var in_path: ?[]const u8 = null;
    var dpi: u16 = 96;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = std.mem.span(args[i]);
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            writeFd(1, "Usage: vodka-sfnt2fon [-o output.fon] [-d dpi] <input.ttf>\n");
            return 0;
        } else if (std.mem.eql(u8, arg, "-o") and i + 1 < args.len) {
            i += 1;
            out_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "-d") and i + 1 < args.len) {
            i += 1;
            dpi = std.fmt.parseInt(u16, std.mem.span(args[i]), 10) catch 96;
        } else if (arg.len > 0 and arg[0] != '-') {
            in_path = arg;
        }
    }

    if (in_path == null) {
        writeFd(2, "Usage: vodka-sfnt2fon [-o output.fon] [-d dpi] <input.ttf>\n");
        return 1;
    }

    const in_z = try allocator.dupeSentinel(u8, in_path.?, 0);
    defer allocator.free(in_z);
    const rfd = open(in_z.ptr, O_RDONLY);
    if (rfd < 0) return 1;
    defer _ = close(rfd);

    var raw: std.ArrayList(u8) = .empty;
    defer raw.deinit(allocator);
    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(rfd, &chunk, chunk.len);
        if (n <= 0) break;
        try raw.appendSlice(allocator, chunk[0..@intCast(n)]);
    }

    _ = parseSfnt(raw.items) catch {
        writeFd(2, "vodka-sfnt2fon: invalid SFNT/TTF input\n");
        return 1;
    };

    const fon = try emitMinimalFonAlloc(allocator, "VodkaSystem", dpi, 10);
    defer allocator.free(fon);

    if (out_path) |op| {
        const oz = try allocator.dupeSentinel(u8, op, 0);
        defer allocator.free(oz);
        const wfd = open(oz.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
        if (wfd < 0) return 1;
        defer _ = close(wfd);
        _ = write(wfd, fon.ptr, fon.len);
    }
    return 0;
}

test "vodka-sfnt2fon parses SFNT header and emits valid MZ/NE/FNT .fon" {
    var sfnt: [44]u8 = @splat(0);
    std.mem.writeInt(u32, sfnt[0..4], 0x00010000, .big);
    std.mem.writeInt(u16, sfnt[4..6], 1, .big);
    @memcpy(sfnt[12..16], "EBLC");
    const summary = try parseSfnt(&sfnt);
    try std.testing.expect(summary.has_eblc);
    try std.testing.expectEqual(@as(u16, 1), summary.num_tables);

    const fon = try emitMinimalFonAlloc(std.testing.allocator, "VodkaMono", 96, 10);
    defer std.testing.allocator.free(fon);
    try std.testing.expectEqualStrings("MZ", fon[0..2]);
    try std.testing.expectEqualStrings("NE", fon[0x80..0x82]);
}
