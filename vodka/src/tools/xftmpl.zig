// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 4: Vodka Direct3D X-file binary template compiler (`vodka-xftmpl`).
// Clean-room Apache-2.0 replacement for tools/make_xftmpl.c.
// Encodes text-format Direct3D X templates (`xof 0302txt ...`) into binary
// `xof 0302bin 0064` blobs or C header byte arrays (`-H`, `-i`, `-s`, `-o`).

const std = @import("std");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

const TOKEN_NAME: u16 = 1;
const TOKEN_STRING: u16 = 2;
const TOKEN_INTEGER: u16 = 3;
const TOKEN_GUID: u16 = 5;
const TOKEN_OBRACE: u16 = 10;
const TOKEN_CBRACE: u16 = 11;
const TOKEN_OPAREN: u16 = 12;
const TOKEN_CPAREN: u16 = 13;
const TOKEN_OBRACKET: u16 = 14;
const TOKEN_CBRACKET: u16 = 15;
const TOKEN_DOT: u16 = 18;
const TOKEN_COMMA: u16 = 19;
const TOKEN_SEMICOLON: u16 = 20;
const TOKEN_TEMPLATE: u16 = 31;
const TOKEN_WORD: u16 = 40;
const TOKEN_DWORD: u16 = 41;
const TOKEN_FLOAT: u16 = 42;
const TOKEN_DOUBLE: u16 = 43;
const TOKEN_CHAR: u16 = 44;
const TOKEN_UCHAR: u16 = 45;
const TOKEN_SWORD: u16 = 46;
const TOKEN_SDWORD: u16 = 47;
const TOKEN_VOID: u16 = 48;
const TOKEN_LPSTR: u16 = 49;
const TOKEN_UNICODE: u16 = 50;
const TOKEN_CSTRING: u16 = 51;
const TOKEN_ARRAY: u16 = 52;

const Keyword = struct { word: []const u8, token: u16 };
const KEYWORDS = [_]Keyword{
    .{ .word = "ARRAY", .token = TOKEN_ARRAY },
    .{ .word = "CHAR", .token = TOKEN_CHAR },
    .{ .word = "CSTRING", .token = TOKEN_CSTRING },
    .{ .word = "DOUBLE", .token = TOKEN_DOUBLE },
    .{ .word = "DWORD", .token = TOKEN_DWORD },
    .{ .word = "FLOAT", .token = TOKEN_FLOAT },
    .{ .word = "SDWORD", .token = TOKEN_SDWORD },
    .{ .word = "STRING", .token = TOKEN_LPSTR },
    .{ .word = "SWORD", .token = TOKEN_SWORD },
    .{ .word = "TEMPLATE", .token = TOKEN_TEMPLATE },
    .{ .word = "UCHAR", .token = TOKEN_UCHAR },
    .{ .word = "UNICODE", .token = TOKEN_UNICODE },
    .{ .word = "VOID", .token = TOKEN_VOID },
    .{ .word = "WORD", .token = TOKEN_WORD },
};

pub const CompileResult = struct {
    binary: []u8,
    pragma_name: ?[]u8 = null,
    pragma_size: ?[]u8 = null,

    pub fn deinit(self: *CompileResult, allocator: std.mem.Allocator) void {
        allocator.free(self.binary);
        if (self.pragma_name) |n| allocator.free(n);
        if (self.pragma_size) |s| allocator.free(s);
    }
};

fn putU16(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: u16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, v, .little);
    try out.appendSlice(allocator, &b);
}

fn putU32(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .little);
    try out.appendSlice(allocator, &b);
}

fn matchKeyword(name: []const u8) ?u16 {
    for (KEYWORDS) |kw| {
        if (std.ascii.eqlIgnoreCase(name, kw.word)) return kw.token;
    }
    return null;
}

fn parseHexByte(s: []const u8) !u8 {
    return try std.fmt.parseInt(u8, s, 16);
}

