// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Message Compiler (vodka-mc) — CLI entry point and integration tests.

const std = @import("std");

pub const lexer = @import("lexer.zig");
pub const parser = @import("parser.zig");
pub const emitter = @import("emitter.zig");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

fn writeFd(fd: c_int, s: []const u8) void {
    var off: usize = 0;
    while (off < s.len) {
        const n = write(fd, s.ptr + off, s.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_RDONLY);
    if (fd < 0) return error.FileOpenFailed;
    defer _ = close(fd);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.FileReadFailed;
        if (n == 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try buf.toOwnedSlice(allocator);
}

fn writeFile(allocator: std.mem.Allocator, path: []const u8, data: []const u8) !void {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
    if (fd < 0) return error.FileCreateFailed;
    defer _ = close(fd);

    var off: usize = 0;
    while (off < data.len) {
        const n = write(fd, data.ptr + off, data.len - off);
        if (n <= 0) return error.FileWriteFailed;
        off += @intCast(n);
    }
}

/// Convert UTF-16LE input (with optional BOM) into UTF-8 for lexing (`-u` flag).
pub fn decodeUtf16LeToUtf8Alloc(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    if (raw.len % 2 != 0) return error.InvalidUtf16;
    var start: usize = 0;
    if (raw.len >= 2 and raw[0] == 0xFF and raw[1] == 0xFE) {
        start = 2;
    }
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var i: usize = start;
    while (i + 1 < raw.len) {
        const unit0 = std.mem.readInt(u16, raw[i..][0..2], .little);
        i += 2;
        var cp: u21 = unit0;
        if (unit0 >= 0xD800 and unit0 <= 0xDBFF and i + 1 < raw.len) {
            const unit1 = std.mem.readInt(u16, raw[i..][0..2], .little);
            if (unit1 >= 0xDC00 and unit1 <= 0xDFFF) {
                i += 2;
                cp = 0x10000 + ((@as(u21, unit0 - 0xD800) << 10) | @as(u21, unit1 - 0xDC00));
            }
        }
        var enc: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &enc) catch continue;
        try out.appendSlice(allocator, enc[0..n]);
    }
    return try out.toOwnedSlice(allocator);
}

fn stemWithoutExt(path: []const u8) []const u8 {
    const base = if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| path[idx + 1 ..] else path;
    if (std.mem.lastIndexOfScalar(u8, base, '.')) |dot| {
        if (dot > 0) return base[0..dot];
    }
    return base;
}

fn joinPathAlloc(allocator: std.mem.Allocator, dir: ?[]const u8, file: []const u8) ![]u8 {
    if (dir) |d| {
        if (d.len > 0) {
            const trimmed = std.mem.trimEnd(u8, d, "/");
            return try std.fmt.allocPrint(allocator, "{s}/{s}", .{ trimmed, file });
        }
    }
    return try allocator.dupe(u8, file);
}

fn printHelp() void {
    writeFd(1,
        \\Usage: vodka-mc [OPTIONS] <input.mc>
        \\Vodka Windows Message Compiler (.mc -> .h, .rc, .bin).
        \\
        \\Options:
        \\  -h, --help      Display this help message and exit
        \\  -o <file>       Output .rc resource script path
        \\  -H <file>       Output .h C header file path
        \\  -r <dir>        Output directory for .rc and .bin files
        \\  -u              Input .mc file is UTF-16LE Unicode
        \\  -U              Emit Unicode (UTF-16LE) .bin message tables (default)
        \\  -A              Emit ANSI .bin message tables
        \\  -c              Set the Customer bit (bit 29) in all message IDs
        \\  -d              Emit decimal values in the generated .h header
        \\  -v              Verbose diagnostic output
        \\
    );
}

pub const CliConfig = struct {
    in_path: ?[]const u8 = null,
    rc_out: ?[]const u8 = null,
    hdr_out: ?[]const u8 = null,
    rc_dir: ?[]const u8 = null,
    unicode_input: bool = false,
    unicode_output: bool = true,
    customer_bit: bool = false,
    decimal_values: bool = false,
    verbose: bool = false,
    show_help: bool = false,
};

pub fn parseCliArgs(args: []const []const u8) !CliConfig {
    var cfg = CliConfig{};
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            cfg.show_help = true;
            return cfg;
        } else if (std.mem.eql(u8, arg, "-o")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.rc_out = args[i];
        } else if (std.mem.eql(u8, arg, "-H")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.hdr_out = args[i];
        } else if (std.mem.eql(u8, arg, "-r")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.rc_dir = args[i];
        } else if (std.mem.eql(u8, arg, "-u")) {
            cfg.unicode_input = true;
        } else if (std.mem.eql(u8, arg, "-U")) {
            cfg.unicode_output = true;
        } else if (std.mem.eql(u8, arg, "-A")) {
            cfg.unicode_output = false;
        } else if (std.mem.eql(u8, arg, "-c")) {
            cfg.customer_bit = true;
        } else if (std.mem.eql(u8, arg, "-d")) {
            cfg.decimal_values = true;
        } else if (std.mem.eql(u8, arg, "-v")) {
            cfg.verbose = true;
        } else if (arg.len > 0 and arg[0] != '-') {
            cfg.in_path = arg;
        } else {
            return error.UnknownOption;
        }
    }
    return cfg;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var arg_slices: std.ArrayList([]const u8) = .empty;
    defer arg_slices.deinit(allocator);
    for (raw_args[1..]) |a| {
        try arg_slices.append(allocator, std.mem.span(a));
    }

    const cfg = parseCliArgs(arg_slices.items) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-mc: argument error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 2;
    };

    if (cfg.show_help) {
        printHelp();
        return 0;
    }

    const in_path = cfg.in_path orelse {
        writeFd(2, "vodka-mc: missing input .mc file (use --help for usage)\n");
        return 1;
    };

    const raw_bytes = readFileAlloc(allocator, in_path) catch {
        writeFd(2, "vodka-mc: failed to read input file\n");
        return 1;
    };
    defer allocator.free(raw_bytes);

    var decoded_buf: ?[]u8 = null;
    defer if (decoded_buf) |b| allocator.free(b);

    const source: []const u8 = if (cfg.unicode_input) blk: {
        decoded_buf = decodeUtf16LeToUtf8Alloc(allocator, raw_bytes) catch {
            writeFd(2, "vodka-mc: invalid UTF-16LE input\n");
            return 1;
        };
        break :blk decoded_buf.?;
    } else raw_bytes;

    var mc = parser.parseMc(allocator, source, .{ .customer_bit = cfg.customer_bit }) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-mc: parse error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };
    defer mc.deinit(allocator);

    const stem = stemWithoutExt(in_path);

    // 1. Emit C header (.h)
    const hdr_text = try emitter.emitHeaderAlloc(allocator, &mc, .{ .decimal_values = cfg.decimal_values });
    defer allocator.free(hdr_text);

    const hdr_path = if (cfg.hdr_out) |hp|
        try allocator.dupe(u8, hp)
    else blk: {
        const def_h = try std.fmt.allocPrint(allocator, "{s}.h", .{stem});
        defer allocator.free(def_h);
        break :blk try joinPathAlloc(allocator, cfg.rc_dir, def_h);
    };
    defer allocator.free(hdr_path);

    writeFile(allocator, hdr_path, hdr_text) catch {
        writeFd(2, "vodka-mc: failed to write header file\n");
        return 1;
    };

    // 2. Emit resource script (.rc)
    const rc_text = try emitter.emitRcAlloc(allocator, &mc, .{});
    defer allocator.free(rc_text);

    const rc_path = if (cfg.rc_out) |rp|
        try allocator.dupe(u8, rp)
    else blk: {
        const def_rc = try std.fmt.allocPrint(allocator, "{s}.rc", .{stem});
        defer allocator.free(def_rc);
        break :blk try joinPathAlloc(allocator, cfg.rc_dir, def_rc);
    };
    defer allocator.free(rc_path);

    writeFile(allocator, rc_path, rc_text) catch {
        writeFd(2, "vodka-mc: failed to write .rc file\n");
        return 1;
    };

    // 3. Emit per-language .bin message tables
    const bins = try emitter.emitAllBinsAlloc(allocator, &mc, .{ .unicode = cfg.unicode_output });
    defer {
        for (bins) |*b| b.deinit(allocator);
        allocator.free(bins);
    }

    for (bins) |b| {
        const bin_path = try joinPathAlloc(allocator, cfg.rc_dir, b.filename);
        defer allocator.free(bin_path);
        writeFile(allocator, bin_path, b.data) catch {
            writeFd(2, "vodka-mc: failed to write .bin message table\n");
            return 1;
        };
    }

    if (cfg.verbose) {
        const info = try std.fmt.allocPrint(
            allocator,
            "vodka-mc: compiled {d} message(s), {d} binary table(s)\n",
            .{ mc.messages.items.len, bins.len },
        );
        defer allocator.free(info);
        writeFd(1, info);
    }

    return 0;
}