pub fn compileXTemplate(allocator: std.mem.Allocator, input: []const u8) !CompileResult {
    if (input.len < 16) return error.TruncatedHeader;
    if (!std.mem.eql(u8, input[0..4], "xof ")) return error.InvalidMagic;
    if (!std.mem.eql(u8, input[4..8], "0302") and !std.mem.eql(u8, input[4..8], "0303")) return error.UnsupportedVersion;
    if (!std.mem.eql(u8, input[8..12], "txt ")) return error.UnsupportedEncoding;
    if (!std.mem.eql(u8, input[12..16], "0032") and !std.mem.eql(u8, input[12..16], "0064")) return error.UnsupportedFloatFormat;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(allocator, "xof 0302bin 0064");

    var pragma_name: ?[]u8 = null;
    errdefer if (pragma_name) |n| allocator.free(n);
    var pragma_size: ?[]u8 = null;
    errdefer if (pragma_size) |s| allocator.free(s);

    var pos: usize = 16;
    while (pos < input.len) {
        const ch = input[pos];
        pos += 1;

        switch (ch) {
            '\n', '\r', ' ', '\t' => {},
            '{' => try putU16(allocator, &out, TOKEN_OBRACE),
            '}' => try putU16(allocator, &out, TOKEN_CBRACE),
            '[' => try putU16(allocator, &out, TOKEN_OBRACKET),
            ']' => try putU16(allocator, &out, TOKEN_CBRACKET),
            '(' => try putU16(allocator, &out, TOKEN_OPAREN),
            ')' => try putU16(allocator, &out, TOKEN_CPAREN),
            ',' => try putU16(allocator, &out, TOKEN_COMMA),
            ';' => try putU16(allocator, &out, TOKEN_SEMICOLON),
            '.' => try putU16(allocator, &out, TOKEN_DOT),
            '/' => {
                if (pos >= input.len or input[pos] != '/') return error.InvalidComment;
                while (pos < input.len and input[pos] != '\n') : (pos += 1) {}
            },
            '#' => {
                const start = pos;
                while (pos < input.len and input[pos] != '\n') : (pos += 1) {}
                const line = std.mem.trim(u8, input[start..pos], " \t\r");
                var it = std.mem.tokenizeAny(u8, line, " \t");
                const t0 = it.next() orelse continue;
                if (!std.mem.eql(u8, t0, "pragma")) continue;
                const t1 = it.next() orelse continue;
                if (!std.mem.eql(u8, t1, "xftmpl")) continue;
                const t2 = it.next() orelse continue;
                const t3 = it.next() orelse continue;
                if (std.mem.eql(u8, t2, "name") and pragma_name == null) {
                    pragma_name = try allocator.dupe(u8, t3);
                } else if (std.mem.eql(u8, t2, "size") and pragma_size == null) {
                    pragma_size = try allocator.dupe(u8, t3);
                }
            },
            '<' => {
                // Format: <XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX> (37 chars after '<')
                if (pos + 37 > input.len or input[pos + 36] != '>') return error.InvalidGuid;
                const g = input[pos .. pos + 36];
                pos += 37;
                if (g[8] != '-' or g[13] != '-' or g[18] != '-' or g[23] != '-') return error.InvalidGuid;

                const d1 = try std.fmt.parseInt(u32, g[0..8], 16);
                const d2 = try std.fmt.parseInt(u16, g[9..13], 16);
                const d3 = try std.fmt.parseInt(u16, g[14..18], 16);
                var d4: [8]u8 = undefined;
                d4[0] = try parseHexByte(g[19..21]);
                d4[1] = try parseHexByte(g[21..23]);
                d4[2] = try parseHexByte(g[24..26]);
                d4[3] = try parseHexByte(g[26..28]);
                d4[4] = try parseHexByte(g[28..30]);
                d4[5] = try parseHexByte(g[30..32]);
                d4[6] = try parseHexByte(g[32..34]);
                d4[7] = try parseHexByte(g[34..36]);

                try putU16(allocator, &out, TOKEN_GUID);
                try putU32(allocator, &out, d1);
                try putU16(allocator, &out, d2);
                try putU16(allocator, &out, d3);
                try out.appendSlice(allocator, &d4);
            },
            '"' => {
                const start = pos;
                while (pos < input.len and input[pos] != '"') : (pos += 1) {}
                if (pos >= input.len) return error.UnterminatedString;
                const slice = input[start..pos];
                pos += 1;
                try putU16(allocator, &out, TOKEN_STRING);
                try putU32(allocator, &out, @intCast(slice.len));
                try out.appendSlice(allocator, slice);
            },
            else => {
                const start = pos - 1;
                if (std.ascii.isDigit(ch) or ch == '-') {
                    var has_dot = false;
                    while (pos < input.len) {
                        const c2 = input[pos];
                        if (std.ascii.isDigit(c2)) {
                            pos += 1;
                        } else if (!has_dot and c2 == '.') {
                            has_dot = true;
                            pos += 1;
                        } else break;
                    }
                    const tok = input[start..pos];
                    if (has_dot) {
                        const fval = try std.fmt.parseFloat(f32, tok);
                        try putU16(allocator, &out, TOKEN_FLOAT);
                        try putU32(allocator, &out, @bitCast(fval));
                    } else {
                        const ival = try std.fmt.parseInt(i32, tok, 10);
                        try putU16(allocator, &out, TOKEN_INTEGER);
                        try putU32(allocator, &out, @bitCast(ival));
                    }
                } else if (std.ascii.isAlphabetic(ch) or ch == '_') {
                    while (pos < input.len and (std.ascii.isAlphanumeric(input[pos]) or input[pos] == '_' or input[pos] == '-')) : (pos += 1) {}
                    const name = input[start..pos];
                    if (matchKeyword(name)) |kw_tok| {
                        try putU16(allocator, &out, kw_tok);
                    } else {
                        try putU16(allocator, &out, TOKEN_NAME);
                        try putU32(allocator, &out, @intCast(name.len));
                        try out.appendSlice(allocator, name);
                    }
                } else {
                    return error.InvalidToken;
                }
            },
        }
    }

    return .{
        .binary = try out.toOwnedSlice(allocator),
        .pragma_name = pragma_name,
        .pragma_size = pragma_size,
    };
}

pub fn formatCHeader(
    allocator: std.mem.Allocator,
    infile_name: []const u8,
    outfile_name: []const u8,
    var_name: []const u8,
    size_name: ?[]const u8,
    data: []const u8,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    const base = if (std.mem.lastIndexOfScalar(u8, outfile_name, '/')) |idx| outfile_name[idx + 1 ..] else outfile_name;
    var guard = try allocator.alloc(u8, base.len);
    defer allocator.free(guard);
    for (base, 0..) |ch, i| {
        guard[i] = if (ch == '.') '_' else std.ascii.toUpper(ch);
    }

    const head = try std.fmt.allocPrint(
        allocator,
        "/* File generated automatically from {s}; do not edit */\n\n#ifndef __VODKA_{s}\n#define __VODKA_{s}\n\nunsigned char {s}[] = {{",
        .{ infile_name, guard, guard, var_name },
    );
    defer allocator.free(head);
    try out.appendSlice(allocator, head);

    for (data, 0..) |byte, i| {
        if (i % 12 == 0) try out.appendSlice(allocator, "\n ");
        const elem = try std.fmt.allocPrint(allocator, " 0x{x:0>2},", .{byte});
        defer allocator.free(elem);
        try out.appendSlice(allocator, elem);
    }

    try out.appendSlice(allocator, "\n};\n\n");
    if (size_name) |sn| {
        const sline = try std.fmt.allocPrint(allocator, "#define {s} {d}\n\n", .{ sn, data.len });
        defer allocator.free(sline);
        try out.appendSlice(allocator, sline);
    }
    const tail = try std.fmt.allocPrint(allocator, "#endif /* __VODKA_{s} */\n", .{guard});
    defer allocator.free(tail);
    try out.appendSlice(allocator, tail);

    return try out.toOwnedSlice(allocator);
}