test {
    std.testing.refAllDecls(@This());
}

test "vodka-mc CLI parser and UTF-16LE decoder end-to-end" {
    const argv = [_][]const u8{ "-c", "-d", "-U", "-v", "-H", "out.h", "-o", "out.rc", "-r", "build", "errors.mc" };
    const cfg = try parseCliArgs(&argv);
    try std.testing.expect(cfg.customer_bit);
    try std.testing.expect(cfg.decimal_values);
    try std.testing.expect(cfg.unicode_output);
    try std.testing.expect(cfg.verbose);
    try std.testing.expectEqualStrings("out.h", cfg.hdr_out.?);
    try std.testing.expectEqualStrings("out.rc", cfg.rc_out.?);
    try std.testing.expectEqualStrings("build", cfg.rc_dir.?);
    try std.testing.expectEqualStrings("errors.mc", cfg.in_path.?);

    // UTF-16LE with BOM -> UTF-8
    const utf16_in = [_]u8{ 0xFF, 0xFE, 'M', 0, 'C', 0, '\n', 0 };
    const utf8_out = try decodeUtf16LeToUtf8Alloc(std.testing.allocator, &utf16_in);
    defer std.testing.allocator.free(utf8_out);
    try std.testing.expectEqualStrings("MC\n", utf8_out);
}