fn readAllFile(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(z);
    const fd = open(z.ptr, O_RDONLY);
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var buf: [64 * 1024]u8 = undefined;
    while (true) {
        const n = read(fd, &buf, buf.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        try out.appendSlice(allocator, buf[0..@intCast(n)]);
    }
    return try out.toOwnedSlice(allocator);
}

fn writeAll(fd: c_int, data: []const u8) !void {
    var pos: usize = 0;
    while (pos < data.len) {
        const w = write(fd, data[pos..].ptr, data.len - pos);
        if (w <= 0) return error.WriteFailed;
        pos += @intCast(w);
    }
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const args = init.minimal.args.vector;

    var header_mode = false;
    var inc_var: ?[]const u8 = null;
    var inc_size: ?[]const u8 = null;
    var outfile_name: []const u8 = "-";
    var infile_name: ?[]const u8 = null;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = std.mem.span(args[i]);
        if (std.mem.eql(u8, arg, "-h")) {
            const msg = "Usage: vodka-xftmpl [-H] [-i NAME] [-s NAME] [-o FILE] INFILE\n";
            _ = write(2, msg.ptr, msg.len);
            return 0;
        } else if (std.mem.eql(u8, arg, "-H")) {
            header_mode = true;
        } else if (std.mem.eql(u8, arg, "-i") and i + 1 < args.len) {
            header_mode = true;
            i += 1;
            inc_var = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "-s") and i + 1 < args.len) {
            i += 1;
            inc_size = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "-o") and i + 1 < args.len) {
            i += 1;
            outfile_name = std.mem.span(args[i]);
        } else if (arg.len > 0 and arg[0] != '-') {
            infile_name = arg;
        }
    }

    const in_path = infile_name orelse return 1;
    const raw = readAllFile(allocator, in_path) catch return 1;
    defer allocator.free(raw);

    var compiled = compileXTemplate(allocator, raw) catch return 1;
    defer compiled.deinit(allocator);

    const out_bytes: []const u8 = if (header_mode) blk: {
        const vname = inc_var orelse compiled.pragma_name orelse return 1;
        const sname = inc_size orelse compiled.pragma_size;
        break :blk try formatCHeader(allocator, in_path, outfile_name, vname, sname, compiled.binary);
    } else compiled.binary;
    defer if (header_mode) allocator.free(out_bytes);

    if (std.mem.eql(u8, outfile_name, "-")) {
        try writeAll(1, out_bytes);
    } else {
        const z = try allocator.dupeSentinel(u8, outfile_name, 0);
        defer allocator.free(z);
        const fd = open(z.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
        if (fd < 0) return 1;
        defer _ = close(fd);
        try writeAll(fd, out_bytes);
    }
    return 0;
}

test "compileXTemplate encodes X header, GUID, keywords, numbers, and pragmas" {
    const allocator = std.testing.allocator;
    const sample =
        \\xof 0302txt 0064
        \\#pragma xftmpl name D3DRM_XTEMPLATES
        \\#pragma xftmpl size D3DRM_XTEMPLATE_BYTES
        \\template Header {
        \\ <3D82AB43-62DA-11cf-AB39-0020AF71E433>
        \\ WORD major;
        \\ DWORD flags;
        \\}
    ;
    var res = try compileXTemplate(allocator, sample);
    defer res.deinit(allocator);

    try std.testing.expectEqualStrings("xof 0302bin 0064", res.binary[0..16]);
    try std.testing.expectEqualStrings("D3DRM_XTEMPLATES", res.pragma_name.?);
    try std.testing.expectEqualStrings("D3DRM_XTEMPLATE_BYTES", res.pragma_size.?);
    try std.testing.expect(res.binary.len > 48);

    const hdr = try formatCHeader(allocator, "test.x", "rmxftmpl.h", res.pragma_name.?, res.pragma_size, res.binary);
    defer allocator.free(hdr);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#ifndef __VODKA_RMXFTMPL_H") != null);
}
